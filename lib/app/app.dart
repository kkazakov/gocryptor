import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/crypto/session_controller.dart';
import '../core/storage/providers.dart';
import '../core/updates/update_checker.dart';
import '../core/version.dart';
import '../features/browser/browser_screen.dart';
import '../features/browser/device_folder_picker_screen.dart';
import '../features/browser/device_media_picker_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/vaults/home_screen.dart';
import '../features/viewer/image_viewer_screen.dart';
import '../features/viewer/video_viewer_screen.dart';
import 'theme.dart';

class GocryptorApp extends ConsumerStatefulWidget {
  const GocryptorApp({super.key});

  @override
  ConsumerState<GocryptorApp> createState() => _GocryptorAppState();
}

class _GocryptorAppState extends ConsumerState<GocryptorApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final GoRouter _router;
  bool _updateDialogShown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _router = GoRouter(
      navigatorKey: _navigatorKey,
      initialLocation: '/',
      redirect: (context, state) {
        final loc = state.matchedLocation;
        if (!loc.startsWith('/vault')) return null;
        if (!ref.read(vaultSessionProvider).isUnlocked) return '/';
        final extra = state.extra;
        if (loc.endsWith('/image') && extra is! ImageViewerArgs) return '/';
        if (loc.endsWith('/video') && extra is! VideoViewerArgs) return '/';
        if (loc.endsWith('/import') && extra is! MediaImportArgs) return '/';
        if (loc.endsWith('/device-folders') && extra is! DeviceFolderPickerArgs) return '/';
        return null;
      },
      routes: [
        GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
        GoRoute(path: '/settings', builder: (context, state) => const SettingsScreen()),
        GoRoute(
          path: '/vault/:vaultId',
          builder: (context, state) => VaultBrowserScreen(vaultId: state.pathParameters['vaultId']!),
        ),
        GoRoute(
          path: '/vault/:vaultId/image',
          builder: (context, state) => ImageViewerScreen(args: state.extra as ImageViewerArgs),
        ),
        GoRoute(
          path: '/vault/:vaultId/video',
          builder: (context, state) => VideoViewerScreen(args: state.extra as VideoViewerArgs),
        ),
        GoRoute(
          path: '/vault/:vaultId/import',
          builder: (context, state) => DeviceMediaPickerScreen(args: state.extra as MediaImportArgs),
        ),
        GoRoute(
          path: '/vault/:vaultId/device-folders',
          builder: (context, state) => DeviceFolderPickerScreen(args: state.extra as DeviceFolderPickerArgs),
        ),
      ],
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeCheckForUpdates());
  }

  Future<void> _maybeCheckForUpdates() async {
    if (_updateDialogShown) return;
    if (!ref.read(checkUpdatesOnStartProvider)) return;
    final info = await checkForUpdate();
    if (!mounted || info == null) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    if (ref.read(vaultSessionProvider).isUnlocked) return;
    final ctx = _navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    _updateDialogShown = true;
    final open = await showDialog<bool>(
      context: ctx,
      barrierColor: ctx.colors.scrim,
      builder: (dialogContext) {
        final c = dialogContext.colors;
        return AlertDialog(
          backgroundColor: c.surface,
          surfaceTintColor: Colors.transparent,
          title: Text(
            'Update available',
            style: serifStyle(size: 26, color: c.ink),
          ),
          content: Text(
            'Gocryptor ${info.version} is available on GitHub. You’re on $kGocryptorVersion.',
            style: uiStyle(size: 13.5, color: c.muted, height: 1.5),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              style: TextButton.styleFrom(
                foregroundColor: c.muted,
                textStyle: uiStyle(size: 14, weight: FontWeight.w500),
              ),
              child: const Text('Later'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: c.accent,
                textStyle: uiStyle(size: 14, weight: FontWeight.w600),
              ),
              child: const Text('Open release'),
            ),
          ],
        );
      },
    );
    if (open == true && mounted) {
      unawaited(ref.read(platformBridgeProvider).openUrl(info.releaseUrl.toString()));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Strict lock: any loss of foreground focus locks the open vault immediately.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      if (ref.read(vaultSessionProvider).isUnlocked) {
        unawaited(ref.read(vaultSessionProvider.notifier).lock());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);

    ref.listen<VaultSessionState>(vaultSessionProvider, (previous, next) {
      final wasUnlocked = previous?.isUnlocked ?? false;
      if (wasUnlocked && !next.isUnlocked) {
        _navigatorKey.currentState?.popUntil((route) => route.isFirst);
        _router.go('/');
        FocusManager.instance.primaryFocus?.unfocus();
      }
    });

    return MaterialApp.router(
      title: 'Gocryptor',
      debugShowCheckedModeBanner: false,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: themeMode,
      routerConfig: _router,
      builder: (context, child) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
            statusBarBrightness: dark ? Brightness.dark : Brightness.light,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
            systemNavigationBarContrastEnforced: false,
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
