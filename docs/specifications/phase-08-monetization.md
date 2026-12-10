# Billfern — Phase 8: Billfern Pro, Membership, Profile and Settings

## 1. Status and Approval Gates

**Status: revision 6 (2026-12-09). M0 approved; M1 (entitlement and
membership foundation), M2 (profile, Settings, membership and paywall
UI) and the M3 development integration (RevenueCat provider, account-
bound purchases, display-name sync, verified email change) implemented
on `feat/monetization`. M4 closed as
development implementation complete with runtime validation deferred
(section 17, "M4 checkpoint"), not fully validated or production-ready;
A1 (application experience) and M5a (enforcement behind a disabled flag)
proposed.** M3 is development-only
(section 17, "M3 implementation"): at M3 no RevenueCat project (the
development project followed in M4), store product,
hosted Supabase setting or backend change exists, builds without keys
stay Free with purchases unavailable, and no feature is restricted. This
document doesn't authorize implementation by itself: every milestone
(section 17) needs the user's explicit approval.

Rules for every milestone:

- Read `CLAUDE.md`, `README.md`, this document and the Phase 5, 6 and 7
  specifications completely before starting.
- Work happens on `feat/monetization`, created from `main` after Phase 7
  is merged (section 18). No monetization, membership or profile code goes
  into `feat/renewal-notifications`.
- No new dependency, Supabase migration, hosted Supabase change, store
  product or RevenueCat project without the approval named in the
  milestone.
- Re-verify every external fact in section 20 on the day M3 starts: store
  rules, SDK versions and deadlines change often.

### 1.1 Revision history

| Rev | Date | Change |
|---|---|---|
| 6 | 2026-12-09 | M4 checkpoint: runtime session 2 (R1–R3, O1, U4, U5, blocker B1), verified and deferred items, M4 closed as development implementation complete with runtime validation deferred; sending-domain plan preserved for release preparation; A1 (application experience completion) and M5a (enforcement behind a disabled flag) proposed; M5 split into M5a and M5b |
| 5 | 2026-12-06 | M3 development integration (section 17, "M3 implementation"): `purchases_flutter` 12.1.0, `RevenueCatPurchaseProvider`, environments, account required before purchase (Apple 5.1.1(v) risk recorded), ownership cases mapped to 9.5, transfer configuration recommended (not applied), Test Store instructions, display-name sync, email change behind a flag with the two hosted settings, RevenueCat data on deletion (backend change proposed only), M4 acceptance criteria |
| 4 | 2026-12-06 | M2 implemented (section 17, "M2 implementation"): profile stored on this device per identity (remote sync stays M3), placeholder profile removed, Settings in Account / Preferences / Support / About / Data & security, My membership, paywall, development purchase preview, feedback, rating link, version, export, deletion notice (12.2). Deviations from the plan recorded there |
| 3 | 2026-12-05 | M0 approved with the decisions below; M1 implemented. Offline grace of 7 days approved with safeguards (9.4); purchase identity approved with safeguards and the restore/transfer cases to approve before M3 (9.5); profile storage in user metadata approved, Supabase dashboard changes need separate approval (6.3, 6.5); dependencies approved in principle, each added only with its milestone (10.2). Model names updated to the implementation (9.1, 9.6) |
| 2 | 2026-12-05 | Approved decisions: pricing, five-active free limit, C2 (sync free), C3 (insights split), C6 (analytics split, from the implemented analytics). Added personal profile, guest profile, secure email change, complete Settings architecture, "My membership", membership lifecycle, offline entitlement policy, feedback and reviews, required dependencies, backend and external configuration, milestones M0–M5 with tests and boundaries, integration strategy. Corrected the analytics matrix (there is no all-time trend). Replaced the profiles-migration purchase id with the Supabase user id (no migration) |
| 1 | 2026-12-04 | First M0 draft |

## 2. Objective

Turn Billfern into an app customers can pay for with confidence:

- a fair freemium model (Free stays useful; Pro adds depth)
- a membership the customer can see, restore and manage through the
  store that sold it
- a personal profile they control
- a Settings screen where every row does something real

Billfern never holds a customer's own financial records behind a paywall
(section 12).

## 3. Approved Business Model

| Plan | Launch price (proposed, set in the stores) | Billing |
|---|---|---|
| Billfern Free | €0 | — |
| Billfern Pro Monthly | €2.99 per month | Auto-renewing, monthly |
| Billfern Pro Yearly | €19.99 per year | Auto-renewing, yearly |

- **No free trial** at launch. Trials or introductory offers later need a
  specification update (eligibility differs per store and must come from
  the SDK).
- **Prices are never hard-coded.** They are configured in App Store
  Connect and the Google Play Console (local price tiers per storefront).
  The app shows only the localized price string, amount and period that
  the store returns through the SDK. €2.99 and €19.99 appear only in this
  document and store configuration, never in Dart code or copy.
- **Savings are calculated** from the real monthly and yearly products of
  the current offering (section 14.3). With the proposed euro prices that
  is 44% (€19.99 versus 12 × €2.99 = €35.88), but the app never contains
  "44%".
- Family Sharing (Apple) is off at launch.

## 4. Free and Pro Feature Matrix (decided)

Based on what is implemented today (inspected 2026-12-05). Nothing that
doesn't exist is listed as a Pro benefit.

### 4.1 Always free

| Area | Included |
|---|---|
| Tracking | Up to five **active** subscriptions (section 5); every existing record viewable, editable, pausable and deletable regardless of plan |
| Catalogue | 82-service catalogue, logos, custom subscriptions |
| Dashboard | Greeting, this month's spending and yearly projection, stat chips (active count, due this week), upcoming renewals, category donut, trend card, recently added, the **top-insight preview** |
| Renewals | Subscriptions list (search, filters, sort), details, upcoming renewals |
| Analytics (C6) | Overview (this month, month-over-month comparison, projected yearly, active count), spending trend at **3 and 6 months**, category breakdown (slices and percentages), upcoming payments for **7 and 30 days** |
| Multi-currency | Every currency, display-currency choice, conversion notes |
| Reminders (C1) | Renewal reminders, global settings, per-subscription reminders, the notification centre |
| Account (C2) | Optional account, cloud backup and sync on every device, guest → account migration, conflict resolution |
| Profile | Personal profile, initials avatar, email review and secure email change |
| Data | Export, erase this device, sign out, account deletion |
| Sample mode | The whole app, Pro features included, with the "Sample data" banner (a demo, never a purchase) |

### 4.2 Billfern Pro

| Area | Pro adds (existing capabilities only) |
|---|---|
| Tracking | Unlimited active subscriptions |
| Smart Insights (C3) | The Insights overview (`/analytics/insights`): savings overview card, all priority recommendations, spending patterns, upcoming-renewal insights, dismissed insights; insight details with evidence and related subscriptions; review marks |
| Savings scenarios (C3) | The scenario sheet (cancel or pause, monthly / annualized / avoidable figures) |
| Budget (C3) | The monthly budget: editor, `BudgetOverviewCard`, budget levels and budget insights |
| Analytics (C6) | The **12-month** trend period; the yearly summaries card (year to date and next 12 months); category drill-down (the subscriptions inside each slice); upcoming payments for **90 days**; the full smart-suggestions list beyond the first suggestion |

### 4.3 Decisions behind the matrix

- **C1 (reminders):** always free (Phase 7 definition of done). M1 adds a
  test that no reminder path reads the entitlement.
- **C2 (sync), decided:** accounts, backup and sync stay available to Free
  and Pro. Existing synced data is never paywalled. Sync stays subject to
  the Phase 5 architecture and its outstanding hosted and device
  validation; no production Supabase change is part of this decision.
  *Operating cost (for later review):* every synced user costs database
  rows, egress and Auth MAU on Supabase; the free tier and Pro pricing
  should be reviewed against real usage (rows per user, sync requests per
  day) before scaling. Possible later levers that don't strand data:
  rate limits per user, history retention for ended records, or a
  Pro-only extra (for example more devices) — each a separate approval.
- **C3 (insights), decided:** the dashboard's top-insight preview stays
  free and keeps showing the top insight's title, message and key figure.
  Its "See all insights" opens the paywall for Free members. Pro gets the
  complete Insights experience (4.2). Critical information stays free:
  renewal dates, prices, the subscriptions themselves, upcoming payments
  and reminders are never behind Pro. Nothing AI-powered is advertised;
  Phase 6B stays behind its own hosted security gates.
- **C6 (analytics), decided:** Free members can understand their
  recurring spending (4.1). Pro adds the existing advanced views (4.2).
  Evaluated and **not** listed because they don't exist: advanced
  visualizations beyond the current charts, per-subscription comparison
  screens, advanced budget analysis beyond the budget levels. They become
  Pro benefits only when implemented and approved.
- **Analytics' smart suggestions:** the first suggestion and the combined
  potential-savings card stay free (the same transparency as the dashboard
  preview); the full list is Pro.

### 4.4 What a gate looks like

A Pro-only area shows a calm, inline "Included with Billfern Pro" card in
place of the content, with "See Billfern Pro" (opens the paywall) and the
reason in one sentence. Never a blurred copy of the user's own figures,
never a modal on entering a tab, never during onboarding.

## 5. Free Subscription Limit

### 5.1 Counting rule

- **Counted:** the active identity's personal subscriptions that are
  current and **active**: `!isPaused && !isEnded` (the `Subscription`
  lifecycle helpers; `status` is never read directly).
- **Not counted:** paused subscriptions, ended (archived) records,
  history, sample data, and other identities' data.
- `FreeLimit.maxActive = 5`, one constant in the domain layer.

### 5.2 What the limit restricts

| Action | Free, under 5 active | Free, at or above 5 active |
|---|---|---|
| Add a subscription | Allowed | Opens the limit explanation and paywall (never a silent failure) |
| Resume a paused subscription (reactivation) | Allowed | Opens the limit explanation and paywall |
| View, edit, pause, delete | Allowed | Allowed |
| Export, erase, sign out, delete account | Allowed | Allowed |
| Reminders for every subscription | Allowed | Allowed |
| Records arriving by sync pull, guest → account merge, conflict "keep this device" | Never blocked | Never blocked |

Explanation copy (proposed): "Billfern Free includes 5 active
subscriptions. You have N. Everything you already track stays here — you
can edit, pause or delete any of it. Billfern Pro removes the limit."

### 5.3 Boundaries

- The limit is a **local UX gate**, not a server rule: sync never rejects
  records because of it, so data never gets stuck between devices.
- Not enforced until M1's entitlement architecture is approved and M3
  can deliver real purchases (section 17). Until M3 every build behaves
  as today (no limit), except with the development override.

## 6. Personal Profile

### 6.1 Current state (inspected 2026-12-05)

- **Defect to fix in M2:** the dashboard greeting and avatar use a
  hard-coded mock profile (`currentUserProvider` returns "Alex Morgan";
  `spending_overview.dart` shows "Good morning, Alex" and the header "AM"
  initials) for every user. M2 replaces it with the real profile.
- Accounts are passwordless (email one-time codes). `SignedIn` carries the
  user id and email. `profiles` holds only `display_currency` and
  timestamps. No display name is stored anywhere.

### 6.2 Screen (`/settings/profile`, `ProfileScreen`, M2)

Opened from the Settings account card and the Account section row.

- Initials avatar (no photo upload; no image storage).
- Display name: current value, editable field, Save and Cancel (Cancel
  discards unsaved edits; leaving with unsaved edits asks first, like the
  subscription form).
- Email (signed in): read-only value with "Change email" (6.5).
- Authentication status: "Signed in", "Session expired — sign in again",
  "Using Billfern without an account".
- Loading, validation ("Use 1–40 characters", trimmed, no control
  characters, no all-whitespace) and recoverable errors ("Couldn't save
  that change. Try again." keeps the input).
- Nothing else is asked for: no phone number, date of birth or address.

### 6.3 Storage (recommended: no migration)

| Identity | Where the display name lives |
|---|---|
| Guest | Device-local, in the guest's own identity file (`billfern.db`, a `profile` store), never synced |
| Account | Supabase Auth **user metadata** `display_name`, written with `auth.updateUser(UserAttributes(data: …))`, plus a local copy in the account's identity file for offline use |

- **Why user metadata:** it already exists, is owner-writable through the
  authenticated Auth API, is deleted with `auth.users` on account
  deletion, and needs no table, column, migration or RLS change.
- **Offline:** the edit is saved locally first (shown immediately) with a
  `pendingUpload` flag and pushed on the next sync run; failures retry
  with the existing backoff and never block the UI.
- **Conflicts:** user metadata has no server timestamp, so the rule is the
  same as a single-field profile: a pending local edit wins and is
  uploaded; otherwise the server value replaces the local copy on sign-in
  and on each sync run. (If true two-device conflict detection is wanted
  later, add `display_name` to `profiles` with the existing
  `ProfileSyncPolicy` — a migration that needs its own approval.)
- **Identity isolation:** the name is read only from the active identity
  (the same `LocalStore` switching as Phase 5); sign-out shows the guest's
  own name or the guest state; a name never crosses identities.
- **Guest → account:** the guest name is offered as the account's name
  during the existing import consent only if the account has none; never
  uploaded without that step.
- **Privacy:** the display name is never sent to RevenueCat, notification
  payloads, logs or analytics. Notifications never contain it.

### 6.4 Greeting and initials

`currentUserProvider` becomes identity-aware: display name if set, else
the part of the email before "@" is **not** used (it may be personal);
instead a neutral greeting ("Good morning") and a person icon. Initials
come from the display name only.

### 6.5 Secure email change (M3, passwordless preserved)

- Uses Supabase's verified flow: `auth.updateUser(UserAttributes(email:
  newEmail))`, then the code sent by email is entered and checked with
  `verifyOTP(type: OtpType.emailChange, email: newEmail, token: code)`.
- Hosted settings required (user approval, section 16): "Secure email
  change" on (confirmation on both addresses) and the email-change
  template containing `{{ .Token }}` so codes work without deep links
  (`detectSessionInUri` stays false).
- The local email shown changes only after Supabase confirms the change.
  Never a local-preference email. No passwords are introduced.
- Codes reuse `OtpCode` (6–10 digits, no "6-digit" copy). Errors use the
  typed `AuthFailureKind` messages; no raw server text or emails in logs.
- RevenueCat isn't affected (the purchase identity isn't the email).
- **Revision 3:** the two Supabase dashboard changes ("Secure email
  change" and the email-change template) each need the user's separate
  approval before they are made. No auth setting was changed and nothing
  was deployed in M1.

### 6.6 Guest profile

- Guests keep full free functionality; nothing requires an account.
- Settings shows "Using Billfern without an account" with Create account
  and Sign in (existing flows), and the guest's optional local name.
- Profile management is never a Pro feature.

## 7. Settings Architecture (M2)

Every row does something real. A row whose capability isn't configured in
a build (for example no support URL yet) is **not shown** — never a
"Coming soon" button. The existing "Premium plans are coming soon."
footer is removed in M2 (replaced by My membership).

| Section | Row | Destination | Status today | Needs |
|---|---|---|---|---|
| ACCOUNT | Account card (initials, name, email or guest state) | `/settings/profile` | Guest/account card exists | M2 |
| | Personal profile | `/settings/profile` | New | M2 |
| | My membership | `/settings/membership` | New | M2 (UI), M3 (store) |
| | Account and cloud sync | `/settings/account` (the existing `AccountSyncSection` moved to its own screen: sync status, Sync now / Retry, conflicts, import review) | Exists inline | M2 (move, no behaviour change) |
| PREFERENCES | Renewal reminders | `/settings/notifications` | Exists | — |
| | Display currency | `/settings/currency` | Exists | — |
| SUPPORT AND ABOUT | Send feedback | Feedback sheet (section 15.2) | New | Support channel configured; `url_launcher` |
| | Rate Billfern | Store review (15.1) | New | `in_app_review` |
| | Help and support | Support URL | New | URL configured; `url_launcher` |
| | Privacy policy | URL | New | Published policy; `url_launcher` |
| | Terms of service | URL | New | Published terms; `url_launcher` |
| | About (logo, tagline, attribution) and app version | Existing card + version line | Card exists | `package_info_plus` (or the existing native channel) |
| DATA AND SECURITY | Export my data | Builds the existing `DataExportService` JSON and opens the share sheet | Service exists, no UI | `share_plus` |
| | Erase data on this device | Existing | Exists | — |
| | Sign out | Existing confirmation | Exists | — |
| | Delete account | Existing typed confirmation, plus the membership notice (12.2) | Exists | M2 notice |

Other preferences: none are genuinely supported beyond these (the app is
light-only by design), so none are added.

Configuration: support email or URL, help URL, privacy URL and terms URL
come from build-time config (`config/app_links.json`, committed example
only, never invented); a row appears only when its value is present and
valid (`https://` or `mailto:`).

## 8. My Membership (`/settings/membership`, M2 UI, M3 data)

This is the customer's **Billfern** membership, never the Netflix or
Spotify subscriptions they track. Copy always says "membership" or
"Billfern Pro", never "subscription" alone.

### 8.1 Free members

- "Billfern Free" and its included features (4.1).
- Usage: "N of 5 active subscriptions" (paused and archived not counted,
  explained in one line).
- Upgrade: monthly and yearly options with the store's localized prices
  and the calculated saving (14.3), opening the paywall.
- Restore purchases.
- Terms of service and Privacy policy (when configured).

### 8.2 Pro members

- "Billfern Pro", billing period (Monthly / Yearly) and store (App Store /
  Google Play) **as reported by the provider**.
- Status line from the lifecycle (section 9): "Renews on [date]", "Ends on
  [date] — automatic renewal is off", "There's a problem with your
  payment", "Purchase pending", "Couldn't confirm your membership".
- Price: shown only when the provider returns it for the active product;
  otherwise omitted, never guessed.
- Manage membership (9.3), Restore purchases, billing support (the store's
  own support for refunds and charges; Billfern support for everything
  else), Terms and Privacy.

### 8.3 Rules

- Never fabricate billing data: any field the provider doesn't supply is
  omitted.
- Unavailable states: "Purchases aren't available in this build" (no
  keys), "Connect to the internet to load prices" (offline, no cached
  offering), "The store isn't available right now. Try again." — each with
  a recovery action where one exists. The rest of the app is unaffected.

## 9. Membership Lifecycle and Entitlements

### 9.1 Model (M1, pure Dart; implemented, see 9.6)

- One entitlement: **`pro`**, with the monthly and yearly products.
- `EntitlementSnapshot`: what the provider **verified** at one moment
  (active with period, store, `expiresAt`, `willRenew` and a
  `BillingIssue` — store grace period or billing retry; or inactive with
  `InactiveReason` never purchased, expired or revoked).
- `MembershipState` (sealed): `ProMembership(source: confirmed | cached |
  offlineGrace, …)`, `FreeMembership(reason)` and
  `UnknownMembership(reason: loading | neverVerified |
  verificationNeeded)`. Only `ProMembership` unlocks Pro.
- `PurchaseActivity` (`idle`, `purchasing`, `pending`, `restoring`,
  `failed(kind)`, plus the last restore outcome) is **separate** from the
  membership: a pending purchase never unlocks Pro and a cancelled store
  sheet never changes the membership.
- `FeatureAccess` (pure): `check(ProFeature, membership, sampleMode:)`,
  `trendPeriod`, `upcomingWindow` and `visibleSuggestions`, returning
  `allowed` or `restricted(requiresPro | membershipUnverified)`. All
  gates in one file. `SubscriptionLimit` applies section 5.
- `PurchaseProvider` interface: `UnavailablePurchaseProvider` (never Pro;
  the default in every build until M3), the RevenueCat implementation
  (M3) and `FakePurchaseProvider` in tests. A debug-only override
  (`--dart-define=BILLFERN_PRO_OVERRIDE=free|pro|expired|unknown`,
  ignored in release builds) for M2 development.
- `MembershipController` (Riverpod, identity-scoped like `LocalStore`):
  on every identity change it starts from **that identity's own** stored
  verification (loading if none), then identifies and refreshes; never
  shows a previous identity's state.

### 9.2 States and behaviour

| Situation | Status | App behaviour |
|---|---|---|
| Free | `free` | Free matrix; upgrade offered where relevant |
| Active monthly / yearly | `active` | Pro matrix; "Renews on [date]" |
| Purchase processing | activity `purchasing` | Buttons disabled, progress shown; the store sheet is the confirmation |
| Successful purchase | `active` after the SDK returns `pro` active | Success only then; never from a local flag |
| Pending (Ask to Buy, slow payment) | activity `pending` | "Purchase pending. You'll get Pro when it's approved." No access yet |
| User cancelled the store sheet | activity back to `idle` | No error message |
| Failed purchase | activity `failed(kind)` | Plain message by kind (network, store unavailable, not allowed, already owned → offer Restore); nothing charged is implied |
| Cancelled, still paid | `active`, `willRenew = false` | Full Pro until `expiresAt`; "Ends on [date]" |
| Grace period | `active`, `inGracePeriod` | Full Pro; "There's a problem with your payment" + Manage |
| Billing retry (after grace) | `expired` or `active` exactly as the provider reports | Follows the provider; payment-problem line + Manage |
| Expired | `expired` | Free matrix; nothing deleted; "Billfern Pro has ended" with Renew and Restore |
| Refund / revoked | `expired` at the next refresh | Same as expired; nothing deleted |
| Restored | `active` if the store account owns `pro` | "Billfern Pro restored"; else "No Billfern Pro purchase found for this store account" |
| Offline / service unavailable | last verified state, see 9.4 | Data always available |
| Unknown | `unknown` | Existing data and free features unaffected; Pro-only screens show "Checking your membership…" then the result |
| Sign-in | `unknown` → load | `logIn(appUserId)` then refresh (9.5) |
| Sign-out | `unknown` → load | `logOut()`; the device's store account may restore its own purchase; the previous account's Pro is never shown |
| Account switch | as sign-out then sign-in | Never mixed |
| Account deletion | n/a | Deletes Billfern data only; the store membership continues until cancelled — the deletion sheet says so and offers Manage membership first (Apple guideline 5.1.1(v)) |

### 9.3 Managing the membership

- "Manage membership" opens the store's own subscription management
  (the SDK's management URL, or the store's standard subscriptions page):
  upgrade between monthly and yearly, cancel, change payment method.
- Billfern never cancels, downgrades or changes a plan by changing local
  state; the status updates only when the provider reports the change.
- Cancelling never removes access before the paid period ends.
- Monthly ↔ yearly changes are the stores' own flows (Apple subscription
  group upgrades/crossgrades; Google base-plan change through the SDK
  with the store's proration); Billfern displays the result.

### 9.4 Offline entitlement policy

Missing network never means a lost membership.

- The provider's cached customer info is the offline source; Billfern
  also keeps the last verified status per identity in the identity's own
  file (never shared between identities).
- If the last verified status is `active` and its `expiresAt` hasn't
  passed: Pro, no warning.
- If `expiresAt` has passed while offline: Pro continues for an **offline
  grace of 7 days** after `expiresAt` (proposed; decision in 17), with
  "Connect to the internet to confirm your membership" in My membership.
  After that, Pro-only screens show the same message with Retry; nothing
  is deleted, free features continue.
- If nothing was ever verified (`unknown`) offline: free features work;
  Pro-only screens say "Connect to the internet to check Billfern Pro".
- A successful refresh always replaces the cached state.

**Approved safeguards (revision 3, implemented in M1 by
`MembershipPolicy`):**

- The grace applies only to an identity with a previously **verified
  active** Pro. Nothing verified means unknown, never Pro.
- A known refund, revocation, expiry or other inactive state is never
  overridden by the grace.
- The grace end is fixed from the stored `expiresAt` (`expiresAt` + 7
  days), so restarting the app never restarts it. An active entitlement
  without an expiry is due for verification from its verification time
  (never lifetime access).
- The device clock can't trivially extend it: each identity stores a
  **clock high-water mark** (the latest time its membership was evaluated
  at, and never earlier than its last verification); time never runs
  backwards past it. A provider server time, when given, resets the mark
  to trusted time.
- Verification is persisted per identity in the identity's own file
  (`membership_state` store); another identity's cache is never read.
- The membership refreshes on start-up, identity changes, app resume, an
  offline → online transition and provider updates.
- Confirmed, cached, offline grace and unknown are distinct states
  (`MembershipSource`, `UnknownReason`).
- When the grace ends, every record is preserved (section 12).
- This grace is Billfern's own offline policy. It is **not** RevenueCat's
  customer-info cache and **not** the stores' billing grace period
  (`BillingIssue.storeGracePeriod`, which the provider reports).

**Limitations:** these checks run on the device. Local storage and the
clock can be changed by a determined user (for example on a rooted or
jailbroken device), so the offline policy is **not tamper-proof**; it
only makes casual abuse (setting the clock back, restarting the app)
ineffective. Verified purchase information always comes from the
provider, and no secret or server resource depends on Pro.

### 9.5 Purchase identity

- **No email address, name or display name** is ever sent to RevenueCat.
- Guests: RevenueCat's anonymous App User ID.
- Accounts: the Supabase **user id** (a random UUID v4, never derived from
  personal data) as the App User ID. This needs no migration. It is
  treated as a secret-ish identifier: never logged, never shown. (Revision
  1's separate opaque purchase id in `profiles` remains an alternative if
  the user wants the two systems unlinkable by id; it needs a migration.)
- Sign-in: `logIn(userId)`; sign-out: `logOut()`.
- **Approved safeguards (revision 3; implemented in M1 against the
  provider interface):** identity changes are serialized with every
  provider call (`MembershipOperationQueue`); each answer is checked
  against the identity generation it was asked for **and** the active
  store it was built for, and stale answers are dropped (never stored or
  shown); a previous account's Pro is never
  shown, even briefly; `PurchaseIdentity` accepts only user ids and never
  prints them.

**Before M3: restore and transfer behaviour to document and approve.**
RevenueCat's project-level restore behaviour (transfer to the new App
User ID, keep with the original, or alias) decides who owns a store
purchase. Before any RevenueCat code, document the expected result of
each case below for the chosen setting and get the user's approval:

1. A guest buys Pro (anonymous App User ID).
2. That guest then creates an account or signs in (guest → account).
3. Someone signs in to an existing account that already has Pro.
4. Several Billfern accounts on one device and one store account.
5. One Billfern account on several devices.
6. Several people sharing one store account (Family Sharing is off).
7. Reinstalling the app (guest and account).
8. "Restore purchases" for a guest and for an account.
9. Account deletion and re-creation with the same email (a new user id).

### 9.6 M1 implementation (2026-12-05)

`lib/features/membership/`:

| File | Holds |
|---|---|
| `domain/membership.dart` | `BillingPeriod`, `PurchaseStore`, `BillingIssue`, `InactiveReason`, `EntitlementSnapshot`, `MembershipState` (Pro, Free, Unknown), `PurchaseFailure`, `PurchaseActivity`, `RestoreOutcome`, `VerificationStatus` |
| `domain/membership_policy.dart` | `VerificationRecord`, `MembershipCache`, `MembershipPolicy` (confirmed, `fromCache`, offline grace, clock high-water mark, `afterVerification`) |
| `domain/feature_access.dart` | `ProFeature` (the 4.2 matrix), `RestrictionReason`, `AccessDecision`, `FeatureAccess` |
| `domain/subscription_limit.dart` | `LimitAction` (add, resume, reactivate, edit, pause, delete, incoming), `LimitDecision`, `SubscriptionLimit` (five active) |
| `domain/membership_savings.dart` | `MembershipSavings.yearlyPercent` (14.3) |
| `data/purchase_provider.dart` | `PurchaseIdentity`, `CustomerInfo`, `MembershipOffer`, `PurchaseResult` (completed, pending, cancelled), `PurchaseProviderException`, `PurchaseProvider`, `UnavailablePurchaseProvider` |
| `data/membership_cache_repository.dart` | `MembershipCacheRepository`, in-memory and sembast (`membership_state` store in the identity file, `LocalStore.membership`), `MembershipCacheCodec` (schema 1, strict) |
| `presentation/providers/membership_providers.dart` | `purchaseProviderProvider`, `membershipDebugOverrideProvider`, `MembershipOperationQueue`, `MembershipView`, `MembershipController` / `membershipProvider`, `proFeatureAccessProvider`, `subscriptionLimitProvider` |
| `presentation/widgets/membership_lifecycle_observer.dart` | Keeps the controller alive and refreshes on resume (in `app.dart`'s builder) |

- **Nothing is enforced.** No screen reads `proFeatureAccessProvider` or
  `subscriptionLimitProvider`; every flow behaves exactly as before.
- **Production default:** `UnavailablePurchaseProvider` gives
  `FreeMembership(purchasesUnavailable)` with no listeners, no requests
  and no Pro; purchase and restore return
  `failed(purchasesUnavailable)`.
- **Failures:** provider errors become a `PurchaseFailure` (never a
  platform message); the stored verification decides the state
  (`fromCache`); a failed cache write never blocks.
- **Free limit:** evaluated on the identity's personal subscriptions
  (never sample data); only add, resume and reactivate are counted;
  incoming synced records, guest import and conflict resolution are
  never rejected; nothing is deleted, hidden or locked. When enforced
  (M2), callers evaluate against the latest list inside the serialized
  write so concurrent adds can't both take the fifth slot.
- **Data ownership:** the controller never touches subscriptions or any
  other record; the cache is device-local, never synced, and is erased
  with the identity's file (erase, account deletion).
- **No dependency** was added in M1.
- **Defect found in CI and fixed:** Riverpod rebuilds the controller
  lazily, so right after a store switch the generation had not advanced
  yet and a slow answer for the previous identity could be shown and
  stored for a moment. Work now publishes only while the active store is
  still the one its build was made for (`ee557d0`).
- **Tests (80):** `test/features/membership/` — policy, feature access,
  limit, savings, cache codec and persistence (isolation, erase), the
  controller over `FakePurchaseProvider` (default provider, debug
  override, initialization failures, offline cached/grace/unknown, clock
  rollback, no grace restart, revocation remembered offline,
  connectivity transitions, resume, coalescing, sign-in/sign-out/switch
  without leaking Pro, stale answers and purchases across identity
  switches, erase, purchases completed/pending/cancelled/failed, one
  operation at a time, restore outcomes, offers, billing issues, server
  time, limit and access providers, sample mode, records untouched) and
  the lifecycle observer.

## 10. Payment Infrastructure

### 10.1 Provider

**RevenueCat** with native App Store (StoreKit 2) and Google Play Billing:
server-side receipt validation, entitlements, grace periods, refunds and
store notifications without Billfern server code. Alternatives
considered: `in_app_purchase` (needs our own receipt validation, webhook
handling and entitlement state: more code and security surface);
Adapty / Qonversion (no advantage). Final technical verification is part
of M3's first step.

### 10.2 Dependencies (each needs approval at its milestone)

| Package | Purpose | Milestone |
|---|---|---|
| `purchases_flutter` (12.x at 2026-12-04) | Purchases, entitlements, restore, management URL | M3 |
| `url_launcher` | Privacy, terms, help, feedback (`mailto:`), manage-membership fallback | M2 |
| `in_app_review` | Rate Billfern (system review prompt and store listing) | M2 |
| `package_info_plus` | App version and build (or extend the existing `com.billfern.app/device` channel instead: no dependency) | M2 |
| `share_plus` | Share the data export file | M2 |

`purchases_ui_flutter` is not used (custom paywall).

**Revision 3:** approved in principle. Each package is added only in the
milestone that uses it (`package_info_plus` only if the device channel
can't provide the version). None was added in M1.

### 10.3 Compatibility (verified 2026-12-04; re-verify at M3)

- `purchases_flutter` 12.0.0: Flutter ≥ 3.41 / Dart ≥ 3.11 (Billfern
  3.47.2 / ^3.13), Kotlin ≥ 2.1 (2.4.0), compileSdk ≥ 35 (37), Swift
  Package Manager on iOS (Billfern uses SPM, no Podfile). The purchasing
  activity must be `standard` or `singleTop` (`MainActivity` is
  `singleTop`).
- Google Play requires Play Billing Library 8 or later for new apps and
  updates (Google's deadline 31 August 2026, extension to 1 November
  2026); the version comes from the RevenueCat SDK and is checked against
  Google's live table at M3.

### 10.4 Keys and environments

- Only RevenueCat **public SDK keys** (iOS and Android) are compiled in,
  via `--dart-define-from-file=config/revenuecat.json` (git-ignored;
  `config/revenuecat.example.json` committed). Missing keys → purchases
  unavailable, the app stays usable as Free.
- **Never** in the app, repository, CI logs or artifacts: RevenueCat
  secret keys, App Store Connect API keys, the In-App Purchase key, the
  Play service-account JSON, signing keys, webhook secrets.
- Separate RevenueCat projects (or apps) for development and production;
  sandbox (Apple) and license testers (Google) for development.

### 10.5 Verification

- The app never trusts a local flag; Pro comes only from the provider's
  validated entitlement.
- Gates are UI gates over the user's own data; nothing secret depends on
  them. Any future server-side Pro feature must verify server-side
  (RevenueCat webhook → trusted Edge Function), a separate approval.

## 11. Identifiers

| Item | Identifier (proposed) |
|---|---|
| Entitlement | `pro` |
| Offering | `default` |
| Packages | `$rc_monthly`, `$rc_annual` |
| Apple subscription group | Billfern Pro |
| Apple products | `com.billfern.app.pro.monthly`, `com.billfern.app.pro.yearly` |
| Google subscription | `billfern_pro`, base plans `monthly` (P1M) and `yearly` (P1Y), auto-renewing |

## 12. Data Ownership and Downgrade

### 12.1 Rules

- Never automatically delete, hide or lock: tracked subscriptions,
  history (revisions, pauses, ended records), budgets, review marks,
  dismissals, reminder settings, profile data or synced data.
- After Pro ends: every record stays viewable, editable, pausable and
  deletable; export, account management, account deletion and renewal
  reminders keep working. Only the approved Pro areas (4.2) and the
  add/resume limit (5.2) change.
- Pro-only state (the budget, review marks) is kept and returns unchanged
  when Pro is active again. While Free, the budget no longer drives
  insights or cards; it is not deleted.
- Users above five active subscriptions keep all of them.

### 12.2 Account deletion and membership

The deletion sheet adds: "Deleting your account doesn't cancel Billfern
Pro. Manage it in the App Store / Google Play." with Manage membership,
shown when the status is `active`.

## 13. Security and Privacy

- No secrets in the app or repository (10.4); CI uses no store or
  RevenueCat secrets.
- Never log receipts, purchase tokens, App User IDs, customer info,
  emails, names or display names.
- Feedback never auto-attaches financial records, tokens or personal data
  (15.2).
- The entitlement is identity-scoped (9.1, 9.5); tests prove no leakage
  between guest and accounts.
- Store privacy forms: App Privacy "Purchases" and Play Data safety
  "Purchase history" declared at M5.

## 14. Paywall (M2 UI, M3 live)

### 14.1 Content

- Billfern's own design (midnight, yellow, mint, lavender, cream,
  Manrope, light theme, existing tokens, `PrimaryButton`,
  `SecondaryButton`, `ChoicePill`, `AppCard`); not a separate premium
  visual language.
- Value proposition in one line, the Pro benefits from 4.2 only, and a
  Free vs Pro comparison.
- Monthly and yearly options: localized price, "per month" / "per year",
  the yearly per-month equivalent and the calculated saving.
- One "Continue" button for the selected plan; the store sheet confirms.
- "Continue with Free" (always visible, full size), "Restore purchases",
  Terms and Privacy.
- Auto-renewal disclosure: price, period, renews until cancelled, how to
  cancel in the store settings.
- Loading (skeleton, no fake prices), offline, unavailable and error
  states.

### 14.2 Never

Countdowns or "today only", fabricated reviews or ratings, scarcity,
guaranteed savings, hidden or tiny close buttons, pre-selected extras,
hidden cancellation, confusing periods, any fake success, AI claims.
Wording tests enforce banned phrases (as Phases 4 and 6).

### 14.3 Savings calculation

`saving = 1 − yearlyPrice / (12 × monthlyPrice)` using the providers'
price amounts in micros, integer arithmetic, both products in the **same
currency**, floored to a whole percent, shown only if positive. Otherwise
no saving is shown.

### 14.4 Entry points

Adding or resuming beyond the free limit, a Pro gate (4.4), My
membership, and "See all insights" for Free members. Never at first
launch, during onboarding, over reminders or notification taps, or more
than once per user action.

## 15. Reviews and Feedback (M2)

### 15.1 Rate Billfern

- A Settings row only (voluntary). It opens the store listing
  (`in_app_review`'s `openStoreListing`), which always works when tapped.
- The system review prompt (`requestReview`) may be used at most after a
  clear success moment (for example the third subscription added, at
  least 7 days after install), at most once per app version, never during
  onboarding, a purchase, deletion or a notification flow. The OS limits
  it further and may show nothing.
- No rating is required or rewarded; nothing unlocks with a review.

### 15.2 Send feedback

- A sheet with three choices: Report a problem, Suggest an improvement,
  Ask for help. Each opens the configured channel (`mailto:` support
  address or support URL) with a subject naming the choice.
- The pre-filled body contains only what the user can see and remove:
  app version, platform and OS version — shown in the sheet, with a
  switch "Include app and device version" (on by default, explained).
  Never subscriptions, amounts, tokens, emails, ids or logs.
- If no channel is configured in the build, the row isn't shown.
- **External configuration required (not invented here):** support email
  address or contact URL, help page, privacy policy, terms of service.

## 16. Required Backend and External Configuration

### 16.1 Backend changes

| Change | Needed for | Migration? | Approval |
|---|---|---|---|
| None for M1 and M2 | — | No | — |
| Display name in Auth user metadata | M3 profile sync | No (existing Auth API) | M3 approval |
| Hosted Auth: "Secure email change" on; email-change template with `{{ .Token }}` | M3 email change | No (dashboard settings on the dev project first, production later) | Explicit, per project |
| Optional: `profiles.display_name` with `ProfileSyncPolicy` | Only if two-device conflict detection is wanted | Yes (new file; revoke/grant discipline; pgTAP) | Separate approval |
| Optional: RevenueCat webhook → Edge Function | Only for server-side Pro features | Edge Function + table | Separate approval |

No production Supabase change happens without explicit approval.

### 16.2 External services

- **RevenueCat:** projects for development and production, entitlement
  `pro`, offering `default`, Apple and Google apps with their store
  credentials (uploaded in RevenueCat's dashboard only), restore behaviour
  "Transfer".
- **Apple:** Paid Applications Agreement, banking and tax; In-App Purchase
  capability; subscription group and two products with localized names,
  prices and review screenshots; In-App Purchase key for RevenueCat; App
  Store Server Notifications v2 to RevenueCat; sandbox testers; privacy
  policy URL, terms (standard EULA or custom); App Privacy update.
- **Google:** payments profile; subscription `billfern_pro` with two base
  plans, grace period and account hold; service account for RevenueCat;
  Real-time Developer Notifications; license testers and an internal
  testing track (products need an uploaded build); Data safety update.
- **Billfern:** published privacy policy and terms URLs, support email or
  contact URL, help page, store listings.

## 17. Milestones

Each milestone: explicit approval to start, CI green (format, analyze,
full suite with no skips, Android APK, unsigned iOS Simulator, backend
when touched), `MIN_TESTS` raised, documentation updated, and an honest
report (automated vs compiled vs runtime).

### M0 — Architecture and product specification (this document)

- **Scope:** pricing, matrix, profile, membership, Settings, payment
  infrastructure, identity, offline policy, data ownership, downgrade,
  security, gates.
- **Acceptance:** the user approves this revision, including the open
  choices: offline grace length (9.4, proposed 7 days), purchase identity
  (9.5, proposed Supabase user id), profile storage (6.3, proposed user
  metadata), the dependency list (10.2).
- **Boundary:** documentation only.

### M1 — Entitlement and membership foundation

**Status: implemented (2026-12-05) on `feat/monetization`; see 9.6.**
Names differ from this plan: `MembershipState` (for
`MembershipStatus`), `PurchaseProvider` + `UnavailablePurchaseProvider`
(for `EntitlementRepository` + `NoEntitlementRepository`) and
`SubscriptionLimit` (for `FreeLimit`). No reminder path reads the
membership.

- **Scope:** `MembershipStatus`, `PurchaseActivity`, `FeatureAccess`,
  `FreeLimit` and the counting rule, `EntitlementRepository` +
  `NoEntitlementRepository` + debug override, identity-scoped
  `MembershipController`, last-verified cache per identity, offline
  policy as pure logic. No SDK, no UI gates, no dependency.
- **Tests:** every gate × every status; counting rule (paused, ended,
  sample, other identity); offline policy (before/after expiry, grace
  end, never verified); identity reset on sign-in, sign-out, switch,
  deletion, erase; no reminder path reads the entitlement; savings
  calculation (same and different currencies, rounding, missing product).
- **Acceptance:** all pure and provider tests green; release builds
  behave exactly as before (override compiled out).

### M2 — Settings and customer-facing UI

**Status: implemented (2026-12-06) on `feat/monetization`; see "M2
implementation" below.**

- **Scope:** Settings restructure (section 7), `ProfileScreen` (guest and
  account, local name storage), real greeting and initials (6.4),
  `/settings/account`, `MembershipScreen` and paywall with a **fake
  offering** behind the debug override, Free/Pro comparison, gate cards,
  limit explanation, feedback sheet, Rate Billfern, legal links, version,
  export via share sheet. Dependencies `url_launcher`, `in_app_review`,
  `share_plus` and (optional) `package_info_plus` — each approved.
- **Tests:** widget tests for every screen and state (loading, empty,
  error, offline, unavailable), no fake success, wording bans, gates and
  data ownership (nothing hidden after expiry), the greeting never shows
  mock data, rows hidden when unconfigured, accessibility guidelines,
  overflow sweep (iPhone SE to 16 Pro Max at 1.0× and 1.35×).
- **Boundary:** no purchase can succeed; release builds don't enforce
  gates.

### M2 implementation (2026-12-06)

**Status: implemented on `feat/monetization`; automated tests and
compiled builds only. Not reviewed on a simulator or device.**

| Area | Where | Notes |
|---|---|---|
| Profile domain | `features/profile/domain/` | `DisplayName` (trimmed, inner whitespace collapsed, at most 50 user-perceived characters, any script and emoji, no control or bidirectional-override characters, empty = no name; initials from the first and last words; greeting from the first word), `LocalProfile` (`ProfileOrigin.thisDevice`), `UserProfile` (guest, local-only, account; email only for accounts, never used as a name) |
| Profile storage | `features/profile/data/profile_repository.dart` | `profile` store, key `local`, in the identity's own file (`LocalStore.profile`); strict `LocalProfileCodec` (schema 1); unreadable records load empty and are left in place; in-memory repository without a store |
| Profile state | `profile_providers.dart` | `ProfileController` (`profileProvider`): serialized saves returning `saved`, `unchanged`, `invalid`, `stale` or `failed`, identity-checked by generation **and** active store (the M1 timing window); `currentProfileProvider` hides the name while the account state and active store disagree, so sign-in and sign-out never pair one identity's name with the other |
| Profile screen | `/settings/profile`, `ProfileScreen`, `ProfileCopy` | Avatar preview, name field with counter and accessible errors, Save / Cancel / Remove name (confirmed), unsaved-change guard (back button and system back), snackbar results, failure keeps the input, an identity change with the screen open replaces the field and says so, read-only sign-in email for accounts, sign-in link for guests, "Saved on this device only" note. No email change, password or photo |
| Dashboard | `DashboardHeader`, `SpendingOverview`, `ProfileAvatar` | `currentUserProvider` and the "Alex Morgan" mock are deleted. Greeting "Good morning" or "Good morning, Ana"; initials or a neutral person icon |
| Settings | `SettingsScreen`, `settings_row.dart` | ACCOUNT (profile card, My membership, the existing account and sync card), PREFERENCES, SUPPORT (configured rows only), ABOUT (version when the platform reports it, About card), DATA & SECURITY (Export my data, Erase, Sign out and Delete account, moved from the account card with their confirmations). Non-lazy scroll view. "Premium plans are coming soon." removed |
| Membership | `/settings/membership`, `MembershipScreen`, `MembershipCopy`, `membership_widgets.dart` | Every `MembershipState` and `PurchaseActivity` from `membershipProvider`: plan, status, source (confirmed, cached, offline grace), billing problem, known Pro facts only (plan, renewal or end date, automatic renewal, store), usage against the proposed five-active allowance (paused, ended and sample excluded; above it "nothing is removed"), Free features, Pro additions, ownership note, Compare plans / See plans, Manage (provider link, else store guidance), Restore and Check again only when purchases are available |
| Paywall | `/membership/upgrade` (root navigator), `PaywallScreen` | Value line, plans from `MembershipController.loadOffers` (yearly selected by default, store price labels, per-month equivalent and saving from micros via `MembershipPricing` and `MembershipSavings`, same currency only), Continue for the selected plan, renewal disclosure, Continue with Free, Restore, Free/Pro comparison, ownership note, legal links when configured; loading, unavailable, empty and failed (retry) states; pending, failed and cancelled purchases. Without a provider: no price and the purchase action disabled with an explanation |
| Development preview | `data/purchase_preview.dart` | `PreviewPurchaseProvider` (`--dart-define=BILLFERN_PURCHASE_PREVIEW=success\|pending\|cancel\|error`), `null` in release builds; fixture offers €2.99 / €19.99 (EUR), in-memory entitlement per identity, labelled "Development preview" everywhere (`PurchaseProvider.isDevelopmentPreview`, `MembershipView.isDevelopmentPreview`, also for `BILLFERN_PRO_OVERRIDE`) |
| Support | `features/support/` | `SupportLinks` from defines (`BILLFERN_SUPPORT_EMAIL`, `BILLFERN_HELP_URL`, `BILLFERN_PRIVACY_URL`, `BILLFERN_TERMS_URL`, `BILLFERN_APP_STORE_ID`, `BILLFERN_PLAY_STORE_LISTED`; https only, no credentials); feedback sheet (three kinds, typed message, removable app-version line, opens the user's mail app; nothing attached automatically); Rate Billfern opens the store's review page; `DataExportAction` shares the personal export JSON |
| App version | `core/platform/app_info.dart`, native `appVersion` on `com.billfern.app/device` | `AppVersion` validated; `null` (row hidden) on any failure |
| Deletion notice | `_DeleteAccountSheet` | While Pro is active: "Deleting your account doesn't cancel Billfern Pro…" with Manage membership when purchases are available (12.2) |

**Dependencies:** `url_launcher` ^6.3.3 (already resolved through
`supabase_flutter`; no new native code; https, `mailto:` and store
links) and `share_plus` ^13.3.1 (export share sheet; adds a FileProvider
on Android, minimum SDK 21 and iOS 12, both below Billfern's). Not
added: `in_app_review` (rating opens the store's write-review page;
there is no automatic prompt) and `package_info_plus` (the existing
device channel reports the version). No `purchases_flutter`.

**Deviations from the plan (approved brief takes precedence):**

- Display names allow up to 50 characters and may be empty (removing the
  name) instead of "1–40 characters" (6.2).
- The account and sync card stays inline in Settings → ACCOUNT instead of
  a separate `/settings/account` screen (no behaviour change; fewer
  moving parts).
- Support configuration uses `--dart-define` values (they can come from a
  `--dart-define-from-file` JSON) instead of a new `config/app_links.json`
  reader.
- Rate Billfern is a store link only (15.1's optional system prompt is
  not implemented).
- The remote profile (Auth user metadata) is M3: account names are saved
  on this device only and the screen says so.
- "Session expired" is shown by the account card (existing), not the
  profile screen.

**Nothing is enforced:** no screen reads `proFeatureAccessProvider`, and
adding, resuming, analytics, insights, budgets and scenarios behave as
before. No Supabase change, migration or auth setting.

**Tests:** `test/features/profile/` (domain, codec, repository,
controller with identity isolation, stale saves across sign-in, failure,
rapid saves, deletion, erase; profile and Settings screens with
navigation, validation, cancel, discard guard, removal, guest and account
flows, identity change with the screen open, failed save, configured
links, feedback composition, export, deletion notice, overflow sweep and
tap-target guidelines), `test/features/membership/membership_presentation_test.dart`
(pricing, savings, wording bans, pending never Pro, unknown facts
omitted, preview provider, offers, management, acknowledgement),
`membership_screens_test.dart` (production default, paywall with offers,
default plan, savings across currencies, empty and failed plans,
pending / cancelled / failed / verified purchases, Pro, cancelled Pro,
billing problem, manage, restore, unverified, development preview,
layout and accessibility), `test/features/support/support_domain_test.dart`
and `test/shared/widgets/profile_widgets_test.dart`.

**CI on `3320f62`:** Flutter CI 47634223035, 1,149 passed, 0 failed,
0 skipped (1,056 before M2; `MIN_TESTS` raised to 1149). A save that
outlives its identity reports `stale` even when the old file is already
closed (found in CI and fixed).

**Outstanding manual validation (not performed):** the screens on the
Billfern Simulator and a device (layout, VoiceOver and TalkBack, Dynamic
Type), keyboard behaviour while editing the name, the iOS and Android
share sheets with a real export, the mail app hand-off, external links,
the native `appVersion` reply, and the development preview flows.

**Required before or in M3:** approval of the nine restore and transfer
cases (9.5) and the two Supabase email settings (6.5); RevenueCat and
store products; `purchases_flutter`; the remote display name (Auth user
metadata, 6.3) with a visible synced state; secure email change;
published privacy, terms and support destinations; the enforcement
decision for gates and the free limit.

### M3 — Native payment and account integration

- **Scope:** `purchases_flutter` (approved), keys via config, RevenueCat
  `EntitlementRepository`, offerings, purchase, restore, management,
  `logIn`/`logOut` on identity changes, profile sync to user metadata,
  secure email change (hosted settings approved), deletion notice.
  Enforcement of gates and the free limit switched on only when this
  milestone is approved for release builds.
- **Tests:** adapter mapping from fake customer-info fixtures, identity
  transitions, error kinds, email-change flow with a fake Auth
  repository, profile offline upload; CI builds without keys stay Free.

### M3 implementation (2026-12-06)

Development integration only. Nothing external was configured: no
RevenueCat project, store product, hosted Supabase setting or backend
change. Builds without RevenueCat keys behave exactly as before (Free,
purchases unavailable). Nothing is enforced (section 15 of the brief):
no screen reads `proFeatureAccessProvider`.

**Dependency.** `purchases_flutter` 12.1.0 (pinned `^12.1.0`, resolved
exactly 12.1.0; native iOS 5.106.0, Android 11.5.0, Play Billing 9.1.0).
Requirements met: Flutter ≥ 3.41 (CI 3.47.2), Dart ≥ 3.11, iOS 13+ (we
target 15.0, Swift Package Manager), Android minSdk 24 (Flutter default),
compileSdk ≥ 35 (we use 37). No other dependency changed.

**Provider** (`features/membership/data/revenuecat/`):

- `RevenueCatPurchaseProvider` implements the M1 `PurchaseProvider`
  interface; `MembershipController` stays the single membership state.
  `RevenueCatSdk` wraps the static plugin API so tests use
  `FakeRevenueCatSdk`.
- **Identity.** App User ID = the Supabase user UUID
  (`PurchaseIdentity.account`). Never an email, name, device id, token or
  financial data. Guests are never identified (no call, no customer).
  The SDK is configured lazily: with the account's id on first use, or
  anonymously only when a guest opens the plans screen (prices only; the
  anonymous id is aliased by RevenueCat on the later `logIn`). `logIn`
  on account changes; `logOut` is never called (it would create a new
  anonymous customer).
- **Safety.** Before every purchase, restore and customer read the SDK's
  current App User ID must equal the expected account, and an epoch
  counter (incremented on every `identify`) drops answers and listener
  updates that span an identity change. A mismatch fails as
  `accountRequired`; nothing is bought or restored for the wrong account.
- **Mapping.** Entitlement `pro` only. Active → `EntitlementSnapshot.active`
  (period from the product or plan id, store, expiry, will-renew,
  billing issue, sandbox). An entitlement reported active but already
  past its expiry is treated as unverifiable (`storeUnavailable`), so the
  offline policy decides. A failed signature check is
  `verificationFailed`. Refunds cannot be told apart from expiry in the
  SDK model; both map to `expired`. `requestDate` is not used as server
  time (it may come from the SDK cache).
- **Offerings.** The current offering's monthly and annual packages;
  prices come only from the store (`StoreProduct.priceString` as label,
  `price` → micros for the per-month equivalent and saving). Packages with
  a non-positive price, an invalid currency, an empty label or a
  non-subscription product are skipped.
- **Errors.** Every `PlatformException` maps to a `PurchaseFailure`
  (cancelled → `PurchaseActivity.cancelled`, payment pending →
  `pending`, `receiptAlreadyInUse`/`purchaseBelongsToOtherUser` →
  `ownedByAnotherAccount`, network → `network`, store problems →
  `storeUnavailable`, ...). No platform message is shown or logged.
- **Management.** RevenueCat's `managementURL` when https, else the
  store's own subscription page.

**Environments** (`RevenueCatConfig`, build defines; example
`config/revenuecat.example.json`, real file git-ignored):

| Environment | How | Labelled |
|---|---|---|
| Unconfigured (default, CI, production today) | no keys | — (purchases unavailable) |
| Development preview | `BILLFERN_PURCHASE_PREVIEW` (debug/profile only, `null` in release) | "Development preview" |
| RevenueCat Test Store | `BILLFERN_BILLING=testStore` + `REVENUECAT_TEST_STORE_API_KEY` (`test_…`), **debug builds only** | "RevenueCat Test Store" |
| Platform sandbox | `BILLFERN_BILLING=store` + `appl_…`/`goog_…` key, sandbox / license-test account | "Sandbox purchase" (from `EntitlementInfo.isSandbox`) |
| Production | same as sandbox with a production store account | none |

Keys are checked: secret keys (`sk_…`) are refused, the prefix must match
the store, placeholders are refused, and a Test Store key outside a debug
build is refused (RevenueCat's SDK also crashes release builds that use
one). Only public SDK keys may be used.

**Account required before purchase.** Guests keep every free feature and
see plans and prices. "Sign in to continue" explains why an account is
needed (`MembershipCopy.accountReason`: Pro belongs to an account so it
works on every device and can be restored), keeps the selected plan
(`AppRoutes.upgradeFor(plan)`), runs the existing sign-in and the
existing guest-data consent (`importGuestDataThen(returnTo)`), then
returns to the plans screen with the plan selected. A payment never
starts automatically. Restore also signs in first. Guest data is never
lost or merged without consent.

**Platform rules (conflict to accept).** Apple 5.1.1(v) says apps may not
require registration unless the feature is account-based, and reviews
have rejected apps that require registration before buying in-app
purchases that are not account-based. Billfern's position: Pro is an
account membership (it follows the account across devices, which 3.1.2(a)
asks of subscriptions, and it is restored by signing in); registration
is email-only with no personal data; every free feature works without an
account; Restore is always visible. This is a review risk, not a
violation; if App Review objects, the fallback is anonymous purchase
with transfer on sign-in (RevenueCat aliasing), which needs a new
decision. Google Play has no equivalent rule.

**Ownership cases** (brief → section 9.5):

| Brief case | Behaviour | Spec 9.5 |
|---|---|---|
| 1 Guest uses Free | Free (`accountRequired`), no RevenueCat call or customer | — (new) |
| 2 Guest starts purchase | sign in first, plan kept, no automatic payment | replaces 9.5 case 1 (guest buys; now impossible) |
| 3 Guest signs in to an existing account | account's own membership; guest cache never merged; guest data only through the consent screen | 9.5 case 2 |
| 4 Existing Pro signs in | `logIn` → Pro from RevenueCat | 9.5 case 3 |
| 5 Same account, another device | Pro after sign-in; Restore available | 9.5 case 4 |
| 6 Several accounts on one device | each identity its own cache; previous Pro never shown; epoch and App User ID checks | 9.5 case 5 |
| 7 Shared store account | with "Keep with original App User ID": `receipt_already_in_use` → "owned by another Billfern account"; never transferred silently; support can transfer in the RevenueCat dashboard | 9.5 case 6 |
| 8 Reinstall | sign in → Pro; Restore available | 9.5 case 7 |
| 9 Deletion and re-creation | deletion doesn't cancel the store subscription (notice + Manage); the purchase stays with the deleted user's id; a new account with the same email doesn't receive it; recovery through support (dashboard transfer) or the future backend change below; never by email | 9.5 case 9 |
| (9.5 case 8 "restore for guest and account") | guests sign in first | changed |

**Transfer configuration (recommendation; not applied).** RevenueCat
Project settings → Restore behavior → **"Keep with original App User
ID"**. Reasons: it is the option RevenueCat documents for apps that
require an account before purchase; it never moves Pro between Billfern
accounts silently (shared store accounts, case 7); the anonymous-to-
account aliasing on `logIn` still works. Consequences: case 7 and
case 9 need support (RevenueCat's customer transfer), and "Track new
purchases from server-to-server notifications" must stay off (it is
incompatible with this option). Re-test on Android: a community report
describes inconsistent transfer behaviour between platforms. The other
options were rejected: "Transfer to new App User ID" (default) moves Pro
silently between accounts; "Transfer if there are no active
subscriptions" still moves an expired or other-account history and is
reported inconsistent; the legacy alias option merges customers.
**The RevenueCat project setting must not be changed until the user
approves this configuration.**

**RevenueCat Test Store (instructions; nothing done).**

1. In RevenueCat, create (or open) the Billfern project.
2. Apps and providers → Test configuration → add the Test Store app.
3. Product catalog → Products: create `com.billfern.app.pro.monthly`
   (1 month) and `com.billfern.app.pro.yearly` (1 year) for the Test
   Store, with test prices €2.99 and €19.99.
4. Product catalog → Entitlements: create `pro` and attach both
   products.
5. Product catalog → Offerings: create the default offering with a
   `$rc_monthly` package (monthly product) and a `$rc_annual` package
   (yearly product); make it current.
6. Project settings → API keys: copy the Test Store **public** key
   (`test_…`). Never copy a secret key.
7. Copy `config/revenuecat.example.json` to `config/revenuecat.json`
   (git-ignored), set `BILLFERN_BILLING` to `testStore` and paste the key
   into `REVENUECAT_TEST_STORE_API_KEY`.
8. Run a **debug** build with both files:
   `flutter run --dart-define-from-file=config/supabase.json --dart-define-from-file=config/revenuecat.json`.
   (A release or profile build refuses the key.)
9. Sign in with a test account, open Settings → My membership → See
   Billfern Pro plans: the plans show the Test Store prices and the
   "RevenueCat Test Store" label.
10. Buy, then use the Test Store dialog to simulate success, failure and
    cancellation; check Restore, sign-out, a second account, and the
    customer in RevenueCat's dashboard (App User ID = the Supabase user
    UUID, never an email).
11. Record each result in the M4 checklist with evidence. Test Store
    subscriptions renew on an accelerated schedule up to five times.

**Store products (prepared, not created).** Apple:
`com.billfern.app.pro.monthly`, `com.billfern.app.pro.yearly` in one
subscription group. Google: subscription `billfern_pro` with base plans
`monthly` and `yearly` (`RevenueCatProducts`). None is activated.

**Offline entitlement.** The M1 policy (section 9.4) is unchanged and is
the only offline rule. RevenueCat's SDK keeps its own customer-info cache
and may answer from it offline; Billfern treats an SDK answer as a fresh
verification only when the entitlement is active and its expiry is still
in the future, so a stale cached "active" past expiry falls back to the
7-day grace instead of extending Pro. `requestDate` is not used as a
server clock.

**Display-name sync** (section 6.3). Stored in Supabase Auth user
metadata (`display_name`) through `SupabaseProfileRemote`
(`updateUser(data:)`, `getUser`); never used for authorization, never
sent to RevenueCat. Every edit is saved locally first and marked
`pendingSync`; sync runs on activation, after saves, on resume and on
reconnect, outside the save queue, and its result is applied only if
the local record and the identity are unchanged. Conflict rule: a
pending local edit wins; otherwise the account's value is adopted; a name
saved before sync existed is uploaded when the account has none. States
shown: saved on this device only (guest or local-only build), pending,
syncing, synced, failed (retried). No migration. The spec 6.3 idea of
offering the guest's name to a new account at import is deferred.

**Email change** (section 6.5). `EmailChangeScreen`
(`/settings/profile/email`) and `EmailChangeController` over
`SupabaseEmailChangeGateway` (`updateUser(email:)`,
`verifyOTP(type: emailChange)` for each address,
`resend(type: emailChange)`). Handles invalid email, address in use,
same address, wrong or expired codes, resend limits, cancel, one of two
confirmations, account switch (dropped), network failure and session
expiry. The account email in the app changes only when Supabase returns
the user with the new email. **Hidden** until
`--dart-define=BILLFERN_EMAIL_CHANGE=true`, which must wait for the two
hosted settings:

1. **Authentication → Providers → Email → "Secure email change"**:
   current hosted value not checked (Supabase's default is on);
   proposed **on**. Both the current and the new address must confirm,
   so a stolen session can't move the account to an attacker's address.
   With it on, the app needs both codes (implemented).
2. **Authentication → Email templates → "Change email address"**:
   current hosted template not checked (Supabase's default sends a
   confirmation link); proposed: include `{{ .Token }}` (the one-time
   code) instead of `{{ .ConfirmationURL }}`, matching the app's
   passwordless code flow (no deep links, `detectSessionInUri: false`).

Effect on OTP sign-in: none (the "Magic link" / sign-in template is
unchanged; the new address becomes the sign-in address only after
confirmation). Only the "Change email address" template changes. SMTP:
Supabase's built-in mailer is rate limited (a few emails an hour) and
meant for testing; each change sends two emails and each resend two
more, so a custom SMTP provider is needed before release. Rollback:
restore the previous template text and setting; pending changes simply
expire. Security: codes are short-lived and single-use; with secure
change on, a session alone cannot change the email.

**Account deletion and memberships.** Deletion stays available with an
active membership and never claims to cancel the store subscription
(`MembershipCopy.deletionNotice`: cancel in the store; a new account with
the same email does not receive the purchase; contact support).
RevenueCat customer data: today it stays in RevenueCat under the deleted
user's UUID (no personal data besides purchase records). **Proposed
backend change (not made):** the `delete-account` Edge Function deletes
the RevenueCat customer with a server-side secret key
(`DELETE /v1/subscribers/{app_user_id}`), stored as a Supabase function
secret. Needs approval, a secret, and a decision on whether support
transfers should remain possible (deleting the customer makes recovery
impossible).

**Tests (mocked unless stated).** `revenuecat_provider_test.dart`
(configuration, mapping, identity, stale answers, offers for guests,
initialization retry, purchase, restore, updates, management),
`membership_account_test.dart` (ownership cases and environments),
`purchase_account_flow_test.dart` (guest sign-in flow, plan kept, no
automatic purchase, guest-data consent), `profile_sync_test.dart`
(remote load, offline edit, pending, retry, failure, removal, conflict
rule, account switch, sign-out, deletion, stale answers, codec),
`email_change_test.dart` (every 6.5 case, the screen). Nothing here was
run against RevenueCat, the Test Store, Apple sandbox, Google license
testing, production stores or hosted Supabase.

CI on `30f657c`: Flutter CI 47683195177, 1,242 passed, 0 failed, 0 skipped (the first M3 run, 47681704648 on `8117522`, had 3 failing new tests, fixed in `30f657c`); Android APK 47681704637 and iOS Simulator 47681704694 green on `8117522`. All purchase, profile-sync and email-change results are mocked: nothing ran against RevenueCat, the Test Store, Apple sandbox, Google license testing or hosted Supabase.

### M4 acceptance criteria (proposed; needs approval)

Each case reported as passed, failed or not performed, with evidence
(screenshots, RevenueCat customer page, store receipts), on a real
device for each platform:

1. External setup done with approval: RevenueCat project, Test Store,
   entitlement `pro`, offering, restore behaviour per this section; the
   two Supabase settings; custom SMTP for email change.
2. Test Store (debug): monthly and yearly purchase, simulated failure,
   cancellation, Restore, renewal and expiry, labels.
3. Apple sandbox and Google license testing: purchase both plans,
   cancelled sheet, pending (Ask to Buy / slow card), failure, cancel in
   the store (stays Pro until the end), expiry, refund, billing retry and
   grace, plan change, restore on a second device, reinstall.
4. Identity: guest flow (plan kept, no automatic payment), sign-in to an
   account with and without Pro, sign-out, switching accounts, shared
   store account (owned by another account message), account deletion
   with an active membership and re-creation; App User ID in RevenueCat
   is the user UUID for every case.
5. Offline: Pro before expiry offline, after expiry within and beyond 7
   days, clock moved back.
6. Profile: edit offline, reconnect, edit on two devices, removal,
   sign-out and switch.
7. Email change: both codes, wrong and expired codes, resend limit,
   cancel, address in use, sign-in with the new address afterwards.
8. VoiceOver and TalkBack on the paywall, My membership, profile and
   email change; no layout overflow at large text.
9. No premium restriction is active (still M5 / separate approval).

### M4 progress (development validation, started 2026-12-07)

M4 was approved on 2026-12-07 for development validation only: RevenueCat
Test Store first, no production payments, no enforcement, no deployment.

**RevenueCat development project (configured by the user, 2026-12-07).**
Project "Billfern Development" (`1e3df7b0`), Test Store only. Entitlement
`pro` ("Billfern Pro"). Offering `default` ("Billfern Pro", current) with
`$rc_monthly` → `com.billfern.app.pro.monthly` (1 month, **$9.99 test
price**) and `$rc_annual` → `com.billfern.app.pro.yearly` (1 year,
**$79.99 test price**); the sample lifetime package was removed from the
offering. Test Store prices are fixed at creation, so they deliberately
differ from the proposed launch prices (€2.99 / €19.99); the product
identifiers stay as approved. The paywall shows the provider's strings
($9.99, $79.99), $6.67 a month for the yearly plan and "Save 33%"
(1 − 79.99 / 119.88 = 33.27 %, floored), covered by a test. The public
Test Store key is in the git-ignored `config/revenuecat.json` (format
checked; never committed).

**Audit results.**

- *Cached entitlements (9.4).* Defect found and fixed (`c97d434`,
  `26af32e`): RevenueCat's SDK answers and pushes from its own
  CustomerInfo cache, and M3 treated such an answer as a fresh
  confirmation and let an older cached answer replace a newer state
  (a replayed "active" could undo a recorded refund). Each answer now
  carries `requestDate` as `CustomerInfo.observedAt` (ordering only,
  never trusted time), stored with the verification: older answers are
  ignored; answers more than 15 minutes from the device clock are stored
  but shown as cached, never as confirmed. Grace stays fixed by the
  stored expiry, the clock high-water mark is unchanged, an unverified
  identity never inherits Pro, and connectivity recovery refreshes with
  the cache invalidated first.
- *SDK identity (9.5).* Verified in code and mocked tests: sign-out never
  shows the previous account's Pro (each identity reads its own cache);
  guests can't purchase or restore (refused before the SDK); every
  purchase, restore, read and pushed update checks the SDK's App User ID
  and an epoch; account switches `logIn` to the new UUID and wait in the
  membership queue for an in-flight purchase or restore. Residual risks,
  not fixable in the app: (1) a purchase that completes long after it
  started (Ask to Buy, deferred payment) is posted by the SDK under
  whichever App User ID is current at that moment, so a switch in
  between could credit another Billfern account; (2) after sign-out a
  guest who opens the plans screen fetches offerings under the previous
  account's RevenueCat identity (no personal data shown; RevenueCat may
  attribute the paywall view to that customer). Both need Apple sandbox
  evidence; (1) is a reason to keep "Keep with original App User ID"
  under review.

**Restore behaviour (configured by the user, 2026-12-08; development
project only; not production approval).** Project settings → General →
"Handling multiple app user IDs":

| Setting | Before | Now |
|---|---|---|
| Main restore behaviour | Transfer to new App User ID | Transfer to new App User ID (unchanged) |
| Use a different behaviour for sandbox | off | **on** |
| Sandbox restore behaviour | (none) | **Keep with original App User ID** |
| Sandbox testing access | (not recorded) | Anybody |

Saved and verified after a refresh. Rollback: switch the sandbox override
off. The user also confirmed: `pro` holds exactly the two Billfern
products; the sample monthly, yearly and lifetime products are archived
and detached; the old `billfern_development_pro` entitlement is archived;
no customer purchases exist; `default` is the current offering; Test
Store prices are $9.99 and $79.99.

Consequences:

- The strict rule applies to sandbox purchases only. The project has no
  App Store or Play Store app, so the main setting affects nothing today;
  the **production restore policy is undecided** and is a release
  blocker (section 19). Choosing it needs the T18 sandbox evidence.
- Test Store purchases are expected to count as sandbox (RevenueCat marks
  them as test data); T14 must confirm it from the customer page before
  any restore result is recorded as Passed.
- "Sandbox testing access: Anybody" is fine for development. For the
  production project, App Review purchases are sandbox purchases, so a
  restricted setting could break review; decide it with the production
  policy.
- "Track new purchases from server-to-server notifications" was not
  changed or verified. It must be checked (off) when the App Store and
  Play Store apps are added; RevenueCat documents that it may leave
  customers without access.

**Charged-without-access risk (open).** With "Keep with original App
User ID", a new purchase is refused (`RECEIPT_ALREADY_IN_USE`) when the
device's store receipt belongs to another identified App User ID.
RevenueCat says a failed purchase can be assumed not charged unless a
store problem occurred, but whether the store completes the charge
before RevenueCat refuses (for example account B buying after account A's
subscription on the same Apple Account expired) is not documented. It
must be reproduced in Apple sandbox and Google license testing before
production. If a charge without access is possible, the safer
alternative is "Transfer if there are no active subscriptions" combined
with the in-app explanation, or anonymous purchase with account linking
(section 9.5 alternative, needs approval).

**Test Store purchase checklist** (debug build, dedicated test accounts
`billfern-test-…`, one simulator or device; each case Passed, Failed,
Not performed, Blocked or Not applicable, with evidence: screenshot and
the RevenueCat customer page showing App User ID = the account UUID).

| # | Case | Test Store can show it? |
|---|---|---|
| T1 | Guest opens plans: both plans, $9.99 / $79.99, "Save 33%", "RevenueCat Test Store" label, no customer created for the guest beyond the anonymous paywall id | Yes |
| T2 | Guest → "Sign in to continue" → sign in → plans with the chosen plan kept, no purchase dialog | Yes |
| T3 | Buy monthly → dialog → success → Pro (confirmed), My membership shows monthly, renewal date, Test Store | Yes |
| T4 | Buy yearly on a second test account | Yes |
| T5 | Dialog → cancel → no change, no error | Yes |
| T6 | Dialog → failure → typed failure message, still Free, retry possible | Yes |
| T7 | Tap Continue twice quickly → one dialog only | Yes |
| T8 | Airplane mode before buying → network message, nothing bought | Yes |
| T9 | Restart the app while Pro → cached Pro, then confirmed after refresh | Yes |
| T10 | Monthly test subscription renews every 5 minutes (up to 5 times), then lapses → Free (expired) after the last renewal | Yes (accelerated) |
| T11 | Entitlement revoked in the RevenueCat customer page → Free (revoked) after refresh; a cached replay doesn't restore Pro | Yes (manual grant/revoke) |
| T12 | Sign out → guest Free, no Pro shown at any moment; sign in again → Pro | Yes |
| T13 | Account A Pro, sign in as B → B Free; purchase as B is B's | Yes |
| T14 | Restore on A → Pro; restore on a fresh install / erased device after sign-in → Pro | Partly (Test Store purchases live on the customer) |
| T15 | Offline after a confirmed purchase: cached Pro until expiry; 7-day grace boundaries | Partly (expiry is 5 minutes for monthly) |
| T16 | Missing offering / products (temporarily detach a package) → "no plans" with retry, no crash | Yes (needs a dashboard change, then undo) |
| T17 | Pending purchase | No (Test Store has no pending state) |
| T18 | Receipt owned by another account, shared Apple Account / Google account, transfer, refund through the store, billing grace and retry, Ask to Buy | No: Apple sandbox / Google license testing |

**Validation matrix** (status at the M4 checkpoint, 2026-12-09).

| Area | Mocked tests | Test Store | Apple sandbox | Google license | Hosted dev Supabase | Simulator review | Device review | Production |
|---|---|---|---|---|---|---|---|---|
| Offerings and prices | Passed | Not performed (seen in U2 and R3, not a formal case) | Not performed | Not performed | Not applicable | Not performed | Not performed | Not performed |
| Purchase, cancel, failure | Passed | Not performed (one purchase seen in U2) | Not performed | Not performed | Not applicable | Not performed | Not performed | Not performed |
| Pending purchase | Passed | Not applicable | Not performed | Not performed | Not applicable | Not performed | Not performed | Not performed |
| Renewal, expiry, revocation | Passed | Not performed | Not performed | Not performed | Not applicable | Not performed | Not performed | Not performed |
| Restore and ownership | Passed | Not performed | Not performed | Not performed | Not applicable | Not performed | Not performed | Not performed |
| Identity switching | Passed | Not performed (sign-out seen in U3) | Not performed | Not performed | Not performed | Not performed | Not performed | Not performed |
| Offline grace and cache | Passed | Not performed | Not performed | Not performed | Not applicable | Not performed | Not performed | Not performed |
| Profile sync | Passed | Not applicable | Not applicable | Not applicable | Not performed | Not performed | Not performed | Not performed |
| Email change | Passed | Not applicable | Not applicable | Not applicable | Blocked (settings not applied) | Not performed | Not performed | Not performed |
| Visual review (M2/M3 screens) | Not applicable | Not applicable | Not applicable | Not applicable | Not applicable | Usage meter fix verified (R2); full review not performed | Not performed | Not performed |

#### Runtime session 1 (2026-12-08, Billfern Simulator, Test Store)

Debug build of `71bf65d` (Flutter 3.47.2, iOS 26.3.1 simulator) with
`config/supabase.json` and `config/revenuecat.json`, built once and
relaunched with `simctl` afterwards. Memory pressure stayed at warning for
most of the session, so **no formal case (T1–T16) was run**; everything
below is unplanned runtime evidence, kept apart from the checklist.

| # | Evidence | Result |
|---|---|---|
| U1 | Start-up while still signed in to the user's personal account: RevenueCat shows one customer (first seen 08:15 UTC, no purchase) | Genuine SDK connectivity with the Test Store key under an account App User ID |
| U2 | A yearly Test Store purchase on that account (08:32 UTC, `com.billfern.app.pro.yearly`, offering `default`, simulated $79.99, entitlement `pro` active, renewing hourly); the app showed "Confirmed by the store", Yearly, RevenueCat Test Store | Genuine end-to-end purchase path; **RevenueCat records Test Store purchases as "Sandbox data"** (also in its Test Store documentation) |
| U3 | After signing out: Settings "Guest · no account", My membership "Billfern Free" with "Sign in to upgrade", no Pro details; the guest's own profile name comes from the guest file | Guest doesn't inherit the account's Pro (formal T12 and T13 still to run with test accounts) |

No email address or user id is recorded. The personal account and its
RevenueCat customer were left untouched (no revoke, no deletion).

**Defects found and fixed** (validated in remote CI, not yet on the
simulator: the installed build predates them):

1. *Membership didn't age while the app stayed open* (`2b0c40e`). From
   about 09:33 to 11:46 the app stayed in the foreground and kept showing
   "Confirmed by the store, renews Dec 8" although the last confirmed
   expiry was about 10:32. The controller re-evaluated only on start-up,
   answers and failed refreshes; a failed restore ("store unavailable",
   RevenueCat's cached answer past its expiry) also left it unchanged.
   Fix: one timer per generation waits for the stored verification's next
   boundary (`MembershipPolicy.nextChange`): confirmed → cached after 15
   minutes without a request; at the end of the paid period one request
   (renewal, expiry or refund), offline grace if it fails; "verification
   needed" when grace ends; at most a 12-hour wait between local checks.
   Failed purchases and restores re-evaluate with `MembershipPolicy.current`.
   Timers are cancelled on every identity change and on disposal, and
   stale callbacks are ignored. Tests: `membership_time_transitions_test.dart`
   (17).
2. *The usage meter's fill never showed* (`0104b7c`). "3 of 5 active
   subscriptions" sat above an empty bar: the fill's `FractionallySizedBox`
   got loose constraints in its `Stack` and collapsed to zero height. Fix:
   `heightFactor: 1`, `AlignmentDirectional.centerStart`. Tests measure the
   rendered fill at three widths in both text directions
   (`usage_meter_test.dart`, 8).

CI on `0104b7c`: Flutter CI 48085431078, 1,279 passed, 0 failed, 0
skipped; Android build 48085431045 and iOS Simulator build 48085430854
green.

**Open question Q1.** The RevenueCat customer page shows "Transfer to new
App User ID" although the sandbox override is "Keep with original App User
ID". RevenueCat's documentation doesn't say whether that field shows the
main or the effective sandbox setting, or whether transfer rules apply to
Test Store purchases at all (they exist only on the customer that made
them). Nothing was changed; settle it with RevenueCat support or the Apple
sandbox case S13.

#### Runtime session 2 (2026-12-08 to 2026-12-09, Billfern Simulator, Test Store)

One approved incremental debug build of `0104b7c` (no uninstall, no
`flutter clean`, app data kept), relaunched with `simctl` afterwards.
Every result comes from Claude's own simulator screenshots; images pasted
into the conversation were not used as evidence. Memory pressure reached
warning repeatedly, and steps paused until it was normal. No formal case
passed (see "M4 checkpoint" below).

| # | Evidence | Result |
|---|---|---|
| R1 | Guest after sign-out: "Guest · no account", My membership "Billfern Free", "Sign in to upgrade", no Pro details | Guest membership isolation verified on the rebuilt app |
| R2 | My membership with 3 active subscriptions: "3 of 5 active subscriptions", the fill measured at 0.599 of the track width, from the start edge, full height | Usage meter fix (`0104b7c`) verified at runtime |
| R3 | T1, app side only: guest plans screen with both plans, $9.99 / $79.99, "Save 33%", "RevenueCat Test Store" label | Not a pass: the RevenueCat side of T1 (no customer beyond the anonymous paywall) wasn't checked |
| O1 | One card mixes number formats: the store's price string follows the simulator's region ("US$ 79,99"), Billfern's per-month figure follows the device locale ("$6.67") | Presentation inconsistency, amounts correct; decision in A1 |
| U4 | After signing in to the personal account from the paywall: My membership "Billfern Pro · Yearly" and "Welcome to Billfern Pro." (shown only after a purchase or restore ends in Pro) | Unplanned. Purchase or restore **not determined** until RevenueCat's transaction history is read |
| U5 | Next morning (2026-12-09 08:10 UTC), same personal account: "Billfern Free" | Unplanned. Consistent with the Test Store yearly cycle (hourly renewals, at most five) ending, but **expiry is not validated** until RevenueCat's renewal and expiry timestamps are read |
| B1 | Account A: one OTP request to the registered address with a `+billfern-a` suffix gave "Something went wrong. Please try again." (`AuthFailureKind.unknown`); only the exact registered address can sign in | Blocker. Resend without a verified sending domain delivers only to the account owner's exact address. Attempts stopped after the single approved one; no setting changed |

No email address or user id is recorded. The personal account and its
RevenueCat customer were left untouched: no revocation, refund, transfer
or deletion.

#### M4 checkpoint (closed 2026-12-09): development implementation complete, runtime validation deferred

M4 is **development implementation complete with runtime validation
deferred**. It is not fully validated and not production-ready. The
user decided not to set up a sending domain now and to return to
application development.

**Verified:**

- Automated: 1,279 tests passed, 0 failed, 0 skipped (Flutter CI
  48085431078 on `0104b7c`); Android APK (48085431045) and unsigned iOS
  Simulator (48085430854) builds green.
- Genuine RevenueCat SDK connectivity with the Test Store key under an
  account App User ID (U1).
- A genuine yearly Test Store purchase, recorded by RevenueCat as sandbox
  data, and Pro entitlement activation shown in the app (U2).
- Guest membership isolation after sign-out (U3, R1).
- The usage meter fix, at runtime (R2).
- The entitlement freshness defect (membership not ageing while the app
  stays open) corrected in `2b0c40e` and covered by 17 regression tests;
  **not** validated at runtime.
- Unplanned observations U1–U5 (U4 and U5 are not interpreted beyond the
  table above).

**Not verified (deferred):**

- Formal cases T1–T16: none passed (T1's app side only, R3).
- Dedicated test accounts A and B (blocked by B1).
- Entitlement freshness and expiry at runtime: the 15-minute confirmed →
  cached switch, expiry, revocation and offline grace. Not passed until
  RevenueCat's timestamps confirm them.
- Purchase restoration and cross-account ownership (T13, T14, S12, S13,
  S14), and Q1.
- Apple sandbox and Google license testing (S1–S16); needs paid developer
  accounts.
- Hosted Supabase profile sync (P1–P8) and email change (E0–E10).
- The production restore policy.
- Privacy, retention and purchase-recovery policy (including RevenueCat
  customer data on account deletion).
- The full manual review checklist (simulator and devices, VoiceOver,
  TalkBack).

**To resume:** a verified sending domain (plan below), then accounts A
and B, then T1–T16 one step at a time with the RevenueCat customer pages
read alongside.

#### Test-account email delivery: sending-domain plan (deferred to release preparation)

Not executed. The existing Resend and Supabase configuration and the
existing API key stay unchanged; no domain is bought and no DNS record is
changed. Each step needs approval when release preparation starts.

1. **Record current state (read only):** the Supabase development
   project's SMTP host, port, username, sender email and name, and the
   auth email rate limit. Never the password (the Resend API key).
2. **Domain:** one whose DNS the user controls (an existing domain costs
   nothing; a new .com is about USD 10–15 a year, depending on the
   registrar). Send from a dedicated subdomain such as
   `auth-dev.<domain>`, so the root domain's mail is untouched.
3. **Resend:** Domains → Add the subdomain. Optionally a new API key
   limited to sending from it (then the Supabase password changes too).
4. **DNS:** copy exactly from Resend's Records tab: DKIM (TXT at
   `resend._domainkey.<subdomain>`) and SPF on `send.<subdomain>` (MX and
   TXT, or CNAMEs for domains added after August 2026). No proxying.
   DMARC (`p=none`) optional. Check with `dig`; Resend shows Verified,
   usually within about 15 minutes, at most 72 hours.
5. **Supabase (development project):** change only the sender email to
   an address on the subdomain. Host `smtp.resend.com`, port 465,
   username `resend` unchanged.
6. **Smoke test:** one code to the registered address; check the sender
   and delivery.
7. **Accounts A and B** (from guest, one step at a time): request one code
   for the `+billfern-a` address, enter it, choose "Keep them on this
   device only" for guest data, check the suffix on the sync card, check
   in RevenueCat that the App User ID differs from the personal one
   (first and last four characters only), confirm Free; then B with
   `+billfern-b`.
8. **Rollback:** restore the recorded sender email (and the old key if
   swapped), delete the domain in Resend, remove the DNS records. A and B
   stay unless their deletion is approved.

Costs: Resend's free plan (100 emails a day, 3,000 a month, up to three
domains) costs nothing; the domain costs nothing if already owned. The
same domain later serves production auth email.

#### Guest purchase alternative (prepared, not implemented)

Sign-in before purchase stays, provisionally. **Risk:** Apple 5.1.1(v)
lets apps require registration only for account-based features, and
reviews have rejected apps that require it before an in-app purchase;
3.1.2(a) requires subscriptions to work on all of the user's devices,
which an account provides. Mitigation for review: the review notes
explain that Pro is an account membership restored by signing in, that
sign-in needs only an email code, and that every free feature works
without an account; a demo account is supplied.

**Alternative, if App Review objects: anonymous purchase, then linking.**

1. A guest purchase runs under RevenueCat's anonymous App User ID;
   `requiresAccount` becomes false for purchase and restore. Pro is
   cached in the guest's own store.
2. Signing in calls `logIn(uuid)`. RevenueCat moves an anonymous
   customer's purchases to the identified id when that id is new; what
   happens when the account already has purchases under "Keep with
   original App User ID" must be verified in sandbox first.
3. Sign-out would then need `logOut()` (a fresh anonymous id), reversing
   the M3 "never `logOut`" decision, so a later guest never reads the
   previous account. That brings back RevenueCat's
   receipt-already-in-use cases for anonymous ids.
4. Changes: provider identity rules, `MembershipController` guest
   refreshes, guest Restore, `MembershipCopy`, the paywall's sign-in
   step (becomes optional: "Sign in to use Pro on all your devices"), and
   tests for each 9.5 case. Estimate: one milestone with its own
   approval.
5. Costs: guest Pro is tied to one store account and device until
   linked, reinstalling needs Restore, and support cases rise.

Recommendation: keep sign-in first for the first submission and switch
only on a rejection.

#### Supabase development settings (instructions; not applied)

No dashboard or Management API access is used from this repository, so
the user applies these steps. The app's local configuration points at
the only hosted project (the development project, free plan); its
reference is masked here (README "Continuous integration").

1. **Confirm the project.** Dashboard → Project Settings → General: the
   project reference equals the host in `config/supabase.json`, and the
   project is the development project. Stop if it isn't.
2. **Record for rollback** (in a private note, never in the repository):
   Authentication → Sign In / Providers → Email: "Secure email change",
   "Confirm email", the email OTP expiry and length (8). Authentication →
   Emails → Templates → "Change email address": subject and body.
3. **Apply.** Turn "Secure email change" on (if off). In the "Change
   email address" template only, replace the confirmation link with the
   code, for example:
   subject "Confirm your Billfern email change"; body "Enter this code in
   Billfern to change your sign-in email from {{ .Email }} to
   {{ .NewEmail }}: {{ .Token }}. If you didn't ask for this, ignore this
   email; nothing changes." With secure change on, Supabase sends this
   template to both addresses, each with its own `{{ .Token }}`. No other
   template changes.
4. **Verify.** Reload and compare; sign in with a test account by OTP
   (the sign-in template is unchanged).
5. **Rollback.** Restore the recorded template and toggle; pending
   changes expire.

The built-in mailer allows only a few emails an hour and each change
sends two, so plan about one email-change case an hour until custom SMTP
is approved (release blocker).

#### Hosted email-change validation (procedure)

Dedicated test accounts only (`billfern-test-…`, addresses the user
controls): A (changes), A′ (A's new address), C (an existing account, for
"address in use"). Never the user's own Billfern account or a real user.
A local debug build with `--dart-define=BILLFERN_EMAIL_CHANGE=true`
(never a release configuration).

| # | Case | Expected |
|---|---|---|
| E0 | OTP sign-in after the template change | unchanged |
| E1 | A → A′, both codes entered | app shows A′ only after Supabase returns the user; sign out, sign in with A′ reaches the same account (same data, same RevenueCat App User ID) |
| E2 | Only one code entered | email unchanged, the app says one confirmation is missing |
| E3 | Wrong code | typed error, retry possible |
| E4 | Expired code | typed error, resend offered |
| E5 | Resend until limited | rate-limit message, no crash |
| E6 | Cancel mid-flow | email unchanged |
| E7 | New address = C | "already in use" |
| E8 | New address = current | refused before any request |
| E9 | Offline when verifying | network message, retry works |
| E10 | Sign out during the flow | flow dropped, nothing applied to another identity |

Evidence: screenshots without visible addresses, and the Authentication →
Users row (not committed).

#### Hosted profile-sync validation (procedure)

Test accounts only, no migration; the name lives in Auth user metadata
`display_name`.

| # | Case | Expected |
|---|---|---|
| P1 | Set a name online | "Synced"; Users → user → metadata shows `display_name` |
| P2 | Edit offline, reconnect | "Pending", then "Synced" with the offline value |
| P3 | Erase this device, sign in again | the account's name comes back |
| P4 | Remove the name | metadata cleared, greeting falls back to neutral |
| P5 | Sign out; sign in as B | guest shows no account name at any moment; B shows B's name |
| P6 | Invalid names (51 grapheme clusters, bidi override) | refused locally, nothing sent |
| P7 | RevenueCat customer page | no name, email or attributes |
| P8 | Edits on two devices | needs a second device: Device review, later |

#### RevenueCat customer data on account deletion (policy proposal; needs approval)

**Today:** deleting a Billfern account deletes its Supabase data and local
file; the RevenueCat customer stays under the deleted user's UUID with
purchase records (transaction ids, products, dates, store, country,
platform; Billfern sets no attributes). The UUID no longer links to an
email inside Billfern, but store transaction ids can identify the person
through Apple or Google, so it remains personal data.

| Option | Privacy | Recovery and support | Work |
|---|---|---|---|
| A. Keep, disclose, delete on request | weakest | support can transfer the purchase to a new account | privacy policy text and a support runbook |
| B. Delete at once in `delete-account` | strongest | impossible; an active store subscription can reappear under whoever restores | Edge Function change and a secret key (not authorized) |
| C. Delayed deletion (for example 30 days, or after the paid period) | strong | possible within the window | scheduled server job, secret key and a pending-deletions table (a migration) |

**Recommendation:** A now (no code; the `delete-account` function stays
unchanged), C before or soon after release, after separate approval.
Elements of A:

- **Retention:** disclose RevenueCat as a processor and that purchase
  records are kept for refunds, tax and recovery for a fixed period (to
  decide, for example 30 days after the paid period ends).
- **Requests:** deletion requests sent to support are handled in the
  RevenueCat dashboard within a month (GDPR article 17).
- **Support recovery:** the person proves the purchase with the store's
  order id (Apple receipt email or Google order number); support finds the
  customer by transaction id and transfers it to the new account's UUID.
  Never by email alone.

#### Apple sandbox and Google license testing (procedure; nothing done)

Steps marked **user** need the user's account, payment, legal agreement
or authorization; they are never done from here.

**Apple:**

1. **User:** Apple Developer Program membership; Paid Apps Agreement with
   banking and tax (App Store Connect returns no products without it);
   App ID `com.billfern.app` with In-App Purchase; an app record.
2. **User:** subscription group "Billfern Pro" with
   `com.billfern.app.pro.monthly` and `.yearly` (left "Ready to Submit",
   never submitted); two sandbox testers (A, B) under Users and Access →
   Sandbox.
3. **User:** in RevenueCat's development project, add the App Store app
   with the In-App Purchase key (uploaded to RevenueCat, never to the
   app), point App Store Server Notifications (sandbox) to RevenueCat,
   check "Track new purchases from S2S notifications" is off, attach both
   products to `pro` and the `default` offering.
4. Local: put the public `appl_…` key in `config/revenuecat.json` with
   `BILLFERN_BILLING=store` (never committed).
5. A development-signed build on a physical iPhone (the user's team) is
   preferred over the simulator. Sandbox renews monthly plans every 5
   minutes and yearly every hour.

**Google:**

1. **User:** Play Console account, payments profile, app
   `com.billfern.app`, a signed bundle on the internal testing track.
2. **User:** subscription `billfern_pro` with base plans `monthly` and
   `yearly`. Play requires base plans to be **active** to be bought, even
   by testers, on an unpublished app: this needs the user's explicit
   approval. Add license testers (Settings → License testing) and opt
   them in to internal testing.
3. **User:** RevenueCat Play Store app with a service-account credential
   (uploaded to RevenueCat, never to the app) and Real-time Developer
   Notifications.
4. Local: the public `goog_…` key. Test cards cover always-approves,
   declines and a slow card (pending). Test renewals are accelerated.

**Cases** (both platforms unless noted):

| # | Case |
|---|---|
| S1 | Products load with store prices; yearly per-month and saving computed from micros |
| S2 | Buy monthly; buy yearly on tester B |
| S3 | Cancelled store sheet: no change |
| S4 | Declined payment: typed failure, no Pro |
| S5 | Pending: slow card (Google), Ask to Buy or interrupted purchase (Apple): "pending", never Pro; Pro when it completes |
| S6 | Pending purchase completing after an account switch (residual risk 1) |
| S7 | Cancel in the store: Pro until period end, "ends on" shown |
| S8 | Expiry after the accelerated renewals: Free (expired) |
| S9 | Refund (Apple sandbox refund request / Play Console refund): Free (revoked) |
| S10 | Billing retry and grace, where the sandbox can simulate it |
| S11 | Plan change monthly ↔ yearly |
| S12 | Restore on a second device or after reinstall, same account |
| S13 | Same store account, Billfern account B, restore: "owned by another Billfern account", no transfer |
| S14 | Same store account, B buys after A's subscription expired: record whether the store charges before `RECEIPT_ALREADY_IN_USE` (the open risk); stop and report if charged without access |
| S15 | Account deletion with an active subscription, re-creation with the same email: no Pro; support transfer works |
| S16 | Offline before and after expiry; 7-day grace |

#### Enforcement plan (for separate approval; nothing enforced)

1. **Preconditions:** production restore policy decided; S1–S16 passed on
   both platforms; Test Store matrix complete; paywall and My membership
   reviewed on a device; legal links configured; the open risk resolved.
2. **Switch:** one build define (proposed `BILLFERN_ENFORCE_PRO`, default
   off) read by a single provider; enforcement changes behaviour only
   through `FeatureAccess` and `SubscriptionLimit`.
3. **Gates:** the section 4 matrix through `proFeatureAccessProvider`;
   `membershipUnverified` shows "couldn't verify" with retry and never
   hides or locks existing data; sample mode demonstrates everything.
4. **Limit:** evaluated inside the serialized `SubscriptionsNotifier`
   write for add, resume and reactivate only; never for sync pulls, guest
   import or conflict resolution; never deletes, hides or locks.
5. **Tests:** boundaries (5 and 6 active, paused and ended not counted),
   incoming records over the limit, offline grace, identity switches, the
   flag off by default.
6. **Rollout:** development build → TestFlight and internal testing →
   production with the flag; turning it off needs an app update (no
   remote configuration without approval).

#### Manual review checklist (simulator, then device)

Widget tests are not visual review. The Billfern Simulator (after
approval and the resource checks), light mode, text at 1.0×, 1.35× and
the largest accessibility size, VoiceOver on; then a physical iPhone and
an Android device (TalkBack).

- **Settings:** every section; unconfigured support rows hidden; version
  row; no "Coming soon"; external rows announce "opens outside Billfern".
- **Profile:** save, cancel, remove (confirmation), unsaved-change guard,
  guest sign-in link, sync status line; greeting and avatar with and
  without a name.
- **Email change** (development flag only): both-code flow and errors.
- **My membership:** guest (sign-in needed), Free account, Pro monthly
  and yearly, cancelled Pro with end date, expired, revoked, cached,
  offline grace, unknown; "RevenueCat Test Store" label; Manage and
  Restore.
- **Paywall:** sign-in explanation, prices, per-month line, "Save 33%",
  plan selection kept after sign-in, loading, no offers with retry,
  purchase in progress, failure messages, Restore; prices read correctly
  by VoiceOver.
- **Deletion sheet** with the Pro notice; feedback sheet; export share
  sheet.
- **Each screen:** no clipping or overflow on small and large phones,
  contrast, 48 px targets, reading order, no trial or urgency wording,
  the email never used as a name.

### M4 — Purchase and profile lifecycle validation (runtime)

- Sandbox and license-test cases: purchase monthly and yearly, pending,
  cancelled sheet, failure, cancellation (still active), expiry, refund,
  grace period, billing retry, restore on a second device, plan change,
  offline before/after expiry, sign-in/out/switch, account deletion with
  an active membership, profile edit offline and on two devices, email
  change. Each reported as passed, failed or not performed, with
  evidence.

### A1 — Application experience completion (proposed 2026-12-09; needs approval)

Finishes the app itself while M4's runtime validation waits. Constraints:
no domain, no paid developer account, no production payments, no hosted
infrastructure change, no Supabase migration, no new dependency, no
change to `Subscription`, `SubscriptionCodec` or the synced `reminder`
field, and no local iOS build (CI builds only). Sample mode keeps
demonstrating everything. Each work package is reported separately.

| # | Work package | Scope | Acceptance criteria |
|---|---|---|---|
| A1.1 | Ended subscriptions | A "Ended" view on the Subscriptions screen (filter or section) listing archived records with their end date and the months they still count in; details read-only with "Remove from history" (typed confirmation). Removal is a normal delete through `SubscriptionsNotifier` (tombstone on accounts), so history, analytics and insights recompute | Ended records reachable; removal updates the dashboard, trend, year to date and insights at once; sync sends one delete; sample mode never writes; README limitation removed |
| A1.2 | Earlier spending ("tracking since") | The add form gets an optional "Paying since" date in the past for new subscriptions (sets `startedOn`; the renewal date rule is unchanged); edits keep history rules (no revision before the start date) | History, trend and year to date include the backfilled months; no invented months before the date; validation and copy tested; README limitation updated |
| A1.3 | State audit | A table of every screen (dashboard, list, details including an unknown id, add and form, analytics, insights, budget, notification centre and settings, Settings, profile, email change, membership, paywall, sign-in, verify, import, welcome) × loading, empty, error, offline, sample. Each gap gets the existing pattern (`EmptyStateCard`, typed message with retry, no fake data) and a widget test | No screen shows a spinner forever, a raw error or a blank area; every failure has a recovery action where one exists |
| A1.4 | Offline behaviour | One consistent offline vocabulary: sync card, paywall ("Connect to the internet to load prices"), membership (cached and grace lines), profile ("waiting to sync"), sign-in (network message). Tested with `FakeConnectivity` and failing fakes | The same situation reads the same everywhere; nothing claims "saved" or "synced" without confirmation; local edits never wait for the network |
| A1.5 | Accessibility sweep | Extend the overflow sweep (iPhone SE to 16 Pro Max, 1.0×, 1.35× and 2.0× text) and `meetsGuideline` (tap targets, labelled targets, text contrast) to Settings, profile, email change, membership, paywall, sign-in, verify, import and the feedback and deletion sheets; semantics order and headers checked | No overflow, every guideline passes, money figures have plain labels, external rows announce "opens outside Billfern" |
| A1.6 | Messages and snackbars | Replace the two uses of `showComingSoon` for success messages (subscription added or saved, deleted) with a dedicated status-message helper; remove `showComingSoon` and `PlaceholderView` if nothing else uses them | No "coming soon" mechanism left for real actions; wording unchanged or improved; tests updated |
| A1.7 | Price formatting (O1) | Decide and implement one rule for the paywall and My membership: keep the store's localized price string and format Billfern's derived figures (per-month equivalent) in the **store's** currency with the device locale, labelled as an equivalent; or show derived figures only as a saving percentage | One card never mixes two formats for the same currency without explanation; tests at en_US, nb_NO and de_DE |
| A1.8 | Onboarding (optional) | A second welcome step confirming the display currency (`CurrencyOptionList`); never a permission request, account wall or paywall | Skippable; the redirect logic and existing welcome tests stay green |

Not in A1 (blocked or separate approval): AI insights (6B), a real
exchange-rate API, confirmed payments sync (`payment_records`; a
local-only "mark as paid" would diverge between devices, so it waits for
a sync design), the launcher icon (asset not supplied), legal and support
URLs, and anything in section 19 that needs external setup.

Validation: `dart format`, `flutter analyze` and the full suite in CI
(no skips, `MIN_TESTS` raised); Android APK and iOS Simulator builds in
CI. Simulator review only with approval and the resource checks.

#### A1 progress (approved 2026-12-09)

- **A1.6 done:** `showStatusMessage` confirms completed actions (added,
  saved, deleted); `showComingSoon` and the unused `PlaceholderView` are
  removed. No placeholder message, empty handler or dead navigation
  remains in `lib/`.
- **A1.1 done:** the Subscriptions screen's filters are All (current
  only), Active, Paused and Ended (shown once there is an ended record);
  Paused now means paused, never ended. Ended rows say "Ended Nov 24,
  2026" and sort by end date. An ended subscription opens read-only
  (no edit, pause or reminders): Ended badge, last price, ended on,
  paying since, the months it counts in and their estimated spending per
  currency (`SubscriptionHistorySummary`, the dashboard's own rules,
  labelled as estimates, never payments). "Remove from history" asks for
  confirmation naming the months, the screens affected and, for
  accounts, the other devices, then calls
  `SubscriptionsNotifier.removeFromHistory` (ended records only; the
  repository's normal delete, so accounts record one delete operation and
  sync it like any deletion). Deleting a current subscription now says
  whether it moved to Ended. No schema, codec, sync protocol or migration
  change. Ended records never count towards the free limit.

- **A1.2 done:** the add and edit forms have "Paying since"
  (`SubscriptionDraft.payingSince`, stored as the existing
  `Subscription.startedOn`; no schema change): today by default for a new
  subscription, any date from 2000 to today, never a future date (a stored
  start after today, from another time zone, is accepted unchanged on
  edit). Earlier months count as **estimated** spending from the billing
  terms (the form says so; Analytics already labels history as estimated);
  no payment or transaction is created. Renewals still come only from the
  billing anchor. Details show "Paying since".

- **A1.7 done (O1):** store products keep the provider's localized price
  string. The yearly plan's per-month equivalent is computed from the
  store's micros (`MembershipPricing`, one rounding) and formatted with
  `CurrencyFormatter.formatLike`, which copies the store string's symbol,
  separators and position: it looks for the store price's digits in some
  locale's number format (device locale first) and swaps in the derived
  amount; the string is never read as a number. "US$ 79,99" now gives
  "US$ 6,67 a month, billed yearly". When the string can't be matched the
  per-month line is omitted (the saving percentage, from micros in one
  currency, stays). Tracked subscriptions keep `CurrencyFormatter.format`
  and integer minor units; membership prices are never converted.

- **A1.8 done:** the welcome screen confirms the suggested display
  currency in place ("Totals in US Dollar (USD) · Change", the existing
  picker and `preferredCurrencyProvider`). No extra step, route or
  account; doing nothing keeps the locale suggestion.

- **A1.4 done:** one vocabulary, `SyncWording` (Saved on this device,
  Waiting to sync, Syncing…, Synced, Sync failed), used by the sync badge
  (`syncPhaseLabel`) and the profile storage line (`ProfileCopy`). Only a
  server-confirmed state says "Synced" or "saved to your account"; a test
  checks every profile state. The local-only build's "On this device
  only" card (no accounts at all) is unchanged.

- **A1.3 done (application states):** audited loading, empty, error,
  offline, sample, guest, missing-record, long-name and large-amount
  states on Home, Subscriptions, details, the forms, Settings, Profile,
  My membership, Plans and Sign in. Defects corrected: a storage failure
  while saving the add or edit form left the button spinning and the
  failure unreported (now "Couldn't save it. Your changes are still
  here. Try again.", input kept); a failed pause, resume or delete on
  details reported nothing (now "Couldn't save that change. Try
  again.", nothing changes); a subscription that no longer exists
  showed a dead end (now "Back to subscriptions"). Regression tests:
  `subscription_failures_test.dart`.

- **A1.5 done (accessibility sweep):** `a1_layout_accessibility_test.dart`
  pumps every Phase 8 and A1 screen above with a long name and large
  amounts on iPhone SE (320 × 568) and 16 Pro Max at 1.0×, 1.35× and
  2.0× text, scrolls each to the end and checks Android and iOS tap
  targets, labelled tappables and text contrast. Defects corrected:
  `textMuted` (#66666E, was 4.35–4.46:1 on the gradient) and
  `dangerStrong` (#B93338, was 4.44:1) now reach at least 4.6:1 on every
  gradient stop; the dashboard category card's title row and the
  Subscriptions count and sort row overflowed at 2.0× on iPhone SE and
  now wrap. Not covered by automated tests (runtime review): focus order
  with VoiceOver and TalkBack, right-to-left layout, and the screens on
  a simulator or device.

- **Launcher icon (investigated, needs a design decision; resolved
  2026-12-10, see "Launcher icons"):** iOS and
  Android still ship Flutter's default icon (`AppIcon.appiconset`,
  `mipmap-*`, unchanged since the project was created). The only approved
  brand asset is `assets/branding/billfern_logo.png`: the "B" mark **and**
  the "Billfern" wordmark on a dark rounded tile with transparent corners.
  It can't be used as is (a wordmark is unreadable at 20–60 px, the tile's
  own corners clash with the platform masks, and Android adaptive icons
  need a separate foreground and background), and `CLAUDE.md` forbids
  cropping, recolouring or generating an icon from it. Needed from the
  user: a symbol-only "B" mark (vector or 1024 px PNG without the
  wordmark, on a solid or transparent background) or explicit approval to
  derive one. With that, the implementation is local: `AppIcon` sizes,
  Android adaptive `mipmap-anydpi-v26` foreground and background, and a
  CI check. This doesn't depend on Apple or Google developer accounts.

### M5a — Premium enforcement behind a disabled flag (approved 2026-12-09; built, disabled)

Builds the gates and the free limit so they can be tested, while every
build behaves exactly as today. Activation (M5b) needs the preconditions
in the enforcement plan above (M4 progress) and a separate approval.

- **Flag:** `BILLFERN_ENFORCE_PRO` (build define, default `false`, ignored
  values treated as `false`), read once by `proEnforcementProvider`.
  Tests override the provider; no remote configuration.
- **Single decision point:** with the flag off, `proFeatureAccessProvider`
  and `subscriptionLimitProvider` keep their decisions available for
  display but every caller treats them as allowed. Callers never read
  the flag themselves; a `GateDecision` (allowed, requiresPro,
  membershipUnverified) comes from one provider.
- **Gates (section 4.2, inactive by default):** `ProGateCard` (the 4.4
  card: "Included with Billfern Pro", one-sentence reason, "See Billfern
  Pro" → `AppRoutes.upgrade`), placed at the 12-month trend pill, the
  yearly summaries card, category drill-down, 90-day upcoming, the
  smart-suggestions list beyond the first, the Insights overview, details,
  scenario sheet and budget editor. "See all insights" opens the paywall
  for Free members only when enforced. `membershipUnverified` shows
  "Couldn't confirm your membership" with retry and never hides data.
- **Free limit:** evaluated inside the serialized `SubscriptionsNotifier`
  write for add, resume and reactivate only, against the latest list; at
  the limit the action returns a typed result and the UI shows the 5.2
  explanation, then the paywall. Never for sync pulls, guest import,
  conflict "keep this device", edits, pauses or deletes. Nothing is
  deleted, hidden or locked.
- **Never gated:** reminders and the notification centre, sync, export,
  erase, sign out, account deletion, every existing record, the
  dashboard's top-insight preview, sample mode.
- **Tests (flag on and off):** the flag off reproduces today's behaviour
  on every gated screen (regression); with the flag on: boundaries (5 and
  6 active; paused and ended not counted), resume at the limit, incoming
  synced records over the limit, guest import over the limit, Pro,
  cached Pro, offline grace, expired, revoked, unknown, identity switches
  mid-action, sample mode, no paywall at launch or from notification taps,
  gate copy wording (banned phrases), accessibility of `ProGateCard`.
- **Acceptance:** CI green with no skips; a test proves no production or
  default build enables enforcement; README and CLAUDE.md say "built,
  disabled".

#### Architecture review (2026-12-09, before M5a)

The code quality standards in `CLAUDE.md` were added first. Findings:

- **Large files** (over 300 lines) in the M5a path, simplified in place:
  `subscription_form_screen.dart` 985 → 664 lines (the six input fields
  moved to `widgets/subscription_form_fields.dart`);
  `subscription_details_screen.dart` 753 → 515 (ended sections to
  `widgets/ended_subscription_sections.dart`, `DetailFactRow` to its own
  file, `EndedCopy` to `ended_copy.dart`); `membership_providers.dart`
  695 → 659 (the access providers moved to `pro_access_providers.dart`).
  `category_breakdown_list.dart` gained a `_MemberRow` widget instead of
  a 40-line inline block.
- **Duplicated access logic avoided:** one gate provider, one `ProGate`
  widget and one limit sheet serve every screen; `FeatureAccess` keeps
  the free trend periods and upcoming windows
  (`forTrendPeriod`, `forUpcomingWindow`); the unused
  `visibleSuggestions`, `trendPeriod` and `upcomingWindow` helpers were
  removed.
- **Recorded for later (not changed, each its own task):**
  - Files over 500 lines: `paywall_screen.dart` (752),
    `notification_scheduler.dart` (668), `membership_providers.dart`
    (`MembershipController` alone is about 425 lines),
    `notification_settings_screen.dart` (591),
    `spending_trend_chart_card.dart` (589),
    `notification_centre_screen.dart` (516), `subscription.dart` (512).
  - The centred-content inset (`max(screenHorizontal, (width -
    contentMaxWidth) / 2)` in a `LayoutBuilder`) is repeated in 11
    screens: a shared `CenteredListView` would remove it.
  - "Couldn't save that change. Try again." is defined in three copy
    classes; one shared constant would do.
  - The back action `context.canPop() ? context.pop() : context.go(…)`
    is repeated in six screens.

#### M5a implementation (2026-12-09)

Built, **disabled**: every build behaves exactly as before.

- **Flag:** `ProEnforcement` (`domain/pro_enforcement.dart`): only
  `BILLFERN_ENFORCE_PRO=true` enables it; any other value or none keeps
  it off. `proEnforcementProvider` reads it once; tests override it. A
  test checks that the default build is off and that no workflow,
  example config, xcconfig or Gradle file sets the define.
- **Decision point:** `proGateProvider(feature)` (allowed while the flag
  is off, else the existing `FeatureAccess` decision) for screens, and
  `subscriptionLimitGuardProvider` for actions. Nothing else reads the
  flag. The `GateDecision` of the proposal is the existing
  `AccessDecision` (allowed, `requiresPro`, `membershipUnverified`), so
  no second type was added.
- **Gates:** `ProGate` / `ProGateCard` (section 4.4 card; unverified shows
  a retry and never hides data) at the 12-month trend figures (the pills
  stay), the Yearly group of the summaries card, category drill-down,
  the 90-day window, smart suggestions beyond the first, and the
  scenario sheet. `ProGatedPage` gates the Insights overview, insight
  details and the budget editor routes (review marks live on the details
  screen, so they are covered by its gate). "See all insights" (dashboard
  and Analytics) opens the plans for Free members only (`openProArea`);
  with an unconfirmed membership it opens the page, whose card offers the
  retry. The dashboard's top-insight preview stays free. The summaries
  card's "Average · <period>" follows the selected period's gate (fixed
  in A2: it showed the 12-month average to Free members).
- **Free limit:** `SubscriptionsNotifier.add` and `resume` run one at a
  time and check the limit against the repository's latest list; a
  refusal returns the `LimitDecision` and saves nothing. The add flow is
  checked before the form opens (`canAddSubscription`) and again on save;
  refusals show `showSubscriptionLimitSheet` (the 5.2 explanation, then
  "See Billfern Pro", or a retry while unverified). Adding from sample
  mode counts the personal data it is saved to. Edits, pauses, deletes,
  sync pulls, guest import and conflict resolution never pass through the
  check (they don't call `add` or `resume`), so nothing is deleted,
  hidden or locked.
- **Tests:** `pro_enforcement_test.dart` (flag parsing and the build
  configuration scan; flag off: every gate open and adds and resumes
  above five allowed; flag on: every membership state including cached
  Pro, offline grace, expired, revoked, guest and unknown; sample mode;
  5 and 6 active; paused and ended not counted; resume at the limit;
  records arriving by repository writes over the limit; two concurrent
  adds; identity switches) and `pro_gates_ui_test.dart` (flag off
  regression on Analytics and Insights; flag on: each gate, the plans
  from "See all insights" and "See Billfern Pro", the Insights pages,
  Pro, unverified retry, sample mode, the limit sheet on add and resume,
  no plans at launch, never-gated screens, wording, `ProGateCard`
  accessibility).
- **Not done (M5b):** turning the flag on in any build, the M5b
  preconditions above, and a device review of the gates.

### A2 — Codebase maintainability and final polish (approved 2026-12-10)

A focused maintainability pass before release preparation: no new
features, no visual redesign, no monetization change, enforcement still
off. Behaviour-preserving refactors and defect fixes are separate
commits.

#### Large-file review

| File | Before → after | Decision |
|---|---|---|
| `paywall_screen.dart` | 752 → 369 | Split: plan choices (`PaywallPlans`, with `MembershipOfferFormat`) to `widgets/paywall_plans.dart`, the comparison table (`PlanComparison`) to `widgets/plan_comparison.dart`; purchase and restore share one completion path; the actions and legal links are small private widgets |
| `membership_providers.dart` | 659 → 633 | Kept whole (one controller, its state and providers). Purchase and restore share their guard (`_cannotStart`) and failure handling (`_failed`, `_failureOf`); the unused `offers()` was removed (its tests now cover `loadOffers`). Generation checks, the queue and the order of re-evaluation are unchanged |
| `notification_centre_screen.dart` | 516 → 429 | `NotificationCentreCopy` moved to `notification_centre_copy.dart`, like the feature's other copy files |
| `notification_settings_screen.dart` | 591 → 569 | Kept: a screen of small private section widgets; only the shared section label and back action changed |
| `notification_scheduler.dart` | 668 | **Unchanged.** `_reconcile` is one linear, spec-numbered sequence (8.6) with a generation check before every platform call; splitting it would scatter those guards. Safety-critical |
| `subscription.dart` | 512 | **Unchanged.** One entity with its history rules (pauses, revisions, ended) plus `copyWith` and equality; every history calculation depends on it |
| `spending_trend_chart_card.dart` | 589 | **Unchanged.** One card with focused private parts and no business logic; the dashboard's compact chart differs in interaction, and sharing it would need a heavily configured widget |
| `subscription_form_screen.dart` | 664 | **Unchanged** beyond shared helpers: the fields were extracted in M5a; the build reads top to bottom like the screen |
| `subscription_details_screen.dart` | 515 | **Unchanged** beyond shared helpers (split in M5a) |

#### Consolidated duplicates

- `ContentInsetBuilder` (`shared/widgets/content_inset_builder.dart`)
  replaces the centred-content inset copied into 11 screens (12 with the
  paywall, which used a different `ConstrainedBox` layout; on wide
  screens its content is now the same width as every other screen's).
- `BuildContext.popOrGo(fallback)` (`core/router/back_navigation.dart`)
  replaces 18 copies of `canPop() ? pop() : go(…)`.
- `showStatusMessage` serves the hand-written snackbars (profile,
  paywall, reminders, tap routing, insight details, account deletion);
  `StatusCopy.saveFailed` is the one "Couldn't save that change. Try
  again." (the feature copy names alias it). Settings' export and My
  membership capture the messenger before an `await` and stay as they are.
- `SectionLabel` (`shared/widgets/section_label.dart`) replaces two
  identical private labels and `SettingsSectionLabel`; Settings labels now
  use `textMutedOnGradient` like the notification screens (slightly
  darker, never lower contrast).
- `Plural.noun` / `Plural.count` (`core/utils/plural.dart`) replace 18
  plural ternaries.

#### Membership and premium access review

The single decision point is unchanged (`proGateProvider`,
`subscriptionLimitGuardProvider`; nothing else reads the flag). Reviewed:
the controller's generation and active-store checks on every answer,
purchase and restore; the policy's freshness, offline grace and clock
high-water mark; the RevenueCat App User ID and epoch checks; the
per-identity cache; and the limit guard inside the serialized add and
resume. No defect found beyond the one below.

- **12-month average (spec 4.2):** the 12-month trend period is Pro, and
  the summaries card's "Average · 12 months" is computed from it, so it
  belongs to that period. With enforcement on it now shows "—" with the
  gate's title ("Included with Billfern Pro", or "Couldn't confirm your
  membership"), decided by `proGateProvider`; the trend card above keeps
  the full gate card and its action. 3- and 6-month averages stay free.
  No effect while the flag is off.

#### Completeness audit

- Removed: `activeSubscriptionsProvider` and
  `popularCatalogItemsProvider` (no readers),
  `SmartSuggestionEngine.overlapCategories`,
  `ReminderCopy.lockScreenTitle` (Android shows its own redacted text),
  unused colour and size tokens (`navInactive`, `chartHighlight`,
  `chartMuted`, `iconTints`, `peachSoft`, `skySoft`, `legendBarHeight`,
  `detailLogo`), and the template's unused `cupertino_icons` dependency.
  Token scale steps (`xxxl`, `xsAll`, `xxlAll`) stay as part of their
  scales.
- No empty callbacks, placeholder copy, "coming soon" rows, TODOs or
  manual currency formatting were found; percentages in spoken labels use
  one decimal by design.
- Recorded, not changed: `AnalyticsCopy.suggestionTitle` and
  `suggestionMessage` are no longer shown in the app (insights replaced
  them) but are woven into the Phase 4 engine tests; removing them means
  rewriting those tests. Erasing this device or deleting the account
  shows no message if the local file itself can't be removed (store
  errors propagate by design); a message would need a failing-store test
  fixture. Both resolved in the final correctness task below.

#### Tests

New: `test/shared/widgets/layout_and_status_test.dart` (inset on phones
and wide screens, `popOrGo` back and fallback, status message
replacement), `test/core/utils/plural_test.dart`, and the summaries
average group in `pro_gates_ui_test.dart` (Free 12 months hidden, 6
months free, unverified wording, flag off, Pro). `MIN_TESTS` is 1430.

### Final correctness task (approved 2026-12-10)

**Defect corrected: local erasure and account deletion failures.**
Before: `LocalStoreController.destroy` closed the active store and then
deleted its file; if the deletion threw, the closed store stayed active.
After a server-confirmed account deletion that meant the screen was
signed out while the deleted account's cached subscriptions could still
be on screen, and the error escaped with no message. Erasing this device
showed no message at all, success or failure.

Now:
- `destroy` never throws and returns whether the erasure is confirmed.
  The active store is always replaced by a fresh guest store, or by none
  (empty, session-only) if even that can't be opened; the erased
  identity's in-memory data is never left active.
- `eraseThisDevice` returns `true` only when confirmed, and reopens the
  same identity either way (an account stays signed in to its own data,
  never the guest's), so trying again is safe. Notification cleanup still
  runs first through `changeIdentity`.
- `deleteAccount` throws `AuthFailure` only when the server didn't delete
  (nothing changes). After a server deletion it is always signed out and
  returns `AccountDeletion.complete` or `localDataPending`. A file that
  couldn't be erased is recorded in `PendingErasures` (device-level key
  `pending_local_erasures`, account ids only) and erased by `main` on the
  next launch, before the initial store opens (never the identity being
  opened). It stays unreachable meanwhile: nobody can sign in to a
  deleted account and guests only open the guest file. Its notifications
  and membership cache are inside that file and were already isolated.
- Messages (`ErasureCopy`, through `showStatusMessage`): "Data on this
  device erased.", "Couldn't confirm that the data on this device was
  erased. Try again, …", "Your account was deleted.", and for the partial
  case "Your account was deleted. Billfern couldn't remove its data from
  this device yet and will try again the next time it opens. That data
  stays hidden until then." A server failure keeps "Account not deleted.
  <reason>".
- Hosted deletion (the `delete-account` Edge Function) is unchanged.

Tests: `test/features/account/local_erasure_test.dart` (confirmed erase;
refused guest erase with retry; refused account erase stays on the
account; no store reopenable; complete deletion; server deleted but file
remains, then the launch retry; refused server deletion; retry keeps
failures and the identity being opened; malformed entries) and two
widget tests in `account_ui_test.dart` (erase messages, partial
deletion message), over the `FlakyOpener` fixture
(`test/helpers/flaky_opener.dart`).

**Housekeeping.** `AnalyticsCopy.suggestionTitle` and
`suggestionMessage` were removed: since Phase 6A A4 the app shows
suggestions only through `InsightCopy`, which has its own wording,
group-noun, duplicate and banned-phrase tests; no later phase plans the
old wording. The engine tests now assert the facts instead (overlap
group and category); the old banned-wording test, which only covered the
removed text, was dropped.

### Final application review checklist (prepared 2026-12-10)

One list for the final visual and runtime review. It points to the
existing detailed checklists instead of repeating them: **N6** = Phase 7
spec 18.3 (S1–S12 simulator, D1–D5 iPhone, A1–A8 Android), **T** = the M4
Test Store checklist (T1–T18), **MR** = the M4 "Manual review checklist"
above, **A1.x** = A1 progress. Record each check as passed, failed (what
happened) or not performed, with date, device and OS; never mark one
passed without seeing it.

**Setup.** Billfern Simulator only after approval and the resource
checks; light mode; text 1.0×, 1.35× and the largest accessibility size;
iPhone SE and iPhone 16 Pro Max sizes. Use only a guest or
`billfern-test-` accounts, never the personal account, for anything
destructive.

**O = offline:** a debug build with no backend, purchase or network
needed (guest, sample data, airplane mode). **X = external:** needs the
Supabase development project, the RevenueCat Test Store, Apple or Google
sandboxes, dedicated test accounts (blocked until test-account email
delivery works, see "Test-account email delivery") or a physical device.

| Area | O: offline checks | X: external checks |
|---|---|---|
| Onboarding | Welcome screen, "Get started" and "Explore with sample data", currency line and picker (A1.8), no welcome after completion | Sign in or create an account from the welcome screen |
| Home | Greeting with and without a name, total and yearly figure, stat chips, renewals, categories donut, insight preview, trend, recently added, bell dot, "+"; empty state | Same figures on two devices of one account |
| Subscriptions | Add from catalog and custom, Paying since (A1.2), validation, amount preview, edit (price change adds history), pause and resume, delete: ended (history kept) or removed, Ended filter, read-only ended details, Remove from history (A1.1), search, filters, sort | Edits, pauses and deletes sync; conflict card choices |
| Analytics | 3, 6 and 12 months, selected month stepping, summaries (average shown on every free period), categories drill-down, upcoming 7, 30, 90 days, suggestions, insufficient-history and empty states, conversion notes | — |
| Smart Insights | Overview, top 5, patterns, renewals, budget editor (save, remove, validation, currency), detail, dismiss and restore, review mark, scenario sheet, empty and sample states (Phase 6 spec 31 items) | — |
| Notifications | Settings screen states, explanation sheet "Not now", centre (off, on, empty, list), per-subscription sheet and form row, no prompt before "Continue" (N6 S1, S2, S10) | Delivery, taps, lock screen, blocked state, account switch, reboot, Doze, time zone (N6 S3–S9, S11, S12, D1–D5, A1–A8) |
| Settings | Every section, hidden unconfigured rows, version row, currency, export share sheet, feedback sheet, Erase data on this device (success message; data gone) (MR) | Support links once configured; erase as an account (data downloads again) |
| Profile | Name save, cancel, remove, unsaved-change guard, limits, emoji (MR) | Name sync across devices; email change (development flag only) |
| Membership and plans | Guest My membership and plans (sign-in needed, no prices without a provider), development preview states (`BILLFERN_PURCHASE_PREVIEW`) | T1–T18; deletion sheet Pro notice; restore; Apple and Google sandboxes (not started) |
| Accounts and deletion | — | Sign in with a code, guest data consent (merge, keep local), sign out (unsynced warning), session expiry notice, delete account ("Your account was deleted."; signed out; guest data back) |
| Guest and sample modes | Sample banner and Exit, adding from sample switches to personal data, sample never persisted, guest data survives restarts | Sample data never uploaded after sign-in |
| Offline | Airplane mode: everything local works, sync status says offline, plans show no prices with retry, no crash | Reconnect sends pending changes (Retry sync); cached Pro and offline grace (T15) |
| Accessibility | Tap targets, contrast, headers, reading order, money read as plain amounts, external rows announced (A1.5 automated; visual check here) | VoiceOver on a physical iPhone, TalkBack on Android (N6 D2, A7; M4 criterion 8) |
| Launcher icon | — | iOS home screen, Spotlight, Settings; Android masks, themed icon (see "Launcher icons") |
| Layouts | No clipping or overflow at the sizes and text scales above, on every screen; wide screens centred | Physical small and large phones |
| Loading, empty, error | Empty Home, list, Analytics, Insights and centre; catalog loading; failed save message; plans unavailable with retry; erase failure and partial deletion messages are covered by tests only (can't be forced on a device) | Sync failures and retry; purchase failures (T6, T8) |

Release blockers stay as listed in section 19 and the M4 checkpoint:
nothing above is passed yet.

### Launcher icons (approved 2026-12-10)

Supplied: `assets/branding/billfern_app_icon.png` (the B symbol on the
dark tile) and `assets/branding/billfern_icon_foreground.png` (the symbol,
transparent); `billfern_logo.png` unchanged.

**Asset check before generating.**

| Check | Result |
|---|---|
| Size and resolution | Both 1254 × 1254 PNG, no DPI metadata (not needed) |
| Transparency | App icon fully opaque (RGB); foreground RGBA with a clean transparent surround |
| Background | App icon: tile about `#07031A`, close to the approved `#08061A`, but with **pre-rounded corners on a pure black (`#000000`) border** (tile 126–1125 × 136–1122 px), so it is not full-bleed and can't be used directly on either platform |
| Symbol proportions | Foreground symbol 698 × 716 px; in the app icon the symbol is 59% of the tile's width |
| Alignment | Foreground symbol 27 px (2.2%) below centre; centred in the generated icons (translation only) |
| Edges | Semi-transparent edge pixels were matted against white (mean luminance 190); not visible in a composite check, but replaced with the nearest opaque colour so no light rim can appear on the dark background; about 1,600 near-invisible stray pixels (alpha ≤ 2) cleared |
| Small sizes | Previewed at 20, 29, 40, 60 px and Android 24–48 px under circle, squircle, rounded-square and teardrop masks: the two-colour B stays recognisable |

**Approach.** `tool/branding/build_launcher_icons.py` (Pillow, run
locally; no Dart dependency) composes the symbol on `#08061A` and writes
every platform file. No shape or colour of the symbol changes.

- **iOS:** all 19 `AppIcon.appiconset` entries (15 files, 20 px to the
  1024 × 1024 App Store icon), opaque RGB, full-bleed, symbol at 59% of
  the width like the supplied app icon. `Contents.json` unchanged.
- **Android:** `mipmap-anydpi-v26/ic_launcher.xml` and
  `ic_launcher_round.xml` (background `@color/ic_launcher_background` =
  `#08061A` in `values/ic_launcher_background.xml`, foreground, monochrome);
  per density (mdpi to xxxhdpi) `ic_launcher_foreground.png` and
  `ic_launcher_monochrome.png` (108 dp; the symbol's farthest point within
  a 64 dp circle, inside the guaranteed 66 dp), and legacy
  `ic_launcher.png` (square) and `ic_launcher_round.png` (round) built from
  the adaptive icon's visible 72 dp. The manifest adds
  `android:roundIcon`. The default Flutter PNGs were replaced in place;
  nothing else was obsolete.
- `pubspec.yaml` bundles only `billfern_logo.png`, so the 1.4 MB of icon
  sources never ship in the app.
- Launch screens are unchanged (still the default blank screens).

**Validation.** `test/platform/launcher_icons_test.dart` (every iOS size
and no alpha; Android sizes, transparency of the layers, adaptive XML,
colour and manifest). The iOS CI job checks `CFBundleIconName` =
`AppIcon` and `Assets.car`; the Android job checks the merged manifest's
`roundIcon` and that the adaptive, round, foreground and monochrome files
are in the APK.

**Remaining visual verification (device or simulator, needs approval):**
iOS home screen, Spotlight, Settings and App Library sizes; Android
launchers with different masks, the themed icon on Android 13+ and the
legacy icon on Android 7.x if supported; light and dark wallpapers.

### Sync retry disposal fix (2026-12-10, `954c863`)

A separate correctness change, found by CI run 48578017545 (one failure
"after test completion" in `account_test.dart`, Retry sync after
reconnecting). `SyncController._sync` publishes the new status, then
`_scheduleRetry` awaits the outbox (`engine.store.pending()`) and reads
`clockProvider`. If the controller was disposed in that gap (sign-out, an
identity switch, account deletion, or a test container being disposed),
`ref.read` threw "Ref used after dispose", and a retry timer could be
created for a controller that no longer exists. `_scheduleRetry` now
returns when `ref.mounted` is false or the engine was replaced, so no
timer outlives its controller. Behaviour is otherwise unchanged.

**Regression test** (`account_test.dart`, "a sync whose controller is
disposed while it schedules a retry ends quietly"): an offline sync whose
container is disposed from the status listener at the moment the offline
status is published, which always lands before the retry reads the
clock. No timing, delays or new infrastructure. Verified both ways
locally: without the fix it fails with the CI error; with it, it passes.

### Final visual review plan (approved 2026-12-10; deferred)

The walkthrough for the "Final application review checklist" above. It
is **deferred until resources allow**: nothing has been built or run.

**Preconditions (all required):** memory pressure normal, at least
15 GiB free, and the user's explicit approval of the build. Checks on
2026-12-10: about 10 GiB free, pressure at warning (level 2), swap 12.5
of 13.3 GB; later reported by the user: 14 GiB free, swap 7.65 GiB,
pressure still level 2. Not met. Simulator devices (Billfern, Wishlishly,
HERE Recording and the others), their data, `build/` and Xcode
DerivedData are preserved; nothing is deleted to make room. The leftover
monitoring loop from an earlier session (PID 23169, with its `tail` and
filter) was verified and stopped with approval; no other process was
touched.

**Build conditions (when approved).** One incremental debug build on the
existing Billfern Simulator, app data preserved, `BILLFERN_ENFORCE_PRO`
unset (off), guest and sample data, no purchases, no sign-in, no external
services; real simulator screenshots; the user taps, one screen at a time
(no coordinate-based automated taps). Findings are collected first; only
confirmed defects or significant usability problems are fixed, and the
existing design is kept.

**Rubric for every screen.** Visual consistency (tokens, cards, radii,
shadows, icons, no default Material look); layout and alignment (centred
content, edges, nothing clipped); typography (Manrope scale, no fake
weights); spacing (4-pt scale, even gaps, room above the floating nav);
navigation (back and fallback, tab reset, sheets); loading, empty and
error states; functional interactions; accessibility (48 px targets,
contrast, labels, headers, large text).

| # | Screen | Specific checks (possible on the Simulator) |
|---|---|---|
| 1 | Launcher icon and onboarding | Home-screen and Spotlight icon (corners, centring, dark background); welcome logo, "Get started", "Explore with sample data", currency line and picker; no welcome after completion |
| 2 | Home | Header (wordmark, "+", bell dot, avatar), greeting, total and yearly figure, stat chips, renewal cards, category donut and legend, insight preview, trend chart, recently added; empty state; sample banner |
| 3 | Subscriptions list | Search, filters (All, Active, Paused, Ended), sort, logos and initials, original-currency prices, converted hints, empty and no-results states |
| 4 | Add and edit forms | Catalog search, popular grid, categories, custom entry; amount preview, currency, cycle, renewal and Paying since pickers, Reminders row; validation; keyboard never hides fields; unsaved edits on back |
| 5 | Details, paused, ended | Figures and history, pause and resume, Reminders row, delete confirmation (ended vs removed), Ended filter, read-only ended view, Remove from history |
| 6 | Analytics | Currency selector, period pills, month stepping, chart tooltip and marker, summaries average, categories drill-down, upcoming 7, 30, 90 days, suggestions; insufficient-history and empty states |
| 7 | Smart Insights | Overview, text priority labels, patterns, renewals, budget card and editor, insight detail (dismiss, restore, review), savings scenario sheet and its warnings |
| 8 | Notifications | Bell to centre (off, on, empty, list), purpose card, settings controls, time sheet, preview; "Not now" never shows the system prompt; the permission prompt after "Continue"; scheduled list |
| 9 | Settings and profile | Every row, no "Coming soon", hidden unconfigured rows, version row, currency screen, export and feedback sheets, erase confirmation and outcome message; profile name save, cancel, remove, unsaved-change guard |
| 10 | Membership and plans | Guest My membership (sign-in needed), usage meter, plans without a provider (no prices, explanation, no purchase), comparison; no trial or urgency wording |
| 11 | Guest, sample, offline | Sample banner and Exit, adding from sample switches to personal data, guest data after a restart; offline: local actions work, offline wording, plans unavailable with retry |
| 12 | Accessibility and small screens | Smallest available iPhone size, text at 1.35× and the largest size, Accessibility Inspector for labels and targets |

**Blocked, and why.**

| Blocked by | Checks |
|---|---|
| Email configuration (Resend delivers only to the owner's address without a verified sending domain) | Sign-in and account creation with `billfern-test-` accounts, guest data consent, sync and conflicts on two accounts, account deletion outcome on a real account, profile sync, email change; Test Store cases needing accounts (T2–T16) |
| Store credentials and developer accounts | Apple sandbox and Google license testing (T17, T18), production prices, restore and ownership across store accounts |
| Resources (memory, storage) | Every Simulator check above until the preconditions are met; Android emulator (one platform at a time) |
| Simulator limits (needs a device) | VoiceOver and TalkBack, real lock-screen previews, time-zone changes, reboot and Doze delivery (Phase 7 18.3 D1–D5, A1–A8), Android launcher masks and themed icon |
| Time (not forceable on demand) | Notification delivery at a chosen time is possible on the Simulator (Phase 7 S4–S7) but needs waiting; membership expiry and offline grace (T10, T15) |

All M4, notification, security and production release blockers stay as
listed in section 19 and the M4 checkpoint.

### M5b — Activation and commercial release hardening

M5's original scope (below) plus turning the flag on, after M4's runtime
validation and the enforcement preconditions.

### M5 — Commercial release hardening

- Full regression, secret scan, logging audit, privacy review (App
  Privacy, Data safety), accessibility validation (VoiceOver, TalkBack),
  store compliance (auto-renewal disclosure, restore, deletion), legal
  documents published, support readiness, production configuration
  review, release notes. No open release blocker (section 19).

## 18. Git and Integration Strategy

Steps 2 and 4 are done: PR #4 was merged on 2026-12-05 under the
development-only exception (Phase 7 spec 1.2; merge commit `d12a0a4`),
tagged `phase-7-baseline`, and `feat/monetization` was created from it.

1. Finish Phase 7 on `feat/renewal-notifications`: N6 automated work
   (done), then the manual runtime checklist (Phase 7 spec 18.3).
2. Merge PR #4 into `main` only with the user's explicit approval — after
   the runtime checks, or under an explicit, documented development-only
   exception (as Phase 6A). Merge commit (keeps the reviewed history);
   tag `phase-7-baseline` on the merge.
3. This specification travels with PR #4 (documentation only).
4. Create `feat/monetization` from the updated `main`. M1–M5 happen there,
   one milestone per approval, with their own PR.
5. Fixes to notifications found later go to a `fix/…` branch from `main`,
   never into `feat/monetization`.

## 19. Release Blockers

Billfern isn't production-ready while any remains:

- Phase 7 native runtime notification validation (V4–V19).
- Phase 6A manual Smart Insights review.
- Phase 5 hosted backend and device validation; production Supabase
  approval.
- Production exchange-rate source (mock rates are development-only).
- Launcher icon visual check on devices (implemented 2026-12-10, see
  "Launcher icons"; not yet seen on a home screen).
- Privacy policy, terms of service, support channel, store listings.
- Apple and Google developer accounts, agreements, tax and banking.
- RevenueCat production configuration and purchase lifecycle validation
  (M4).
- ~~RevenueCat development project, Test Store, entitlement and
  offering~~ (done 2026-12-07). The **production restore policy** is
  undecided (the development project applies "Keep with original App User
  ID" to sandbox only, M4); App Store Connect and Play Console products;
  store public SDK keys.
- The charged-without-access question (S14) answered in Apple sandbox
  and Google license testing.
- A verified sending domain for auth email (Resend without one delivers
  only to the account owner's address: no test accounts, no production
  sign-in emails); plan in section 17, "Test-account email delivery".
- M4 runtime validation deferred at the checkpoint (section 17): T1–T16,
  accounts A and B, freshness and expiry at runtime, U4 and U5 read
  against RevenueCat's history.
- The two hosted Supabase settings for email change (secure email
  change on, code template) and a custom SMTP provider; email change
  stays hidden until then.
- Apple review risk of requiring an account before purchase (5.1.1(v));
  fallback decision if App Review objects.
- RevenueCat customer data on account deletion (backend change proposed,
  not approved).
- M3 screens (paywall sign-in flow, profile sync states, email change)
  reviewed on a simulator and devices.
- Enforcement of gates and the free limit (not implemented; separate
  approval).
- ~~The mock dashboard profile (6.1) replaced by real data (M2).~~
  Done in M2 (the greeting and avatar use the identity's own profile).
- M2 screens reviewed on a simulator and devices (layout, VoiceOver,
  TalkBack, share sheet, mail hand-off, external links).

## 20. Sources (checked 2026-12-04; re-verified 2026-12-06 for M3)

- purchases_flutter: <https://pub.dev/packages/purchases_flutter>
- RevenueCat Flutter installation:
  <https://www.revenuecat.com/docs/getting-started/installation/flutter>
- RevenueCat, Identifying Customers:
  <https://www.revenuecat.com/docs/customers/identifying-customers>
- RevenueCat, Restore Behavior:
  <https://www.revenuecat.com/docs/projects/restore-behavior>
- Google Play Billing deprecation FAQ:
  <https://developer.android.com/google/play/billing/deprecation-faq>
- RevenueCat, Play Billing 8 migration:
  <https://revenuecat.com/blog/engineering/play-billing-8-migration/>
- Supabase Auth `updateUser` and email change (to re-verify at M3):
  <https://supabase.com/docs/reference/dart/auth-updateuser>
- RevenueCat documentation, "Test Store" and "Restoring Purchases"
  pages: <https://www.revenuecat.com/docs>
- App Review Guidelines 3.1 and 5.1.1:
  <https://developer.apple.com/app-store/review/guidelines/>
