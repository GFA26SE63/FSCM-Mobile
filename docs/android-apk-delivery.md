# Android APK delivery

Mobile CI validates all supported branches and PRs. After validation, a push or
manual run on develop builds the staging flavor (FSCM TEST,
com.example.fscm_mobile.test). Main builds production (FSCM,
com.example.fscm_mobile). Download the APK from the workflow run's Artifacts.
Both variants use HTTPS REST and GraphQL endpoints for their corresponding backend.
Staging branch runs validation only.

## Signing setup

Create a private keystore once, outside the repository. Keep an encrypted backup
and retain the same key for future updates. Release builds never fall back to
debug signing. The same signing key can sign both package IDs.

Example in PowerShell (keytool prompts for passwords):

~~~powershell
keytool -genkeypair -v -keystore "$env:USERPROFILE\fscm-release.jks" -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias fscm
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$env:USERPROFILE\fscm-release.jks")) | Set-Clipboard
~~~

In GitHub repository Settings > Secrets and variables > Actions, create repository
secrets:

| Secret | Value |
| --- | --- |
| ANDROID_KEYSTORE_BASE64 | Paste the Base64 keystore from clipboard |
| ANDROID_KEYSTORE_PASSWORD | Keystore password |
| ANDROID_KEY_ALIAS | fscm (or the alias selected when creating the key) |
| ANDROID_KEY_PASSWORD | Key password |
| VIETMAP_MAPS_API_KEY | Client maps key, if maps are used |
| VIETMAP_SEARCH_API_KEY | Client search key, if maps are used |

Create repository variable GOOGLE_SERVER_CLIENT_ID with the Google Web/server
client ID if Google sign-in is used. Register Android OAuth clients for each
package ID with the SHA-1 certificate fingerprint from:

~~~powershell
keytool -list -v -keystore "$env:USERPROFILE\fscm-release.jks" -alias fscm
~~~

Client-side map keys are embedded in the APK despite being supplied via Actions
Secrets. Use provider-supported restrictions. Never embed backend secrets.

Existing APKs signed by a debug certificate cannot be updated with the new key;
uninstalling them removes their local data, including unsynchronized offline work.
Synchronize or export needed data before replacing those installs.

The staging APK handles fscm-test://payos and production handles fscm://payos.
Deploy the matching frontend callback change before testing the staging APK.
Each backend's PayOS return/cancel URLs must point to its own frontend environment.
The callback only resumes the app; payment status is verified against the backend.

## Local builds

Set ANDROID_KEYSTORE_PATH (absolute keystore path), ANDROID_KEYSTORE_PASSWORD,
ANDROID_KEY_ALIAS and ANDROID_KEY_PASSWORD in the local process environment.
Build with --flavor staging or --flavor production and the appropriate
--dart-define-from-file. Never commit signing values or keystores.
Debug builds also require an explicit flavor, for example:

~~~text
flutter run --flavor staging --dart-define-from-file=env/appsettings.json
~~~

CI build numbers use GITHUB_RUN_NUMBER; reruns retain the number. Installed
updates must have a compatible signing key and nondecreasing versionCode.
