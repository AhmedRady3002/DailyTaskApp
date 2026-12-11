const SQL = {
  FIND_USER_BY_USERNAME: `
    SELECT id, username, display_username, password_hash, password_salt, created_at
    FROM users
    WHERE username = ?1
  `,
  FIND_USER_BY_ID: `
    SELECT id, username, display_username, created_at
    FROM users
    WHERE id = ?1
  `,
  INSERT_USER: `
    INSERT INTO users (id, username, display_username, password_hash, password_salt, created_at)
    VALUES (?1, ?2, ?3, ?4, ?5, ?6)
  `,
  INSERT_SESSION: `
    INSERT INTO sessions (token_hash, user_id, created_at, expires_at)
    VALUES (?1, ?2, ?3, ?4)
  `,
  FIND_SESSION_USER: `
    SELECT s.token_hash, s.user_id, s.expires_at, u.display_username
    FROM sessions s
    INNER JOIN users u ON u.id = s.user_id
    WHERE s.token_hash = ?1
  `,
  DELETE_SESSION: `
    DELETE FROM sessions
    WHERE token_hash = ?1
  `,
};

/**
 * Pure SQL repository for user accounts and hashed session tokens in Cloudflare D1.
 */
export function createAuthRepository(db) {
  return {
    SQL,

    async findUserByUsername(normalizedUsername) {
      return db.prepare(SQL.FIND_USER_BY_USERNAME).bind(normalizedUsername).first();
    },

    async findUserById(userId) {
      return db.prepare(SQL.FIND_USER_BY_ID).bind(userId).first();
    },

    async createUserAndSession({ user, session }) {
      const insertUser = db
        .prepare(SQL.INSERT_USER)
        .bind(
          user.id,
          user.username,
          user.displayUsername,
          user.passwordHash,
          user.passwordSalt,
          user.createdAt
        );
      const insertSession = db
        .prepare(SQL.INSERT_SESSION)
        .bind(session.tokenHash, user.id, session.createdAt, session.expiresAt);
      await db.batch([insertUser, insertSession]);
    },

    async createSession({ tokenHash, userId, createdAt, expiresAt }) {
      await db
        .prepare(SQL.INSERT_SESSION)
        .bind(tokenHash, userId, createdAt, expiresAt)
        .run();
    },

    async findSessionWithUser(tokenHash) {
      return db.prepare(SQL.FIND_SESSION_USER).bind(tokenHash).first();
    },

    async deleteSession(tokenHash) {
      await db.prepare(SQL.DELETE_SESSION).bind(tokenHash).run();
    },
  };
}
