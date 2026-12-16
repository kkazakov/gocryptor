# Gocryptor - agent notes

## Release signing (mandatory)

- Release builds MUST be signed with the dedicated release keystore. NEVER fall back to the debug key and NEVER commit signing material.
- Keystore (outside the repo): `~/.android/keystores/gocryptor-release.p12`
  - PKCS12, alias `gocryptor`, RSA 4096, SHA256withRSA, valid until 2054-05-03.
  - Certificate SHA-256: `47:B8:9D:57:C3:E5:39:B3:0B:64:B5:2E:6D:7F:D8:5A:4A:BD:BE:B6:69:E7:9B:67:3C:E6:43:CA:1C:EC:35:05`
  - Subject: `CN=Gocryptor, OU=Release, O=Gocryptor, C=US`
- Credentials/config: `android/key.properties` (gitignored, chmod 600) with `storeFile`, `storePassword`, `keyAlias`, `keyPassword`.
  - Backup copy: `~/.android/keystores/gocryptor-release.properties` (chmod 600).
  - Do not print the password, do not paste it into files tracked by git, and do not copy the keystore into the repository.
- `android/app/build.gradle.kts` loads `android/key.properties`; any Gradle task with `release` in its name fails if it is missing. Do not add a debug fallback for release builds.
- If the keystore or `key.properties` is missing, STOP and ask the user for the backup. Do not generate a replacement key: Android refuses upgrades across signing keys.
- Build and verify a release:
  ```bash
  ./native/build_android.sh
  flutter build apk --release
  /opt/android-sdk/build-tools/36.0.0/apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk
  cp build/app/outputs/flutter-apk/app-release.apk build/app/outputs/flutter-apk/gocryptor-<version>.apk   # asset name for GitHub releases
  ```
  The signer certificate must be `CN=Gocryptor, OU=Release, O=Gocryptor, C=US` with the SHA-256 fingerprint above.
- Release APK asset name (mandatory): upload **`gocryptor-<version>.apk`** (e.g. `gocryptor-0.4.0.apk`, version = `pubspec.yaml` version without `+build`), NEVER `app-release.apk`. Flutter always outputs `build/app/outputs/flutter-apk/app-release.apk`; copy/rename it before uploading:
  ```bash
  VERSION=$(grep '^version:' pubspec.yaml | sed 's/version: \([0-9.]*\).*/\1/')   # e.g. 0.4.0
  cp build/app/outputs/flutter-apk/app-release.apk "build/app/outputs/flutter-apk/gocryptor-${VERSION}.apk"
  ```
- Publishing: bump `version` in `pubspec.yaml` and `defaultValue` in `lib/core/version.dart`, commit, push `main`, `git tag vX.Y.Z && git push origin vX.Y.Z`, then `gh release create vX.Y.Z "build/app/outputs/flutter-apk/gocryptor-${VERSION}.apk" --title "Gocryptor vX.Y.Z" --notes-file <file>` (notes mention the `gocryptor-X.Y.Z.apk` download name). To replace/rename an asset: upload `gocryptor-X.Y.Z.apk` then `gh release delete-asset vX.Y.Z <old-name> -y` (never leave `app-release.apk` in a release). Verify the public URL and checksum:
  ```bash
  curl -sL -o /tmp/gocryptor.apk -w "%{http_code} %{size_download}\n" "https://github.com/kkazakov/gocryptor/releases/download/vX.Y.Z/gocryptor-X.Y.Z.apk"
  sha256sum /tmp/gocryptor.apk "build/app/outputs/flutter-apk/gocryptor-X.Y.Z.apk"
  ```
  GitHub download URL rule: `https://github.com/kkazakov/gocryptor/releases/download/v<version>/gocryptor-<version>.apk` (in-app update prompt links to the release page, not the raw asset).
- Note: builds up to v0.4.0 (before 2026-12-16 release-key switch) were debug-signed; installing a release-key build over one requires a one-time uninstall (vault folders on shared storage are untouched, but the app's vault list/settings are cleared).

## Build and checks

- Native libs: `./native/build_android.sh` builds Go core (arm64-v8a + x86_64) and JNI shim into `android/app/src/main/jniLibs/`; run before `flutter build apk --release`.
- Host FFI tests: `./native/build_linux.sh` then `flutter test`; `flutter analyze`.
- Physical test tablet: `adb -s 4716c5e` (Xiaomi Pad 8 Pro, Android 17, arm64-v8a). Screenshots are taken on virtual devices only.
- Strict lock: vaults lock on `inactive`/`hidden`/`paused`; keep test system pickers out of unlocked flows.
