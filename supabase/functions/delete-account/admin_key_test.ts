// deno test supabase/functions/delete-account/
import assert from "node:assert/strict";
import { adminKey } from "./admin_key.ts";

const keyFrom = (all: Record<string, string>) => adminKey((name) => all[name]);

Deno.test("prefers the project's default secret key", () => {
  assert.equal(
    keyFrom({
      SUPABASE_SECRET_KEYS: '{"default":"new"}',
      SUPABASE_SERVICE_ROLE_KEY: "legacy",
    }),
    "new",
  );
});

Deno.test("falls back to the legacy key", () => {
  for (const secretKeys of ["", "{}", "null", "not json", '{"default":1}']) {
    assert.equal(
      keyFrom({
        SUPABASE_SECRET_KEYS: secretKeys,
        SUPABASE_SERVICE_ROLE_KEY: "legacy",
      }),
      "legacy",
    );
  }
  assert.equal(keyFrom({ SUPABASE_SERVICE_ROLE_KEY: "legacy" }), "legacy");
});

Deno.test("reports a project without keys", () => {
  assert.equal(keyFrom({}), undefined);
});
