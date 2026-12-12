// Sign in with Apple: confirms an account deletion and revokes Billfern's
// access (https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple).
//
// Nothing here is stored or logged: the code, the tokens and the client
// secret live only for the length of one request.

const APPLE = "https://appleid.apple.com";
const TIMEOUT_MS = 4000;

export interface AppleSecrets {
  teamId: string;
  keyId: string;
  clientId: string;
  /** Contents of the .p8 file. */
  privateKey: string;
}

/** The function's secrets, or null while they aren't configured. */
export function appleSecrets(
  env: (name: string) => string | undefined,
): AppleSecrets | null {
  const teamId = env("APPLE_TEAM_ID");
  const keyId = env("APPLE_KEY_ID");
  const clientId = env("APPLE_CLIENT_ID");
  const privateKey = env("APPLE_PRIVATE_KEY");
  if (!teamId || !keyId || !clientId || !privateKey) return null;
  return { teamId, keyId, clientId, privateKey };
}

/**
 * Checks that `code` belongs to the Apple user `appleUserId`, then revokes
 * Billfern's access. Returns false, revoking nothing, when Apple refuses the
 * code (expired or already used) or it belongs to somebody else.
 * Throws when Apple can't be reached or the key is invalid.
 */
export async function revokeAppleAccess(
  code: string,
  appleUserId: string,
  secrets: AppleSecrets,
  request: typeof fetch = fetch,
): Promise<boolean> {
  const client = {
    client_id: secrets.clientId,
    client_secret: await clientSecret(secrets),
  };
  const exchange = await post(request, "/auth/token", {
    ...client,
    code,
    grant_type: "authorization_code",
  });
  if (!exchange.ok) {
    await exchange.body?.cancel();
    return false;
  }
  const tokens = await exchange.json();

  // Received directly from Apple over TLS, so the claims can be trusted
  // without checking the token's signature again.
  const claims = claimsOf(tokens.id_token);
  const matches = claims?.iss === APPLE &&
    claims.aud === secrets.clientId &&
    claims.sub === appleUserId;
  if (!matches || typeof tokens.refresh_token !== "string") return false;

  const revocation = await post(request, "/auth/revoke", {
    ...client,
    token: tokens.refresh_token,
    token_type_hint: "refresh_token",
  });
  await revocation.body?.cancel();
  return revocation.ok;
}

function post(
  request: typeof fetch,
  path: string,
  form: Record<string, string>,
): Promise<Response> {
  return request(`${APPLE}${path}`, {
    method: "POST",
    body: new URLSearchParams(form),
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
}

/** A short-lived JWT signed with the private key (ES256). */
async function clientSecret(secrets: AppleSecrets): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const unsigned = [
    { alg: "ES256", kid: secrets.keyId },
    {
      iss: secrets.teamId,
      iat: now,
      exp: now + 300,
      aud: APPLE,
      sub: secrets.clientId,
    },
  ].map((part) => base64Url(new TextEncoder().encode(JSON.stringify(part))))
    .join(".");
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    await importKey(secrets.privateKey),
    new TextEncoder().encode(unsigned),
  );
  return `${unsigned}.${base64Url(new Uint8Array(signature))}`;
}

function importKey(pem: string): Promise<CryptoKey> {
  const base64 = pem
    .replace(/-----[A-Z ]+-----/g, "")
    .replace(/\\n|\s/g, "");
  return crypto.subtle.importKey(
    "pkcs8",
    Uint8Array.from(atob(base64), (char) => char.charCodeAt(0)),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
}

function base64Url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes))
    .replaceAll("+", "-")
    .replaceAll("/", "_")
    .replaceAll("=", "");
}

function claimsOf(token: unknown): Record<string, unknown> | null {
  if (typeof token !== "string") return null;
  try {
    const payload = token.split(".")[1];
    return JSON.parse(
      atob(payload.replaceAll("-", "+").replaceAll("_", "/")),
    );
  } catch {
    return null;
  }
}
