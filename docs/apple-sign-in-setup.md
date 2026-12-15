# Sign in with Apple: setup

The App Store version of Billfern signs in with Apple only. No domain, email
provider or Services ID is needed, and nothing has to be renewed. Do the steps in
order. Never put the private key in this repository, the app or a message.

## 1. Apple Developer: turn the capability on

At [developer.apple.com/account](https://developer.apple.com/account):

1. Open **Certificates, Identifiers & Profiles → Identifiers** and select
   `com.billfern.app`.
2. Enable **Sign in with Apple** and click **Configure** (or **Edit**).
3. Choose **Enable as a primary App ID**. Leave the server-to-server notification
   URL empty: Supabase doesn't support it.
4. Click **Save**, then **Save** again at the top right. Provisioning profiles
   for this App ID must be regenerated; Xcode does that when it manages signing.

## 2. Apple Developer: create the deletion key

Deleting an account must also remove Billfern's access at Apple. Only the server
can do that, with this key. Signing in doesn't use it.

1. Open **Keys**, click **+** and name it `Billfern account deletion`.
2. Select **Sign in with Apple**, click **Configure**, choose `com.billfern.app`
   as the primary App ID, and save.
3. Click **Continue**, then **Register**, then **Download**. Apple offers the
   `.p8` file **once**. Keep it in a password manager, not in this project.
4. Note the **Key ID** (shown with the key) and your **Team ID** (Account →
   Membership details).

## 3. Supabase: create the production project

1. Create the project and choose its region. Apply the migrations and deploy the
   function from a separate copy of the repository, so this folder stays linked to
   the development project:

   ```bash
   PROD=<production-project-ref>
   COPY="$HOME/billfern-production"
   mkdir "$COPY" && git archive <commit> supabase | tar -x -C "$COPY"
   supabase link --workdir "$COPY" --project-ref "$PROD"
   supabase db push --workdir "$COPY" --linked --dry-run   # 3 migrations
   supabase db push --workdir "$COPY" --linked
   supabase db query --workdir "$COPY" --linked \
     --file "$COPY/supabase/verify_access.sql"             # no rows
   supabase functions deploy delete-account --workdir "$COPY" \
     --project-ref "$PROD" --use-api
   ```

   Keep **Verify JWT** on. Never run `supabase config push`: `config.toml` holds
   settings for the local test stack.
2. Open **Authentication → Providers → Apple**. Turn it on and enter
   `com.billfern.app` under **Client IDs**. Leave the OAuth secret empty: the
   native app doesn't need it.
3. On the same page, turn **Email** off and leave every other provider off.
   Keep new user sign-ups on.
4. Open **Edge Functions → Secrets** and add:

   | Name | Value |
   |---|---|
   | `APPLE_TEAM_ID` | Team ID |
   | `APPLE_KEY_ID` | Key ID |
   | `APPLE_CLIENT_ID` | `com.billfern.app` |
   | `APPLE_PRIVATE_KEY` | The key as one line, see below |

   This copies the key as one line without showing it. Paste it into the
   dashboard, then copy something else to clear the clipboard:

   ```bash
   grep -v -- ----- /path/to/AuthKey_XXXXXXXXXX.p8 | tr -d '\n' | pbcopy
   ```

**Why Email must stay off.** Supabase joins accounts of different sign-in methods
when they have the same verified email address. Billfern itself always uses the
account's ID, never its email. Adding another method later needs a decision about
this first.

## 4. Check it

1. Fill in `config/release.json` and run `tool/release/ios_release.py check`. It
   fails unless Apple is the only sign-in method that is on.
2. On an iPhone, with the production project:
   - [ ] Sign in with **Share My Email**, and with **Hide My Email**
   - [ ] Close Apple's sheet: nothing changes and no error appears
   - [ ] Sign out and in again: the same data and display name come back
   - [ ] Sign in with guest data on the device: Billfern asks before uploading
   - [ ] Remove Billfern in iPhone Settings → your name → Sign in with Apple,
         then reopen it: you're signed out, and signing in again brings the data
         back
   - [ ] Delete the account: Apple asks for confirmation, and Billfern disappears
         from that list in Settings
   - [ ] Close Apple's sheet while deleting: the account stays, and **Delete
         anyway** deletes it

If deletion always says Apple didn't confirm, check the four secrets. The
function's log says when they're missing, and never contains codes or tokens.

## 5. App Review

There is no demo account: Billfern has no password, and a shared Apple Account
must never be handed out. There is also no hidden way in. Reviewers use their own
Apple Account. Put this in **App Review Information → Notes**:

> Billfern works without an account. Choose "Get started" to use it as a guest, or
> "Explore with sample data" to see every screen filled in.
>
> An account is optional and adds backup and sync. It uses Sign in with Apple
> only, so please sign in with any Apple Account, including a test account; Hide
> My Email works. To find it: Settings → Create account.
>
> To delete the account: Settings → Delete account. Apple asks for confirmation so
> Billfern's access can be revoked.
>
> Billfern Pro requires an account because the membership belongs to the account
> and works on all of the user's devices.

Before submitting, follow these notes yourself on a clean installation, with an
Apple Account that has never used Billfern.

**Remaining risk.** Guideline 5.1.1(v) lets an app require an account only for
features that depend on one. Apple may object to requiring it before buying or
restoring Pro. The account is optional elsewhere and the notes explain the reason,
but that doesn't guarantee approval. If Apple objects, the prepared alternative is
"Guest purchase alternative" in the
[Phase 8 specification](specifications/phase-08-monetization.md); it needs its own
approval.

## Known limits

- Supabase can't receive Apple's notices about removed access or deleted Apple
  Accounts. Billfern notices removed access the next time it opens on an Apple
  device. The cloud data stays until the account is deleted in Billfern.
- Someone who loses their Apple Account can't sign in to Billfern. Their data on
  a signed-in device can still be exported.
- On Android there is no production sign-in method yet.
