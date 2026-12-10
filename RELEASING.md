# Publishing a new version

```bash
git tag v1.2.0
```

```bash
git push origin v1.2.0
```

The **Release** workflow (`.github/workflows/release.yml`) then builds everything and makes a
GitHub Release with these files:

| File | Built by | Signed when these repository secrets exist |
|---|---|---|
| `Learn-this-1.2.0.dmg` | `mac-app/release.sh` | `MACOS_CERT_P12`, `MACOS_CERT_PASSWORD`; notarized with `NOTARY_KEY_P8`, `NOTARY_KEY_ID`, `NOTARY_ISSUER` |
| `Learn-this-1.2.0.apk`, `.aab` | Gradle | `ANDROID_KEYSTORE_B64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` |
| `Learn-this-Setup-1.2.0.exe` | `windows/installer.iss` (Inno Setup) | not signed |
| `learn-this_1.2.0_all.deb`, `learn-this-1.2.0-linux.tar.gz` | `linux/package.sh` | not signed |
| `Learn-this-chrome-extension-1.2.0.zip` | zip of `browser-extension/` | |

Without its secrets a job still runs and produces an unsigned build. To try the builds without
releasing: Actions › Release › **Run workflow**.

Secrets go in the repository's Settings › Secrets and variables › Actions, or with
`gh secret set NAME`, which asks for the value without showing it.

## One-time setup: Mac signing and notarization

1. **Certificate.** Keychain Access › My Certificates › right-click
   "Developer ID Application: …" › Export… as a `.p12` with a password of its own.

   ```bash
   base64 -i DeveloperID.p12 | gh secret set MACOS_CERT_P12
   ```

   ```bash
   gh secret set MACOS_CERT_PASSWORD
   ```

   Delete the `.p12` afterwards.
2. **Notarization key.** [App Store Connect › Users and Access › Integrations › App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api):
   make a key with the **Developer** role and download the `.p8` (only possible once).

   ```bash
   gh secret set NOTARY_KEY_P8 < AuthKey_XXXXXXXXXX.p8
   ```

   ```bash
   gh secret set NOTARY_KEY_ID
   ```

   ```bash
   gh secret set NOTARY_ISSUER
   ```

   The key ID and the issuer ID are shown on that page.

To build a notarized image on your own Mac instead, store the credentials once
(`xcrun notarytool store-credentials learnthis`), then:

```bash
NOTARY_PROFILE=learnthis mac-app/release.sh 1.2.0
```

## One-time setup: Android signing

Make the key that signs every future version. **Keep the file and its password safe**: an app
signed with another key cannot update the installed one.

```bash
keytool -genkeypair -v -keystore learnthis.jks -alias learnthis -keyalg RSA -keysize 4096 -validity 10000
```

```bash
base64 -i learnthis.jks | gh secret set ANDROID_KEYSTORE_B64
```

```bash
gh secret set ANDROID_STORE_PASSWORD
```

```bash
gh secret set ANDROID_KEY_ALIAS --body learnthis
```

```bash
gh secret set ANDROID_KEY_PASSWORD
```

For local release builds, put the same four values in `android/keystore.properties` (git ignores
it): `storeFile`, `storePassword`, `keyAlias`, `keyPassword`.

## Google Play

1. [Play Console](https://play.google.com/console): register ($25 once), **Create app**,
   package name `dev.domosi.learnthis`.
2. Fill in the store listing, the privacy policy address, and the Data safety form. The app
   sends the words you pick to the server address you type in, and nowhere else.
3. Upload the first `.aab` by hand (Testing › Internal testing). Play then manages the app
   signing key; the keystore above becomes the upload key.
4. New personal developer accounts must run a **closed test with at least 12 testers for
   14 days** before Play allows a production release.
5. Automatic uploads: in Google Cloud, make a service account with a JSON key, invite its email
   under Play Console › Users and permissions with the right to release to testing tracks, then

   ```bash
   gh secret set PLAY_SERVICE_ACCOUNT_JSON < play-service-account.json
   ```

   Each tag then lands on the **internal testing** track; promote it to production in the console.

Reviewers cannot use the app without a backend. In **App content › App access**, give them a
server address and a token of a demo backend (a second Firebase project made with
`firebase/setup.sh` is enough).

## Not automated

- **iPhone / iPad:** users build it themselves (README). TestFlight or the App Store would need
  an App Store Connect record and a demo backend for review.
- **Windows code signing:** the installer is unsigned, so SmartScreen warns on first run.
- **Chrome Web Store:** the extension is a zip to load unpacked.
