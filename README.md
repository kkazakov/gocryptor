# Gocryptor

A quiet, modern Android vault for [gocryptfs](https://github.com/rfjakob/gocryptfs) folders. Gocryptor opens encrypted folders in place — no FUSE, no mounting, no plaintext on disk unless you explicitly export a copy — and locks the moment the app leaves the foreground.

Built with Flutter, a small MIT-licensed Go crypto core (vendored [libgocryptfs](https://github.com/hardcore-sushi/libgocryptfs) fork of gocryptfs v2), and Media3/ExoPlayer for in-app video.

![Phone browser](docs/screenshots/phone_browser_grid.png)

## Features

- **Add existing vaults** — pick a folder that already contains a gocryptfs vault; the app validates `gocryptfs.conf` and only stores its path.
- **Create new vaults** — pick an empty folder, set a name and password; a standard gocryptfs v2 vault is initialised (AES-256-GCM, or XChaCha20-Poly1305 when the CPU lacks AES acceleration).
- **Unlock** — password is verified on a worker isolate; wrong password, corrupt vault and missing-permission states are shown inline. Passwords are zeroed right after use and never stored.
- **Browse** — grid and list views, breadcrumbs, and a folder tree. Folders always come first. Use **Sort by** to order by modification date (newest first by default) or name in either direction. Uncheck **Order folders, too** to keep folders A–Z. View and sort settings are remembered per vault.
- **View** — unified in-app media viewer: swipe left/right across photos, **animated GIFs** and videos in one gallery, direct pinch-to-zoom/pan from the first gesture on both photos and videos (no double-tap needed), tablet filmstrip (including video thumbnails) and arrows. Videos stream and seek straight from the encrypted file via a custom Media3 `DataSource` (no plaintext temp files), **auto-play when opened or swiped to**, have a mute/unmute button and can loop (Settings → **Loop videos**, off by default; **Start videos muted**, off by default). **Long-press in fullscreen** opens the same actions as the grid (move/copy in or out of the vault, delete); when the current item is moved or deleted the viewer advances to the next item (or the previous one if it was the last).
- **Create folders** inside a vault and inside device export destinations.
- **Add photos & videos from the device** via a built-in in-app media picker (no system picker activity while unlocked, so strict locking stays intact). Files are encrypted directly into the current folder; duplicate names get ` (1)`, ` (2)`, …
- **Copy / move photos and videos** to another folder inside the vault (long-press an image or video tile/row).
- **Strict auto-lock** — locks on any loss of foreground focus (`inactive` / `hidden` / `paused`): closes file handles, wipes keys, pops viewers, clears decrypted caches. `FLAG_SECURE` hides screenshots and the recents preview while unlocked. Manual lock button in the browser header / sidebar.
- **Lock after 5 minutes of inactivity** setting (default on) — closes an unlocked vault after 5 minutes without touch or keyboard input. Any interaction restarts the countdown; turning the setting off disables the idle timer entirely. Setting changes apply immediately to the open vault.
- **Adaptive layout** — single pane on phones, two-pane folder tree + content on tablets (≥ 840 dp); centered dialogs instead of bottom sheets on wide screens.
- **Check for updates on start** setting (default on): on launch, checks `https://api.github.com/repos/kkazakov/gocryptor/releases/latest`; if a newer stable release exists, shows an **Update available** prompt with `Later` / `Open release` (opens the release page in the browser). Off = no network request at all. Requires the repository/releases to be publicly reachable.
- **Light / Dark / Automatic theme** in Settings (Automatic is the default and follows the system).
- **Loop videos** setting in Settings (default off): repeats a video while the viewer is open until you lock or leave.
- **Start videos muted** setting in Settings (default off): new videos open with sound off; the player's mute/unmute button toggles audio at any time.
- **Check for updates on start** setting (default on): asks via the GitHub API (`/releases/latest`) when a newer release exists and offers to open the release page. Turn it off and no request is made. Vault data, passwords and file contents never leave the device.

## Scope (v1)

- In: gocryptfs v2 vaults — AES-256-GCM, XChaCha20-Poly1305, long names, diriv, raw64, plaintext names; create vaults and folders; browse and view; copy/move/import/export files and whole folders (into, inside, out of vault); delete photos/videos; remove vault from app; Automatic/Light/Dark theme.
- Not in v1: rename UI, folder delete, PDF/text/audio viewers, share sheet, FIDO2-protected vaults, reverse mode, iOS, SD-card browsing in the device folder picker.
- Android 8.0+ (API 26+), built as `arm64-v8a` and `x86_64` native libraries.

## Screenshots

Captured on Android 15 virtual devices (phone 1080×2400, tablet 1280×800):

| Phone | | |
|---|---|---|
| ![Home](docs/screenshots/phone_home_light.png) Home | ![Unlock](docs/screenshots/phone_unlock_sheet.png) Unlock | ![Add vault](docs/screenshots/phone_add_vault_sheet.png) Add vault |
| ![Create vault](docs/screenshots/phone_create_vault_sheet.png) Create vault | ![Grid](docs/screenshots/phone_browser_grid.png) Grid | ![List](docs/screenshots/phone_browser_list.png) List |
| ![Image viewer](docs/screenshots/phone_image_viewer.png) Image viewer | ![Video](docs/screenshots/phone_video_playing.png) Video player | ![Device picker](docs/screenshots/phone_device_picker.png) Add photos & videos |
| ![Folder actions](docs/screenshots/phone_folder_actions.png) Folder actions | ![Photo actions](docs/screenshots/phone_entry_actions.png) Photo/video actions | ![Settings](docs/screenshots/phone_settings_light.png) Settings |
| ![Export destination](docs/screenshots/phone_device_folder_picker.png) Export to device | ![Folder import](docs/screenshots/phone_folder_import_sheet.png) Import folder choice | ![Move media](docs/screenshots/phone_media_move_confirm.png) Move media in |
| ![Device media](docs/screenshots/phone_media_move_select.png) Copy/Move picker | ![Delete](docs/screenshots/phone_delete_confirm.png) Delete photo | ![Remove vault](docs/screenshots/phone_remove_from_app.png) Remove vault from app |

Dark theme: [home](docs/screenshots/phone_home_dark.png) · [browser grid](docs/screenshots/phone_browser_grid_dark.png) · [settings](docs/screenshots/phone_settings_dark.png)

Playback: [GIF viewer](docs/screenshots/phone_gif_viewer.png) · [start muted](docs/screenshots/phone_video_muted.png) · [looping](docs/screenshots/phone_video_loop.png) · [ended (loop off)](docs/screenshots/phone_video_ended.png) · [playback settings](docs/screenshots/phone_settings_playback.png) · [tablet media viewer](docs/screenshots/tablet_media_viewer.png)

Updates: [update available dialog](docs/screenshots/phone_update_dialog.png) · [updates setting](docs/screenshots/phone_settings_updates.png)

More captures (permission dialog, create-vault issues, folder destination, import picker, etc.) are in [`docs/screenshots/`](docs/screenshots/).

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
# -> build/app/outputs/flutter-apk/app-release.apk (copy to gocryptor-<version>.apk for GitHub release assets)
```

Release notes:
- Release APKs are signed with the **Gocryptor release keystore**, kept outside the repository (see `AGENTS.md` → Release signing):
  - Keystore: `~/.android/keystores/gocryptor-release.p12` (alias `gocryptor`).
  - Credentials: untracked `android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`); backup copy in `~/.android/keystores/gocryptor-release.properties`.
  - `android/app/build.gradle.kts` loads `key.properties`; release tasks fail when it is missing (debug builds are unaffected). Never commit keystores or `key.properties` (`*.jks`, `*.keystore`, `*.p12`, `/android/key.properties` are gitignored).
  - Keep a secure backup of both files: Android requires the same signing key for all future updates. Builds made before the release-key switch (0.1.0–0.4.0 debug-signed) need a one-time uninstall before installing a release-key build.
- The release APK requests `MANAGE_EXTERNAL_STORAGE` (raw-path access to vault folders, same model as DroidFS), `READ_EXTERNAL_STORAGE` (maxSdk 32), `WAKE_LOCK` (video playback) and `INTERNET` (only for the optional GitHub release check; disabled in Settings = no requests). No `ACCESS_NETWORK_STATE`.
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
    browser/      adaptive browser, folder tree, thumbnails, new folder, media/folder pickers, copy/move/export/delete actions
    viewer/       unified media viewer (swipe/pinch zoom/filmstrip/autoplay/actions)
    settings/     appearance, playback, updates, privacy/about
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
- **No plaintext leftovers**: images and thumbnails are decoded in memory (LRU cleared on lock); video frames are decrypted on demand inside ExoPlayer's `DataSource`; imports stream plaintext from the source file straight into gocryptfs in 64 KiB chunks; moves/copies out stream vault plaintext straight to the chosen device file. Only explicit Copy/Move out operations write decrypted files to device storage.
- **Locking**: `GocryptorApp` observes lifecycle changes; `inactive`/`hidden`/`paused` while unlocked triggers `VaultSessionController.lock()` — state flips immediately, caches clear, FLAG_SECURE drops, native session closes (wiping keys and handles). The router resets to the vaults screen and any modal is popped. Additionally, while a vault is unlocked and **Lock after 5 minutes of inactivity** is enabled, a 5-minute idle timer is armed on unlock and restarted by every pointer or key event; when it fires it calls the same `lock()` path. The setting is persisted (`lock_inactivity`, default `true`) and toggling it off cancels the timer immediately.

## Verification

- `flutter analyze` — clean.
- `flutter test` — 29 tests: model/sorting/format helpers, theme/registry/settings persistence (theme, loop videos, start muted, check updates on start default on, inactivity lock default on + 5-minute timeout), idle-lock timer behavior (locks after inactivity, activity resets the timer, disabled setting never locks), host FFI integration tests against reference volumes created by upstream `gocryptfs` v2.7.0 (AES-GCM, XChaCha20, plaintext names, long names; unlock/wrong password, listing, decryption, mkdir, file/folder copy, rename, whole-folder copy/move, export copy/move, folder import copy/move, delete, create-vault), GIF classification, media-viewer zoom math + pinch/swipe/tap/long-press gestures, and update-check version comparison + local HTTP response handling.
- Emulator end-to-end (Android 15 phone + tablet AVDs): add folder via SAF, create vault, unlock/wrong password, grid/list, unified media viewer with photo/video swipe, video auto-play, direct pinch zoom on photo and video, fullscreen long-press actions advancing after move/delete, tablet filmstrip, video playback with JNI DataSource, new folder, in-app media import (copy), media Move mode, folder import (copy + move), folder copy/move inside vault, export folder copy + move out to device, delete photo, remove vault via long-press — then verified with upstream `gocryptfs` on the host that the resulting vault decrypts and imported/copied/moved/exported files are byte-identical; device source deletion and MediaStore refresh were checked for Move operations.
- Release build checked: no `ACCESS_NETWORK_STATE`; `INTERNET` present for update checks; `FLAG_SECURE` active while unlocked (screencap returns black) and cleared on lock; release-mode JNI (video thumbnails/playback) works after R8.
- 16 KB page alignment verified on both ELF shared libraries.

## Known limitations

- Android only (native libraries are built for Android; the UI itself is portable).
- SD-card vaults outside app-specific directories may be unreadable due to Android storage rules; internal storage works via "All files access".
- Unsupported media: HEIC/AVIF images and codecs ExoPlayer does not support are listed as "Not previewable" or fail with a clear message.
- Long-press actions apply to folders, photos and videos; other file types can be moved/copied as part of folders, but have no direct action sheet or viewer yet. Folders can be moved/copied/exported but not deleted or renamed from the UI.
- The in-app device folder picker browses internal storage (`/storage/emulated/0`); SD-card paths are not exposed there yet.
- Move out/import Move delete originals via raw path / MediaStore delete; after moving a folder, deleted media files are rescanned so galleries drop stale entries (some third-party gallery caches may update lazily).
- `test/fixtures/` vaults are encrypted with the known password `test-password` and are only for tests.
