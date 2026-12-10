# Firebase sign-in setup

MyHealthTrackr uses Firebase Authentication for accounts. Firebase stores
passwords and handles password resets and Google sign-in. The app sends the
Firebase ID token to `POST /auth/firebase`, and the API answers with its own
access and refresh tokens, so the rest of the API is unchanged. The database
keeps no passwords, only each user's Firebase uid (`User.firebase_uid`).

## 1. Create the Firebase project (console)

1. Go to <https://console.firebase.google.com> and add a project, for example
   `myhealthtrackr`. Google Analytics isn't needed.
2. Open **Build > Authentication > Get started**, then **Sign-in method**:
   - turn on **Email/Password** (leave "Email link" off);
   - turn on **Google** and choose a support email.
3. Note the **Project ID** from **Project settings > General**.

## 2. Connect the app

In the console, open **Project settings > General > Your apps** and add an
**iOS** app with the bundle ID `com.jackdaniels.MyHealthTrackr`. Download
`GoogleService-Info.plist` and save it as
`myhealthtrackr_application/ios/Runner/GoogleService-Info.plist`.

`lib/firebase_options.dart` must then hold the same values (`API_KEY`,
`GOOGLE_APP_ID`, `GCM_SENDER_ID`, `PROJECT_ID`, `STORAGE_BUCKET`, `CLIENT_ID`
and `BUNDLE_ID` from the plist). Until it does, the app says sign-in isn't set
up. `flutterfire configure --project=<project-id>` writes this file for you if
you have the FlutterFire CLI, or it can be filled in by hand.

For Google sign-in on iOS, add the plist's `REVERSED_CLIENT_ID` as a URL
scheme in `ios/Runner/Info.plist` (`CFBundleURLTypes`).

These files hold public client identifiers, not secrets, so they can be
committed. For Android, add an Android app the same way and save
`google-services.json` in `android/app/`.

## 3. Configure the API

Add the project ID to `.env`:

```env
FIREBASE_PROJECT_ID=<your-project-id>
```

Rebuild the API, since it has new Python dependencies (`google-auth`):

```bash
docker compose up -d --build api
```

The API checks tokens against Google's public certificates, so it needs only
the project ID, no service-account key. Without `FIREBASE_PROJECT_ID`,
`POST /auth/firebase` answers 503.

## Accounts from before Firebase

The migration drops the old password hashes. Existing users keep all their
data and are linked to Firebase the first time they sign in with the same,
verified, email address:

- **Google:** the email is already verified, so signing in with Google links
  the account straight away.
- **Email and password:** create an account again with the same email. The
  app sends a verification link. After opening it, sign in and the old
  account and its data are linked.

An unverified email is never linked, so nobody can take over an existing
account by signing up with its address.

## Sign in with Apple

Not included: it needs a paid Apple Developer account. Adding it later is a
new provider in the app; the API side already accepts any Firebase sign-in.
