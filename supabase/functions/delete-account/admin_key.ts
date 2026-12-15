/**
 * The server key used to delete a user. Supabase is retiring the legacy
 * service_role key, so the project's default secret key comes first.
 */
export function adminKey(
  env: (name: string) => string | undefined,
): string | undefined {
  try {
    const key = JSON.parse(env("SUPABASE_SECRET_KEYS") ?? "{}")?.default;
    if (typeof key === "string" && key) return key;
  } catch {
    // Malformed: use the legacy key.
  }
  return env("SUPABASE_SERVICE_ROLE_KEY");
}
