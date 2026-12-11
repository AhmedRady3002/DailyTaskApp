const PBKDF2_ITERATIONS = 100_000;
const SALT_BYTES = 16;
const HASH_BITS = 256;
const SESSION_TOKEN_BYTES = 32;

const textEncoder = new TextEncoder();

function toHex(bytes) {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
}

function fromHex(hex) {
  if (typeof hex !== 'string' || hex.length % 2 !== 0) {
    throw new Error('Invalid hex string');
  }
  const bytes = new Uint8Array(hex.length / 2);
  for (let i = 0; i < bytes.length; i++) {
    bytes[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  return bytes;
}

/**
 * Constant-time UTF-8 string comparison.
 */
export function timingSafeEqualStrings(a, b) {
  const aBytes = textEncoder.encode(a);
  const bBytes = textEncoder.encode(b);
  const maxLen = Math.max(aBytes.length, bBytes.length);
  let diff = aBytes.length ^ bBytes.length;

  for (let i = 0; i < maxLen; i++) {
    diff |= (aBytes[i] ?? 0) ^ (bBytes[i] ?? 0);
  }
  return diff === 0;
}

async function derivePasswordHex(password, saltBytes) {
  const keyMaterial = await crypto.subtle.importKey(
    'raw',
    textEncoder.encode(password),
    'PBKDF2',
    false,
    ['deriveBits']
  );
  const derivedBits = await crypto.subtle.deriveBits(
    {
      name: 'PBKDF2',
      salt: saltBytes,
      iterations: PBKDF2_ITERATIONS,
      hash: 'SHA-256',
    },
    keyMaterial,
    HASH_BITS
  );
  return toHex(new Uint8Array(derivedBits));
}

/**
 * Generates a random PBKDF2-SHA256 salt and derived hash compatible with Cloudflare Workers.
 */
export async function hashPassword(password) {
  const saltBytes = crypto.getRandomValues(new Uint8Array(SALT_BYTES));
  const hashHex = await derivePasswordHex(password, saltBytes);
  return {
    saltHex: toHex(saltBytes),
    hashHex,
  };
}

/**
 * Verifies a plaintext password against a stored PBKDF2-SHA256 salt and hash.
 */
export async function verifyPassword(password, saltHex, expectedHashHex) {
  const derivedHex = await derivePasswordHex(password, fromHex(saltHex));
  return timingSafeEqualStrings(derivedHex, expectedHashHex);
}

/**
 * Generates an opaque 256-bit random session token.
 */
export function generateSessionToken() {
  return toHex(crypto.getRandomValues(new Uint8Array(SESSION_TOKEN_BYTES)));
}

/**
 * Hashes a bearer token with SHA-256 before storing or querying in D1.
 */
export async function hashSessionToken(token) {
  const digest = await crypto.subtle.digest('SHA-256', textEncoder.encode(token));
  return toHex(new Uint8Array(digest));
}
