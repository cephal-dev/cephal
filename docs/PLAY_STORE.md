# Publishing on Google Play

`.github/workflows/android.yml` builds the app bundle and sends it to a Play track. Google needs a few things done by hand first, by the account owner: this page lists them in order. Keys and passwords are entered by the owner only, never committed.

## 1. Developer account

Create a Google Play developer account (play.google.com/console, one-time fee, identity check). A **personal** account created after November 2023 must run a **closed test with at least 12 testers for 14 days in a row** before it may publish to production; an organization account does not. Internal testing (up to 100 testers chosen by e-mail) has no such wait.

## 2. Upload key

Play App Signing: Google keeps the key that signs the app on phones; we sign each bundle with an **upload key**, which Google can replace if it is lost.

An upload keystore may already exist (`~/upload-keystore.jks`). To see its alias:

```bash
keytool -list -keystore ~/upload-keystore.jks
```

Otherwise make one (it asks for the passwords):

```bash
keytool -genkey -v -keystore ~/upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Keep it and its passwords outside the repository, with a backup: without it, updates need Google support to reset the upload key.

For local release builds, `client/android/key.properties` (ignored by git):

```properties
storeFile=/home/<user>/upload-keystore.jks
storePassword=…
keyAlias=upload
keyPassword=…
```

Without that file, a release build is signed with the debug key: it runs, Play refuses it.

## 3. Signing secrets

In GitHub, Settings → Secrets and variables → Actions:

| Secret | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | output of `base64 -w0 ~/upload-keystore.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | the keystore's password |
| `ANDROID_KEY_ALIAS` | the alias (`upload`) |
| `ANDROID_KEY_PASSWORD` | the key's password |

## 4. The app in Play Console

Create the app (name Cephal, default language French or English, app, free). Its package name is set by the first bundle: `fr.cephal.cephal`, never changed after.

**The first bundle goes by hand** (the Play Developer API cannot create an app): run the Android workflow by hand with "upload" checked. Without `PLAY_SERVICE_ACCOUNT_JSON` it builds and signs the bundle, skips the sending and keeps it as a run artifact (`cephal-<version>-<code>.aab`). Download it and upload it in Testing → Internal testing → Create release, accepting Play App Signing.

## 5. Sending from the workflow

1. In Google Cloud Console, a project, the **Google Play Android Developer API** enabled, a **service account**, and a JSON key for it.
2. In Play Console → Users and permissions, invite the service account's e-mail, with access to Cephal and the rights to release to testing tracks (and production if the workflow should).
3. Its JSON in the secret `PLAY_SERVICE_ACCOUNT_JSON`.

Then a manual run sends the bundle to the chosen track (internal by default), and a tag `vX.Y.Z` to internal testing. While Google has never reviewed the app, a release can only be a **draft**: the workflow makes drafts by default, rolled out in Play Console. Once the app is reviewed, `completed` publishes at once.

Version codes are `100 + the run number`: always growing, above any bundle sent by hand from `pubspec.yaml`.

## 6. Before the first review

Play Console → Policy and programs → App content, and Store presence:

- **Privacy policy**: the URL of [PRIVACY.md](../PRIVACY.md) on GitHub (`https://github.com/cephal-dev/cephal/blob/main/PRIVACY.md`).
- **App access**: everything works without an account.
- **Ads**: none.
- **Content rating** questionnaire: a productivity app, no user-to-user content shared by Cephal.
- **Target audience**: adults (18+), not designed for children.
- **Data safety**: Cephal collects nothing and shares nothing; the notes stay on the device (Android backup is off, `android:allowBackup="false"`), sync goes only between the user's own devices, encrypted. One point to check before answering: on Android, OCR uses Google's ML Kit, which may send Google diagnostic data about its own use (not the images or text); read ML Kit's data disclosure page (developers.google.com/ml-kit, "Data disclosure") and declare what it lists, if anything.
- **Permissions**: microphone (voice notes, only while recording), notifications and exact alarms (task reminders), biometrics (app lock); none needs a declaration form. No camera permission: "Take a photo" opens the system's camera app, which needs none. No photo permission either: "Choose a photo" opens the system's photo picker.
- **Store listing**: short and full description, 512 × 512 icon, 1024 × 500 feature graphic, at least two phone screenshots.

## 7. Checked by the workflow

- Native libraries aligned on 16 KB pages (required for apps targeting Android 15 and later): the build fails with the library's name otherwise. On 2026-12-07 all of them were (whisper, FFmpeg, ML Kit, SQLite, Flutter).
- The R8 mapping file and native symbols go with the bundle, so crashes in Play Console are readable.
