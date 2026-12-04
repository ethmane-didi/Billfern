# Billfern — Phase 8: Billfern Pro and Monetization

## 1. Status and Approval Gates

**Status: M0 draft (2026-12-04), awaiting review. Nothing in this document
is implemented.** No payment SDK, product, entitlement check, paywall or
feature restriction exists in the app. This specification does not by
itself authorize implementation: every milestone (section 14) needs the
user's explicit approval, and M1 can't start until the Phase 7 integration
strategy is approved (Phase 7 is on `feat/renewal-notifications`, PR #4,
not merged).

Before implementation:

- Read `CLAUDE.md`, `README.md`, this document and the Phase 5, 6 and 7
  specifications completely.
- Work happens on a branch the user approves (proposed
  `feat/monetization`, created from `main` after Phase 7 is merged). No
  monetization code goes into the notification branch.
- Re-verify every external fact in section 15 on the day M3 starts: store
  rules, SDK versions and deadlines change often.

Research for this draft was done on 2026-12-04 against pub.dev, the
RevenueCat documentation and Google's Play Billing deprecation pages
(section 15).

## 2. Business Model

Billfern uses a **freemium subscription** model with one paid tier,
**Billfern Pro**, sold as an auto-renewing subscription through the Apple
App Store and Google Play.

| Plan | Proposed launch price | Billing |
|---|---|---|
| Billfern Free | €0 | — |
| Billfern Pro Monthly | €2.99 / month | Auto-renewing, monthly |
| Billfern Pro Yearly | €19.99 / year | Auto-renewing, yearly |

- These are **proposed** prices. They are configured in App Store Connect
  and the Google Play Console (with each store's local price tiers), never
  in the app. The app only ever displays the localized price string and
  period the store returns through the SDK.
- With the proposed prices the yearly plan costs 44% less than twelve
  monthly payments (€19.99 vs €35.88). The paywall computes this from the
  store prices of the products actually offered (section 9.3); it is never
  a hard-coded "save 44%".
- Introductory offers and free trials are **not** proposed for launch.
  They can be added later through store configuration plus a spec update
  (trial eligibility differs per store and must be read from the SDK).
- Family Sharing (Apple) is off at launch; revisit after launch.

## 3. Feature Allocation

### 3.1 Proposed allocation

| Feature | Free | Pro |
|---|---|---|
| Track subscriptions | Up to 5 current subscriptions | Unlimited |
| Dashboard, spending overview, renewals, categories | ✓ | ✓ |
| Basic analytics (overview, 6-month trend, categories, upcoming payments) | ✓ | ✓ |
| Advanced analytics (12-month and all-time trends, yearly summaries, period comparisons) | — | ✓ |
| Renewal reminders, notification centre, per-subscription reminders | ✓ (always free) | ✓ |
| Service catalogue and logos | ✓ | ✓ |
| Offline use, multiple currencies | ✓ | ✓ |
| Smart Insights: dashboard top-insight preview | ✓ | ✓ |
| Smart Insights: full Insights screen, details, review marks | — | ✓ |
| Savings scenarios | — | ✓ |
| Advanced budget (monthly budget with status levels) | — | ✓ |
| Optional account, cloud backup and sync | See 3.2 | ✓ |
| Data export, erase, account deletion | ✓ (always free) | ✓ |

AI features (Phase 6B) are **not** part of this allocation and must not be
advertised: nothing AI-powered ships today. The paywall and store listing
describe only implemented features (section 9.4).

### 3.2 Conflicts with existing specifications, and recommendations

| # | Conflict | Recommendation |
|---|---|---|
| C1 | Phase 7 (section 2 and the definition of done) makes renewal reminders, their preferences and per-subscription reminders a **core free feature**; the notification centre was added as free in N5 | Keep all of them free, as proposed. M1 adds a test that no reminder path consults the entitlement |
| C2 | Phase 5 accounts and sync are implemented as free, and users may already have synced data when Phase 8 ships. Gating sync could strand data in the cloud or on one device | **Recommended:** keep sign-in, backup and sync free at launch and decide later with real usage data. **If sync becomes Pro:** existing accounts keep full sync (grandfathered), every user keeps sign-in, restore of their own cloud data, export and account deletion, and an expired Pro never deletes cloud or local data (section 4) |
| C3 | Phase 6A Smart Insights are implemented and shown in Analytics and on the dashboard | Keep the dashboard's top-insight preview free (it is the best advertisement for Pro), gate the full Insights screen, details and scenarios. Analytics' Phase 4 smart suggestions section stays free (it existed before 6A) |
| C4 | The 5-subscription limit vs offline-first data that already exists | Existing records are never hidden or deleted (section 4.1). The limit only blocks **adding** a new current subscription |
| C5 | Sample data shows 14 subscriptions and every feature | Sample mode is a demo: it shows Pro features with a "Sample data" banner and never counts toward the limit; nothing it shows is a purchase |
| C6 | "Basic" vs "advanced" analytics isn't defined in Phase 4 | Use the split in 3.1 (6-month trend free, longer periods Pro). Confirm before M1, because it changes the Analytics screen |

**Decision needed from the user before M1:** C2 (sync), C3 (insights
split) and C6 (analytics split).

### 3.3 Counting rule for the free limit

- The limit counts **current** subscriptions of the active identity
  (active and paused); ended (archived) subscriptions, sample data and
  history don't count.
- At the limit, "Add subscription" opens the paywall; it never fails
  silently. Editing, pausing, resuming and deleting are always allowed.

## 4. Data Ownership (never lose access to records)

Users never lose access to their financial records because Pro ended.

### 4.1 Rules

- **Never delete, hide or lock** subscriptions, history, budgets, review
  marks or reminder settings when Pro ends.
- Existing records stay visible and editable; deleting, exporting and
  erasing are always allowed.
- Only **creating** new items beyond the free limit, and **opening**
  Pro-only screens, depend on the entitlement.
- Pro-only state (a budget, insight review marks) is kept while Pro is
  inactive and comes back unchanged after renewing.

### 4.2 Situations

| Situation | Behaviour |
|---|---|
| Free user above the limit (existing data, or after expiry) | Sees and edits everything; adding a current subscription opens the paywall with "You have N subscriptions; Free includes 5. Everything you track stays." |
| Pro expires (not renewed) | Entitlement inactive after the store's expiry (and any grace period). Pro screens show a calm "Billfern Pro has ended" state with Renew and Restore. No data changes |
| Cancelled (auto-renew off) | Pro stays active until the period ends; Settings shows "Ends on <date>" |
| Refunded | The store revokes the purchase; the entitlement becomes inactive at the next refresh. Same as expiry; nothing is deleted |
| Billing failure | Store grace period (if enabled in the store and RevenueCat) keeps Pro active; Settings shows "There's a problem with your payment" with Manage subscription. After the grace period: as expiry |
| Offline | The SDK's cached CustomerInfo decides (section 7.6). Data is always available offline; only Pro screens depend on the cache |
| Account transitions (sign-in, sign-out, deletion) | Section 7.5. Each identity's Pro state is its own; one identity's purchase is never shown as another's |
| Account deletion | Deletes Billfern data only. It does **not** cancel a store subscription: the app says so and links to Manage subscription before deletion |
| Restore purchases | Section 7.4 |
| Existing cloud data | Never deleted or blocked by entitlement changes; see C2 |

## 5. Entitlement Model

- One entitlement: **`pro`** (RevenueCat entitlement identifier).
- `ProStatus` (pure Dart, M1): `unknown` (not loaded yet), `free`,
  `active(expiresAt?, willRenew, period, store, isGracePeriod)`,
  `expired(expiredAt)`. Built from RevenueCat `CustomerInfo` by an adapter;
  widgets never read SDK types.
- `FeatureAccess` (pure, M1): one function per gate, for example
  `canAddSubscription(currentCount, status)`, `canOpenInsights(status)`,
  each returning `allowed` or `requiresPro(reason)`. All gates live in
  one file and are unit-tested. `unknown` is treated generously for
  existing data and strictly only for new Pro-only actions.
- `EntitlementRepository` interface with `NoEntitlementRepository` (always
  free; the default in tests and until M3) and the RevenueCat
  implementation (M3).
- A development-only override (`--dart-define=BILLFERN_PRO_OVERRIDE=…`,
  ignored in release builds) lets M1 and M2 be built and tested without
  billing.

## 6. Product, Offering and Identifier Plan

| Item | Identifier (proposed) |
|---|---|
| Entitlement | `pro` |
| Offering (default) | `default` |
| Packages | `$rc_monthly`, `$rc_annual` (RevenueCat standard package types) |
| Apple subscription group | `Billfern Pro` |
| Apple product ids | `com.billfern.app.pro.monthly`, `com.billfern.app.pro.yearly` |
| Google subscription | `billfern_pro` with base plans `monthly` (P1M) and `yearly` (P1Y), auto-renewing |

- Prices live only in the stores; the offering decides which packages the
  paywall shows, so plans can change without an app release.
- The paywall is Billfern's own UI (section 9) built from the offering's
  packages. RevenueCat's hosted paywall UI is not used.

## 7. Payment Architecture

### 7.1 Provider recommendation

**RevenueCat with native App Store and Google Play billing** is
recommended:

- one SDK for StoreKit 2 and Play Billing, with receipt validation on
  RevenueCat's servers (no Billfern server code for verification)
- entitlements, grace periods, refunds and cancellations handled
  consistently across platforms
- server-to-server store notifications handled by RevenueCat
- free tier up to a revenue threshold (verify current pricing before M3)

Alternatives considered: `in_app_purchase` (official plugin; would need our
own server-side receipt validation, entitlement state and store webhook
handling: more code and more security surface) and Adapty/Qonversion
(similar to RevenueCat; no advantage for Billfern).

### 7.2 SDK and platform compatibility (verified 2026-12-04, re-verify at M3)

- `purchases_flutter` **12.0.0** is the current major version on pub.dev.
  It needs Flutter 3.41 / Dart 3.11 or later (Billfern: Flutter 3.47.2,
  Dart ^3.13: compatible), Kotlin 2.1.0 or later (Billfern: 2.4.0),
  `compileSdk` 35 or later (Billfern: 37) and Swift Package Manager on iOS
  (Billfern's iOS project already uses SPM; there is no Podfile).
- The Android activity that starts purchases needs `launchMode` standard
  or `singleTop` (Billfern's `MainActivity` is `singleTop`).
- `purchases_ui_flutter` is **not** needed (custom paywall).
- Google Play: new apps and updates must use a supported Play Billing
  Library version; Google's reminder states Billing Library 8 or later by
  31 August 2026 (extension possible to 1 November 2026). The bundled
  version comes from the RevenueCat SDK; confirm it against Google's live
  deprecation table at M3.
- Adding the dependency is a separate approval (CLAUDE.md: no new
  dependency without approval).

### 7.3 Keys and environments

- Only RevenueCat **public SDK keys** (one for iOS, one for Android) are
  compiled into the app, via `--dart-define-from-file`
  (`config/revenuecat.json`, git-ignored, with a committed
  `config/revenuecat.example.json`). Missing keys mean **purchases
  unavailable**: the app stays fully usable as Free and Pro screens explain
  that purchases aren't available in this build.
- **Never** compiled in: RevenueCat secret API keys, App Store Connect API
  keys, Play service-account JSON, signing keys or webhook secrets. These
  live only in RevenueCat's dashboard, the store consoles or a secret
  manager.
- Separate RevenueCat projects (or apps) for development and production;
  development builds use sandbox (Apple) and license-test accounts
  (Google). Production keys are never used in debug builds.

### 7.4 Customer identity

- **No email addresses, names or Supabase emails** are sent to RevenueCat
  as App User IDs or attributes.
- **Guests** use RevenueCat's anonymous App User ID. A guest can buy Pro;
  the purchase belongs to the store account (Apple ID / Google account).
- **Accounts** use a random, opaque, per-account purchase id stored in the
  account's `profiles` row (for example a UUID generated on first use), not
  the Supabase user id, so the purchase system can't be joined with
  Billfern's database by id alone. This needs a Phase 8 migration
  (separate approval; no Supabase change before then).
- Sign-in: `logIn(purchaseId)` then `syncPurchases` (RevenueCat aliases
  anonymous purchases when the account has no conflicting history; verify
  the exact rules in the "Identifying Customers" and "Restore Behavior"
  documentation at M3).
- Sign-out: `logOut()` (back to an anonymous id); Pro is then whatever the
  device's store account restores, never the previous account's state.
- Restore behaviour (RevenueCat project setting): **Transfer to new App
  User ID**, the RevenueCat default, so a store account's purchase follows
  the person who restores it. Document that a purchase can only belong to
  one Billfern account at a time.

### 7.5 Account transitions

- Entitlement state is identity-scoped like Phase 5 data: the
  `EntitlementController` resets to `unknown` on every identity change and
  reloads for the new identity; no cached Pro state crosses identities.
- Deleting an account doesn't cancel the store subscription; the deletion
  flow says so and offers "Manage subscription" first.

### 7.6 Offline entitlement caching

- RevenueCat caches `CustomerInfo` on the device. Offline, the cached
  entitlement is used; with no cache, the status is `unknown` and Pro-only
  **new** actions show "Connect to the internet to check Billfern Pro"
  while all existing data stays available.
- An active entitlement whose cached expiry has passed is treated as
  expired until refreshed (no indefinite offline Pro).

### 7.7 Purchase flow and verification

- Purchase: the user selects a package and confirms in the store's own
  sheet; Billfern shows success only after the SDK returns an active `pro`
  entitlement. Cancellation is not an error. Pending purchases (for
  example Ask to Buy, slow payment methods) show "Purchase pending".
- Verification is RevenueCat's server-side receipt validation; the app
  never trusts a local flag. Optionally (later), RevenueCat webhooks can
  mirror entitlement state to Supabase through a trusted Edge Function
  for server-side features (separate approval).
- Management: "Manage subscription" opens the store's subscription page
  (the SDK's `managementURL`, or the store's standard URL).

## 8. Settings: Billfern Pro Section

Replaces the "Premium plans are coming soon." footer only when M2/M3
functionality is real. Contents:

- Current plan (Free / Billfern Pro Monthly / Yearly), status and, when
  known, "Renews on <date>", "Ends on <date>", or the payment-problem
  state.
- "Upgrade to Billfern Pro" (opens the paywall) for Free users.
- Monthly and yearly prices from the store, a feature comparison (section
  3.1).
- "Restore purchases", "Manage subscription", Terms of Service and
  Privacy Policy links.
- Loading, unavailable (no keys, no network, store not set up) and error
  states, each with a recovery action.

## 9. Paywall

### 9.1 Content

- Billfern's design system (midnight, yellow, mint, lavender, cream,
  Manrope, light theme, existing tokens and components).
- Clear benefits: only implemented Pro features (section 3.1).
- Monthly and yearly options with the store's localized price and billing
  period, the yearly option's per-month equivalent and its saving
  (section 9.3).
- One primary "Continue" button that starts the store purchase for the
  selected plan; the store sheet is the explicit confirmation.
- "Continue with Free", "Restore purchases", Terms and Privacy links.
- Auto-renewal disclosure: price, period, that it renews until cancelled,
  and how to cancel (required by both stores).

### 9.2 Not allowed

- Misleading urgency (countdowns, "only today"), fabricated testimonials or
  ratings, guaranteed-savings claims, pre-selected add-ons, hidden or tiny
  close buttons, or any button that pretends a purchase happened.
- AI claims for features that don't exist.

### 9.3 Savings calculation

`saving = 1 − yearlyPrice / (12 × monthlyPrice)`, computed with exact
integer micros from the store's price amounts of the **same currency**,
rounded down to a whole percent, and shown only when both products are in
the same currency and the saving is positive. Never hard-coded.

### 9.4 Entry points

Adding a subscription beyond the limit, opening a Pro screen, the Settings
Pro section, and the Insights preview's "See all insights" (when C3 is
approved). Never at first launch, never repeatedly, and never over a
reminder or notification flow.

## 10. Apple and Google Configuration Required

**Apple (App Store Connect):**

- Paid Applications Agreement signed, banking and tax forms complete.
- Subscription group "Billfern Pro" with the two auto-renewable products,
  localized display names and descriptions, prices per storefront, and
  review screenshots.
- In-App Purchase capability on the App ID; a shared secret or App Store
  Connect API key (In-App Purchase key) uploaded to RevenueCat; App Store
  Server Notifications v2 pointed at RevenueCat.
- Sandbox testers for M4.
- Privacy policy URL, Terms of Use (standard EULA or custom), and the App
  Privacy "Purchases" data type declared.
- Consider the App Store Small Business Program.

**Google (Play Console):**

- Payments profile and merchant account set up.
- Subscription `billfern_pro` with base plans `monthly` and `yearly`,
  prices per country, grace period and account hold configured.
- A service account with the required Play Console permissions, its JSON
  key uploaded to RevenueCat (never to the repo); Real-time Developer
  Notifications (Pub/Sub) pointed at RevenueCat.
- License testers and an internal testing track for M4 (Play needs an
  uploaded build before products can be purchased).
- Data safety form updated for purchases.

## 11. Security

- No secret keys in the app, repository, CI logs or artifacts.
- Never log receipts, purchase tokens, App User IDs or customer info.
- No email or Supabase user id as a purchase identifier (7.4).
- Entitlement checks are advisory UI gates; nothing sensitive depends on
  them (all data is the user's own). Server-side features, if any, must
  verify entitlements server-side.
- The SDK is initialized only on iOS and Android with valid keys; tests
  and desktop use `NoEntitlementRepository`.

## 12. Accessibility and Wording

- The paywall and Pro section follow the existing accessibility rules
  (48 px targets, AA contrast, semantics labels for prices and periods,
  header semantics, overflow sweep on the standard sizes).
- Prices are read as plain text ("€19.99 per year").
- Wording tests ban urgency, guarantees and AI claims, as in Phase 4 and 6.

## 13. Testing Strategy

- Pure tests: `ProStatus` mapping, every `FeatureAccess` gate, the limit
  counting rule, the savings calculation (currencies, rounding, missing
  products), identity resets.
- Provider tests with a fake entitlement repository: purchase, cancel,
  pending, restore, expiry, refund, grace period, offline with and without
  cache, sign-in and sign-out, account deletion warning.
- Widget tests: paywall (both plans, disclosure, restore, close, no
  fake success), Settings Pro section states, gates (add beyond limit,
  Pro screens), data-ownership checks (nothing hidden after expiry),
  accessibility and overflow.
- Regression: reminders, the notification centre and per-subscription
  reminders never consult the entitlement (C1).
- Manual (M4): Apple sandbox and Google license-test purchases, restore on
  a second device, cancellation, refund (Apple sandbox and Play test
  refunds), expiry with accelerated sandbox renewals, account switching.

## 14. Milestones

Each milestone needs explicit approval, ends with CI green, and updates the
documentation.

| Milestone | Content | Acceptance criteria | Gate |
|---|---|---|---|
| **M0 — Specification and architecture** | This document; decisions on C2, C3, C6, prices and identifiers | User approves the document and the open decisions | User approval |
| **M1 — Entitlements and feature access** | `ProStatus`, `FeatureAccess`, `EntitlementRepository` + `NoEntitlementRepository`, identity-scoped `EntitlementController`, the counting rule, the development override; no SDK, no UI gates enforced in release | Pure and provider tests (13); reminders unaffected; no dependency added | User approval |
| **M2 — Pro settings, pricing and paywall UI** | Settings Pro section, paywall, feature comparison, gate UX behind the development override, with a fake offering | Widget, accessibility, wording and overflow tests; no purchase can succeed without a store; the "coming soon" footer stays until M3 | User approval |
| **M3 — RevenueCat and store integration** | `purchases_flutter` (approved dependency), keys via config, RevenueCat entitlement repository, purchase/restore/manage, identity linking (needs the approved `profiles` migration), offline cache | CI green on Flutter, Android and iOS builds; no secrets; release builds without keys stay Free | User approval (dependency and migration) |
| **M4 — Sandbox validation** | Sandbox and license-test purchases, restore, cancellation, refund, expiry, grace period, account transitions, offline | Every case reported as passed, failed or not performed, honestly | User approval |
| **M5 — Security, regression and release readiness** | Secret scan, logging audit, full regression, store metadata, privacy forms, review notes | Checklist complete; no open launch blockers in scope | User approval |

## 15. Sources (checked 2026-12-04)

- purchases_flutter on pub.dev: <https://pub.dev/packages/purchases_flutter>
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

## 16. Commercial Launch Blockers (outside this phase's code)

- Phase 7 merged after its N6 runtime validation (or an approved
  documented exception).
- Phase 6A manual review (deferred under the approved exception).
- Phase 5 hosted and device validation.
- Production exchange-rate source (mock rates are development-only).
- Launcher icon (symbol-only asset not yet supplied).
- Privacy policy, Terms of Service, support URL and store listings.
- Apple and Google developer accounts, agreements and tax/banking setup.
- Production Supabase project review and approval.
