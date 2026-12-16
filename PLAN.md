> Status (updated for v0.5.0): unified media viewer across photos/GIFs/videos with left/right swipe, direct pinch zoom on photos and videos, video auto-play on open/swipe, grid video play-icon tap fix, and fullscreen long-press actions (advance to next, or previous if last). Earlier v0.4.0 note: added "Check for updates on start" (on by default; GitHub latest-release check with Update available prompt, opens release page; off = no request). Earlier v0.3.0 note: added animated GIF playback in the image viewer, Loop videos and Start videos muted settings (both default off), and the mute/unmute button in video playback controls. Earlier v0.2.0 note: approved and implemented. Beyond the initial read-only plan, v1 now includes creating vaults/folders, importing media and whole folders (copy/move), copying/moving files and folders inside and out of the vault, deleting photos/videos from the vault, long-press Remove from app, and Light/Dark/Automatic theme in Settings. See README.md.

> **Status:** Approved and implemented, with scope extended during implementation: creating vaults, creating folders, importing photos/videos from the device, and copying/moving photos/videos inside a vault are in v1. Locking is strict on `inactive`/`hidden`/`paused` (any loss of foreground focus). Settings includes Automatic (default) / Light / Dark theme selection. See README.md for build, architecture and verification details.

# Gocryptor — plan for approval

An Android app (Flutter) that opens gocryptfs folders in place: add a folder, unlock it with its password, browse folders/photos/videos in list or grid, view images and play videos in-app, and lock automatically when the app loses focus.

Mockups: `design/mockups/index.html` · rendered boards in `design/mockups/out/`

---

## 1. Scope

**v1 (what gets built)**
- Add an existing gocryptfs folder through the system folder picker; validate `gocryptfs.conf`; store name + path (never a password).
- Unlock with password (scrypt on a worker thread); wrong password / corrupt vault / missing permission states.
- Browser: folders, images, videos, other files (listed as not previewable). Grid and list modes, remembered per vault. Breadcrumbs, back, manual lock.
- Image viewer: in-app, full-screen, swipe between images in the folder, pinch/double-tap zoom, chrome toggles on tap. Tablet adds a filmstrip.
- Video player: in-app, seekable, custom controls, fullscreen; decrypted stream only, no plaintext temp file.
- Adaptive layout: phone single-pane; tablet (≥ 840 dp) two-pane browser with folder tree; unlock/add become centered dialogs instead of bottom sheets.
- Auto-lock on losing focus: closes the vault, pops viewers, wipes keys, clears decrypted caches; `FLAG_SECURE` blocks screenshots/recents previews while unlocked.
- Light + dark themes; accessible targets, labels, text scaling.

**Not in v1 (say if you want any of these)**
- Creating new vaults, writes, rename/delete/upload, export/share, PDF/text/audio viewers, biometric unlock, iOS build.
- Read-only is intentional for v1: it keeps the native surface area small and the security story simple.

---

## 2. Technical design

### 2.1 Crypto core — reuse libgocryptfs (MIT)
Android apps cannot mount FUSE filesystems, so gocryptfs is used as a library, not a mount (same approach as DroidFS).

- Vendor `hardcore-sushi/libgocryptfs` (MIT fork of gocryptfs v2, pinned commit) under `native/gocryptfs/`. DroidFS itself is AGPL-3.0, so no DroidFS code is copied — only the MIT library.
- Expose a small read-only C ABI from Go: `open(path, password) → session`, `list(dir)`, `stat`, `openFile`, `read(handle, offset, buf)`, `closeFile`, `close(session)`, `isVault(path)`. Compiled with `go build -buildmode=c-shared` into `libgocryptfs.so` for `arm64-v8a` + `x86_64` (emulator), pure-Go crypto backend (AES-GCM / XChaCha20-Poly1305), no OpenSSL dependency. Check 16 KB page-size alignment on Android 15.
- Supported volume features: standard gocryptfs v2 (scrypt, AES-256-GCM, XChaCha20-Poly1305, long names, diriv, raw64, plaintextnames). Not supported: FIDO2, reverse mode.
- Compatibility is verified against a reference volume created by upstream `gocryptfs` CLI, including long file names.

### 2.2 Flutter ↔ native
- **Dart FFI** (`package:ffi`) directly to `libgocryptfs.so`; blocking calls run in a worker isolate so listing/decryption never blocks the UI. Password bytes are zeroed right after the unlock call; Dart never retains them.
- **Video**: Media3 ExoPlayer in a tiny Kotlin platform layer + `AndroidView(PlayerView)`. A custom `DataSource` calls a small JNI shim into the same loaded `libgocryptfs.so` for ranged reads → true seeking/streaming, zero plaintext on disk, no localhost HTTP server.
- **Images/thumbnails**: decrypted bytes decoded in memory with downsampled targets; bounded LRU cache (memory only, cleared on lock/exit). No plaintext or thumbnail files on disk, ever.

### 2.3 Storage & permissions
- `MANAGE_EXTERNAL_STORAGE` ("All files access") is required because libgocryptfs needs real POSIX paths, exactly like DroidFS. The system folder picker gives a tree URI which is mapped to its filesystem path; if permission is missing, a pre-prompt explains and opens the settings page.
- Vault registry (`shared_preferences`, backup disabled): id, display name, path, added/last-opened timestamps.
- Known limit: SD-card paths outside the app-specific folder may not be writable (no writes in v1, so reads are unaffected where the OS allows raw path access; otherwise the app explains why the folder can't be opened).
- Play Store note: Google restricts `MANAGE_EXTERNAL_STORAGE`; sideload/F-Droid is the clean distribution. A Play-compatible build would need a different storage design — flag if that matters.

### 2.4 App architecture
Feature-first layers (UI / logic / data), Riverpod for state, `go_router` for routing:

```
lib/
  app/            theme, router, adaptive shell, locale
  core/
    crypto/       FFI bindings, isolate worker, vault session, models
    storage/      vault registry, path mapping, folder picker, permissions
    platform/     lifecycle lock, FLAG_SECURE, video player bridge
  features/
    vaults/       home, add folder, unlock sheet/dialog
    browser/      folder listing, grid/list, breadcrumbs, adaptive two-pane
    viewer/       image viewer, video player
test/ unit, widget, integration
native/           gocryptfs fork + JNI shim + build scripts
design/           mockups
```

Locking pipeline (single owner: `VaultSessionController`):
1. Lifecycle observer sees `inactive` / `hidden` / `paused` → immediately lock (the strict reading of "switching out of focus"; pulling down the shade also locks — say if you want background-only instead).
2. Cancel in-flight jobs → close open file handles → `gcf_close` wipes keys → pop viewer/browser routes → clear image/thumbnail caches → drop password buffers.
3. `FLAG_SECURE` is set on the activity while a vault is unlocked (recents thumbnail is blank). Lock is also available manually in the browser top bar/sidebar.
4. Folder picker and permission screens happen while locked, so they are unaffected.

---

## 3. Design direction (shown in the mockups)

**Quiet archive.** Calm, editorial, secure — not neon/cyber.
- Palette: mineral paper `#F4F6F2`, ink `#13201A`, pine `#1E6B4E`, tile `#E5EDE6`, night `#0A0F0C`, mint `#86D4AE`; dark tokens for viewers and dark theme. Full palette + dark mapping defined in the mockup HTML.
- Type: Instrument Serif (titles, vault names) + Familjen Grotesk (UI, lists, metadata), bundled in-app.
- Shapes: hairline rules, flat surfaces, 13–16 px tile radii; no shadow cards, no gradients except viewer scrims.
- Breakpoints: < 600 dp single pane (3-col grid, bottom sheets); 600–839 dp single pane wider grid (4–5 cols, centered dialogs); ≥ 840 dp two-pane browser + filmstrip viewer.

---

## 4. Build phases & verification

**Phase 0 — Native core spike (first, de-risks everything)**
- Vendor libgocryptfs, add read-only exports, build `libgocryptfs.so` for x86_64 + arm64-v8a, smoke-test on the Android emulator: unlock a host-created reference vault, list dirs, read a file, verify wrong password fails.
- Also build a Linux `.so` of the same core for host tests and ELF page-alignment checks.

**Phase 1 — App shell, vaults, unlock**
- Flutter project (Android: minSdk 26, target 36), theme, router, registry, permission/path mapping, add-folder + unlock flows, FFI session layer.

**Phase 2 — Browser**
- Folder listing, grid/list toggle, thumbnails, breadcrumbs, phone/tablet adaptive layouts, empty/error/loading states, other-file rows.

**Phase 3 — Viewers**
- Image viewer (phone swipe, tablet filmstrip, zoom). Video: Media3 + custom DataSource via JNI, controls, orientation.

**Phase 4 — Locking, hardening, polish**
- Lifecycle lock + FLAG_SECURE + cache wiping; manual lock; accessibility pass; dark theme; release build.

**Verification**
- Unit/widget tests: registry, path mapping, file classification, adaptive layouts, lock-state transitions; host FFI tests against reference gocryptfs volumes (AES-GCM, XChaCha20, long names).
- Emulator (virtual device, per your note): end-to-end add/unlock/browse/view flows, lifecycle lock, screenshots of each screen for visual review; tablet AVD for the two-pane layout.
- Physical tablet over USB for real-device checks (currently `adb devices` shows `4716c5e unauthorized` — accept the RSA prompt on the tablet when we get there). Screenshots come from the virtual device only.
- Also verify: no plaintext files written during browse/playback, `FLAG_SECURE` active, 16 KB page alignment, rotation/resume.

---

## 5. Decisions to confirm

1. **Read-only v1** (default) vs. include create-vault/write operations now.
2. **Strict lock** on any focus loss including notification shade (default per your request) vs. only on background/home.
3. **Distribution**: sideload/F-Droid with All files access (default) — Play Store would need a different storage approach.
4. **Name**: "Gocryptor" (from the repo folder) — change if you have another.
5. **Visual direction / mockups**: approve as shown, or tell me what to change (dark-first, different palette, type, layout).
