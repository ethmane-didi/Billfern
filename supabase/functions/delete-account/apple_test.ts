// deno test supabase/functions/delete-account/
import assert from "node:assert/strict";
import { appleSecrets, revokeAppleAccess } from "./apple.ts";

const pair = await crypto.subtle.generateKey(
  { name: "ECDSA", namedCurve: "P-256" },
  true,
  ["sign", "verify"],
);
const pkcs8 = await crypto.subtle.exportKey("pkcs8", pair.privateKey);
const base64 = btoa(String.fromCharCode(...new Uint8Array(pkcs8)));
// Generated for this run only, never a real key.
const secrets = {
  teamId: "TEAM",
  keyId: "KEY",
  clientId: "com.billfern.app",
  privateKey:
    `-----BEGIN PRIVATE KEY-----\n${base64}\n-----END PRIVATE KEY-----`,
};

const token = (claims: Record<string, unknown>) =>
  `h.${btoa(JSON.stringify(claims)).replaceAll("=", "")}.s`;
const owner = {
  iss: "https://appleid.apple.com",
  aud: "com.billfern.app",
  sub: "apple-user",
};

/** Answers like Apple and records every request. */
function fakeApple(
  {
    claims = owner as Record<string, unknown>,
    tokenStatus = 200,
    revokeStatus = 200,
  } = {},
) {
  const calls: { path: string; form: URLSearchParams }[] = [];
  const request = ((url: string, init: RequestInit) => {
    const path = new URL(url).pathname;
    calls.push({ path, form: init.body as URLSearchParams });
    return Promise.resolve(
      path === "/auth/token"
        ? new Response(
          JSON.stringify({ id_token: token(claims), refresh_token: "refresh" }),
          { status: tokenStatus },
        )
        : new Response(null, { status: revokeStatus }),
    );
  }) as typeof fetch;
  return { calls, request };
}

Deno.test("revokes the account owner's access", async () => {
  const apple = fakeApple();
  assert.equal(
    await revokeAppleAccess("code", "apple-user", secrets, apple.request),
    true,
  );
  assert.deepEqual(apple.calls.map((c) => c.path), [
    "/auth/token",
    "/auth/revoke",
  ]);
  assert.equal(apple.calls[0].form.get("code"), "code");
  assert.equal(apple.calls[1].form.get("token"), "refresh");
});

Deno.test("signs a short-lived client secret", async () => {
  const apple = fakeApple();
  await revokeAppleAccess("code", "apple-user", secrets, apple.request);
  const [head, body, signature] = apple.calls[0].form
    .get("client_secret")!.split(".");
  const decode = (part: string) =>
    atob(part.replaceAll("-", "+").replaceAll("_", "/"));
  assert.deepEqual(JSON.parse(decode(head)), { alg: "ES256", kid: "KEY" });
  const claims = JSON.parse(decode(body));
  assert.equal(claims.iss, "TEAM");
  assert.equal(claims.sub, "com.billfern.app");
  assert.equal(claims.exp - claims.iat, 300);
  assert.ok(
    await crypto.subtle.verify(
      { name: "ECDSA", hash: "SHA-256" },
      pair.publicKey,
      Uint8Array.from(decode(signature), (c) => c.charCodeAt(0)),
      new TextEncoder().encode(`${head}.${body}`),
    ),
  );
});

Deno.test("never revokes somebody else's access", async () => {
  for (
    const claims of [
      { ...owner, sub: "another-user" },
      { ...owner, aud: "com.example.other" },
      { ...owner, iss: "https://example.com" },
      {},
    ]
  ) {
    const apple = fakeApple({ claims });
    assert.equal(
      await revokeAppleAccess("code", "apple-user", secrets, apple.request),
      false,
    );
    assert.deepEqual(apple.calls.map((c) => c.path), ["/auth/token"]);
  }
});

Deno.test("reports an expired code and a failed revocation", async () => {
  for (const failure of [{ tokenStatus: 400 }, { revokeStatus: 503 }]) {
    const apple = fakeApple(failure);
    assert.equal(
      await revokeAppleAccess("code", "apple-user", secrets, apple.request),
      false,
    );
  }
});

Deno.test("accepts a key saved on one line", async () => {
  const oneLine = secrets.privateKey.replaceAll("\n", "\\n");
  assert.ok(
    await revokeAppleAccess("code", "apple-user", {
      ...secrets,
      privateKey: oneLine,
    }, fakeApple().request),
  );
});

Deno.test("needs every secret", () => {
  const all: Record<string, string> = {
    APPLE_TEAM_ID: "a",
    APPLE_KEY_ID: "b",
    APPLE_CLIENT_ID: "c",
    APPLE_PRIVATE_KEY: "d",
  };
  assert.ok(appleSecrets((name) => all[name]));
  for (const missing of Object.keys(all)) {
    assert.equal(
      appleSecrets((name) => name === missing ? undefined : all[name]),
      null,
    );
  }
});
