-- Read-only check of a Billfern database: lists every difference from the
-- access rules in migrations/. No rows means everything is as intended.
--
--   supabase db query --linked --file supabase/verify_access.sql
--
-- CI runs it against the disposable stack (.github/workflows/backend-ci.yml).
with
expected_grants (object, role, privilege) as (
  values
    ('subscriptions', 'authenticated', 'SELECT'),
    ('subscription_revisions', 'authenticated', 'SELECT'),
    ('sync_operations', 'authenticated', 'SELECT'),
    ('profiles', 'authenticated', 'SELECT'),
    ('profiles', 'authenticated', 'INSERT'),
    ('profiles', 'authenticated', 'UPDATE'),
    ('profiles', 'authenticated', 'DELETE'),
    ('payment_records', 'authenticated', 'SELECT'),
    ('payment_records', 'authenticated', 'INSERT'),
    ('payment_records', 'authenticated', 'UPDATE'),
    ('payment_records', 'authenticated', 'DELETE')
),
actual_grants as (
  select c.relname::text as object,
         coalesce(r.rolname::text, 'public') as role,
         a.privilege_type as privilege
  from pg_class c
  cross join lateral aclexplode(c.relacl) a
  left join pg_roles r on r.oid = a.grantee
  where c.relnamespace = 'public'::regnamespace
    and (a.grantee = 0 or r.rolname in ('anon', 'authenticated'))
),
expected_policies (tbl, name, command) as (
  values
    ('profiles', 'profiles_select_own', 'SELECT'),
    ('profiles', 'profiles_insert_own', 'INSERT'),
    ('profiles', 'profiles_update_own', 'UPDATE'),
    ('profiles', 'profiles_delete_own', 'DELETE'),
    ('subscriptions', 'subscriptions_select_own', 'SELECT'),
    ('subscription_revisions', 'revisions_select_own', 'SELECT'),
    ('sync_operations', 'sync_operations_select_own', 'SELECT'),
    ('payment_records', 'payments_select_own', 'SELECT'),
    ('payment_records', 'payments_insert_own', 'INSERT'),
    ('payment_records', 'payments_update_own', 'UPDATE'),
    ('payment_records', 'payments_delete_own', 'DELETE')
),
actual_policies as (
  select tablename::text as tbl, policyname::text as name, cmd as command
  from pg_policies
  where schemaname = 'public'
    and permissive = 'PERMISSIVE'
    and roles = array['authenticated']::name[]
    -- Every policy compares the row's owner with the caller.
    and (cmd = 'INSERT' or (qual like '%auth.uid()%' and qual like '%user_id%'))
    and (cmd not in ('INSERT', 'UPDATE')
      or (with_check like '%auth.uid()%' and with_check like '%user_id%'))
),
-- Event-trigger functions (Supabase's own helpers) can't be called by clients.
functions as (
  select p.oid, p.proname::text as name, p.prosecdef, p.proconfig,
         p.proname in ('sync_push', 'sync_pull') as entry_point
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.prorettype <> 'event_trigger'::regtype
)
select 'missing grant' as problem, concat_ws(' ', privilege, object, role) as detail
from (select * from expected_grants except select * from actual_grants) g
union all
select 'unexpected grant', concat_ws(' ', privilege, object, role)
from (select * from actual_grants except select * from expected_grants) g
union all
select 'missing or altered policy', concat_ws(' ', tbl, name)
from (select * from expected_policies except select * from actual_policies) p
union all
select 'unexpected policy', concat_ws(' ', tablename, policyname)
from pg_policies
where schemaname = 'public'
  and policyname::text not in (select name from expected_policies)
union all
select 'row level security is off', relname::text
from pg_class
where relnamespace = 'public'::regnamespace and relkind in ('r', 'p')
  and not relrowsecurity
union all
select 'function callable by anon', name
from functions where has_function_privilege('anon', oid, 'execute')
union all
select 'internal function callable by users', name
from functions
where not entry_point and has_function_privilege('authenticated', oid, 'execute')
union all
select 'sync function not callable by users', name
from (values ('sync_push'), ('sync_pull')) as e (name)
where not exists (
  select from functions f
  where f.name = e.name and has_function_privilege('authenticated', f.oid, 'execute'))
union all
select 'function without a fixed search_path', name
from functions
where prosecdef
  and not coalesce(proconfig @> array['search_path=""'], false)
order by 1, 2;
