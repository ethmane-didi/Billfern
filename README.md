# Billfern

**Track smarter. Spend less.**

Billfern is a premium, AI-powered subscription tracker and personal finance app for
iOS and Android. It helps people manage recurring payments, see upcoming renewals,
find subscriptions they no longer need, and save money.

> **Status:** early development. Users can manage their own subscriptions (add from an
> 82-service catalog or create custom ones, edit, pause, resume and delete), stored locally
> on the device, and explore spending analytics. An optional account adds cloud backup
> and sync through Supabase. Billfern works fully offline and without an account.
> Converted totals use European Central Bank reference rates, and savings suggestions
> are local rules, not AI.

## Dashboard

The home screen shows:

- A greeting with your optional display name and a notifications button that opens the notification centre
- Monthly spending, the change versus last month, the number of active subscriptions
  and a projected yearly total
- Upcoming renewals for the next 30 days
- Your top insight with its key figure (for example potential savings or a projected
  charge) and "See all insights". It's computed on the device by local rules, not AI,
  and tagged "Sample data" when it comes from sample data
- A six-month spending trend and a breakdown by category
- Subscription cards and an "Add subscription" action

Every figure is derived from one subscription list (`subscriptionsProvider`) by
`SpendingCalculator`. Amounts are stored as integer cents, so totals always agree
across cards.

The visual reference is [`docs/design/dashboard-reference.png`](docs/design/dashboard-reference.png).

## Subscription catalog and logos

- **Catalog:** 82 popular services across entertainment, music, AI, design,
  productivity, cloud storage, development, gaming, fitness, education, security and
  Nordic services, in `assets/data/subscription_catalog.json`. It stores identity,
  category, brand colour, aliases and the logo path, never prices.
- **Logos:** 59 brand logos are bundled as offline SVGs in `assets/logos/`, from
  [Simple Icons](https://simpleicons.org/) (CC0). Services without a permitted logo
  show coloured initials. Sources and brand guidelines are listed in
  [`docs/brand-logos.md`](docs/brand-logos.md).
- **Regenerating:** run `python3 tool/catalog/build_catalog.py <extracted simple-icons package>`.
  That script is the single source of truth for the catalog.

Users will be able to search the catalog or add custom subscriptions (Phase 3).

## Branding

The official Billfern logo lives in `assets/branding/` and is shown on the first-launch
welcome screen, in the dashboard header and in Settings → About. Third-party service
logos are kept separately in `assets/logos/`.

## Subscription management

- **Subscriptions tab:** monthly total, active and paused counts, search, All, Active
  and Paused tabs, category filters, and sorting by next renewal, name or price
  (compared in your display currency).
- **Add:** search the catalog or browse popular services, filter by category, or
  create a custom subscription. Picking a service fills in its name, logo, category
  and brand colour. You enter the amount, currency, billing cycle (weekly, monthly,
  quarterly, yearly or a custom interval) and the next renewal date, plus
  reminders (Default, Off or Custom), plan, website and notes.
- **Details:** original price and currency, converted monthly and yearly estimates,
  schedule, category, reminder and notes, with edit, pause or resume, and delete
  (with confirmation).
- **Storage:** data is stored on the device in a small local database (sembast) and
  survives restarts. Pausing, price changes, billing-cycle changes and deletions
  never rewrite past months (see [Analytics](#analytics)).
- **Sample data:** you can explore sample data from the empty state. It's kept
  separate, never saved, and clearly labelled.

## Analytics

The Analytics tab shows, in your display currency:

- **Overview:** this month's spending (the same figure as the dashboard), the change
  against last month, projected yearly cost, active and paused counts, and the
  exchange-rate status.
- **Spending trend:** an interactive chart over 3, 6 or 12 months. Tap a month (or use
  the arrows) to see its total and the change from the month before. Below the chart
  are the period total, the monthly average and a comparison with the previous period.
- **Monthly and yearly summaries:** this month, the average month, the year so far and
  the next 12 months.
- **Category breakdown:** each category's monthly spending, share, number of active
  subscriptions and a progress ring. Tap a category to see the subscriptions in it.
- **Upcoming payments:** expected payments in the next 7, 30 or 90 days. Every payment
  in the window is counted, so a weekly plan can appear several times.
- **Insights** (Analytics → See all insights, or the insight card on Home):
  - **Prioritized insights:** overlaps, price and terms changes, renewals,
    spending growth and your largest subscription, each with its evidence.
  - **Actions:** dismiss an insight (it returns if the evidence changes or it
    becomes more urgent), restore it, or mark a subscription for review.
  - **Savings scenarios:** pick subscriptions to cancel or pause hypothetically.
    You see monthly and annualized potential savings, plus the scheduled
    payments that would be avoided, kept separate. Nothing is changed.
  - **Monthly budget:** set it in any currency; it keeps that currency. You see
    how much is used, left or over, and when a missing exchange rate makes the
    comparison unavailable.
  - Converted amounts, and percentages computed from them (shares, growth,
    budget used), are marked "≈" and name the exchange rates and their date,
    including on the budget and on insight details.
  - Everything stays on the device and is separate for each account. Nothing
    from sample data is saved.
  - **Validation status (Phase 6A):** development-ready, not production-ready.
    The full automated suite (534 tests) and `flutter analyze` pass in GitHub
    Actions, and the app builds and runs on the iOS Simulator. Only a partial
    visual review has been done. Before release, these remain outstanding: the
    complete manual Smart Insights review, manual savings scenario checks,
    budget editor validation, dismissal and restoration, sample mode, manual
    accessibility and responsive-layout checks, and the
    Phase 5 hosted backend and device validation. Insights are computed
    locally by rules, not AI, and send nothing to any server.
- **Renewal reminders (Phase 7, in development):** a free feature that
  reminds you before renewals with local notifications on your phone, offline
  and without an account. Open **Settings → Renewal reminders**.
  - **Defaults:** off until you turn them on; 1 and 3 days before at 9:00; an
    extra reminder 30 days before yearly and other long plans; renewal-day
    reminder off; names and prices shown.
  - **Settings:** reminder days (1, 3, 7, 14 or 30 days before, any
    combination, or none), the renewal day, the time of day in 15-minute
    steps, the yearly-plan reminder, and "Hide names and prices" for the lock
    screen. A preview shows an example reminder (never one of your
    subscriptions), and the screen lists the next reminders set on the phone.
  - **Permission:** Billfern asks for notification permission only after you
    tap "Turn on reminders" and confirm an explanation, never on launch or
    when Settings opens. If notifications are turned off for Billfern, the
    screen says reminders won't be delivered and offers "Open Settings"; it
    checks again when you come back.
  - **Status:** the screen keeps three things apart: whether reminders are on,
    whether the phone allows notifications, and whether the reminders were
    actually set. It says "Reminders are on" only after they were set, and
    reports failures, a time zone it couldn't confirm, or a cleanup after an
    account change, with "Try again".
  - **Privacy:** settings are saved on this device and aren't synced; the
    notification text is stored by the phone's operating system; "Hide names
    and prices" removes names, prices and dates from every reminder.
  - **Limitations:** reminders cover the next 60 days, at most 48 at a time,
    and are refreshed only while Billfern is open (no background execution).
    If you don't open Billfern for a long time, later reminders stop after one
    notice. After a time-zone change, reminders follow the new zone the next
    time Billfern opens. Delivery also depends on the phone's notification,
    Focus and battery settings.
  - **Validation status:** the planning logic (N1), the native integration
    (N2), scheduling and account isolation (N3) and the settings screen (N4)
    are implemented and covered by automated tests, and the Android APK and
    unsigned iOS Simulator builds pass in CI. N5 adds the notification
    centre, per-subscription reminders and opening a subscription from a
    reminder, also covered by automated tests. N6's audit fixed two
    defects (records of deleted subscriptions are now cleaned up; a
    subscription's reminder row says when notifications are blocked). Delivery,
    taps on a real notification, the native permission prompt, the
    time-zone reading on a device, lock-screen privacy, Android reboot,
    VoiceOver and TalkBack, and a visual review on a simulator or device
    have **not** been done yet (the N6 plan in the Phase 7 specification).
  - **Development-only merge:** Phase 7 was merged into `main` on
    2026-12-05 under an explicitly approved development-only exception.
    Its automated tests and native compilation pass; notification
    delivery, the permission prompt, taps, accessibility and the visual
    review are still unverified, every runtime check in the Phase 7
    specification (section 18.3) remains mandatory, and Phase 7 isn't
    approved for production release.
  - **Notification centre:** the dashboard bell opens it. It shows whether
    reminders are on and allowed, every reminder the phone has confirmed
    for the next 60 days (subscription, renewal date, expected amount in
    its own currency, reminder time), and opens a subscription's details or
    the reminder settings. Billfern keeps no history of notifications that
    were already shown; the bell's dot means renewals due within a week.
  - **Per subscription:** a subscription's details and edit form offer
    Default (follow the settings), Off or Custom days. A reminder chosen
    in an earlier version is kept and explained until you change it.
  - **Opening a reminder** opens that subscription's details; a reminder
    for another account, a removed subscription or sample data opens a
    safe screen with a short explanation instead.
- **Smart suggestions:** local rules flag possible duplicates, overlapping services,
  annual renewals coming up and your largest subscription, with potential monthly
  and yearly savings.
  - Overlaps only count services with the same purpose, from a curated list: video
    or music streaming, cloud storage, AI assistants, office suites, VPNs, password
    managers and similar.
  - Services that merely share a category aren't counted. For example, YouTube
    Premium isn't treated as an alternative to Netflix.

### How spending is calculated

Every figure is labelled with how it was produced:

| Label | Meaning |
|---|---|
| **Estimated** | Past and current months, calculated from your recorded billing schedules, price changes and pauses. Yearly plans are spread evenly across 12 months. |
| **Projected** | Future payments, calculated from the billing schedules of active subscriptions. |
| **Confirmed** | Payments you have actually recorded. Not available yet: there is no payment confirmation or bank connection, so all history is estimated. |

Billfern never invents history:

- Months before you started tracking show **no data**, not zero.
- A trend needs at least two months of history.
- A change against a month with no spending shows no percentage.
- Price, currency and billing-cycle changes are saved as revisions, so earlier months
  keep the price that applied then.
- Pauses stay in the history.
- Deleted subscriptions stay in earlier months but leave current totals and
  projections. A subscription added and deleted in the same month leaves nothing behind.

### Known limitations

- Converted totals are estimates at the latest European Central Bank reference rates,
  also for past months. Banks and card issuers use their own rates.
- Subscriptions in a currency without a rate are left out of totals, and the screen
  says so.
- Suggestions only look at your subscription list. Billfern has no usage data, so it
  never claims that a service is unused.
- History starts at each subscription's "Paying since" date (today unless you choose an
  earlier one). Earlier months are estimated from the billing terms; Billfern doesn't
  record actual payments.
- Deleted subscriptions that already counted in earlier months move to **Ended**
  (Subscriptions → Ended), where you can see their history and remove it for good.
- Paused subscriptions are not projected, even if you plan to resume them.

## Accounts and cloud sync (optional)

Billfern never requires an account. Everything works offline on the device, and an
account only adds backup and sync across devices.

- **Sign-in with Apple** is the only method in the App Store version. It uses
  Apple's native sheet with a one-time nonce, and Hide My Email works. Removing
  Billfern from the Apple Account signs the person out but keeps their data. Setup:
  [docs/apple-sign-in-setup.md](docs/apple-sign-in-setup.md).
- **Email codes** are available in development builds (and on Android). You enter your email, then type or paste the
  verification code from the email (Billfern accepts 6 to 10 digits; the Supabase
  project currently sends 8). That verifies the address, and there is no password.
  - The **Resend** button waits 60 seconds between emails, and Supabase also limits
    how often emails can be sent.
- The session is stored in the iOS Keychain or Android Keystore. Accounts are
  recognised by their ID, never by their email address.
- **Where data lives:**
  - The device is the source of truth. Every change is saved locally first, so you
    can create, edit, pause, resume and delete subscriptions, and view analytics,
    while offline.
  - Changes are queued in a durable outbox and sent when a connection is available:
    after sign-in, after edits, when the app returns to the foreground, on
    **Settings → Sync now**, and on automatic retries with backoff.
- **Several devices:**
  - If the same subscription was changed on two devices, Billfern doesn't pick a
    winner. Settings shows the conflict, and you choose which version to keep.
  - Deleted subscriptions are never brought back by an outdated device.
- **Settings → Account & sync** shows:
  - your sign-in status
  - the sync status (offline, syncing, synced, pending changes, conflict or failed)
  - when you last synced and how many changes are waiting
  - Sync now / Retry, Sign out and Delete account

  "Synced" is only shown once the server has confirmed every change.
- **Signing out:** the account's data is hidden on the device, not deleted. Changes
  that haven't synced yet stay on the device and sync after you sign in again.
  Switching accounts never shows another account's data.
- **Subscriptions you tracked before signing in:** after you sign in, Billfern asks
  before uploading them. You can add them to your account or keep them on the device
  only. All history is kept, subscriptions are never combined by name, and the copy
  on the device is never deleted.
- **Sample data** stays in memory and is never saved or uploaded.
- **Deleting your account** removes it from Billfern's database right away: your
  subscriptions, history, preferences and pending changes. The account's data on
  this device is erased too. For an account that signs in with Apple, Apple asks for
  confirmation first and the server revokes Billfern's access. If that fails,
  nothing is deleted until the person chooses **Delete anyway**. Database backups expire according to the Supabase
  project's backup retention, and are not rewritten.
- **Erasing this device's data** (Settings → Privacy) needs confirmation. For a
  guest, it permanently deletes local subscriptions and history. For an account, it
  removes the device's copy, which then downloads again from the cloud.

### Supabase setup

Use a **dedicated development project**. Nothing here touches production.

1. Create a project at [supabase.com](https://supabase.com).
2. **Configure the app.** Copy `config/supabase.example.json` to
   `config/supabase.json` (git-ignored). Fill in:
   - `SUPABASE_URL`: Project Settings → API → Project URL.
   - `SUPABASE_PUBLISHABLE_KEY`: the **publishable** key (`sb_publishable_…`), or the
     legacy anon key.

   Never use the service-role or secret key, or the database password, in the app.
3. **Apply the database migrations** in filename order. Use either:
   - the [Supabase CLI](https://supabase.com/docs/guides/cli):
     ```bash
     supabase link --project-ref <your-dev-project-ref>
     supabase db push            # applies supabase/migrations/*.sql in order
     ```
   - or the dashboard **SQL Editor**: paste and run each file in
     `supabase/migrations/`, oldest first.
4. **Deploy the account-deletion function.** Use `supabase functions deploy
   delete-account`, or Dashboard → Edge Functions → Deploy a new function: name it
   `delete-account`, add `index.ts` and `apple.ts` from
   `supabase/functions/delete-account/`, and keep **Verify JWT** on. It reads `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` from the
   Edge runtime; the key stays on the server.
5. **Use codes in sign-in emails.** Under Authentication → Emails, edit the
   **Magic Link** template so the email contains the code `{{ .Token }}` (for example
   "Your Billfern code is {{ .Token }}"). Production doesn't use email codes.
6. **Run the app** with the configuration:
   ```bash
   flutter run --dart-define-from-file=config/supabase.json
   ```

Without `config/supabase.json`, Billfern runs in local-only mode.

### Database

| Migration | Contents |
|---|---|
| `20261125120000_billfern_schema.sql` | `profiles`, `subscriptions` (integer minor units, tombstones, versions, server change sequence), immutable `subscription_revisions` (price terms and pauses), `payment_records` (prepared, unused), `sync_operations` (idempotency), integrity checks and triggers |
| `20261125120100_billfern_rls.sql` | Revokes Supabase's default privileges, then grants the minimum. Row Level Security on every table with owner-only policies; financial tables are read-only for clients; no `anon` access |
| `20261125120200_billfern_sync_functions.sql` | `sync_push` (idempotent, version-checked, the only write path) and `sync_pull` (transaction-ordered cursor, safe under concurrent writes). Both are `SECURITY DEFINER` with an empty `search_path`, require `auth.uid()` and filter every statement by it |

**Security model:** clients can only **read** their own subscriptions, revisions and
sync records. All writes go through `sync_push`, a `SECURITY DEFINER` function with an
empty `search_path` that filters every statement by `auth.uid()`. Default Supabase
table privileges (including `TRUNCATE`) are revoked, and anonymous clients have no
access.

**Security tests (pgTAP)** act as two separate users and an anonymous client, inside
a transaction that is rolled back. Run them with `supabase test db` against a local
stack (needs Docker). You can also paste
`supabase/tests/database/rls.test.sql` into the dev project's SQL Editor after
enabling the `pgtap` extension.

### Live validation (dev project only)

1. In the **dev** project, go to Authentication → Users → Add user. Create three
   **test** users with "Auto confirm": A, B, and a disposable "delete me" user.
2. Copy `config/supabase.test.example.json` to `config/supabase.test.local.json`
   (git-ignored) and enter those test credentials.
3. Run the live suite:
   ```bash
   flutter test test_live/live_supabase_test.dart --concurrency=1
   ```

It covers sign-in, anonymous and cross-account isolation, refused direct writes,
two-device sync, offline recovery and duplicate delivery, conflicts, tombstones,
guest migration, the display currency, and account deletion. It uses synthetic data
only, and every test user's email must start with `billfern-test-`. The suite refuses
to run otherwise.

Account deletion is destructive, so it only runs with
`BILLFERN_LIVE_DELETION=run`. Recreate the "delete me" user before each such run.
Other options:
- `BILLFERN_LIVE_CONFIG` and `BILLFERN_LIVE_USERS` override the configuration paths.
- `BILLFERN_LIVE_REQUIRED=true` makes a missing configuration fail instead of skip.

Email-code sign-in itself needs a real inbox, so test it manually in the app.

### Continuous integration

There are two GitHub Actions tracks, kept strictly apart.

**Track 1: isolated backend CI** (`.github/workflows/backend-ci.yml`), active.

- **Triggers:**
  - pushes and pull requests to `main` and `feat/backend` that touch backend
    files: `supabase/`, `test_live/`, `lib/features/sync|account`, `lib/core`,
    `lib/shared`, `lib/main.dart`, the sync and account tests and helpers, the
    example configs, `tool/ci/`, `pubspec.*`, `analysis_options.yaml` or the
    workflow itself
  - manual runs
- **Where:** a GitHub-hosted Ubuntu runner with a **disposable** local Supabase
  stack. `supabase start` runs Postgres, Auth, PostgREST, the gateway and the Edge
  runtime; everything else is disabled.
- **Credentials:** none. No repository secrets and no remote Supabase credentials.
  The stack's keys and three synthetic users with random passwords exist only for
  the run.
- **Coverage:**
  - the mocked sync and account suites (at least 95 tests)
  - every migration applied from scratch, checked against
    `supabase_migrations.schema_migrations`
  - all **40** pgTAP checks in `supabase/tests/database/rls.test.sql`
  - the full live suite against the local stack, all 11 tests including end-to-end
    account deletion: cross-account isolation, sync, offline recovery and duplicate
    delivery, conflicts, tombstones, guest migration and display currency
- **Strict checks:** `tool/ci/check_test_report.py` fails the job if any test is
  skipped, failed, missing or duplicated, or if fewer tests ran than expected. The
  expected live tests are listed in `tool/ci/live_suite_tests.txt`.
- **Pinned versions:** Flutter 3.47.2, Supabase CLI 2.113.0, Postgres 17 (the dev
  project's version) and actions pinned to commit SHAs.
- **Limits:** 30-minute timeout; a new push cancels the previous run on the same ref.

**Track 2: live dev-project validation** (`.github/workflows/backend-live-dev.yml`),
prepared but **not active**.

- **Trigger:** manual only, and only once the workflow is on `main` (GitHub offers
  manual runs only for workflows on the default branch).
- **Safety gate:** it fails closed unless all of these hold:
  - the repository variable `BILLFERN_LIVE_DEV_ENABLED` is `true`
  - the run is on `main` or `feat/backend`
  - the run is at the exact commit SHA you entered
  - the `supabase-dev` environment has required reviewers and a deployment branch
    policy
- **Project guard:** the dev URL must match `BILLFERN_DEV_PROJECT_REF`, and must not
  match `BILLFERN_PROD_PROJECT_REF` if that is set.
- **Test users:** must be synthetic (`billfern-test-*`).
- **Concurrency:** one live run at a time; queued runs wait.
- **Account deletion:**
  - off by default
  - needs the input, the typed phrase `DELETE SYNTHETIC TEST USER`, and a separate
    approval in the `supabase-dev-destructive` environment
  - runs only the deletion test

**Future environment configuration** (not yet set; activation needs explicit
approval):

| Where | Name | Kind |
|---|---|---|
| Repository | `BILLFERN_LIVE_DEV_ENABLED` | Variable (`true` to activate) |
| Environment `supabase-dev` (required reviewers, branches `main` and `feat/backend`) | `DEV_SUPABASE_URL`, `DEV_SUPABASE_PUBLISHABLE_KEY`, `DEV_TEST_USER_A_EMAIL`, `DEV_TEST_USER_A_PASSWORD`, `DEV_TEST_USER_B_EMAIL`, `DEV_TEST_USER_B_PASSWORD` | Secrets |
| Environment `supabase-dev` | `BILLFERN_DEV_PROJECT_REF`, optionally `BILLFERN_PROD_PROJECT_REF` | Variables |
| Environment `supabase-dev-destructive` (its own required reviewers) | The same secrets and variables plus `DEV_TEST_DELETE_EMAIL` and `DEV_TEST_DELETE_PASSWORD` | Secrets and variables |

No service-role key, database password or Supabase access token is ever stored in
CI. Migrations and Edge Functions are deployed manually, after approval.

**Security boundaries:**
- The repository is public, so logs are public:
  - values derived from secrets (the dev host and project ref) are masked
  - configuration files are written to the runner's temporary directory, outside
    the workspace, and deleted after the run
  - nothing is uploaded as an artifact
- Workflows get `contents: read` permissions only (the gate adds `actions: read`).
- Workflows never use `pull_request_target`, and secrets never reach pull requests
  from forks.
- The local-user script refuses any API URL that is not `127.0.0.1` or
  `localhost`.

**App builds** (Phase 7), on pushes to `main` and `feat/**` that touch the
app, plus manual runs. No secrets, signing or uploads; a successful build is
not proof that notifications are delivered.

- `flutter-ci.yml`: format, analysis and the full Flutter test suite, with a
  minimum test count.
- `android-build.yml` (Ubuntu): debug APK with Android platform 37, plus
  checks of the merged manifest and the reminder icon.
- `ios-build.yml` (standard `macos-26` runner, free for public repositories):
  unsigned iOS Simulator debug build, plus checks of the bundle id, the
  minimum iOS version, the absence of push entitlements, and that the
  notification plugin and the device channel are linked.

**Estimated runner costs** (check GitHub's current pricing):
- Standard GitHub-hosted runners are free for public repositories.
- A Track 1 run takes about 10–15 minutes (image pulls, Flutter setup, tests); a
  Track 2 run about 5 minutes.
- If the repository becomes private, the Free plan includes 2,000 Linux minutes a
  month, which is roughly 130–200 Track 1 runs.
- The dev project stays on Supabase's free plan. Free projects pause after about a
  week of inactivity, so resume it before running Track 2.

### Validation status (Phase 5 checkpoint)

**Phase 5 is development-ready, not production-ready.** It's validated on a
disposable local stack in CI and partly by hand against the dev project. The hosted
and device checks below are still required before any release.

**Verified manually against the dev project:**

- Email-code sign-in, with emails delivered through Resend and 8-digit codes.
- Offline edits saved locally and synced after reconnecting. The records arrived in
  the remote database with the correct prices, currencies and billing cycles.
- Recovery after a token refresh or request that hung while offline (15-second
  HTTP timeout).

**Passed in isolated CI** (Track 1, run 46061426204 at commit `5147392`, on a
disposable local stack; **this is not dev-project validation**):

- 95 mocked sync and account tests
- 3 of 3 migrations applied from scratch
- 40 of 40 pgTAP checks
- 11 of 11 live-suite tests: cross-account isolation, sync, offline recovery and
  duplicate delivery, conflicts, tombstones, guest migration, display currency, and
  end-to-end account deletion

**Migration drift checked** on 30 Nov 2026 against `billfern-dev`:
`supabase migration list` shows all 3 migrations applied locally and remotely, and
`supabase db push --dry-run` reports the remote database up to date.

**Still required before release (dev project, synthetic data only):**

- [ ] Activate and run Track 2 (non-destructive) against the dev project, once
      approved and configured.
- [ ] Delete an account end to end on the dev project (Track 2's destructive job or
      by hand), and confirm that the gateway JWT setting works with the project's API
      keys.
- [ ] Repeat the migration drift check before each future migration or release.
- [ ] Sync between two real devices, including resolving a conflict in the UI.
- [ ] Check the display currency syncs both ways between two devices.
- [ ] Import guest data into an account that already has cloud data.
- [ ] Check automatic sync after reconnecting on a **physical** iPhone. The
      simulator may not report Wi-Fi changes.
- [ ] Do an iOS build after adding `connectivity_plus` (`pod install`), with at least
      15 GiB of free disk.
- [ ] For production: Sign in with Apple (implemented, not yet configured or tried on
      a device) and a backup and retention review.

### Sync limitations

- Live validation is **partial** (see Validation status). The RLS and end-to-end
  tests run on a disposable local Supabase stack in CI. The dev project itself has
  only been validated manually so far.
- Account deletion has not been tested against a live project, so it blocks release.
- Sign in with Google and permanent deletion of
  the server history of individual subscriptions are not available yet.
- **Reconnecting:** when the device's network comes back, Billfern waits a few
  seconds for it to settle and then sends pending changes automatically. You don't
  need to tap **Retry sync**.
  - A network connection doesn't guarantee that the server is reachable. If the
    attempt fails, changes stay safely queued on the device and are retried with
    increasing delays.
  - If there's nothing to send, reconnecting makes no request.
  - Changes the server rejected wait for **Retry sync**.
  - Every Supabase request times out after 15 seconds, so a request that hung while
    offline never blocks sync after the connection returns.
  - The iOS Simulator may not report Wi-Fi changes. There, sync still recovers on the
    next retry, when the app returns to the foreground, or with **Retry sync**.
- If the display currency changes on two devices before they sync, the cloud value
  wins (it's a display preference only).

## Multi-currency

Billfern is built for international users:

- **Original currencies:** every subscription keeps the currency it is billed in.
- **Display currency:** totals, charts and insights are converted into the user's
  preferred currency. It's suggested from the device locale, can be changed from the
  dashboard or **Settings → Display currency**, and is saved on the device.
- **Supported:** USD, EUR, NOK, GBP, SEK, DKK, CHF, CAD and AUD. Other ISO 4217
  currencies work through `intl`.
- **Exact amounts:** money is stored as integer minor units in its own currency.
  Conversion uses exact integer arithmetic with one rounding step, and amounts in
  different currencies are never added directly.
- **Rates:** the European Central Bank's daily euro reference rates. A dated copy is
  bundled (`assets/data/ecb_rates.xml`), so conversion works offline. The app checks
  for newer rates when it opens and keeps the last ones it downloaded. Every converted
  total is marked as an estimate with the source and rate date, and says when the
  rates may be outdated. No user data is sent.
- **Before a release build**, refresh the bundled copy:
  `curl -f -o assets/data/ecb_rates.xml https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml`

See [CLAUDE.md](CLAUDE.md#multi-currency) for the architecture.

## Features (roadmap)

- Subscription management, with active and paused subscriptions
- Monthly and annual spending summaries
- Upcoming renewal timeline and renewal reminders (in development)
- Categories and spending analytics
- AI-powered savings recommendations and insights
- Premium plans (Billfern Pro; in development, see below)

### Billfern Pro (in development)

Billfern will offer **Billfern Free** and **Billfern Pro** (monthly or
yearly, priced in the App Store and Google Play; no free trial). The plan
is in `docs/specifications/phase-08-monetization.md`.

- **Current state (milestones M1, M2 and the M3 development integration,
  `feat/monetization`):**
  - **Profile:** Settings → Personal profile lets you set an optional
    display name used in the dashboard greeting and avatar. Guests keep
    it on this device. When you're signed in it is also saved to your
    account (Supabase user metadata), works offline and is sent when
    you're back online; the screen says whether it's saved on this device
    only, waiting to sync, synced, or failed (retried automatically). Your
    email is never used as a name.
  - **Email change** (verified codes to both addresses) is built but
    hidden until the hosted Supabase settings are approved, and always
    hidden in the App Store version
    (`--dart-define=BILLFERN_EMAIL_CHANGE=true` turns it on).
  - **Settings** is grouped into Account (profile, My membership,
    account and sync), Preferences, Support (shown only when the build
    configures real destinations), About (version) and Data & security
    (export your data as a file, erase this device, sign out, delete
    account).
  - **My membership and the Billfern Pro plans screen** show your
    membership state, the planned Free allowance (five active
    subscriptions; paused and ended ones don't count) and what Pro adds.
  - **Payments (RevenueCat, `purchases_flutter`)** are integrated for
    development only. Builds without RevenueCat keys, including CI and
    every build today, report purchases as unavailable, show no price and
    never grant Pro. With a public SDK key
    (`config/revenuecat.example.json` → `config/revenuecat.json`,
    git-ignored, passed with `--dart-define-from-file`), the plans screen
    shows the store's prices and can buy, restore and manage Pro.
    RevenueCat's Test Store works in debug builds only. Test Store,
    sandbox and development-preview purchases are labelled. A RevenueCat
    development project with Test Store products exists; there are no
    store products and no real purchases.
  - **Pro needs an account:** guests keep every free feature and can see
    the plans; buying or restoring asks you to sign in first, keeps the
    plan you chose, offers the usual choice for your guest data, and
    never starts a payment by itself.
  - Development builds can also simulate purchase states with
    `--dart-define=BILLFERN_PURCHASE_PREVIEW=success|pending|cancel|error`
    or `BILLFERN_PRO_OVERRIDE`; both are labelled "Development preview"
    and ignored in release builds.
  - **Deleting your account doesn't cancel a store subscription:** cancel
    it in the App Store or Google Play first.
  - **Nothing is enforced:** no feature is restricted and adding
    subscriptions isn't limited. The Pro gates and the five-subscription
    limit are built but disabled; only a build made with
    `--dart-define=BILLFERN_ENFORCE_PRO=true` turns them on, and no
    build configuration does.
  - **Support destinations** come from build defines
    (`BILLFERN_SUPPORT_EMAIL`, `BILLFERN_HELP_URL`, `BILLFERN_PRIVACY_URL`,
    `BILLFERN_TERMS_URL`, `BILLFERN_APP_STORE_ID`,
    `BILLFERN_PLAY_STORE_LISTED=true`); none is configured yet, so those
    rows are hidden. Feedback opens your own mail app with only what you
    typed and, if you keep it, the app version.
  - **Validation status (M4 checkpoint, 2026-12-09):** development
    implementation complete, runtime validation deferred; not fully
    validated or production-ready. Verified: the automated suite (1,279
    tests) and the iOS and Android CI builds, RevenueCat connectivity, one
    yearly Test Store purchase that activated Pro, guest isolation after
    sign-out, and the corrected usage meter on the iOS Simulator. Not yet
    verified: the formal Test Store cases, dedicated test accounts (they
    need a verified email sending domain), renewal and expiry timing,
    restore and cross-account ownership, Apple sandbox and Google license
    testing, hosted profile and email-change checks, and a full review on
    a simulator and devices.
- **Your data is never held back:** when limits arrive, records above
  the free limit stay viewable, editable, pausable and deletable, records
  from other devices are never rejected, and nothing is deleted, hidden
  or locked when Pro ends.
- **Offline:** a verified Pro membership keeps working offline until its
  paid period ends, plus seven days. This check runs on the device and
  isn't tamper-proof; purchases are always verified by the store's
  provider.
- **Privacy:** purchases are linked to the account's random user id,
  never to an email address or a name. Your display name is never sent to
  the payment provider.

## Tech stack

| Area | Technology |
|---|---|
| Framework | Flutter (Dart 3.13+) |
| State management | Riverpod 3 |
| Navigation | GoRouter (stateful shell routes) |
| Typography | Manrope, bundled (SIL Open Font License) |
| Icons | Lucide (`lucide_icons_flutter`) |
| Charts | FL Chart |
| Local storage | sembast (one database per identity), shared_preferences |
| Backend (optional) | Supabase: Auth (Sign in with Apple; email codes in development), PostgreSQL with RLS, Edge Functions; `flutter_secure_storage` for sessions |
| Notifications | Flutter Local Notifications, `timezone` (bundled IANA database) |
| Links and sharing | `url_launcher`, `share_plus` |
| Payments | RevenueCat (`purchases_flutter` 12.1.0; development integration, not configured) |
| Planned | OpenAI (insights) |

## Architecture

Feature-first structure with a centralized design system:

```
lib/
├── core/
│   ├── constants/   # App-wide constants
│   ├── router/      # GoRouter config, app shell, destinations
│   ├── theme/       # Design tokens: colors, typography, spacing, radius, gradients, shadows, sizes, motion, theme
│   ├── utils/       # Formatters and helpers
│   └── services/    # Platform and API services (future)
├── features/
│   ├── dashboard/  subscriptions/  analytics/  settings/
│   └── onboarding/ authentication/            # each: data / domain / presentation as needed
├── shared/
│   ├── widgets/     # Reusable UI components
│   ├── models/      # Subscription, catalog item, branding, billing cycle, category, user
│   ├── data/        # Repositories (subscriptions, catalog), catalog search, logo resolver
│   └── providers/   # Clock, subscriptions, catalog/search/branding, current user
├── app.dart         # Root widget (theme + router)
└── main.dart        # Entry point
```

Design values are never hardcoded in widgets. Everything comes from the tokens in
`lib/core/theme/`. See [CLAUDE.md](CLAUDE.md) for the full design system,
conventions and contribution rules.

## Getting started

### Prerequisites

- Flutter 3.47+ (stable channel)
- Xcode with an iOS Simulator (for iOS), or Android Studio with an emulator (for Android)

### Run locally

```bash
flutter pub get
open -a Simulator           # or start an Android emulator
flutter run
```

Manrope is bundled in `assets/fonts/`, so the app never downloads fonts.

### Quality checks

```bash
dart format lib test
flutter analyze
flutter test --concurrency=2   # keeps memory use modest
supabase test db               # database security tests (local Supabase stack)
```

## Configuration

No configuration is needed for local-only use. Cloud sync reads `SUPABASE_URL` and
`SUPABASE_PUBLISHABLE_KEY` at build time from `config/supabase.json` (see
[Supabase setup](#supabase-setup)). That file is git-ignored and must only contain the
public URL and the publishable key. Secrets such as the service-role key belong only in
Supabase's server-side environment and are never committed.

## License

Proprietary. All rights reserved.
