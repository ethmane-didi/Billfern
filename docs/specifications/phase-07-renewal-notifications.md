# Billfern — Phase 7: Renewal Notifications

## 1. Starting Point and Approval Gates

**Status: N6 automated work done (2026-12-05); merged into `main` for
development under the exception in 1.2; runtime validation outstanding.** N0 was specification-approved on
2026-12-03 and every decision in section 22 is approved. N1 (the pure
domain, preferences and planner), N2 (the native adapter, time zones and
platform configuration; the unsigned iOS Simulator and Android APK builds
pass in CI), N3 (scheduling and reconciliation, section 8.6), N4 (the
notification settings UI, section 14.7) and N5 (per-subscription control,
tap routing and, as an approved scope addition, the notification centre,
section 14.8) are in place and pass automated tests in CI. None of the
runtime checks (delivery, taps, the native prompt, zone id on a device,
lock screen, Android reboot, VoiceOver and TalkBack, visual review) has been
performed; they are listed in the N6 plan (section 18.2). Phase 7 is not
merged while they are outstanding unless the user approves a documented
exception. Phase 6A was merged into `main`
(`d6ed413`) before N1 began.

Billfern is an offline-first Flutter subscription tracker. Phase 6A (Local Smart
Insights) is implemented on `feat/ai-insights` and CI-validated (530 tests, run
46862110145).

**Phase 6A manual validation and its merge into `main` must be completed before
any Phase 7 implementation starts.**

This specification does not by itself authorize implementation. Each milestone
(section 18) starts only after the user explicitly approves it.

Before implementation:

- Read `CLAUDE.md`, `README.md`, this specification and the Phase 5 and Phase 6
  specifications completely.
- Phase 7 work starts on a branch the user approves (proposed:
  `feat/renewal-notifications`, created from `main` after the Phase 6A merge).
- `docs/specifications/phase-07-notifications.md` is kept and points to this
  file (approved decision D10).

Research for this document was done on 2026-12-02 and 2026-12-03 against
pub.dev, the locally cached packages (`flutter_local_notifications` 23.0.4,
`flutter_local_notifications_platform_interface` 13.0.0, `timezone` 0.11.2), and
the installed Flutter SDK (3.47.2).

### 1.2 Development-only merge exception (approved 2026-12-05)

The user explicitly approved merging PR #4 into `main` for development
only, before native runtime validation, so Phase 8 can build on it.

- Phase 7's automated implementation (N1–N6) is complete: 976 tests
  passed, 0 failed, 0 skipped; format and analyze clean (Flutter CI
  47561442928 on `6936f20`).
- Native compilation is confirmed: Android debug APK (47561442900) and
  unsigned iOS Simulator app (47561442868); backend CI green
  (47561442898).
- **Unverified:** actual notification delivery, native permission
  behaviour (prompts), native notification tap behaviour (warm and cold),
  manual accessibility (VoiceOver, TalkBack) and visual validation.
- Every check in section 18.3 stays **mandatory** where applicable:
  S1–S12 (iOS Simulator), D1–D5 (physical iPhone), A1–A8 (Android).
- Phase 7 is **not approved for production release**. No previous release
  blocker is waived.
- The five documented deviations (14.9) were reviewed before the merge:
  they concern wording and where a control lives; none introduces an
  unresolved security, privacy or data-loss issue.

### 1.1 Revision history

| Revision | Date | Change |
|---|---|---|
| 1 | 2026-12-02 | Initial specification (N0 draft) |
| 3 | 2026-12-03 | Final approval: D2, D7, D12–D16, Q1 and Q2 approved; isolation must be restored before a new identity is scheduled; time-zone deferral instead of approximation; replenishment notice can't displace earlier reminders; preferences documented as device-local; N0 specification-approved |
| 4 | 2026-12-04 | N1 refinements (approved): `timezone` promotion and the IANA integration move to N2 (N1 defines a `ZoneRules`/`TimeZoneResolver` interface tested with fixtures); Default is an explicit stored record, so "no record" means only "legacy choice not imported yet"; the replenishment payload uses the sentinel `sub` `"-"` with offset 0 and opens notification settings |
| 5 | 2026-12-04 | N2 implementation notes: the plugin exposes no Android `publicVersion`, so full-detail notifications use `NotificationVisibility.private` with the system's redacted lock-screen text (13.2); reminders are handed to the plugin as UTC instants (15.4); permission "not determined" vs "denied" is tracked per session (15.4); AGP stays 9.1.0 because the CI APK build passes (D14) |
| 6 | 2026-12-04 | N3 implementation (approved architecture): `NotificationScheduler` and `ReminderSchedulingController` (8.6); new requirements assigned to milestones (18.1): persisted device-level permission-request history and a bounded, de-duplicated, identity-cleared tap buffer (N3), final tap identity and destination validation (N5); notification cleanup never blocks an account operation, `isolationPending` persists across restarts, identity invalidation is never debounced; the unsigned iOS Simulator build runs in CI (15.3) |
| 10 | 2026-12-05 | Development-only merge exception (1.2) |
| 9 | 2026-12-05 | N6 audit (14.9): two defects fixed (stale-record housekeeping never ran; the per-subscription row didn't show Blocked), deviations documented, practical runtime checklist (18.3) by environment |
| 8 | 2026-12-04 | N5 implementation (14.8) with the approved notification-centre scope addition; confirmed reminder list in the scheduling status; per-subscription control in details and the form; validated tap routing (warm, resume, cold) behind the scheduler queue; legacy note as a persistent explanation; N6 validation plan (18.2) |
| 7 | 2026-12-04 | N4 implementation (14.7): settings screen, Settings row, deliberate permission flow, status and denied states, illustrative preview, upcoming list, `AppSwitch`, `SettingsToggleRow`, `TimeOfDaySheet`; preference writes serialized in the scheduler queue; documented deviations (illustrative preview instead of the next real renewal, upcoming list only after a scheduling run, the one-time legacy note moved to N5) |
| 2 | 2026-12-03 | Review refinements: approved decisions recorded; native IANA time zone; explicit DST rules; 48-notification cap on both platforms; payload schedule fingerprint; partial-failure recovery; serialized operations and identity generations; strict payload validation; legacy reminder mapping; new defaults; renewal reminders confirmed as a free feature; verified platform requirements |

## 2. Product Objective and Scope

Help users avoid unexpected subscription charges with timely, configurable
renewal reminders. Reminders:

- work fully **offline** and **without a Billfern account** (guest mode)
- are **native local notifications** on iOS and Android, scheduled on the device
- come from Billfern's existing renewal calculations, never a second engine
- never reveal another identity's data, and never come from sample data
- are a **core free feature**: Phase 8 (monetization) must not put renewal
  reminders, their preferences, or per-subscription reminders behind a paywall

### 2.1 In scope

- Global notification preferences (per identity).
- Notification permission request and status, requested only after a
  deliberate user action.
- Reminders 1, 3, 7, 14 and 30 days before renewal, plus an optional
  renewal-day reminder.
- A configurable local reminder time.
- Per-subscription overrides.
- An extra reminder for annual (long-cycle) plans.
- Deep links into the subscription when a notification is tapped.
- A lock-screen privacy option that hides names and prices.
- Settings UI, a notification preview, and permission-denied guidance.

### 2.2 Not in scope

- Remote push (APNs or FCM), Firebase, Supabase Edge Functions, or any server
  scheduling.
- Background fetch or background tasks (iOS `BGTaskScheduler`, Android
  WorkManager): see section 9.6.
- **Free-trial reminders (D9, deferred).** The current model has no trial
  concept: `Subscription` has no trial or trial-end field (verified in
  `lib/shared/models/subscription.dart`). They need a model, codec and SQL change
  under a separate specification.
- Syncing notification preferences across devices.
- Notification actions (for example "Snooze") and digests.
- Exact alarms (D3).
- AI, OpenAI, monetization, Track 2, or any Supabase change.
- Upgrading the Flutter SDK or existing dependencies without approval.

## 3. Verified Platform Requirements

### 3.1 `flutter_local_notifications` 23.0.4 (installed)

| Item | Finding (source) |
|---|---|
| Version | **23.0.4**, the latest release, published 2026-11-23 (pub.dev). Already a **direct dependency** of Billfern (`^23.0.4`) and registered by the generated plugin registrants, but **not used** in Dart |
| Flutter / Dart | Flutter ≥ 3.44, Dart ≥ 3.12 (plugin `pubspec.yaml`). Billfern uses Flutter 3.47.2 and Dart ^3.13: **compatible** |
| iOS deployment target | 13.0 (podspec). Billfern targets **15.0**: compatible. Swift Package Manager is supported (`ios/flutter_local_notifications/Package.swift`); Billfern has no Podfile |
| Android `minSdk` | 24 (plugin `build.gradle.kts`). Billfern uses `flutter.minSdkVersion` = **24** (Flutter SDK `FlutterExtension.kt`): compatible |
| Android `compileSdk` | The app **must** set `compileSdk` to **37** at a minimum (plugin README). Billfern uses `flutter.compileSdkVersion`, which is **36** in Flutter 3.47.2 (`FlutterExtension.kt`). **Approved for N2 (D15):** `compileSdk = 37` in `android/app/build.gradle.kts`, and Android SDK platform 37 in CI after verifying it's available and compatible |
| AGP | The plugin uses AGP **9.1.1** and asks apps to use at least that version (README). Billfern declares `com.android.application` **9.1.0** (`android/settings.gradle.kts`). **Approved for N2 (D14): upgrade to 9.1.1 if the N2 compatibility check confirms it's necessary** |
| Kotlin | AGP 9 uses built-in Kotlin. Billfern's app module doesn't apply `kotlin-android` and already uses `kotlin { compilerOptions { … } }`. `settings.gradle.kts` still declares `org.jetbrains.kotlin.android` 2.4.0 with `apply false`; N2 confirms this is harmless |
| Desugaring | Required: `isCoreLibraryDesugaringEnabled = true` and `coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")` (README). Billfern has **neither** today |
| Android manifest | Since v16 the plugin's own manifest declares only `POST_NOTIFICATIONS` and `VIBRATE` (verified in its `AndroidManifest.xml`). For scheduling, the **app** must add `RECEIVE_BOOT_COMPLETED`, the `ScheduledNotificationReceiver`, and the `ScheduledNotificationBootReceiver` with `BOOT_COMPLETED`, `MY_PACKAGE_REPLACED`, `QUICKBOOT_POWERON` and `com.htc.intent.action.QUICKBOOT_POWERON` filters |
| ProGuard | Not needed: since v19 the rules come with GSON (README) |
| iOS setup | Set the notification-centre delegate (`UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate`) in `application(_:didFinishLaunchingWithOptions:)`. Billfern **uses the UIScene lifecycle** (`FlutterImplicitEngineDelegate` and `SceneDelegate.swift`). For UIScene apps the README places `FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { GeneratedPluginRegistrant.register(with: $0) }` inside `didInitializeImplicitFlutterEngine`. That callback is only needed for background notification actions, which Phase 7 doesn't use, so N2 adds it only if the spike shows it's needed |
| Past schedules | `zonedSchedule` throws `ArgumentError` ("Must be a date in the future") for a past `scheduledDate` (`lib/src/helpers.dart`) |
| Pending API | `pendingNotificationRequests()` returns only **`id`, `title`, `body` and `payload`** (`PendingNotificationRequest`, platform interface 13.0.0). It does **not** expose the scheduled time, channel or other details. Reconciliation therefore relies on a **versioned schedule fingerprint in the payload** (section 7.3) |
| Delivered API | `getActiveNotifications()` lists delivered notifications. `cancel(id)` and `cancelAll()` remove pending notifications and, on iOS, delivered ones too |
| Recent fixes | 23.0.3 and 23.0.4 made iOS trigger scheduling use the Gregorian calendar; 23.0.2 replaced a deprecated Android exact-alarm call |

### 3.2 Time-zone packages

| Package | Version | Use |
|---|---|---|
| `timezone` | 0.11.2 (latest; already resolved **transitively**) | Promote to a **direct** dependency **in N2** (refinement, revision 4). Bundled IANA database: **`latest_all` (441 KB), approved (D16)**, rather than `latest` (258 KB) or `latest_10y` (67 KB), so legacy aliases reported by devices (for example `Asia/Calcutta`) always resolve |
| `flutter_timezone` | 5.1.1 | **Not used.** The device's IANA identifier comes from Billfern's own approved native channel (section 10.1), which avoids a new dependency |

### 3.3 Dependency and build changes (N2, after approval)

All of these belong to N2. N1 changes no dependency: `pubspec.yaml` and
`pubspec.lock` stay unchanged, and N1's time-zone logic runs against the
`ZoneRules` interface (section 10.5).

| Change | Type | Status |
|---|---|---|
| `timezone: ^0.11.2` | Transitive → direct | Same version already in `pubspec.lock`; no new download |
| `coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")` and `isCoreLibraryDesugaringEnabled = true` | Android Gradle | Required by the plugin |
| `compileSdk = 37` | Android Gradle | Approved for N2 (D15); CI installs platform 37 after verifying availability |
| AGP 9.1.0 → 9.1.1 | Build tool upgrade | Approved for N2 (D14), only if the compatibility check confirms it's necessary |
| Native channel `com.billfern.app/device` | Native code, about 30 lines each in `AppDelegate.swift` and `MainActivity.kt` | Approved (D6) |

No new pub package is introduced. The Flutter SDK and other dependencies are
not upgraded.

## 4. Architecture

### 4.1 Layers

1. **Reminder domain (pure Dart).** Preferences, per-subscription overrides, and
   the `ReminderPlanner`, which turns subscriptions, preferences, the clock and a
   time-zone location into the exact set of desired notifications. It is
   deterministic and has no platform calls.
2. **Gateways.** `NotificationGateway` (one interface over the plugin: a real
   implementation, a no-op for unsupported platforms and the default in tests,
   and a fake for tests) and `DeviceGateway` (the native channel: time-zone id,
   opening notification settings).
3. **Notification operation queue and reconciler.** One serial queue runs every
   cancel and schedule operation (section 8.1). The reconciler compares the
   desired plan with the OS's pending requests and applies the minimum
   operations. Nothing else calls the gateway's mutating methods.
4. **Presentation.** Notification settings, per-subscription controls,
   permission and delivery status, a preview, and deep-link routing.

### 4.2 Reuse (no second renewal engine)

| Existing component | Phase 7 use |
|---|---|
| `Subscription.billingDatesBetween(from, to)` | The **only** source of renewal dates. Dates come from the anchor and are never chained, so month-end and 29 February anchors behave as elsewhere |
| `Subscription.isActive`, `isPaused`, `isEnded` | Paused and ended subscriptions get no reminders (`billingDatesBetween` already returns nothing for them) |
| `BillingCycle` | Clamping offsets to the cycle length (section 6.4) |
| `RuleBasedSuggestionEngine.isLongCycle` | The "annual plan" definition: billed every six months or less often, the same as the annual-renewal insight |
| `CurrencyFormatter`, `DateLabels` | Notification text, in the original currency (never converted) |
| `clockProvider` / `todayProvider` | Injected time |
| `LocalStore` / `activeLocalStoreProvider` / `LocalStoreController` | Identity-scoped storage, and the identity-switch signal |
| `AuthController` (sign-out, expiry, deletion, erase) | Triggers for cancel-then-reconcile |
| `SyncLifecycleObserver` pattern | App resume triggers reconciliation |
| `appRouterProvider`, `AppRoutes.subscriptionDetails` | Deep links |
| FNV-1a (`InsightIdentity.fnv1a64`) | Fingerprints and ids (moved to a shared utility if reused; no new hash code) |

### 4.3 Module layout

```
lib/features/notifications/
├── domain/
│   ├── notification_preferences.dart  # global per-identity settings, validation
│   ├── reminder_override.dart         # per-subscription override + legacy mapping
│   ├── reminder_planner.dart          # subscriptions + prefs + clock + location → desired reminders
│   ├── planned_reminder.dart          # key, id, fire instant, content, payload, fingerprint
│   ├── reminder_payload.dart          # versioned, strictly validated JSON payload codec
│   ├── reminder_rules.dart            # effective offsets, annual extra, cycle clamp
│   ├── reminder_identity.dart         # notification ids (collision-free) and fingerprints
│   ├── time_zone.dart                 # ZoneRules, ZoneResolution, TimeZoneResolver (interfaces; IANA in N2)
│   ├── wall_clock.dart                # local date + time in a zone → UTC instant (DST rules)
│   └── reminder_copy.dart             # all notification wording
├── data/
│   ├── notification_preferences_repository.dart  # sembast stores in the identity file
│   ├── notification_gateway.dart                 # interface + FlutterLocalNotificationsGateway
│   ├── device_gateway.dart                       # native channel: zone id, open settings
│   └── noop_notification_gateway.dart
└── presentation/
    ├── providers/notification_providers.dart     # prefs controller, queue, reconciler, status
    ├── notification_router.dart                  # validated payload → navigation
    ├── screens/notification_settings_screen.dart # /settings/notifications
    └── widgets/                                  # preview, status card, offset pills, time sheet
```

### 4.4 Data flow

```
activeLocalStoreProvider ─┬─ LocalStore.subscriptions (the PERSONAL repository, never sample data)
                          └─ LocalStore.notificationPrefs (prefs, overrides, scopeId, last zone)
DeviceGateway.timeZoneId ── tz Location ─┐
clockProvider ──────────────────────────┤
                                         ▼
                                ReminderPlanner (pure)
                                         ▼ desired (≤ 48)
NotificationGateway.pending() ──► Reconciler ──► NotificationOperationQueue (serial, identity generation)
                                                         ▼ cancel / schedule
                                                 NotificationGateway (OS)
```

**The reconciler reads the active identity's personal repository directly,
never `subscriptionsProvider`.** In sample mode `subscriptionsProvider` serves
demo data; reading the personal repository means sample subscriptions can never
schedule an OS notification, while real reminders keep working during sample
browsing (approved decision D5).

## 5. Data Model

All new state lives in **the active identity's own sembast file**, in new stores
opened by `LocalStore`, like Phase 6A insight state. It is not synced and not
migrated. Erasing the device and deleting the account remove it with the file.

### 5.1 `NotificationPreferences` (store `notification_preferences`, one record)

| Field | Type | Default | Notes |
|---|---|---|---|
| `enabled` | bool | `false` | Master switch. Turning it on is the deliberate action that may request OS permission |
| `offsetsDays` | sorted set ⊆ {1, 3, 7, 14, 30} | **{1, 3}** | Days before renewal |
| `renewalDay` | bool | **`false`** | Also remind on the renewal day |
| `reminderMinuteOfDay` | int 0–1439, multiple of 15 | **540 (09:00)** | Local wall-clock time |
| `annualExtra` | bool | **`true`** | An extra 30-day reminder for long-cycle plans |
| `hideDetails` | bool | `false` | Lock-screen privacy (section 13.2) |
| `scopeId` | String (random 128-bit hex, `Random.secure`) | Generated on first write | Identifies this identity in payloads without exposing a user id or email. Regenerated after erase |
| `lastZoneId` | String? | null | The IANA zone used by the last successful reconcile |
| `legacySeedVersion` | int | 0 | Records that legacy reminder choices were imported (5.3) |
| `schema` | int | 1 | Versioned codec. Corrupt records fall back to defaults and are left in place, never deleted |

All defaults (approved decision D12) can be changed by the user.

### 5.2 `ReminderOverride` (store `notification_overrides`, keyed by subscription id)

| State | Meaning |
|---|---|
| No record | The legacy choice hasn't been imported yet (5.3); it is interpreted from the legacy field until then |
| `inherit` (**Default**) | An explicit stored record: use the global preferences |
| `off` | No reminders for this subscription |
| `custom` | Its own `offsetsDays` and `renewalDay`. Time, annual extra and privacy stay global |

**Refinement (revision 4, approved):** Default is persisted as an explicit
`inherit` record. Otherwise choosing Default would delete the record and the
next import would bring the legacy choice back. Once any record exists, the
legacy synced field never overrides it; switching from Custom or Off to
Default persists across restarts and reconciliation. Import is idempotent.

Each record also stores `origin` (`user` or `legacy`). Housekeeping removes
overrides for subscriptions that no longer exist or have ended, checked against
the identity's own repository (the Phase 6A review-mark rule).

### 5.3 Preserving existing reminder choices (approved decision D1)

`Subscription.reminder` (`ReminderPreference`: `none`, `sameDay`,
`oneDayBefore`, `threeDaysBefore`, `oneWeekBefore`) already exists. It is chosen
in the subscription form (default `oneDayBefore`), stored by
`SubscriptionCodec`, and **synced** (`reminder text`, schema and sync
functions). Phase 7 must not change `Subscription`, `SubscriptionCodec` or the
SQL.

Rules:

- Local overrides become the **source of truth** for scheduling.
- Any subscription **without** an override record is seeded from its legacy
  value the first time the planner sees it. That covers enabling reminders,
  later additions, and subscriptions that arrive by sync from another device
  (overrides aren't synced):

  | Legacy value | Seeded override |
  |---|---|
  | `none` | `off` (approved: preserve "No reminder" as Off) |
  | `sameDay` | `custom` {renewal day} |
  | `threeDaysBefore` | `custom` {3} |
  | `oneWeekBefore` | `custom` {7} |
  | `oneDayBefore` | `custom` {1} (approved Q1). It's the old form's default, so it may or may not have been chosen explicitly; it is preserved either way. The user can switch to **Default** explicitly |

- Explicit legacy choices are **never** silently replaced by the global
  default.
- The settings screen shows a one-time note: "Your existing reminder choices
  were kept. Change them per subscription at any time."
- The form's legacy "Reminder" chip row is replaced by the new control (section
  14.3).
- **No write-back (approved Q2).** The synced `Subscription.reminder` field is
  never changed by Phase 7: new local preferences aren't written to it. It's
  only read for seeding.
- **Notification preferences are device-local.** Global preferences and
  per-subscription overrides live in this device's identity file and aren't
  synced. A second device seeds from the legacy field and keeps its own
  settings. The README, the settings screen footnote and the per-subscription
  control say so: "Reminder settings are saved on this device."

### 5.4 `PlannedReminder` (computed, never stored)

| Field | Notes |
|---|---|
| `key` | `"<subscriptionId>|<kind>|<renewal yyyy-mm-dd>|<offsetDays>"`, where `kind` ∈ {`renewal`, `annualExtra`, `replenish`} |
| `notificationId` | Stable, collision-free 31-bit positive int (section 7.1) |
| `fireAt` | UTC instant from the wall-clock rules (section 10) |
| `title`, `body` | From `ReminderCopy`, privacy-aware |
| `payload` | Versioned JSON with the schedule fingerprint (section 12.1) |
| `fingerprint` | Schedule fingerprint, version 1 (section 7.3) |

## 6. Reminder Rules

### 6.1 Effective offsets for one subscription

1. If the subscription isn't active (paused or ended), it has no reminders.
2. Apply the override: `off` gives none; `custom` uses its own offsets and
   renewal-day flag; `inherit` uses the global ones.
3. If `renewalDay` is set, add offset 0.
4. If the plan is long-cycle and `annualExtra` is on, add a 30-day reminder
   (kind `annualExtra`; it merges with a regular 30-day reminder if both apply).
5. Clamp to the cycle (6.4). Duplicates merge.

### 6.2 Fire time and never in the past

For renewal date `D` and offset `k`, the reminder fires at the wall-clock time
`reminderMinuteOfDay` on calendar date `D − k days` in the device's IANA zone,
resolved by the rules in section 10.2.

- **Never in the past.** A reminder is only planned when `fireAt > now + 60 s`,
  and the gateway re-checks against the injected clock immediately before each
  call (the plugin would throw anyway).
- Missed reminders are **never back-filled** or shown late.

### 6.3 Annual plans

"Annual" means `isLongCycle` (every six months or less often). The extra
reminder fires 30 days before; its copy uses `BillingCycle.label` ("yearly",
"every 6 months").

### 6.4 Cycle clamp

An offset must be **shorter than the cycle's minimum length in days**: weekly 7,
monthly 28, quarterly 89, yearly 365; custom `n × unit` uses its minimum.
Weekly plans never get 7-, 14- or 30-day reminders; monthly plans can't use 30.
Dropped offsets are shown with a caption in the per-subscription control.

### 6.5 Window, cap and priority

- **Planning window:** the next **60 days** of fire times
  (`billingDatesBetween(today, today + 90)`).
- **Cap: at most 48 pending Billfern notifications on both iOS and Android.**
  That leaves headroom under iOS's 64-request limit, and one cap keeps behaviour
  consistent.
- **Priority:** the **nearest** fire times first; ties break by subscription
  name, then key (a total order).
- **The 48 cap includes the replenishment notice** (approved D13). When the
  notice is needed it uses one slot, chosen by the non-displacement rule in 6.7.
- Window, cap and margin are constants in one place, with tests.

### 6.6 Content and payload minimization

| Case | Title | Body |
|---|---|---|
| Offset k > 1 | "Netflix renews in 3 days" | "Expected charge: $15.99 on Thu, Dec 31." |
| Offset 1 | "Netflix renews tomorrow" | (same) |
| Offset 0 | "Netflix renews today" | "Expected charge: $15.99." |
| Annual extra | "Your yearly Adobe plan renews in 30 days" | "Expected charge: kr 2,399.00 on Jan 30. A good time to review it." |
| `hideDetails` | "A subscription renews in 3 days" | "Open Billfern for details." |

Rules:

- Amounts appear **only in the visible text** (and not at all with
  `hideDetails`), in the **original currency** through `CurrencyFormatter`.
  There are no converted estimates.
- The **payload carries no financial information** (no price, currency or
  name; section 12.1).
- Wording is neutral ("expected charge"). Banned by tests: urgency or pressure
  ("act now", "don't miss", "hurry", "cancel now"), usage claims, and
  guarantees.
- Android uses the channel "Renewal reminders" (default importance) with a group
  key. iOS uses `threadIdentifier` "renewals".

### 6.7 Replenishment notice (approved decision D4)

- At most **one** pending at any time (id derived from key
  `replenish|<scopeId>`), counted within the 48 cap.
- Payload (revision 4): kind `replenish`, `sub` is the sentinel `"-"`,
  `offset` is 0 and `date` is its local fire date (12.1).
- **Needed only when something won't be scheduled:** at least one planned
  reminder is dropped by the cap, or the 90-day lookahead contains a reminder
  that fires after the 60-day window. Otherwise no notice.
- **Fire time:** `T = min(fireAt of the earliest reminder that won't be
  scheduled, end of the window at the reminder time)`.
- **Non-displacement rule:** every renewal reminder that fires **before `T`** is
  always scheduled. The notice can only take the slot of a reminder at or after
  `T`, never a more urgent one.
  - Concretely, when the cap is reached, the 47 nearest reminders are kept and
    the notice fires at the 48th reminder's time.
  - If fewer than 48 reminders exist, nothing is displaced.
- Text: "Open Billfern to keep your renewal reminders up to date." No names or
  amounts.
- Every reconcile moves or removes it. It never repeats on its own: once
  delivered, nothing else is scheduled until the app is opened.

## 7. Identifiers and Fingerprints

### 7.1 Stable ids without collisions

The plugin needs `int` ids (Android: 32-bit).

1. Base: `fnv1a32(scopeId + "|" + key) & 0x7FFFFFFF`, avoiding 0.
2. The desired set (at most 48) is sorted by key. Each reminder takes its base id,
   or on collision the next free value (`id + 1`, wrapping and skipping 0), so
   **no two desired reminders share an id**.
3. A pending request with the same id but a different key in its payload is
   treated as a mismatch: it is replaced (scheduling an id replaces it on both
   platforms).
4. Ids are stable while the key and the ordering of colliding keys are stable.
   Collisions are rare (48 entries in 2³¹), and the fingerprint check (7.3) makes
   any change safe.

### 7.2 Ownership

Billfern uses no other local notifications. A pending request is Billfern's if
its payload parses as a Billfern payload (12.1). Requests with missing or
unparsable payloads, or a foreign `app` tag, are cancelled during reconcile as
stale.

### 7.3 Schedule fingerprint (versioned, in the payload)

Because `pendingNotificationRequests()` doesn't return the scheduled time
(3.1), the payload carries `fpv` (fingerprint version, currently 1) and `fp`:
FNV-1a 64 over

- the key, `fireAt` as UTC ISO-8601, and the IANA zone id
- the exact title and body
- the channel id, the privacy flag and the `CurrencyFormatter` locale

A pending request matches a desired reminder only if id, key, `fpv` and `fp` are
all equal. A change of time, zone, content, privacy, locale or fingerprint
version replaces it.

## 8. Scheduling and Reconciliation

### 8.1 Serialized operations and identity generations

- **`NotificationOperationQueue`** is one FIFO queue for every gateway mutation
  (cancel, cancelAll, schedule) and every permission request. Operations never
  overlap.
- **Identity generation:** an integer incremented synchronously whenever the
  active identity changes (sign-in, sign-out, expiry, deletion, erase, or
  personal ↔ sample if that ever affects scheduling). Every queued operation
  records the generation it was created for.
- Before **each** individual schedule call, the queue checks that the
  operation's generation equals the current one. Otherwise it stops without
  scheduling anything else for the old identity.
- On an identity change, the controller:
  1. increments the generation (so in-flight work stops at its next check)
  2. enqueues `cancelAll` (pending and delivered), which runs after any
     operation already executing
  3. switches the store
  4. enqueues a reconcile for the new identity

  Anything an aborted operation scheduled before stopping is removed by step 2.

- **Isolation must be restored before scheduling.** If step 2 fails (the
  plugin throws, or a verify read still finds requests whose `scope` isn't the
  new identity's):
  - the controller enters **`isolationPending`**
  - **no notification is scheduled for the new identity** while it lasts
  - every later trigger (resume, data change, midnight timer, manual retry)
    first retries cancellation (`cancelAll`, then cancelling each remaining
    foreign id) and re-verifies with `pending()`
  - only when `pending()` succeeds and shows no foreign-scope request is
    `isolationPending` cleared and the new identity reconciled
  - the settings status card shows "Reminders are paused while notifications
    from the previous session are cleared."
- **OS limits (documented):** cancellation goes through the operating system.
  Billfern can't guarantee that every previous notification disappears
  immediately: for example, a delivered notification may stay visible if the OS
  call fails, or until the OS processes the removal. Billfern never schedules
  for the new identity until verified isolation, and tapping any leftover is
  harmless (12.3: wrong scope → Home, nothing shown).

### 8.2 Reconcile algorithm

```
reconcile(reason):                                   # runs inside the queue; single-flight
  gen = currentGeneration; identity = active store identity
  if isolationPending: retry cancellation + verify (8.1); if still pending: return
  if unsupported platform or !prefs.enabled or permission != granted:
      cancel every Billfern pending request; record status; return
  zone = resolve zone (10.1, 10.4); if unresolved: defer (no changes), record recoverable error; return
  desired = ReminderPlanner.plan(personal subscriptions, prefs, overrides, now, zone)  # ≤ 48
  pending = gateway.pending() → parse payloads
  if gen != currentGeneration: return                 # identity changed
  stale    = pending not Billfern, unparsable, scope ≠ prefs.scopeId,
             key not desired, or (id, key, fpv, fp) ≠ desired
  missing  = desired without an exact pending match
  cancel(stale ids)                                   # cancel before schedule
  for each r in missing, nearest first:
      if gen != currentGeneration: return
      if r.fireAt <= now + 60 s: skip
      schedule(r)                                     # each call isolated (8.3)
  verify: pending' = gateway.pending(); if count(Billfern) > 48 → cancel the farthest extras
  prefs.lastZoneId = zone.name
```

Properties:

- The OS pending list is the single source of truth: there is **no ledger**, so
  nothing goes stale across identities or reinstalls.
- Idempotent: a second run with no changes performs no operations.
- Triggers are debounced (500 ms) and coalesced: a trigger during a run marks
  "run again", and exactly one further run follows.

### 8.3 Partial failures and recovery

- Each cancel and schedule call is isolated in `try`/`catch`. One failure
  doesn't stop the rest of the batch, except a generation change, which stops
  it.
- Failures are logged by **category only** (operation, platform error code);
  never text, payloads, ids, names or prices.
- After the batch, the verify step reads `pending()` again and enforces the cap
  and the absence of duplicates (two pending requests with the same key: the
  extra one is cancelled).
- Anything missing after a failure is retried by the **next** reconcile (the next
  trigger, resume or the midnight timer). There's no tight retry loop.
- If `pending()` itself fails, the run makes **no changes** (it can't compute a
  safe diff) and reports "reminders couldn't be updated" in the status card
  until a later run succeeds.
- If `cancelAll` fails during an identity switch, the controller enters
  `isolationPending` (8.1) and schedules nothing for the new identity until
  cancellation is verified.
- If the time zone can't be resolved reliably (10.4), the run is **deferred**: no
  cancellations or schedules, a recoverable error in the status card, and a
  retry on the next trigger.

### 8.4 Lifecycle

| Event | Behaviour |
|---|---|
| Subscription created | Personal-data change → reconcile; the override is seeded (5.3) |
| Renewal date (anchor) changed | Keys change → old ids cancelled, new ones scheduled |
| Billing cycle changed | Dates and clamp change → affected reminders replaced |
| Price, currency or name changed | Content changes → fingerprint changes → replaced |
| Override or global preference changed | Reconcile; a privacy or time change rewrites all |
| Paused | No dates → cancelled |
| Resumed | Scheduled from the next renewal on |
| Ended or deleted | Cancelled; the override is removed by housekeeping |
| Cloud sync pull (`applyRemote`) | Personal-data change → reconcile. Records with conflicts keep their local version until resolved |
| Account switch (sign-in, guest → account) | Generation++ → `cancelAll` (verified; otherwise `isolationPending`) → switch store → reconcile for the new identity |
| Sign-out or session expiry | Generation++ → `cancelAll` → guest store → reconcile for the guest |
| Account deletion | Generation++ → `cancelAll` before the file is destroyed → guest reconcile |
| Erase this device | Generation++ → `cancelAll` → new `scopeId` → reconcile |
| Permission granted | Reconcile |
| Permission revoked or disabled | Detected on resume → cancel Billfern pending requests → denied status shown |
| Time-zone change | Detected on resume: the zone id differs from `lastZoneId` → reconcile (section 10.3) |
| DST transition | No action: each fire time is resolved for its own date (10.2) |
| Device restart | iOS keeps pending notifications. Android: the plugin's boot receiver restores alarms. The next launch reconciles |
| App launch and resume | Reconcile (replenishes the window) |
| Date change while in the foreground | A timer at the next local midnight triggers a reconcile |
| Sample mode entered or exited | No scheduling change; sample data is never read (D5) |
| App update or reinstall | Update: pending survive, launch reconciles. Reinstall: the OS clears them, and the first launch reconciles once preferences exist |

### 8.5 Identity isolation summary (see also 8.6)

- Only the **active identity** has scheduled reminders.
- All operations are serialized and generation-checked (8.1).
- Previous identities' pending and delivered notifications are removed on every
  identity change. If removal fails, the new identity isn't scheduled until
  removal is verified (`isolationPending`), within the OS limits in 8.1.
- Payloads carry the random `scopeId`, never a user id, email or credential.
- Taps are validated against the active identity before anything is shown
  (12.3).

### 8.6 N3 implementation (revision 6)

- **`NotificationScheduler`** (`application/notification_scheduler.dart`,
  plain Dart) owns the `NotificationOperationQueue` and the identity
  generation and implements 8.1 to 8.3. It reads the active identity's
  `LocalStore` when each run starts: its reminder settings and its
  **personal** subscriptions, never sample data, whatever the data mode
  (D5). The OS pending list is the only source of truth (no ledger).
  - Diff: a pending request is kept only if its payload decodes, its scope
    is the identity's, its key is desired, and its id, fingerprint version
    and fingerprint match exactly. Everything else is cancelled before
    anything is scheduled.
  - A stale request whose cancel fails keeps its slot, and its key isn't
    scheduled under another id, so a failure can't exceed 48 or create a
    duplicate. The verify step then cancels duplicate keys and the farthest
    extras above 48 (unrecognised requests first).
  - Delivered notifications of another scope, or unreadable ones, are
    removed on every run (best effort).
  - Legacy choices are imported (5.3) and the scope is created on the first
    enabled run. `lastZoneId` is recorded after a successful run, and the
    status reports a zone change.
  - Database rules are compared with the OS at now and at every planned
    `fireAt`; on a mismatch `TimeZoneResolver.platformFallback()` supplies
    verified platform rules, otherwise the run is deferred.
- **Identity changes** (`AuthController`: sign-in, sign-out, expiry, account
  deletion, erase) go through `ReminderSchedulingController.changeIdentity`.
  It is **immediate**, never debounced:
  1. the generation advances and undelivered taps are dropped
  2. queued behind any running operation, `isolationPending` is recorded,
     then `cancelAll`, then pending and delivered are re-read and any
     leftover is cancelled individually and re-verified
  3. the store switches (deletion destroys the account file only after
     step 2)
  4. a reconcile runs for the new identity at once
  - **Cleanup failures never block the account operation:** sign-out,
    deletion and erase always complete. If cleanup isn't verified, the flag
    stays set and nothing is scheduled until a later run verifies it.
  - The flag is device-level and **persisted** (`IsolationFlag`,
    `shared_preferences`), set before cleanup and cleared only after
    verification, so an app killed in between retries on its next launch.
  - A store switch that bypasses the hook is caught by a listener on the
    active store and invalidated the same way (defence in depth).
- **`ReminderSchedulingController`** (Riverpod) drives the triggers.
  - App start runs a reconcile immediately.
  - Subscription writes and reloads (local edits, sync pulls, guest merges,
    erase), resume, and preference, override and permission changes are
    debounced (500 ms) into **one** timer. A trigger during a run marks "run
    again", and exactly one more run follows.
  - The subscription signal is `subscriptionDataRevisionProvider`, bumped by
    `SubscriptionsNotifier`, so a sync pull is noticed while sample data is
    shown.
  - One timer at the next local midnight while the app runs. It is **not**
    background execution (9.6).
  - Every timer is cancelled on disposal, and one `ReminderLifecycleObserver`
    serves the app's lifetime, so repeated lifecycle events never add
    listeners or timers.
  - Platforms without local notifications get no listeners and no timers.
- **Permission:** requested only through
  `ReminderSchedulingController.requestPermission` (N4's deliberate user
  action), serialized in the queue. Nothing in N3 calls it.
- **Not in N3:** the settings UI (N4), the per-subscription control and tap
  routing (N5). Reminders stay off until N4 lets the user turn them on.

## 9. Platform Limitations and Delivery

**Billfern never promises delivery.** The settings footnote says: "Reminders are
scheduled on this device. Your phone's settings, Focus modes and battery savers
can delay or silence them."

### 9.1 iOS

- 64 pending notifications per app (the most recently scheduled are kept);
  Billfern's cap is 48.
- Focus modes, Scheduled Summary and "Show Previews" can hide, delay or redact
  notifications.
- Provisional authorization isn't used (D7).
- Foreground notifications are shown using the plugin's presentation options.

### 9.2 Android

- Android 13+ (API 33) needs the runtime `POST_NOTIFICATIONS` permission.
- **Approximate scheduling** (`AndroidScheduleMode.inexactAllowWhileIdle`), with
  no `SCHEDULE_EXACT_ALARM` or `USE_EXACT_ALARM` (approved decision D3). Copy
  never promises an exact minute.
- Doze and app standby can batch approximate alarms into maintenance windows.
- Some manufacturers' battery managers can block alarms; this is documented and
  not worked around.
- Force stop cancels alarms until the app is opened again.
- Reboot: the plugin's boot receiver restores alarms (it needs the manifest
  entries in 3.1).

### 9.3 Permission (deliberate action only)

| State | Meaning | UI |
|---|---|---|
| `notDetermined` | Never asked | "Turn on reminders" (a deliberate action) explains, then asks |
| `granted` | Allowed | Normal controls |
| `denied` | Refused or disabled in Settings | Denied state with delivery status and guidance (14.4) |
| `unsupported` | Platform without local notifications (desktop, tests) | Section hidden or explained |

- Permission is **never requested automatically**: not on first launch, not
  during onboarding, not when a subscription is added. Only when the user taps
  "Turn on reminders" or turns on a subscription's reminders while permission
  is undetermined.
- Status is re-read on every resume.

### 9.4 Delivery status

- Reminders on but permission denied: the Settings row reads "Blocked — reminders
  won't be delivered", and the settings screen's status card says the same, with
  guidance.
- The upcoming list stays visible but labelled "Not scheduled: notifications are
  blocked".
- Each subscription's reminder row shows "Blocked".
- If the last reconcile couldn't update the schedule (8.3), the status card says
  "Reminders couldn't be updated. Billfern will try again."
- `isolationPending` (8.1) and time-zone deferral (10.4) have their own status
  lines.

### 9.5 Duplicates and stale notifications

Prevented by: collision-free stable ids (7.1), the payload fingerprint (7.3),
the OS pending list as truth (8.2), the verify step (8.3), cancel-all and scope
checks on identity changes (8.1), cancelling on permission revocation, and the
cycle clamp (6.4).

### 9.6 Replenishment and long absences

- Every launch, resume, midnight timer and data change refills the 60-day window
  up to the cap.
- **Limitation:** there's no background execution. Reminders after the window,
  or past the cap, are scheduled only when the app is opened. If Billfern isn't
  opened for about 60 days (less if many reminders fill the cap), later
  reminders stop after one replenishment notice (6.7).
- Background refresh would need native background tasks or a new dependency,
  and still couldn't guarantee execution. It is a possible later improvement.

## 10. Time Zones and Daylight Saving

### 10.1 Device time zone (approved native API)

- The approved channel `com.billfern.app/device` provides `timeZoneId`:
  - **iOS:** `TimeZone.current.identifier` (after `NSTimeZone.resetSystemTimeZone()`,
    so a changed zone is picked up without restarting)
  - **Android:** `java.util.TimeZone.getDefault().id` (API 24 compatible)
- Billfern never relies only on the UTC offset or the abbreviation
  (`timeZoneName`).
- The identifier resolves to a `timezone` `Location` from the bundled database
  (`latest_all`, D16), initialized once at start-up.

### 10.2 Wall-clock rules (deterministic, the same in tests and production)

`WallClock.resolve(location, date, minuteOfDay)` returns a UTC instant:

1. Let `before` and `after` be the location's UTC offsets just before and just
   after any transition near that local time.
2. Candidate instants are `local − before` and `local − after`. A candidate is
   **valid** if converting it back to `location` gives exactly the requested
   wall time.
3. **Normal:** one valid candidate.
4. **Ambiguous** (fall back, two valid candidates): use the **earlier** instant
   (the first occurrence).
5. **Nonexistent** (spring forward, no valid candidate): use `local − before`.
   That is the requested time **shifted forward by the gap length** (02:30 →
   03:30 for a one-hour gap; 02:15 → 02:45 for Lord Howe's 30-minute gap).

Reminder times are restricted to 15-minute steps. Billfern's own rule is used
instead of relying on the `timezone` package's or the platform's implicit
behaviour, so results are identical everywhere and fully testable.

### 10.3 Changing time zone

- `fireAt` values are absolute instants calculated for the zone at reconcile
  time. On every resume, the zone id is compared with `lastZoneId`, and on change
  everything is recalculated, so reminders return to 09:00 local time.
- **Limitation (documented in the footnote):** if the app stays closed during
  travel, reminders fire at the instant calculated for the previous zone (09:00
  in Oslo arrives at 03:00 in New York) until Billfern is opened.

### 10.4 Fallbacks and database staleness

Billfern **never approximates future DST transitions with the current UTC
offset or abbreviation.** Resolution order:

1. **Primary:** the native IANA id (10.1), resolved in the bundled `latest_all`
   database, with the rules in 10.2.
2. **Verified platform fallback:** used only when the native id is unavailable
   or unknown to the database, or when the database disagrees with the OS (see
   staleness below). Dart's local-time conversion uses the operating system's
   own zone rules **for each individual date** (`DateTime(y, m, d, h, min)` in
   local time); it doesn't project today's offset. Each result is verified by
   converting it back to local time. Gaps and overlaps detected that way follow
   the 10.2 rules, using the OS-reported offsets of the instants either side.
3. **Deferral:** if neither (1) nor a verified (2) is available, affected
   scheduling is **deferred**. The reconcile makes no changes (existing pending
   requests stay as they are), the status card shows "Reminder times couldn't be
   confirmed. Billfern will try again.", and the next trigger retries. This
   recoverable error never blocks the UI.

- **Database staleness:** if a government changes its DST rules after the
  bundled database was built, Billfern's calculation could differ from the OS.
  At each reconcile, the database's offset for the zone at the current instant
  **and** at each planned `fireAt` is compared with the OS's offset for the same
  instants. On any mismatch the run uses the verified platform fallback (2) and
  records a non-identifying status. Updating `timezone` follows the normal
  dependency-approval process.

### 10.5 N1 interface (revision 4)

N1 defines `ZoneRules` (zone id plus the UTC offset at an instant),
`ZoneResolution` (`ZoneResolved` with its source, or `ZoneDeferred`) and
`TimeZoneResolver`. `WallClock` and the planner depend only on `ZoneRules`.
N1's tests use hand-written rule **fixtures** (Oslo, New York, Lord Howe,
Tokyo, UTC) that live in the test folder and are never used by production
code. The real IANA database adapter and platform validation are mandatory in
N2.

## 11. Permissions Flow

1. The user taps **"Turn on reminders"** in Settings, or turns on reminders for
   a subscription while permission is undetermined.
2. An in-app explanation sheet: reminders are created on this phone and nothing
   is sent anywhere; they can be changed or turned off at any time.
3. The user taps "Continue", and only then the OS prompt appears: iOS
   `requestPermissions(alert: true, badge: false, sound: true)`; Android 13+
   `requestNotificationsPermission()`.
4. Granted: `enabled = true`, legacy seeding (5.3), reconcile, then the preview
   and upcoming list. Denied: `enabled` stays false and the denied state is
   shown with guidance.
5. Every resume re-reads the status (8.4).

## 12. Deep Links and Payload Validation

### 12.1 Payload (schema 1, JSON, at most 512 bytes)

```json
{"app":"billfern","v":1,"scope":"<32 hex>","sub":"<subscription id>",
 "kind":"renewal","date":"2026-12-31","offset":3,"fpv":1,"fp":"<16 hex>"}
```

It holds no name, price, currency, email, user id or token. The subscription id
stays on the device.

**Replenishment notice (revision 4, approved):** `kind` is `replenish`, `sub`
is the sentinel `"-"`, `offset` is 0 and `date` is the notice's local fire
date. The sentinel is never interpreted as a subscription id: it is valid only
for `replenish`, and rejected for `renewal` and `annualExtra`.

### 12.2 Strict validation (taps and reconciliation)

A payload is accepted only if **all** hold:

- valid JSON object, at most 512 bytes, with exactly the listed keys
- `app == "billfern"`, `v == 1` (unknown versions are rejected), `fpv` known
- `scope` is 32 lowercase hex; `sub` matches the subscription-id format (UUID v4
  or legacy `sub_…`) and is at most 64 characters
- `kind` ∈ {`renewal`, `annualExtra`, `replenish`}; `date` is a valid
  `yyyy-mm-dd`; `offset` ∈ {0, 1, 3, 7, 14, 30}; `fp` is 16 lowercase hex
- per kind: `renewal` needs a subscription id and any listed offset;
  `annualExtra` needs a subscription id and offset 30; `replenish` needs
  `sub == "-"` and offset 0

Anything else is **malformed**: ignored for navigation and cancelled as stale
during reconciliation. Payload contents are never logged.

### 12.3 Tap handling (identity validated first)

- **Warm:** `onDidReceiveNotificationResponse`. **Cold:**
  `getNotificationAppLaunchDetails()`, processed once onboarding is complete and
  the active store has loaded.
- Taps are serialized behind any identity switch already in progress (they wait
  for the queue's current generation).

| Situation | Result |
|---|---|
| Onboarding incomplete | Finish onboarding; the payload is discarded |
| Malformed payload | Open Home; nothing else |
| `scope` ≠ active identity's `scopeId` (stale or other account) | Open Home with "This reminder was for a different account." Nothing about that identity is shown or looked up |
| `kind == replenish` | Open notification settings (`/settings/notifications`); the launch itself reconciles. The sentinel `sub` is never looked up |
| Sample mode active | Open Subscriptions with a banner: "This reminder is for your own subscriptions. Exit sample data to see it." Sample data is never searched |
| `sub` exists in the active personal repository | `AppRoutes.subscriptionDetails(id)` (Subscriptions branch, so back returns to the list). Paused or ended subscriptions show their status |
| `sub` not found | Open Subscriptions with "This subscription is no longer in your list." |

## 13. Privacy and Security

### 13.1 Rules

- Preferences, overrides, `scopeId` and `lastZoneId` are **identity-scoped and
  device-local** (never synced; approved Q2).
- Only the active identity's reminders are scheduled; previous identities'
  notifications are removed (8.1, 8.5).
- Sample subscriptions never schedule OS notifications (4.4).
- No external notification services, analytics, AI or network requests.
- Logs never contain notification text, payloads, ids, names, prices, emails or
  user identifiers.
- The OS stores scheduled notification text locally (iOS notification store, the
  plugin's Android SharedPreferences). The README discloses this, and
  `hideDetails` keeps names and prices out of it.
- The native channel exposes only the zone id and opening notification settings.
  It accepts no arguments from Dart beyond the method name.

### 13.2 Lock-screen privacy option (`hideDetails`)

- **On:** title and body never include the service name, price or date, on any
  platform. The preview and upcoming list reflect it.
- **Android:** full-detail notifications always use
  `NotificationVisibility.private`, so the lock screen is redacted even with
  `hideDetails` off on secure lock screens. **Revision 5:**
  `flutter_local_notifications` 23.0.4 has no `publicVersion` option, so the
  system's own redacted text ("Contents hidden" or similar) is shown instead
  of a custom "A subscription renews soon". With `hideDetails` on, all text is
  generic.
- **iOS:** there's no per-app lock-screen-only redaction. `hideDetails` changes
  the text everywhere, and the system "Show Previews" setting also applies. The
  caption explains this.

## 14. UI and Design

The existing design system and light-only theme are preserved: midnight
`#202020`, yellow `#FFDA69`, mint `#43C4AE`, lavender `#E7E8F4`, cream
`#F5EFEB`, Manrope, the tokens in `lib/core/theme/`, `GradientScaffold`,
`AppCard`, `ScreenHeader`, `ChoicePill`, `PrimaryButton` and `SecondaryButton`.
There are no hard-coded values and no default Material switches.

### 14.1 Entry points

- Settings → **PREFERENCES**: a "Renewal reminders" row showing the state ("Off",
  "1 and 3 days before · 09:00", "Blocked — reminders won't be delivered"). It
  opens `/settings/notifications` (`AppRoutes.notifications`, inside the
  Settings branch).
- Subscription details → the existing bell row shows the effective reminders
  and opens that subscription's control.

### 14.2 `NotificationSettingsScreen` (order)

1. `ScreenHeader` "Renewal reminders", subtitle "Get a heads-up before you're
   charged".
2. `SampleDataBanner` in sample mode, plus "Reminders come from your own
   subscriptions, never from sample data."
3. **Status card:** master switch and delivery status (9.4). When off: a value
   line and the "Turn on reminders" `PrimaryButton`. When denied: the denied
   state (14.4).
4. **When:** `ChoicePill` multi-select for 1, 3, 7, 14 and 30 days, the "On the
   renewal day" switch, and "Reminder time" opening a 15-minute
   `TimeOfDaySheet`.
5. **Annual plans:** "Extra reminder 30 days before yearly and other long
   plans".
6. **Lock screen:** "Hide names and prices", with a platform-specific caption
   (13.2).
7. **Preview:** a mock notification card (white, `AppRadius.lg`, `BillfernLogo`
   at a small size, app name, "in 3 days") using the next real renewal, or a
   generic example. It follows `hideDetails`. Semantics: "Notification preview:
   …".
8. **Upcoming reminders:** the next five planned reminders (date, time, name or
   "A subscription"), and "N more scheduled". Labelled "Not scheduled" when
   blocked.
9. **One-time note** after legacy seeding (5.3).
10. **Footnote:** delivery limitations (9), the time-zone limitation (10.3), and
    "Reminder settings are saved on this device", in `textMuted`.

### 14.3 Per-subscription control

- In the subscription form and in a bottom sheet from details: "Reminders" with
  the pills **Default** / **Off** / **Custom**.
- Custom shows the offset pills and the renewal-day switch. Offsets removed by
  the cycle clamp are disabled with a caption.
- A summary of the current default ("Default: 1 and 3 days before · 09:00").
- When reminders are globally off: "Turn on reminders" (a deliberate action,
  9.3). When blocked: the blocked status with a link to settings.

### 14.4 Permission-denied state

A cream `AppCard` with a bell-off icon tile, "Notifications are turned off for
Billfern — reminders won't be delivered", and the steps: iOS "Settings →
Notifications → Billfern → Allow Notifications"; Android "Settings → Apps →
Billfern → Notifications". It includes an **"Open Settings"** `SecondaryButton`
through the native channel:

- iOS 16+: `UIApplication.openNotificationSettingsURLString`; iOS 15:
  `openSettingsURLString`
- Android 8+: `Settings.ACTION_APP_NOTIFICATION_SETTINGS`; Android 7:
  `ACTION_APPLICATION_DETAILS_SETTINGS`

It refreshes on resume.

### 14.5 New shared components

| Component | Purpose |
|---|---|
| `AppSwitch` | Billfern-styled switch: midnight track when on, lavender when off, white thumb, a 48 px target, `Semantics(toggled:)` |
| `SettingsToggleRow` | Label, optional caption and `AppSwitch` as one semantics node |
| `TimeOfDaySheet` | A 15-minute-step time picker in a bottom sheet, using the locale's 12/24-hour format |

Each gets a widget test.

### 14.6 Accessibility

- Header semantics on section titles; `container: true` toggles with label,
  value and `toggled`.
- Touch targets are at least 48 px; AA contrast tokens (`textMuted` for small
  text, no mint text on light backgrounds).
- Status changes are announced through a live region.
- Overflow sweep on iPhone SE, 13 mini, 16 and 16 Pro Max at 1.0× and 1.35×
  text.

### 14.7 N4 implementation (revision 7)

- **Navigation:** Settings → PREFERENCES → "Renewal reminders" (below
  "Display currency") opens `/settings/notifications`
  (`AppRoutes.notifications`, inside the Settings branch; back returns to
  Settings). The row shows "Off", "1 and 3 days before · 9:00 AM" (the
  device's 12/24-hour format), "No reminder days selected", "Blocked —
  reminders won't be delivered" (on, but the last reconcile found
  notifications refused) or "Not available on this device". The Settings
  footer now reads "Premium plans are coming soon."
- **Screen** (`NotificationSettingsScreen`), in order: header and subtitle;
  sample banner and note (sample mode); status card (master `AppSwitch`,
  live-region status line, "Turn on reminders", "Allow notifications" or
  "Try again"); the denied card (14.4) whenever permission is refused; WHEN
  (offset pills, "On the renewal day", "Reminder time"); YEARLY PLANS; LOCK
  SCREEN (platform caption, 13.2); PREVIEW; UPCOMING REMINDERS (only while
  reminders are on); the footnote (device-local, 60 days and 48 at a time,
  long absences, time-zone changes, delivery depends on the phone's
  settings).
- **Three separate facts.** The preference (`enabled`), the OS permission
  (`notificationPermissionProvider`, read without prompting when the screen
  opens, on resume while it is open, after "Open Settings" and after a
  request) and the scheduling result (`ReminderScheduleStatus`) are shown
  separately. "Reminders are on" appears only after a reconcile confirmed
  the schedule; while a reconcile is pending or running
  (`reminderUpdatingProvider`), or the last result predates the current
  settings, the card says "Updating reminders…".
- **Status lines:** off; permission required; blocked; checking; couldn't
  check (retry); updating; on with N reminders set for the next 60 days;
  on with none due; some couldn't be set (retry); couldn't be updated
  (retry); waiting for the time zone (retry); finishing a cleanup
  (isolation pending, retry); not available on this device. None promises
  delivery or shows payloads, scopes or errors.
- **Permission flow (11):** "Turn on reminders" (or the master switch)
  reads the permission. Granted: enabled. Never asked: the explanation sheet
  ("Not now" asks nothing); "Continue" shows the system prompt through
  `ReminderSchedulingController.requestPermission`; granted enables,
  refused leaves reminders off and shows the denied card. Already refused:
  no prompt, the denied card with "Open Settings" (native channel); the
  status is re-read on return. Unsupported: explained, the switch is
  disabled. One flow at a time; a second tap never shows the prompt twice.
  Nothing requests permission on launch or when Settings opens. A later
  revocation keeps the stored preference (reported as blocked).
- **Persistence:** `NotificationSettingsController` applies each change to
  the latest stored preferences inside the scheduler's queue
  (`NotificationScheduler.updatePreferences`), so rapid edits compose and a
  reconcile's own writes (scope, zone, legacy seeding) are never lost. The
  repository and identity generation are captured when an action starts; a
  change that outlives an identity switch writes nothing (`stale`). A
  successful write requests a debounced reconcile; a failed write changes
  nothing and shows "Couldn't save that change. Try again." Unchanged values
  write nothing. Per-subscription records (including imported legacy
  choices) are never touched, and `Subscription.reminder` is never written.
  `LocalStore.notificationSettings` is typed as the repository interface.
- **Empty selection:** allowed. With no default day and no renewal-day
  reminder, the WHEN card explains that subscriptions using the default get
  only the annual 30-day reminder (or none when that is off); the Settings
  row reads "No reminder days selected". Subscriptions with their own
  (imported) choice keep it.
- **Preview:** always an illustrative "Example Music" at 9.99 in the
  display currency (never a real subscription, a deliberate deviation from
  14.2 item 7), built with `ReminderCopy.renewal` for the nearest chosen day
  (the renewal day, or 3 days when nothing is chosen), the chosen time and
  `hideDetails`, with a platform caption. Semantics: "Notification preview:
  …". Nothing is scheduled or delivered.
- **Upcoming list:** the five nearest confirmed renewal reminders from the
  last scheduling run (`ReminderScheduleStatus.upcoming`: fire time and the
  notification's own privacy-aware title), "N more scheduled", and "Later
  reminders are added whenever you open Billfern" when some are beyond the
  window or cap. Deviation: when notifications are blocked, nothing is
  planned, so the card says "Not scheduled: notifications are blocked"
  instead of listing would-be reminders.
- **Shared components (14.5):** `AppSwitch` (midnight/lavender track, white
  thumb, `AppShadows.switchThumb`, 48 px target, toggled semantics),
  `SettingsToggleRow` (one node: label, caption as value, toggled state;
  the whole row toggles) and `showTimeOfDaySheet` (hour, 00/15/30/45 and
  AM/PM pills following `alwaysUse24HourFormat`, a live "Reminders at …"
  line). `ClockTime` formats minutes of the day.
- **Deferred to N5:** the one-time note after legacy seeding (14.2 item 9),
  with the per-subscription control it explains.
- **`ChoicePill`** now exposes its tap action to screen readers and has a
  48 px minimum width (short labels such as hour "1"), so the time sheet and
  offset pills are activatable with assistive technology.
- **Validation (CI only, no local runs):** Flutter CI run 47379638768 on
  `14939fb`: 883 passed, 0 skipped, 0 failed (65 new N4 tests; `MIN_TESTS`
  883); Android APK build 47378585654 and unsigned iOS Simulator build
  47378585804 on `c019781` (the same `lib/`). **Outstanding:** a visual
  review of the screen on the Billfern Simulator or a device, VoiceOver and
  TalkBack checks, the real permission prompt, "Open Settings" and the
  return refresh on both platforms, and the N2 runtime spike. Widget tests
  are not proof of on-device behaviour.

### 14.8 N5 implementation (revision 8)

**Approved scope addition (2026-12-04):** a functional notification centre
behind the dashboard bell, in addition to the planned N5 content
(per-subscription control, validated tap routing, warm and cold launches).
Notifications, the centre and per-subscription reminders are free.

- **Bell:** the dashboard bell opens `/notifications`
  (`AppRoutes.notificationCentre`, nested in the Home branch, so the
  floating navigation stays and back returns to the dashboard). The
  "Renewal reminders are coming soon." snackbar (`showComingSoon` in
  `DashboardScreen`) is removed. The bell keeps its existing dot, which
  means **renewals due within a week** (`dueSoonRenewalsProvider`), never
  unread notifications; there is no unread model and no badge count.
- **Notification centre** (`NotificationCentreScreen`):
  - header (settings shortcut), subtitle, sample banner and note
  - the N4 status card and denied card (shared as `ReminderStatusCard`
    and `ReminderDeniedCard`) and the same deliberate flow
    (`ReminderPermissionFlow` mixin, shared with the settings screen);
    opening never requests permission, permission is re-read on resume
  - **off:** a "Know before you pay" card explaining reminders, with
    "Turn on reminders"
  - **SCHEDULED REMINDERS:** every reminder the OS confirmed in the last
    run (`ReminderScheduleStatus.scheduled`, at most 48): logo and name
    (looked up in the active identity's personal repository), "Renews
    [date] · [price in its own currency]", "Reminder [date · time] ·
    [N days before | On the renewal day | 30 days before · yearly plan]";
    rows open the subscription's details. A reminder whose subscription
    was removed since the run is shown as "A subscription" and opens
    nothing. With `hideDetails` on, a note says names are shown in the app
    only. Sample mode lists no sample data and rows open nothing.
  - states without a list: permission required, blocked ("Nothing is
    scheduled…"), checking/updating ("Updating reminders…", no spinner),
    permission unreadable, update failed / zone deferred / isolation
    pending ("couldn't be confirmed yet", with "Try again" on the status
    card); **empty** ("No reminders in the next 60 days", not an error, with
    "Change reminder days"); partial lists only confirmed reminders
  - ABOUT NOTIFICATIONS: scheduled reminders vs upcoming renewals (in
    Subscriptions) vs delivered notifications (the phone's notification
    centre; **Billfern keeps no delivered history**), plus the N4 footnote
  - "Reminder settings" (header and bottom) go to `/settings/notifications`
- **Confirmed list:** the scheduler records `scheduled` (all confirmed
  renewal and annual reminders, nearest first; never the replenishment
  notice) from reminders the OS accepted in this run **and** the verify
  step found pending; `UpcomingReminder` now carries `subscriptionId`,
  `renewalDate` and `offsetDays`. `upcoming` stays the first five.
- **Per-subscription control (14.3):**
  - Details: the "Reminders" row shows what is in force ("1 and 3 days
    before", "Off", "None while paused") and where it comes from
    ("Default: follows your reminder settings", "Custom for this
    subscription", "Off for this subscription", "Kept from your earlier
    reminder choice"), plus "Renewal reminders are off…" when off
    globally. It opens a sheet with Default / Off / Custom pills, the
    current default ("Default: 1 and 3 days before"), Custom day pills
    (days not shorter than the billing period are omitted with "Not
    available for this billing period: …"), "On the renewal day", an
    empty-selection note, the legacy explanation, the blocked or
    globally-off note, "Done" and "Reminder settings". Changes are stored
    immediately; a failed write shows "Couldn't save that change. Try
    again." and keeps the previous choice. Sample subscriptions are
    read-only ("None for sample data").
  - Form: the legacy chip row ("Saved now; notifications arrive in a
    later update.") is replaced by a "Reminders" row opening the same
    sheet in draft mode. New subscriptions start on Default and store an
    explicit Default record after saving; edits store a record only when
    the choice changed, so an imported choice kept as is stays imported.
    `Subscription.reminder` is never written (the draft keeps the stored
    value; new subscriptions keep the model default, which is ignored
    because a record exists).
  - `SubscriptionRemindersController` writes through
    `NotificationScheduler.setOverride`: queued, generation- and
    repository-checked, only for the active identity's current personal
    subscriptions (sample, deleted, ended and other-identity ids return
    `stale`), then a debounced reconcile. Without a local store (widget
    tests) choices are session-only.
  - **Legacy note (14.2 item 9):** the settings screen shows "N
    subscriptions keep the reminder you chose for it earlier…" while any
    current subscription still has an imported (or not yet imported)
    legacy choice. Deviation: it is a persistent explanation rather than a
    dismissible one-time note, so no extra device state is stored.
- **Tap routing (12.3):** `NotificationTapListener` (in `app.dart`'s
  builder) subscribes to `NotificationGateway.taps` and, after the first
  frame, takes the launch tap through `NotificationScheduler.takeLaunchTap`
  (queued, initializes the plugin, never prompts). Each tap is handled in
  order, after `NotificationScheduler.idle()` (every queued operation,
  including an identity change in progress), then validated by the pure
  `NotificationTapResolver` against the identity active at that moment
  (its store's scope): onboarding incomplete → discarded; malformed → Home;
  other or missing scope → Home + "This reminder was for a different
  account."; replenish → reminder settings; sample mode → Subscriptions +
  notice (never searched); found → details in the Subscriptions branch;
  not found or ended → Subscriptions + "This subscription is no longer in
  your list." The last eight validated taps are remembered by notification
  id and payload, so a launch tap reported again as a warm tap never
  navigates twice. Nothing is persisted or logged.
- **Accessibility:** rows are single buttons with a full label (name,
  renewal, reminder time); headers are marked; status lines are live
  regions; small copy drawn directly on the gradient uses
  `AppColors.textMutedOnGradient` (5.3:1), because `textMuted` measured
  4.34–4.46:1 on the darker gradient stops. Tap-target, label and contrast
  guidelines are asserted in widget tests; VoiceOver and TalkBack are N6.
- **Validation (automated and compiled only):** 89 new tests; CI on `5e48e6a`: Flutter CI 47403945742 (push) and 47403959387 (pull request): 972 passed, 0 failed, 0 skipped; iOS Simulator build 47403959420 and Android APK 47403959407 green (the Android run was re-run after a Maven Central 429). No runtime check has been performed.

### 14.9 N6 audit and hardening (revision 9)

The implementation was audited on 2026-12-05 against sections 5–14 and 21
(bell, centre, global and per-subscription settings, native adapter,
permission, scheduling, payloads, warm and cold taps, isolation, privacy,
sample mode, accessibility, recovery, limits, time zones, wording).

**Defects found and fixed:**

| # | Requirement | Defect | Fix | Regression tests |
|---|---|---|---|---|
| D1 | 8.4: "Ended or deleted: the override is removed by housekeeping" | `removeStaleOverrides` existed but was never called, so records of deleted or ended subscriptions stayed in the identity file forever | The reconcile runs it (after the permission check, before the legacy import); best effort: a failure never blocks scheduling and is retried next run | `notification_scheduler_n5_test.dart` (deleted record removed and its reminders cancelled; failed cleanup still schedules) |
| D2 | 9.4: "Each subscription's reminder row shows Blocked" | The details row said nothing when notifications were blocked (only the sheet did) | `SubscriptionReminderCopy.summary(blocked:)`; the row reads permission without prompting and shows "Blocked — reminders won't be delivered" (globally off still wins) | `subscription_reminder_copy_test.dart`, `subscription_reminder_ui_test.dart` (never prompts) |

**Validation (automated and compiled only):** 4 new tests; CI on `370f21a`: Flutter CI 47560962844 (push) and 47560966881 (pull request), 976 passed, 0 failed, 0 skipped; Android APK 47560962815 and iOS Simulator 47560962995 green. No runtime check performed.

**Checked without defects:** foreground presentation (Darwin
`defaultPresent*` and per-notification `present*` alert, banner, list,
sound; no badge), no logging anywhere in the feature, payload strictness
(12.2), tap rules (12.3) including identity changes in progress, the
48 cap and lead time, time-zone resolution and per-`fireAt` checks,
`hideDetails`, Android private visibility, sample isolation, erase (a new
file gets a new scope), permission re-read on resume, contrast on the
gradient (fixed in N5).

**Documented deviations (kept, wording-level):**

- 14.3: when reminders are globally off, the per-subscription sheet
  explains it and links to Reminder settings (where "Turn on reminders"
  and the explanation live) instead of embedding the permission flow in a
  bottom sheet. The sheet never prompts.
- 14.3: days not shorter than the billing period are omitted with a
  caption naming them, rather than shown disabled.
- 14.3: the default summary in the sheet omits the reminder time
  ("Default: 1 and 3 days before"); the time is on the settings screen.
- 12.3: an ended subscription's tap opens the Subscriptions list with
  "This subscription is no longer in your list." (ended records have no
  details screen), not a details screen with its status.
- 14.2 item 9: the legacy note is persistent, not one-time (N5).

## 15. Native Configuration (N2, implemented)

### 15.1 Android

- `AndroidManifest.xml` (the app's):
  - `RECEIVE_BOOT_COMPLETED`. `POST_NOTIFICATIONS` comes from the plugin's
    manifest and may be repeated for clarity.
  - `ScheduledNotificationReceiver` (`exported="false"`)
  - `ScheduledNotificationBootReceiver` (`exported="false"`) with the four boot
    and replace intent filters (3.1)
  - **no** exact-alarm or full-screen-intent permissions
- `android/app/build.gradle.kts`: `compileSdk = 37`,
  `isCoreLibraryDesugaringEnabled = true`, and
  `coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")`.
- `android/settings.gradle.kts`: AGP 9.1.1, only if the N2 compatibility check
  confirms it's necessary (D14).
- **Small icon:** a neutral monochrome bell vector drawable
  (`res/drawable/ic_stat_reminder.xml`, white on transparent; approved decision
  D8), not derived from the Billfern logo.
- `MainActivity.kt`: the `com.billfern.app/device` channel (`timeZoneId`,
  `openNotificationSettings`).

### 15.2 iOS

- `AppDelegate.swift`:
  - set `UNUserNotificationCenter.current().delegate` in
    `application(_:didFinishLaunchingWithOptions:)`
  - register the `com.billfern.app/device` channel in
    `didInitializeImplicitFlutterEngine` (UIScene lifecycle)
  - add `FlutterLocalNotificationsPlugin.setPluginRegistrantCallback` there only
    if the N2 spike shows it's needed (it's for background actions, which Phase 7
    doesn't use)
- No push entitlement, capability or `Info.plist` key is needed for local
  notifications.

### 15.3 CI (approved decision D11)

- A new GitHub Actions job builds an **Android debug APK** with the pinned
  Flutter 3.47.2, installing Android SDK platform 37. It uses no secrets and
  uploads no artifacts.
- The existing Flutter CI suite and `MIN_TESTS` are raised with the new tests.
- **iOS (revision 6):** `ios-build.yml` builds the app for the iOS Simulator
  (`flutter build ios --simulator --debug --no-codesign`) on the standard
  `macos-26` runner (free for public repositories), with the same branch and
  path filters plus manual runs, read-only permissions, concurrency
  cancellation and a 45-minute timeout. It checks the bundle id, the minimum
  iOS version (15.0), the absence of the `remote-notification` background
  mode and of any `aps-environment` entitlement, and that
  `flutter_local_notifications` and the `com.billfern.app/device` channel
  are linked. No secrets, signing, uploads or deployment. First green run:
  47322022411 (Xcode 26.6, iOS Simulator SDK 26.5). A build is not proof of
  delivery.

Platform folders change only in N2 and N5, as listed here.

### 15.4 N2 implementation notes (revision 5)

- **AGP:** stays 9.1.0. The CI debug APK build (compileSdk 37, desugaring)
  passes, so the 9.1.1 upgrade isn't necessary (D14).
- **Scheduling instant:** `fireAt` (computed with the rules in 10.2) is
  passed to `zonedSchedule` as a `TZDateTime` in the `UTC` location. iOS
  (`NSTimeZone`) and Android (`ZoneId`) then fire at that exact instant and
  never re-apply their own zone database to Billfern's times. A zone change
  is handled by recalculating (10.3).
- **Permission state:** neither platform's plugin API tells "never asked"
  from "refused". Revision 6 (N3): whether a request was ever made is
  persisted at **device level** (`PermissionRequestHistory`,
  `shared_preferences` key `notification_permission_requested`), because
  the OS permission belongs to the installation, not an account. A disabled
  state reads `notDetermined` before any request and `denied` after one
  (refused, or granted and later turned off), also after a restart. The OS
  stays the source of truth for the current authorization; failed or
  unanswered requests aren't recorded. A request after an earlier refusal
  returns immediately without a prompt.
- **Taps (revision 6, N3):** `NotificationTapBuffer` keeps taps that arrive
  before anything listens. It holds at most 8 taps (oldest dropped first),
  in memory only and with decoded payloads only (no text). It delivers each
  validated response once, including when a launch tap is reported again as
  a warm tap, and is cleared on every identity change. Nothing navigates
  from it until N5, which keeps the final identity and destination
  validation (12.3).
- **Opening settings:** through the approved native channel (D6), not the
  plugin's `openAppNotificationSettings`.
- **iOS:** no `setPluginRegistrantCallback`; it is only needed for background
  notification actions, which Phase 7 doesn't use.
- **Fake gateway:** implemented in N3 (`test/features/notifications/
  fake_notification_gateway.dart`), with failure injection, a call log, a
  concurrency probe and mid-call hooks; N2's adapter tests drive the real
  plugin over a mocked channel.
- **Not yet performed:** the simulator spike (18, N2 acceptance), any
  delivery or tap test, and reading the zone id on a device.

## 16. Testing Strategy

All **534** existing tests are preserved. New tests use the existing helpers
(`appTestOverrides`, `pumpBillfern`, the fixed clock on Tue 24 Nov 2026 09:00,
en_US).

### 16.1 Domain (pure, injected clock and location)

- **Planner:**
  - the defaults {1, 3}, 09:00, annual extra on and renewal day off
  - each offset, the renewal day, and the annual-extra merge with 30
  - override modes and legacy seeding (each mapping)
  - the cycle clamp (weekly, monthly, quarterly, yearly, custom)
  - never in the past (at the 60-second margin)
  - the window edge (day 60 included, day 61 excluded)
  - the **48 cap with nearest-first priority, including the replenishment
    notice**; the notice only when something won't be scheduled; at most one;
    **never displacing a reminder that fires before it** (cap reached → 47 + the
    notice at the 48th reminder's time; window-only truncation → no
    displacement)
  - legacy `oneDayBefore` → custom {1}; no write-back to `Subscription.reminder`
  - paused and ended subscriptions
- **Billing boundaries:** month-end anchors (31 Jan → 28/29 Feb → 31 Mar), 29
  February anchors, leap years, year boundaries. Dates come from
  `billingDatesBetween`.
- **Ids:** stability under unrelated edits, **forced collisions** resolving
  deterministically with no shared id, scope separation.
- **Fingerprints:** change on time, zone, content, privacy and locale; version
  mismatch.
- **Copy:** every case, `hideDetails` (no name, price or date), original currency,
  banned phrases.
- **Payload validation:** round trip; every rejection rule (extra keys, wrong
  types, oversize, unknown `v` or `fpv`, bad scope, id, date or offset); no
  financial fields.
- **Wall clock and time zones (named zones):**
  - Europe/Oslo and America/New_York spring gaps and autumn overlaps
  - Australia/Lord_Howe (30-minute DST)
  - a zone without DST
  - nonexistent times shift forward by the gap; ambiguous times take the
    earlier instant
  - zone change → recalculation; unknown id → verified platform fallback;
    database/OS offset mismatch at a planned `fireAt` → fallback; neither
    available → deferral (no changes, recoverable status); no code path uses
    only the current UTC offset

### 16.2 Queue and reconciler (fake gateways, fake clock)

- Exact plan scheduling; an idempotent second run.
- Duplicate prevention; the verify step removes extra same-key requests and
  enforces 48.
- Every lifecycle row in 8.4.
- **Partial failures:** a schedule failing midway (the rest continue, the next
  reconcile completes it); `pending()` failing (no changes, status shown);
  `cancelAll` failing during a switch (`isolationPending`: nothing scheduled
  for the new identity; later retries clear it only after `pending()` shows no
  foreign scope).
- **Identity:**
  - the generation increments before `cancelAll`
  - an in-flight reconcile for the old identity stops at its next check and
    schedules nothing more
  - nothing from the old identity remains (pending or delivered)
  - sign-out, expiry, deletion and erase
- **Sample isolation:** demo subscriptions never scheduled; personal reminders
  unchanged while browsing sample data.
- Permission denied, revoked or granted; never requested without a user action.
- Serialization: operations never overlap; debounce and coalescing.

### 16.3 Widgets and navigation

- Settings screen states (off, on, denied, unsupported, sample, update failure),
  pills, time sheet, lock-screen toggle, preview, upcoming list, one-time note.
- Per-subscription control: Default, Off and Custom, clamp captions, blocked
  state.
- **Deep links:** warm and cold to details and back to the list; scope mismatch;
  malformed payload; sample mode; deleted subscription; replenish; incomplete
  onboarding; a tap during an identity switch.
- Accessibility guidelines, toggle semantics, live region, and the overflow
  sweep extended to the new screen.

### 16.4 Persistence

- A real sembast file database across restarts (preferences, overrides,
  `scopeId`); per-identity isolation; erase and deletion; corrupt records
  skipped and left in place.

### 16.5 CI and manual validation

- Full regression in GitHub Actions (format, analyze, the whole suite, no
  skips), and the Android debug APK job (D11).
- **Manual validation** (N6, after resource checks; no physical iPhone unless
  approved):
  - **iOS Simulator** (Billfern Simulator): the deliberate permission prompt;
    delivery via a **debug-only** short-offset hook; foreground presentation;
    warm and cold taps to details; lock-screen privacy text; the denied state
    and "Open Settings"; a time-zone change via simulator settings.
  - **Android emulator**, if resources allow on the 8 GB Mac: permission, delivery,
    `adb reboot` restore, Doze (`adb shell dumpsys deviceidle force-idle`),
    taps, the redacted lock screen.
  - Results are reported honestly as performed, failed or not performed.

## 17. Documentation Requirements

- `CLAUDE.md`: current phase, notifications architecture, queue, generation and
  reconciler rules, time-zone rules, native configuration, tests.
- `README.md`: the free renewal-reminder feature, defaults, limitations
  (delivery, long absences, travel), privacy (local only; text stored by the
  OS; lock-screen option), validation status.
- This specification: a status section after N6.

## 18. Milestones

Each milestone needs explicit approval, ends with CI green, and updates
documentation. **None starts before Phase 6A is validated and merged.**

| Milestone | Content | Acceptance |
|---|---|---|
| **N0 — Specification and architecture** ✅ | This document; decisions | **Specification-approved 2026-12-03**; every decision in section 22 approved |
| **N1 — Notification domain and preferences** ✅ | Preferences, overrides (explicit Default), legacy import, identity-scoped stores, `ReminderPlanner`, `WallClock` (DST rules) over the `ZoneRules` interface, `ReminderCopy`, payload codec and validation, ids and fingerprints, gateway and resolver interfaces | Pure Dart: no UI, no native code, no dependency change, nothing scheduled. Tests 16.1 (time zones with fixtures) and 16.4. Existing tests unchanged |
| **N2 — Native notification integration** 🟡 implementation-complete; runtime validation outstanding | `timezone` promoted to direct with the bundled `latest_all` database and its `ZoneRules` adapter (moved from N1, revision 4), the verified platform fallback, IANA validation on the simulator; gateways (plugin, no-op, fake), the native channel (zone id, settings), initialization, Android manifest, `compileSdk 37` (D15), desugaring, AGP 9.1.1 if confirmed necessary (D14), bell icon, iOS delegate under UIScene, Android APK CI job | Spike in the Billfern Simulator: one test notification shown and tapped; zone id read; CI APK build green |
| **N3 — Scheduling and reconciliation** 🟡 implemented; runtime validation outstanding | Operation queue, identity generations, reconciler, failure recovery, triggers (data, resume, midnight, zone, permission), identity hooks in `LocalStoreController` and `AuthController`, cap, replenishment notice | Tests 16.2 |
| **N4 — Notification settings UI** 🟡 implemented; visual and native review outstanding | Settings screen, Settings row, deliberate permission flow, denied and delivery status, preview, upcoming list, `AppSwitch`, `SettingsToggleRow`, `TimeOfDaySheet` | Widget, accessibility and overflow tests |
| **N5 — Subscription integration, deep links and notification centre** 🟡 implemented; runtime validation outstanding | Per-subscription control (replacing the legacy chip row), validated tap routing, warm and cold launches, and (approved scope addition) the notification centre behind the dashboard bell (14.8) | Deep-link, form and centre tests; no change to `Subscription`, codec or SQL |
| **N6 — Validation and hardening** | Specification audit, CI regression, manual iOS (and, if feasible, Android) validation, documentation, final report | Every item reported as passed, failed or not performed |

### 18.2 N6 validation plan (prepared with N5)

Status labels: **automated** (unit and widget tests in CI), **compiled**
(CI native builds), **runtime** (observed on a simulator, emulator or
device). Nothing below is marked passed until it has been observed.

| # | Check | Platform | Kind | Status |
|---|---|---|---|---|
| V1 | Spec audit of sections 5–14 against the code | — | review | to do |
| V2 | Full regression, analyzer and format in CI | — | automated | passed in CI (972 tests, run 47403945742) |
| V3 | Android APK and unsigned iOS Simulator builds | both | compiled | passed in CI (47403959407, 47403959420) |
| V4 | Permission prompt appears only after "Continue" (settings and centre) | iOS Simulator, Android | runtime | not performed |
| V5 | A reminder is delivered at the expected local time (debug-only short-offset hook, to be approved) | iOS Simulator, Android | runtime | not performed |
| V6 | Foreground presentation | both | runtime | not performed |
| V7 | Warm tap → details; back → list | both | runtime | not performed |
| V8 | Cold-start tap → details after launch | both | runtime | not performed |
| V9 | Replenishment notice tap → reminder settings | both | runtime | not performed |
| V10 | Stale tap after sign-out / sign-in → Home with notice | both | runtime | not performed |
| V11 | Denied state, "Open Settings" opens the system page, return refreshes | both | runtime | not performed |
| V12 | Device IANA zone id read; time-zone change reschedules on next open | iOS Simulator, device | runtime | not performed |
| V13 | Lock-screen privacy: `hideDetails` text; Android redacted lock screen | both | runtime | not performed |
| V14 | Android reboot restores pending reminders (`adb reboot`) | Android emulator | runtime | not performed |
| V15 | Doze (`dumpsys deviceidle force-idle`) delivery is late, not lost | Android emulator | runtime | not performed |
| V16 | VoiceOver: settings, centre, sheet, details row | iOS | runtime | not performed |
| V17 | TalkBack: same screens | Android | runtime | not performed |
| V18 | Visual review: settings, centre, sheet, form row, small screens | iOS Simulator | runtime | not performed |
| V19 | Pending count never above 48; no duplicates after repeated opens | both | runtime | not performed |

Resource rules (CLAUDE.md) apply: the Billfern Simulator only, one
platform at a time, resource checks first. Phase 7 is not merged while V4–
V19 are outstanding unless the user approves a documented development-only
exception.

### 18.3 N6 manual runtime checklist (for the user)

Prepared 2026-12-05. **Nothing here has been performed.** Record each
result as passed, failed (with what happened) or not performed, with the
date, device and OS version. Never mark a check passed without seeing it.

**Before starting (resources):** close heavy apps, check free memory and
storage (`df -h /`, at least 15 GiB before a build), use only the existing
Billfern Simulator, one platform at a time. Use a test guest or a
`billfern-test-` account, never personal data you want to keep.

**Making a reminder fire soon (no debug code needed):** in Reminder
settings set the time to the next quarter hour at least 2 minutes ahead,
turn on "On the renewal day", then add a subscription whose next renewal
is **today**. Its renewal-day reminder fires at that time. Open the
notification centre to confirm it is listed before locking the screen.

#### A. Already covered by automated tests (CI, no action)

Planner, ids, payloads, wall-clock and DST rules, the reconcile (cap 48,
duplicates, failures, isolation), tap resolution, settings, centre and
sheet UI states, guideline checks for tap targets, labels and contrast,
overflow sweeps. These prove logic, not OS behaviour.

#### B. iOS Simulator (existing Billfern Simulator)

| # | Steps | Expected |
|---|---|---|
| S1 (V4) | Needs a Billfern that has never asked: a fresh install (uninstalling deletes Billfern's data on the simulator, so do it only with test data). Open Settings → Renewal reminders, then the bell → notification centre | No system prompt on launch or when either screen opens |
| S2 (V4) | Tap "Turn on reminders" → read the sheet → "Not now" | No prompt; reminders stay off |
| S3 (V4) | "Turn on reminders" → "Continue" | System prompt appears once; Allow → status "Reminders are on…" after a moment |
| S4 (V5, V6) | Create the "fires soon" subscription; keep Billfern in the background | Banner at the chosen time with the name, price and "today" wording |
| S5 (V6) | Repeat with Billfern open in the foreground | Banner still shown (foreground presentation) |
| S6 (V7) | Tap the delivered banner while Billfern runs in the background | The subscription's details open in the Subscriptions tab; back → list |
| S7 (V8) | Schedule another; quit Billfern from the app switcher; tap the banner | Billfern launches and opens the details once |
| S8 (V11) | Simulator Settings → Notifications → Billfern → off; return to Billfern | Blocked card, "Blocked — reminders won't be delivered" on the settings row, the centre and the subscription's Reminders row; "Open Settings" opens Billfern's notification settings; turning them back on and returning refreshes the status |
| S9 (V13) | Turn on "Hide names and prices"; let a reminder fire on the lock screen (Device → Lock) | No name, price or date in the notification |
| S10 (V18) | Visual review: settings, centre (on, off, empty, list), details Reminders row and sheet, form row, small screen (iPhone SE) and large text | Matches the design system; nothing clipped |
| S11 (V19) | Open and close Billfern several times | The centre's count stays the same; no duplicate banners |
| S12 (V10, partial) | Schedule as guest; sign in to a test account before it fires | The guest's reminder is removed; nothing from the guest fires under the account |

#### C. Physical iPhone required

| # | Why not the simulator | Steps / expected |
|---|---|---|
| D1 (V12) | The simulator follows the Mac's time zone | Settings → General → Date & Time → set a different zone manually; reopen Billfern → reminders move to 9:00 local; the zone id is read |
| D2 (V16) | VoiceOver isn't available in the Simulator | Navigate settings, centre, sheet and details row: every control announced with role and value; status changes announced |
| D3 (V13) | "Show Previews" behaviour on a real lock screen | With previews "When Unlocked", locked notification shows no content |
| D4 (V9, V19) | The notice fires days later, at the 48th reminder's time, so its tap can't be triggered quickly (the cap itself can be checked on the simulator) | Add 16 or more monthly subscriptions with 1 and 3 days; the centre lists 47 reminders and the 'later' note; when the notice is delivered, tapping it opens Reminder settings |
| D5 (V10) | Real account switching with delivered notifications | Delivered reminders of a previous account are removed after sign-in; tapping a stale one opens Home with "This reminder was for a different account." |

#### D. Android device (or emulator when resources allow)

| # | Steps | Expected |
|---|---|---|
| A1 (V4) | Android 13+: as S1–S3 | No prompt until "Continue"; then the POST_NOTIFICATIONS prompt |
| A2 (V5–V8) | As S4–S7 | Delivery may be a few minutes late (inexact by design); taps route correctly, cold start included |
| A3 (V11) | App info → Notifications off | Blocked states; "Open Settings" opens Billfern's notification settings |
| A4 (V13) | Secure lock screen, "Hide sensitive content" | Redacted system text on the lock screen; with "Hide names and prices" all text generic |
| A5 (V14) | Schedule, then `adb reboot` (or restart the phone) without opening Billfern | Pending reminders still fire after reboot |
| A6 (V15) | `adb shell dumpsys deviceidle force-idle` across a fire time | Delivered late, not lost |
| A7 (V17) | TalkBack on: settings, centre, sheet, details row | Controls announced with role and state |
| A8 (V12) | Change the time zone in system settings; reopen Billfern | Reminders move to the new local time |

#### E. Release blockers

V4–V19 above, plus: no runtime check may be reported as passed without
evidence. Phase 7 isn't merged until they are done or the user approves
a documented development-only exception.

### 18.1 Requirements added after N2 (revision 6)

| Requirement | Milestone |
|---|---|
| Persist the permission-request history at device level, so a refusal isn't shown as "never asked" after a restart; the OS stays the source of truth; never request automatically (15.4) | N3 (gateway and storage); N4 shows it |
| Bounded, in-memory, de-duplicated tap buffer between plugin initialization and listener registration, cleared on identity changes (15.4) | N3 |
| Final identity and destination validation of every tap before any navigation (12.3); never navigate from an unvalidated payload | N5 |
| Notification cleanup failures never block sign-out, deletion or erase; `isolationPending` persists across restarts; identity invalidation is never debounced (8.6) | N3 |
| Unsigned iOS Simulator build in CI (15.3) | N2 validation (done before N3) |

## 19. Risks

| Risk | Impact | Mitigation |
|---|---|---|
| No background execution | Reminders stop after about 60 days without opening the app | Replenish on every launch and resume; one replenishment notice; documented |
| OS delays or suppression (Focus, Doze, battery managers, force stop) | Late or missing reminders | Approximate by design, neutral copy, no guarantees, delivery status shown |
| `compileSdk 37` not the Flutter 3.47.2 default | Build failure until set | Set explicitly in N2; CI installs platform 37 |
| AGP 9.1.0 below the plugin's recommended 9.1.1 | Possible build or desugaring issues | D14; verified by the CI APK job |
| UIScene lifecycle integration | Taps or foreground presentation not handled | N2 spike before feature work; README UIScene guidance |
| The pending API lacks the scheduled time | Undetected stale schedules | Versioned schedule fingerprint in the payload; verify step |
| Partial plugin failures | Missing or extra reminders | Isolated operations, verify step, retry on the next reconcile, status card |
| Race between identity switch and scheduling | Old account's reminders scheduled | Serial queue, generation checks before each schedule, cancel-all, foreign-scope cleanup |
| Bundled tz database older than OS rules | An hour off after a rule change | Per-instant offset cross-check; verified platform fallback; deferral if unresolved |
| Traveller doesn't open the app | Reminder at an odd local hour | Recalculate on resume; documented |
| Legacy `oneDayBefore` preserved as custom {1} | Those subscriptions don't follow the new defaults until the user switches | Approved Q1; one-time note explains how to switch to Default |
| OS cancellation failure on identity change | Old notifications briefly visible | `isolationPending` blocks new scheduling until verified; documented OS limits; harmless taps |
| 8 GB development Mac | Simulator and emulator can't run together | Sequential validation; resource checks; CI build |

## 20. Scope Restrictions

Not in Phase 7 (initial implementation):

- Remote push, Firebase, Edge Functions, or server scheduling.
- Changes to `Subscription`, `SubscriptionCodec`, sync payloads or SQL; any
  Supabase change or migration.
- Trial reminders (D9), background tasks, exact alarms, notification actions,
  digests, preference sync.
- Paywalling any part of renewal reminders (they are free).
- AI or OpenAI, monetization, Track 2, a dark theme.
- Flutter SDK or dependency upgrades without approval.

## 21. Definition of Done

- Every in-scope requirement is implemented and every approved decision is
  respected.
- `dart format` produces no changes, `flutter analyze` is clean, the full suite
  passes in CI with no skips (530 existing tests plus the new ones), and the
  Android debug APK builds in CI.
- No reminder can come from sample data or a non-active identity; no
  notification is ever scheduled in the past; at most 48 are pending.
- No change to `Subscription`, the codec, sync or SQL; no Supabase change.
- Accessibility and overflow sweeps pass.
- Manual delivery validation is reported honestly.
- Documentation is updated; nothing is committed or pushed without approval.

## 22. Decisions

All decisions are approved (2026-12-03). **N0 is specification-approved.**

| # | Decision | Outcome |
|---|---|---|
| D1 | Legacy reminder field | Local per-subscription preferences are the source of truth. Explicit legacy choices are preserved where an equivalent exists; "No reminder" → Off; never silently replaced by the global default (5.3) |
| D2 | Time zones | Native IANA identifier, bundled database, explicit DST rules (10.2), verified platform fallback or deferral (10.4); never the current offset alone |
| D3 | Android alarms | Approximate (`inexactAllowWhileIdle`); no exact-alarm permissions |
| D4 | Replenishment notice | One quiet notice, only when something won't be scheduled, never repeating, never displacing an earlier reminder (6.7) |
| D5 | Sample browsing | Real reminders stay active; sample subscriptions never schedule |
| D6 | System settings | Small native platform channel (also provides the IANA zone id) |
| D7 | Permission | Always after a deliberate user action; no provisional authorization; never at first launch |
| D8 | Android small icon | A neutral monochrome bell |
| D9 | Free-trial reminders | Deferred to a separate specification |
| D10 | Old empty specification | Kept, with a reference to this file |
| D11 | Android validation | Debug APK build in GitHub Actions |
| D12 | Defaults | 1 and 3 days before, 09:00 local, extra 30-day reminder for annual plans, renewal day off, "Hide names and prices" off; all configurable |
| D13 | Window and cap | 60-day window; at most 48 pending on both platforms, including the replenishment notice |
| D14 | AGP | Upgrade 9.1.0 → 9.1.1 in N2 only if the compatibility check confirms it's necessary |
| D15 | `compileSdk` | Set to 37 in N2, with Android SDK platform 37 in CI after verifying availability and compatibility |
| D16 | Time-zone database | Bundle `latest_all` |
| Q1 | Legacy `oneDayBefore` | Preserved as `custom` {1}; the user can switch to Default explicitly |
| Q2 | Legacy field write-back | None: `Subscription.reminder` stays unchanged; notification preferences are device-local and documented as such |
| — | Product | Renewal reminders are a core free feature |
| — | Isolation safety | No scheduling for a new identity until previous-identity cancellation is verified (`isolationPending`); OS cancellation limits documented (8.1) |
