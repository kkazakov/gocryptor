import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gocryptor/app/app.dart';
import 'package:gocryptor/app/theme.dart';
import 'package:gocryptor/core/crypto/session_controller.dart';
import 'package:gocryptor/core/models/vault.dart';
import 'package:gocryptor/core/storage/providers.dart';
import 'package:gocryptor/features/vaults/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('home shows empty state and primary actions', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(theme: lightTheme, home: const HomeScreen()),
      ),
    );
    expect(find.text('Vaults'), findsOneWidget);
    expect(find.text('Add folder'), findsOneWidget);
    expect(find.text('New vault'), findsOneWidget);
    expect(find.text('No encrypted folders yet'), findsOneWidget);
    expect(find.textContaining('quiet place'), findsOneWidget);
  });

  test('theme mode persists and defaults to system', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
    addTearDown(container.dispose);
    expect(container.read(themeModeProvider), ThemeMode.system);
    await container.read(themeModeProvider.notifier).setMode(ThemeMode.dark);
    expect(container.read(themeModeProvider), ThemeMode.dark);
    expect(prefs.getString('theme_mode'), 'dark');
    await container.read(themeModeProvider.notifier).setMode(ThemeMode.light);
    expect(prefs.getString('theme_mode'), 'light');
    await container.read(themeModeProvider.notifier).setMode(ThemeMode.system);
    expect(prefs.getString('theme_mode'), 'system');
  });

  test('vault registry adds, dedupes, touches and removes', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
    addTearDown(container.dispose);
    final registry = container.read(vaultRegistryProvider.notifier);
    final added = await registry.add(name: 'Field Notes', path: '/storage/emulated/0/Documents/Field Notes');
    expect(added, isNotNull);
    expect(container.read(vaultRegistryProvider), hasLength(1));
    final duplicate = await registry.add(name: 'Again', path: '/storage/emulated/0/Documents/Field Notes');
    expect(duplicate, isNull);
    await registry.touch(added!.id);
    expect(container.read(vaultRegistryProvider).single.lastOpenedAt, isNotNull);
    await registry.remove(added.id);
    expect(container.read(vaultRegistryProvider), isEmpty);
  });

  test('video loop setting defaults off and persists', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
    addTearDown(container.dispose);
    expect(container.read(loopVideoProvider), isFalse);
    await container.read(loopVideoProvider.notifier).setLoop(true);
    expect(container.read(loopVideoProvider), isTrue);
    expect(prefs.getBool('loop_video'), isTrue);
    await container.read(loopVideoProvider.notifier).setLoop(false);
    expect(container.read(loopVideoProvider), isFalse);
    expect(prefs.getBool('loop_video'), isFalse);
  });

  test('start-muted setting defaults off and persists', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
    addTearDown(container.dispose);
    expect(container.read(startMutedVideoProvider), isFalse);
    await container.read(startMutedVideoProvider.notifier).setStartMuted(true);
    expect(container.read(startMutedVideoProvider), isTrue);
    expect(prefs.getBool('mute_videos'), isTrue);
    await container.read(startMutedVideoProvider.notifier).setStartMuted(false);
    expect(container.read(startMutedVideoProvider), isFalse);
    expect(prefs.getBool('mute_videos'), isFalse);
  });

  test('check-updates-on-start defaults on and persists off', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
    addTearDown(container.dispose);
    expect(container.read(checkUpdatesOnStartProvider), isTrue);
    await container.read(checkUpdatesOnStartProvider.notifier).setEnabled(false);
    expect(container.read(checkUpdatesOnStartProvider), isFalse);
    expect(prefs.getBool('check_updates_on_start'), isFalse);
    await container.read(checkUpdatesOnStartProvider.notifier).setEnabled(true);
    expect(container.read(checkUpdatesOnStartProvider), isTrue);
    expect(prefs.getBool('check_updates_on_start'), isTrue);
  });


  test('inactivity lock defaults to on with a 5 minute timeout and persists off', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
    addTearDown(container.dispose);
    expect(container.read(autoLockInactivityProvider), isTrue);
    expect(container.read(inactivityLockTimeoutProvider), const Duration(minutes: 5));
    await container.read(autoLockInactivityProvider.notifier).setEnabled(false);
    expect(container.read(autoLockInactivityProvider), isFalse);
    expect(prefs.getBool('lock_inactivity'), isFalse);
    await container.read(autoLockInactivityProvider.notifier).setEnabled(true);
    expect(container.read(autoLockInactivityProvider), isTrue);
    expect(prefs.getBool('lock_inactivity'), isTrue);
  });

  testWidgets('open vault locks after inactivity, activity resets timer, disabled disables it', (tester) async {
    SharedPreferences.setMockInitialValues({'check_updates_on_start': false});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      inactivityLockTimeoutProvider.overrideWithValue(const Duration(milliseconds: 500)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const GocryptorApp()));
    await tester.pump();

    final vault = Vault(id: 'v1', name: 'Vault', path: '/tmp/vault', addedAt: DateTime(2026, 1, 1));
    container.read(vaultSessionProvider.notifier).activate(999001, vault);
    await tester.pump();
    expect(container.read(vaultSessionProvider).isUnlocked, isTrue);

    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(vaultSessionProvider).isUnlocked, isTrue);

    // A touch restarts the countdown.
    await tester.tapAt(const Offset(200, 200));
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(vaultSessionProvider).isUnlocked, isTrue);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(container.read(vaultSessionProvider).isUnlocked, isFalse);

    // With the setting off there is no idle lock.
    await container.read(autoLockInactivityProvider.notifier).setEnabled(false);
    container.read(vaultSessionProvider.notifier).activate(999002, vault);
    await tester.pump(const Duration(milliseconds: 700));
    expect(container.read(vaultSessionProvider).isUnlocked, isTrue);

    unawaited(container.read(vaultSessionProvider.notifier).lock());
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
