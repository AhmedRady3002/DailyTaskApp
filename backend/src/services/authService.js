import { ConflictError, UnauthorizedError } from '../models/task.js';
import {
  generateSessionToken,
  hashPassword,
  hashSessionToken,
  verifyPassword,
} from '../utils/crypto.js';

const SESSION_TTL_MS = 90 * 24 * 60 * 60 * 1000;

function formatUserDto(row) {
  return {
    id: row.id ?? row.user_id,
    username: row.display_username ?? row.username,
  };
}

/**
 * User authentication and session management service.
 */
export function createAuthService({
  authRepository,
  clock = () => new Date(),
  idGenerator = () => crypto.randomUUID(),
}) {
  function currentDates() {
    const now = clock();
    return {
      createdAt: now.toISOString(),
      expiresAt: new Date(now.getTime() + SESSION_TTL_MS).toISOString(),
    };
  }

  async function issueSession(userId) {
    const rawToken = generateSessionToken();
    const tokenHash = await hashSessionToken(rawToken);
    const { createdAt, expiresAt } = currentDates();
    return { rawToken, tokenHash, createdAt, expiresAt };
  }

  return {
    async register({ username, password }) {
      const normalized = username.toLowerCase();
      const existing = await authRepository.findUserByUsername(normalized);
      if (existing) {
        throw new ConflictError('Username is already taken', 'USERNAME_TAKEN');
      }

      const { saltHex, hashHex } = await hashPassword(password);
      const userId = idGenerator();
      const { rawToken, tokenHash, createdAt, expiresAt } =
        await issueSession(userId);

      try {
        await authRepository.createUserAndSession({
          user: {
            id: userId,
            username: normalized,
            displayUsername: username,
            passwordHash: hashHex,
            passwordSalt: saltHex,
            createdAt,
          },
          session: {
            tokenHash,
            createdAt,
            expiresAt,
          },
        });
      } catch (err) {
        if (String(err?.message || '').toUpperCase().includes('UNIQUE')) {
          throw new ConflictError('Username is already taken', 'USERNAME_TAKEN');
        }
        throw err;
      }

      return {
        token: rawToken,
        user: {
          id: userId,
          username,
        },
      };
    },

    async login({ username, password }) {
      const normalized = username.toLowerCase();
      const userRow = await authRepository.findUserByUsername(normalized);
      if (!userRow) {
        throw new UnauthorizedError('Invalid username or password');
      }

      const valid = await verifyPassword(
        password,
        userRow.password_salt,
        userRow.password_hash
      );
      if (!valid) {
        throw new UnauthorizedError('Invalid username or password');
      }

      const { rawToken, tokenHash, createdAt, expiresAt } =
        await issueSession(userRow.id);

      await authRepository.createSession({
        tokenHash,
        userId: userRow.id,
        createdAt,
        expiresAt,
      });

      return {
        token: rawToken,
        user: formatUserDto(userRow),
      };
    },

    async authenticateToken(rawToken) {
      if (!rawToken) {
        throw new UnauthorizedError('Missing Bearer token');
      }
      const tokenHash = await hashSessionToken(rawToken);
      const session = await authRepository.findSessionWithUser(tokenHash);
      if (!session) {
        throw new UnauthorizedError('Invalid or expired session');
      }

      const nowIso = clock().toISOString();
      if (session.expires_at <= nowIso) {
        await authRepository.deleteSession(tokenHash);
        throw new UnauthorizedError('Session expired');
      }

      return {
        tokenHash,
        user: formatUserDto(session),
      };
    },

    async logout(tokenHash) {
      if (tokenHash) {
        await authRepository.deleteSession(tokenHash);
      }
      return { ok: true };
    },
  };
}
