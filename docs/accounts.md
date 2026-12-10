# Accounts, approval, roles and push (Milestone 1)

Who may use ISPapp: every teacher signs up with email and password, confirms the email,
and waits for an admin to approve them. Going live: `docs/deploy-accounts.md`.

## The life of an account

```
sign up ──► unverified ──(email link)──► pending ──(admin approves)──► approved ⇄ suspended
               │ 7 days unconfirmed: deleted         │ admin declines: deleted
```

- **unverified**: signed up, email not confirmed. The app shows "Confirm your email".
  After 7 days the nightly clean-up deletes it.
- **pending**: email confirmed. The admins get a "New request" push and see the person
  under Requests. The person sees the Waiting screen.
- **approved**: full app. Their public profile `users/{uid}` is created at this moment.
  They get a "You're approved" push.
- **suspended**: sees the Suspended screen, can't read or write anything, and isn't
  counted on the map. An admin can lift it.
- **Declined** isn't a status: the person is deleted, as with "Delete my account".

Someone on `config/adminEmails` (Firebase console only) becomes an approved admin as
soon as their email is confirmed. This is how the first admin is made, and the way back
in if every admin is lost.

## Roles

`teacher` → `leader` → `admin`, plus a **reviewer** flag (used for content review in
Milestone 2). Admins change them in **Admin → People → person**. The last approved admin
can't be demoted, suspended or removed, and can't delete their own account.

## Where it is stored

| Where | What | Who reads / writes |
|---|---|---|
| `accounts/{uid}` | private: email, status, role, reviewer, sign-up answers, consent, dates | the person (own) and admins read; **only functions write** |
| `users/{uid}` | public profile (name, country, city, photo) | approved members read; the person edits a few fields |
| sign-in token (custom claims) | status, role, reviewer | set only by functions. **The rules trust only this** |
| `adminLog/{id}` | who did what to whom, when | admins read; functions write |
| `config/adminEmails` | starter / emergency admins | console only |
| `pushTokens/{hash}` | one per phone: uid, token, platform | functions only |

## Server (functions/accounts/)

| File | What |
|---|---|
| `logic.js` | the rules as plain code: statuses, moves, roles, checks (unit-tested) |
| `signup.js` | `completeSignUp` (form → unverified), `syncMyAccount` (confirmed → pending or admin) |
| `admin_emails.js` | `onAdminEmailsWritten`: the starter-admin list |
| `admin.js` | `approveAccount`, `declineAccount`, `setAccountRole`, `setAccountReviewer`, `suspendAccount`, `unsuspendAccount`, `removeAccount`, `setSensitiveCountries`, `deleteMyAccount` |
| `delete.js` | deleting a person: everything personal goes; documents and translations stay |
| `cleanup.js` | nightly (inside `reconcileMapStats`): unconfirmed after 7 days, half-finished deletions |
| `push.js` | `onAccountStatusChanged` sends the push; `registerPushToken` / `unregisterPushToken` |

The translation, document and map functions also require an approved account.

## Push notifications

| When | Who gets it | Text |
|---|---|---|
| someone confirms their email (→ pending) | every approved admin, on every phone | "New request — Name (Country) asked to join ISP." |
| an admin approves someone | that person | "You're approved — Welcome to ISP. Open the app to get started." |

Nothing else sends push: suspension, roles and deletion don't. The app registers the
phone once the account is waiting or approved, and takes it back on sign-out. Tapping
"New request" opens Requests. Push is off when the app runs against the emulators. There,
a stand-in records messages in `_pushOutbox` instead of sending them. iOS needs the APNs
key in Firebase and the Push capability in Xcode (`docs/deploy-accounts.md`, steps 5–7).

## App

- `lib/services/session.dart`: the signed-in person's stage; GoRouter sends each stage
  to its screen (`session_routes.dart`).
- `lib/screens/auth/`: sign in, sign up, confirm email, waiting, declined, suspended.
- `lib/screens/admin/`: Requests, People, person, sensitive countries, log.
- `lib/screens/delete_account_screen.dart`: Delete my account (password asked again).
- `lib/services/push_service.dart`: permission, phone token, notification taps.

## Testing

```bash
flutter test                      # app
(cd functions && npm test)        # functions, no emulator
scripts/test-map-emulators.sh     # rules + functions end to end in the emulators
scripts/accounts-emulator.sh      # emulators with test people, to try the app by hand
```
