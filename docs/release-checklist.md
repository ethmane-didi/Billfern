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

Apple's side is simulated in all of these. Sign in with Apple, bundled Manrope and
the live rate download have **not been seen on a device**, and no signed release
build has been made.

## Decided

- Guest mode works offline; accounts and cloud sync are optional.
- The App Store version signs in with **Apple only**. Email codes and changing the
  email address stay in development builds.
- Billfern Pro costs €2.99 a month or €19.99 a year.
- **Pro restrictions stay off** (`BILLFERN_ENFORCE_PRO=false`) until production
  purchases and entitlements pass every check below.
- Production gets its own Supabase project. The website uses free GitHub Pages.
  No domain is bought.

## Blockers

### 1. Legal and contact details

- [ ] Publisher's legal name, postal address and country
- [ ] Privacy and support email addresses
- [ ] Retention periods: backups and logs, purchase records, support email
- [ ] Fill in every highlighted placeholder in `docs/index.html`,
      `docs/privacy/` and `docs/support/`
- [ ] Publish: remove the draft notice and `published: false` from each page
      and the draft entries from `docs/_config.yml`, then turn on GitHub Pages
      for `main`, folder `/docs`. Open every page.

### 2. Production Supabase

- [ ] Create the project, choose its region, and apply the migrations and the
      `delete-account` function
- [ ] Decide on the plan: free projects can be paused when inactive
- [ ] Sign in with Apple, steps 1 to 4 of the [setup guide](apple-sign-in-setup.md):
      App ID capability, deletion key, Supabase provider and function secrets
- [ ] The guide's device checks, including deleting an account
- [ ] Sync between two devices

### 3. Purchases

- [ ] Apple agreements, tax and banking
- [ ] Both products in App Store Connect, and the RevenueCat production app,
      `pro` entitlement and offering
- [ ] Restore policy, and what happens to RevenueCat data when an account is
      deleted (undecided)
- [ ] Apple sandbox: buy, renew, cancel, expire, restore and switch accounts
      (Phase 8 spec, T1-T18)
- [ ] App Review may object to requiring an account before buying or restoring Pro
      (guideline 5.1.1(v)): accept the risk or change it ([setup
      guide](apple-sign-in-setup.md), section 5)
- [ ] Only then turn Pro restrictions on (milestone M5b)

### 4. Device checks

- [ ] "Final application review checklist" (Phase 8 spec) on iPhone and iPad,
      including reminders, Smart Insights, accessibility and the launcher icon
- [ ] Manrope looks right on first launch in airplane mode
- [ ] Converted totals work in airplane mode, and the rate date updates online

### 5. App Store submission

- [ ] Encryption question: the answer depends on selling in France
- [ ] Review notes from the [setup guide](apple-sign-in-setup.md), tried on a clean
      installation
- [ ] Privacy answers match the published policy; screenshots and description
- [ ] GitHub Actions pass on the pull request to `main`
- [ ] Refresh the bundled ECB rates (README, "Multi-currency")
- [ ] At least 15 GiB free, then fill in `config/release.json` (git-ignored) and
      run `tool/release/ios_release.py build 3`. Never use Product > Archive in
      Xcode: it can ship without the configuration, as builds 1 and 2 did.

Google Play is a separate release with its own products, keys, signing and
device checks.
