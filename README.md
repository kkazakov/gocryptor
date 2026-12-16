# Gocryptor

A quiet, modern Android vault for [gocryptfs](https://github.com/rfjakob/gocryptfs) folders. Gocryptor opens encrypted folders in place — no FUSE, no mounting, no plaintext on disk — and locks the moment the app leaves the foreground.

Built with Flutter, a small MIT-licensed Go crypto core (vendored [libgocryptfs](https://github.com/hardcore-sushi/libgocryptfs) fork of gocryptfs v2), and Media3/ExoPlayer for in-app video.

![Phone browser](docs/screenshots/phone_browser_grid.png)

## Features

- **Add existing vaults** — pick a folder that already contains a gocryptfs vault; the app validates `gocryptfs.conf` and only stores its path.
- **Create new vaults** — pick an empty folder, set a name and password; a standard gocryptfs v2 vault is initialised (AES-256-GCM, or XChaCha20-Poly1305 when the CPU lacks AES acceleration).
- **Unlock** — password is verified on a worker isolate; wrong password, corrupt vault and missing-permission states are shown inline. Passwords are zeroed right after use and never stored.
- **Browse** — folders, images, videos and other files; grid and list modes (remembered per vault), natural sorting, breadcrumbs, folder tree, loading/empty/error states.
- **View** — in-app image viewer (swipe between images, double-tap/pinch zoom, tablet filmstrip and arrows) and in-app video player (streamed and seekable straight from the encrypted file via a custom Media3 `DataSource`; no plaintext temp files).
- **Create folders** inside a vault.
- **Add photos & videos from the device** via a built-in in-app media picker (no system picker activity while unlocked, so strict locking stays intact). Files are encrypted directly into the current folder; duplicate names get ` (1)`, ` (2)`, …
- **Copy / move photos and videos** to another folder inside the vault (long-press an image or video tile/row).
- **Strict auto-lock** — locks on any loss of foreground focus (`inactive` / `hidden` / `paused`): closes file handles, wipes keys, pops viewers, clears decrypted caches. `FLAG_SECURE` hides screenshots and the recents preview while unlocked. Manual lock button in the browser header / sidebar.
- **Adaptive layout** — single pane on phones, two-pane folder tree + content on tablets (≥ 840 dp); centered dialogs instead of bottom sheets on wide screens.
- **Light / Dark / Automatic theme** in Settings (Automatic is the default and follows the system).
- **No network permission** in release builds; nothing leaves the device.

## Scope (v1)

- In: gocryptfs v2 vaults — AES-256-GCM, XChaCha20-Poly1305, long names, diriv, raw64, plaintext names; read/write for photos/videos/folders; creating vaults.
- Not in v1: delete/rename UI, export/share out of the vault, PDF/text/audio viewers, FIDO2-protected vaults, reverse mode, iOS.
- Android 8.0+ (API 26+), built as `arm64-v8a` and `x86_64` native libraries.

## Screenshots

Captured on Android 15 virtual devices (phone 1080×2400, tablet 1280×800):

| Phone | | |
|---|---|---|
| ![Home](docs/screenshots/phone_home_light.png) Home | ![Unlock](docs/screenshots/phone_unlock_sheet.png) Unlock | ![Add vault](docs/screenshots/phone_add_vault_sheet.png) Add vault |
| ![Create vault](docs/screenshots/phone_create_vault_sheet.png) Create vault | ![Grid](docs/screenshots/phone_browser_grid.png) Grid | ![List](docs/screenshots/phone_browser_list.png) List |
| ![Image viewer](docs/screenshots/phone_image_viewer.png) Image viewer | ![Video](docs/screenshots/phone_video_playing.png) Video player | ![Device picker](docs/screenshots/phone_device_picker.png) Add photos & videos |
| ![Media actions](docs/screenshots/phone_media_actions.png) Move / copy | ![Destination](docs/screenshots/phone_destination_picker.png) Destination picker | ![Settings](docs/screenshots/phone_settings_light.png) Settings |

Dark theme: [home](docs/screenshots/phone_home_dark.png) · [browser grid](docs/screenshots/phone_browser_grid_dark.png) · [settings](docs/screenshots/phone_settings_dark.png)

Tablet: [two-pane browser](docs/screenshots/tablet_browser_grid.png) · [image viewer with filmstrip](docs/screenshots/tablet_image_viewer.png)

Design mockups that were approved before implementation: [`design/mockups/index.html`](design/mockups/index.html) and [`design/mockups/out/`](design/mockups/out/). Plan: [`PLAN.md`](PLAN.md).

## Build

Prerequisites: Flutter 3.50+ (Dart 3.14+), Go 1.22+, Android SDK 36, Android NDK r28+ (default path `/opt/android-sdk/ndk/28.2.13676358`, override with `ANDROID_NDK_HOME`).

```bash
# 1. Build the native crypto core + JNI shim and copy them to android/app/src/main/jniLibs
./native/build_android.sh

# 2. Tests (host) — builds the Linux core and exercises real reference vaults
./native/build_linux.sh
flutter test

# 3. Sideload build
flutter build apk --release
# -> build/app/outputs/flutter-apk/app-release.apk
```

Release notes:
- The `release` build type currently signs with the debug keystore (see `android/app/build.gradle.kts`) so local sideload builds work. Configure a real signing key before publishing updates (Android requires the same key for upgrades).
- The release APK requests only `MANAGE_EXTERNAL_STORAGE` (raw-path access to vault folders, same model as DroidFS), `READ_EXTERNAL_STORAGE` (maxSdk 32) and `WAKE_LOCK` (video playback). No `INTERNET`.
- `--dart-define=GOCRYPTOR_ALLOW_SCREENSHOTS=true` disables `FLAG_SECURE` for screenshot builds only. Never ship that flag.

## Architecture

```
lib/
  app/            theme tokens, router, lock observer, shared widgets
  core/
    crypto/       libgocryptfs FFI bindings, isolate workers, session controller, memory-only image cache
    models/       vault, entry classification/sorting, device media
    platform/     MethodChannel bridge (folder picker, permissions, FLAG_SECURE, video/import)
    storage/      SharedPreferences: vault registry, theme mode, view mode
  features/
    vaults/       home, add vault, unlock, create vault flows
    browser/      adaptive browser, folder tree, thumbnails, new folder, import picker, move/copy
    viewer/       image viewer (swipe/zoom/filmstrip), ExoPlayer video viewer
    settings/     appearance + privacy/about
native/
  gocryptfs/      vendored libgocryptfs (MIT) + read/write C API (api.go) + without_openssl build
  gocryptfs_jni/  JNI shim for Kotlin (probe, import, ExoPlayer DataSource)
  build_android.sh / build_linux.sh
android/app/src/main/kotlin/dev/gocryptor/app/
  MainActivity.kt             platform channels: folder picker, permissions, secure flag, device media list, import, probe
  video/                      GocryptfsDataSource (Media3), VideoHost/VideoPlatformView, GocryptfsNative
test/                         unit tests, host FFI integration tests, fixtures created with upstream gocryptfs
```

- **Crypto**: the Go `libgocryptfs.so` is loaded once per process; Dart FFI handles unlock/list/read/mkdir/copy/rename/create-vault in worker isolates. The same loaded library serves the JNI shim used by Kotlin for video streaming/thumbnails and media import, so session IDs are shared.
- **No plaintext on disk**: images and thumbnails are decoded in memory (LRU cleared on lock); video frames are decrypted on demand inside ExoPlayer's `DataSource`; imports stream plaintext from the source file straight into gocryptfs in 64 KiB chunks.
- **Locking**: `GocryptorApp` observes lifecycle changes; `inactive`/`hidden`/`paused` while unlocked triggers `VaultSessionController.lock()` — state flips immediately, caches clear, FLAG_SECURE drops, native session closes (wiping keys and handles). The router resets to the vaults screen and any modal is popped.

## Verification

- `flutter analyze` — clean.
- `flutter test` — 13 tests: model/sorting/format helpers, theme/registry persistence, and host FFI integration tests against reference volumes created by upstream `gocryptfs` v2.7.0 (AES-GCM, XChaCha20, plaintext names, long names; unlock/wrong password, listing, decryption, mkdir/copy/move, create-vault).
- Emulator end-to-end (Android 15 phone + tablet AVDs): add folder via SAF, create vault, unlock/wrong password, grid/list, image swipe + double-tap zoom, tablet filmstrip, video playback with JNI DataSource, new folder, in-app import, move/copy — then verified with upstream `gocryptfs` on the host that the resulting vault decrypts and imported/copied/moved files are byte-identical.
- Release build checked: no `INTERNET`/`ACCESS_NETWORK_STATE`; `FLAG_SECURE` active while unlocked (screencap returns black) and cleared on lock; release-mode JNI (video thumbnails/playback) works after R8.
- 16 KB page alignment verified on both ELF shared libraries.

## Known limitations

- Android only (native libraries are built for Android; the UI itself is portable).
- SD-card vaults outside app-specific directories may be unreadable due to Android storage rules; internal storage works via "All files access".
- Unsupported media: HEIC/AVIF images and codecs ExoPlayer does not support are listed as "Not previewable" or fail with a clear message.
- Move/copy actions apply to photos and videos; folders can be created but not moved/deleted from the UI yet.
- `test/fixtures/` vaults are encrypted with the known password `test-password` and are only for tests.
