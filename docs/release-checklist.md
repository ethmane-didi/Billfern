# Release checklist: Billfern 1.0 for the App Store

The single list of what stands between `release/1.0-preparation` and the first
App Store release. Details stay in the documents it links to. Tick an item only
after seeing it work.

## Validated (2026-12-12)

On GitHub Actions at `3efcfd0`, the first full run with Sign in with Apple:

- [x] Flutter: 1,491 passed, 0 failed, 0 skipped; formatting and `flutter analyze` clean
- [x] Backend, on a disposable local stack: 3 migrations, 40 database checks, 11 live
      tests (including account deletion) and the deletion function's 6 tests
- [x] Android debug APK and unsigned iOS Simulator app build
- [x] Bundled ECB rates match the ECB's published file of 2026-12-11

Apple's side is simulated in all of these, and no signed release build has been made.

At `4dcb2af` (2026-12-13): Flutter 1,493 passed, 0 failed; backend, Android and iOS
workflows pass. This version runs on an iPhone 17 Pro against production Supabase
(development signing, purchases not configured, Pro restrictions off), and application
code is frozen there. Seen on that iPhone: Sign in with Apple and a first sync. The
live rate download has not been checked on a device.

At `02c4cb2` (2026-12-15): Flutter 1,507 passed, 0 failed; backend, Android and iOS
workflows pass. The built simulator app is iPhone-only. It was opened on the iPhone 17 Pro
simulator with fictional guest data and no Supabase or RevenueCat settings.

## Submission status

Apple rejected build 2 under guideline 3.1.2 (reported by the owner 2026-12-16): the App
Store description had no Terms of Use (EULA) link. The owner has corrected the description.
Builds 1 and 2 come from the same archive, which has no Supabase or RevenueCat settings, so
neither may be resubmitted. Version 1.0.0 goes back to review only with build 3, after the
procedure below.

In build 3 the plans screen and Settings name the link "Terms of Use (EULA)". A test checks
that the plans screen shows each price and billing period, the renewal terms, Restore
Purchases and working terms and privacy links.

## Decided

- **Version 1.0 is iPhone-only** (2026-12-15). iPad support comes later, with its own
  layouts and testing. App Review may still open the iPhone app on an iPad.
- Guest mode works offline; accounts and cloud sync are optional.
- The App Store version signs in with **Apple only**. Email codes and changing the
  email address stay in development builds.
- Billfern Pro costs €2.99 a month or €19.99 a year.
- **Version 1.0 launches with Pro restrictions on** (2026-12-15), but only after every
  purchase and account safety test passes and the owner approves turning them on. Until
  then `BILLFERN_ENFORCE_PRO` stays `false`.
- Features and design are frozen (2026-12-15): only release blockers and verified bugs.
- Restoring or buying Pro from another Billfern account moves it there: RevenueCat's
  **Transfer to new App User ID**, production project only (2026-12-14).
- Production gets its own Supabase project. The website uses free GitHub Pages.
  No domain is bought.

## Blockers

### 1. Legal and contact details

- [x] Publisher's legal name: Ethmane Didi, as on the Apple developer team
- [x] Privacy and support email: billfernsupport@gmail.com
- [ ] Send a test message to that address and reply to it
- [ ] **Public business address.** The pages show only a name and email address (owner,
      2026-12-15). Ehandelsloven section 8 requires a service provider to give its name,
      address and email, plus its business register, organisation number and VAT status
      where they apply. Get an address that may be public and add it before launch. Never
      publish the owner's home address without explicit permission.
- [ ] Is the business registered? If so, add the organisation number and VAT status.
- [ ] Test the order-ID lookup in [privacy-requests.md](privacy-requests.md) with the first
      real purchase (it doesn't work for sandbox purchases)
- [x] Quarterly privacy maintenance approved (2026-12-15): same file, first in January 2027
- [x] Retention periods: support email 12 months, accounting records five years, Supabase
      Free logs one day and no backups (update the policy if the plan changes)
- [x] Pages complete and published on GitHub Pages from `release/1.0-preparation`,
      folder `/docs` (2026-12-15). Update the policy's date when its text changes.
- [ ] After the release branch is merged, switch GitHub Pages to `main` before deleting it

### 2. Production Supabase

- [x] Create the project, choose its region, and apply the migrations and the
      `delete-account` function (2026-12-13, from `3fc7611`; checked on the server)
- [ ] **Before launch: upgrade Supabase from Free.** Free stays during development and
      testing; it has no automatic backups and pauses after a week without activity
- [ ] **Before launch: backup strategy.** Daily backups on, a restore tried once, and the
      policy's "Server logs and backups" text updated to the new periods
- [x] Sign in with Apple, steps 1 to 4 of the [setup guide](apple-sign-in-setup.md):
      App ID capability, deletion key, Supabase provider and function secrets. The
      deletion key itself is only proven by the deletion test below.
- [ ] The guide's other device checks: staying signed in after a restart, signing out,
      and offline changes that sync later
- [ ] **Deferred until the second iPhone is available** (it needs its own Apple Account,
      a place in the development profile and an approved build):
  - [ ] Two accounts never see each other's subscriptions
  - [ ] Deleting a disposable test account: its cloud records are gone and Apple no
        longer lists Billfern. Never use the owner's own account.
- [ ] Sync between two devices on the same account

### 3. Purchases

- [ ] Apple agreements, tax and banking
- [x] Subscription group "Billfern Pro" with `com.billfern.app.pro.monthly` and
      `com.billfern.app.pro.yearly` in App Store Connect (created by the owner)
- [x] RevenueCat production project serves both products, the `pro` entitlement and the
      current `default` offering with `$rc_monthly` and `$rc_annual` (read with the
      app's public key, 2026-12-14). `config/release.json` holds that key.
- [ ] Product details: both products show "Missing Metadata" until their App Review
      screenshots are uploaded (the Paid Apps agreement is active)
- [x] Store wording follows the platform: on iOS the plans screen, My membership and the
      account deletion notice name only the App Store. Not yet seen in a device build.
- [ ] App Review screenshots: a temporary one from `1780387` clears "Missing Metadata".
      Replace it on both products with one from a build that has the wording above.
- [ ] A sandbox purchase proves the App Store side and RevenueCat's In-App Purchase key
- [ ] Apple server notifications (version 2) point to RevenueCat, with "Track new
      purchases from server-to-server notifications" off
- [ ] Set that restore policy in the production project, with sandbox testing access
      "Anybody" (App Review buys in the sandbox)
- [x] RevenueCat data stays when an account is deleted. The owner deletes the customer in
      RevenueCat on request, found by Apple order ID ([routine](privacy-requests.md)).
- [x] On the iPhone (`1780387`, 2026-12-14): the plans screen shows App Store prices
      through RevenueCat, 249 NOK a year and 39 NOK a month. Nothing bought yet.
- [ ] Apple sandbox: buy, renew, cancel, expire, restore and transfer between accounts
      (Phase 8 spec, T1-T18). Needs a device build that includes the RevenueCat key.
- [ ] App Review may object to requiring an account before buying or restoring Pro
      (guideline 5.1.1(v)): accept the risk or change it ([setup
      guide](apple-sign-in-setup.md), section 5)
- [ ] Only then turn Pro restrictions on (milestone M5b)

### 4. Device checks

- [ ] "Final application review checklist" (Phase 8 spec) on iPhone,
      including reminders, Smart Insights, accessibility and the launcher icon
- [ ] Manrope looks right on first launch in airplane mode
- [ ] Converted totals work in airplane mode, and the rate date updates online

### 5. App Store submission

- [ ] Encryption question: the answer depends on selling in France
- [ ] Review notes from the [setup guide](apple-sign-in-setup.md), tried on a clean
      installation
- [ ] Listing text: approve the draft in [app-store-listing.md](app-store-listing.md).
      It needs the published support and privacy addresses.
- [x] App Privacy answers published in App Store Connect (owner, 2026-12-15). These
      replace the draft table in the listing file: Name, Email Address, Other Financial Info, Other User Content,
      User ID and Device ID for App Functionality; Purchase History for App Functionality
      and Analytics. All linked to the user, none used for tracking.
- [x] Device ID: RevenueCat's SDK sends Apple's identifier for vendor (IDFV) by default.
      Its data processing agreement covers device identifiers and keeps personal data until
      the agreement ends, so it counts as collected. The policy says so (2026-12-15).
- [x] RevenueCat diagnostics are off in the app and no remote setting turns them on (read
      with the app's public key, 2026-12-15)
- [x] RevenueCat dashboard, production project: no active integrations of any type
      (checked by the owner, 2026-12-15)
- [ ] Screenshots: six are ready for approval (home, subscriptions, details, analytics,
      insights, upcoming payments), kept outside the repository. Apple requires at least
      one at 1206 x 2622 (iPhone 17 Pro class), PNG or JPEG without transparency, and no
      iPad set. They show other companies' names and logos: accept that risk or replace
      them. A plans screenshot must come from a real build with App Store prices.
- [ ] The current set shows Pro features and more than 5 active subscriptions: add a
      "Billfern Pro" caption or retake it (guideline 2.3.2)
- [ ] EU trader status (Digital Services Act). A trader's address, phone number and email
      are shown on the EU App Store page.
- [x] App Review contact and China compliance resolved in App Store Connect (reported by
      the owner, 2026-12-15)
- [ ] App Store Connect still asks for a 13-inch iPad screenshot, because build 2 supports
      iPhone and iPad (seen in its metadata by the owner, 2026-12-15). Select build 3 for the
      version and check that the error is gone. The Release settings give
      `TARGETED_DEVICE_FAMILY = 1`, and the release script rejects an archive that isn't
      iPhone-only. Don't upload iPad screenshots.
- [ ] Age rating questionnaire, category, copyright and countries
- [ ] Build 3: follow the [procedure](#build-3-procedure) below
- [ ] GitHub Actions pass on the pull request to `main`
- [ ] Refresh the bundled ECB rates (README, "Multi-currency")

## Build 3 procedure

Prepared 2026-12-15 and chosen by the owner the same day. Build 3 comes after the sandbox
tests, with Pro restrictions on. Never use Product > Archive in Xcode: it can ship without
the configuration, as builds 1 and 2 did.

**Before building**

1. [ ] Sandbox tests pass on the iPhone, using the installed build `1780387`. Since then
       the app changed only in store wording and the iPhone-only setting, not in purchase
       handling.
2. [ ] Owner approves Pro restrictions; then set `BILLFERN_ENFORCE_PRO` to `true` in
       `config/release.json` (git-ignored)
3. [ ] Refresh the bundled ECB rates, commit and push. All GitHub checks pass on that
       commit, and nothing under `lib`, `ios`, `assets`, `tool` or `pubspec` is uncommitted.
4. [ ] Restart the Mac, close other apps, and have at least 15 GiB free
5. [ ] Xcode is signed in to the developer team. The App Store profile on this Mac
       predates Sign in with Apple, so the export has to fetch a new one. The only local
       certificate is a development one; Xcode must create or use a distribution one.
6. [ ] `tool/release/ios_release.py check` passes **without** the Pro warning
7. [ ] Owner approves the build

**Build and check**

8. [ ] `tool/release/ios_release.py build 3` ends with "The archive contains every release
       setting." If it fails, don't upload.
9. [ ] Check the upload file too, because the script checks only the archive:

   ```bash
   D=$(mktemp -d) && unzip -q build/ios/ipa/*.ipa -d "$D" && A="$D/Payload/Runner.app"
   codesign --verify --deep --strict "$A" && echo "signature valid"
   codesign -d --entitlements - --xml "$A" 2>/dev/null | plutil -p -
   plutil -extract UIDeviceFamily json -o - "$A/Info.plist"
   plutil -extract CFBundleVersion raw "$A/Info.plist"
   ```

   Expect: a valid signature, `com.apple.developer.applesignin` present, `get-task-allow`
   false or absent, `[1]`, and `3`.

**Upload and test**

10. [ ] Owner approves the upload; send that exact `.ipa` with Apple's Transporter app (not
        installed yet). Then answer the encryption question.
11. [ ] Select build 3 for version 1.0.0: the 13-inch iPad error is gone
12. [ ] Install it through TestFlight as an internal tester. Check sign-in, sync, App Store
        prices, that a Free account can't add a sixth active subscription, that Pro removes
        the limit, and restore.
13. [ ] Take the new plans screenshot and replace it on both subscription products

**Submit**

14. [ ] Every remaining item in this file is ticked or accepted by the owner
15. [ ] Owner approves submission; send both subscriptions together with the version

If build 3 needs a fix, its number can't be reused: continue with build 4.

Google Play is a separate release with its own products, keys, signing and
device checks.
