import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../models/entry.dart';
import '../models/vault.dart';
import '../platform/platform_bridge.dart';

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPreferencesProvider must be overridden in main()');
});

final platformBridgeProvider = Provider<PlatformBridge>((ref) => PlatformBridge());

// ---------------- Theme ----------------

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);

class ThemeModeController extends Notifier<ThemeMode> {
  static const _key = 'theme_mode';

  @override
  ThemeMode build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return decode(prefs.getString(_key));
  }

  Future<void> setMode(ThemeMode mode) async {
    if (state == mode) return;
    state = mode;
    await ref.read(sharedPreferencesProvider).setString(_key, encode(mode));
  }

  static ThemeMode decode(String? raw) => switch (raw) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  static String encode(ThemeMode mode) => switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };
}

// ---------------- Playback ----------------

final loopVideoProvider = NotifierProvider<LoopVideoController, bool>(LoopVideoController.new);

class LoopVideoController extends Notifier<bool> {
  static const _key = 'loop_video';

  @override
  bool build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return prefs.getBool(_key) ?? false;
  }

  Future<void> setLoop(bool value) async {
    if (state == value) return;
    state = value;
    await ref.read(sharedPreferencesProvider).setBool(_key, value);
  }
}

final startMutedVideoProvider =
    NotifierProvider<StartMutedVideoController, bool>(StartMutedVideoController.new);

class StartMutedVideoController extends Notifier<bool> {
  static const _key = 'mute_videos';

  @override
  bool build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return prefs.getBool(_key) ?? false;
  }

  Future<void> setStartMuted(bool value) async {
    if (state == value) return;
    state = value;
    await ref.read(sharedPreferencesProvider).setBool(_key, value);
  }
}

final checkUpdatesOnStartProvider =
    NotifierProvider<CheckUpdatesOnStartController, bool>(CheckUpdatesOnStartController.new);

class CheckUpdatesOnStartController extends Notifier<bool> {
  static const _key = 'check_updates_on_start';

  @override
  bool build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return prefs.getBool(_key) ?? true;
  }

  Future<void> setEnabled(bool value) async {
    if (state == value) return;
    state = value;
    await ref.read(sharedPreferencesProvider).setBool(_key, value);
  }
}

// ---------------- Inactivity lock ----------------

/// Default idle timeout for locking an open vault. Overridable in tests.
final inactivityLockTimeoutProvider = Provider<Duration>((ref) => const Duration(minutes: 5));

final autoLockInactivityProvider =
    NotifierProvider<AutoLockInactivityController, bool>(AutoLockInactivityController.new);

class AutoLockInactivityController extends Notifier<bool> {
  static const _key = 'lock_inactivity';

  @override
  bool build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return prefs.getBool(_key) ?? true;
  }

  Future<void> setEnabled(bool value) async {
    if (state == value) return;
    state = value;
    await ref.read(sharedPreferencesProvider).setBool(_key, value);
  }
}

// ---------------- Vault registry ----------------

final vaultRegistryProvider = NotifierProvider<VaultRegistry, List<Vault>>(VaultRegistry.new);

class VaultRegistry extends Notifier<List<Vault>> {
  static const _key = 'vaults';
  final Random _random = Random.secure();

  @override
  List<Vault> build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return Vault.decodeList(prefs.getString(_key));
  }

  Future<void> _persist(List<Vault> next) async {
    state = next;
    await ref.read(sharedPreferencesProvider).setString(_key, Vault.encodeList(next));
  }

  String _newId() {
    final a = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final b = _random.nextInt(1 << 32).toRadixString(36);
    return '$a-$b';
  }

  bool containsPath(String path) => state.any((v) => v.path == path);

  /// Adds a vault and returns it. Returns null if the path is already registered.
  Future<Vault?> add({required String name, required String path}) async {
    if (containsPath(path)) return null;
    final vault = Vault(id: _newId(), name: name, path: path, addedAt: DateTime.now());
    await _persist([...state, vault]);
    return vault;
  }

  Future<void> touch(String id) async {
    final now = DateTime.now();
    final next = [
      for (final v in state) v.id == id ? v.copyWith(lastOpenedAt: now) : v,
    ];
    await _persist(next);
  }

  Future<void> remove(String id) async {
    await _persist(state.where((v) => v.id != id).toList());
  }
}

// ---------------- Browser view mode (per vault, remembered) ----------------

enum BrowserViewMode { grid, list }

final viewModeStoreProvider = Provider<ViewModeStore>((ref) => ViewModeStore(ref.watch(sharedPreferencesProvider)));

class ViewModeStore {
  ViewModeStore(this._prefs);

  final SharedPreferences _prefs;

  BrowserViewMode modeFor(String vaultId) =>
      _prefs.getString('view_mode_$vaultId') == 'list' ? BrowserViewMode.list : BrowserViewMode.grid;

  Future<void> setMode(String vaultId, BrowserViewMode mode) =>
      _prefs.setString('view_mode_$vaultId', mode.name);

  EntrySort sortFor(String vaultId) {
    final name = _prefs.getString('sort_order_$vaultId');
    return EntrySort.values.firstWhere((order) => order.name == name, orElse: () => EntrySort.modifiedDesc);
  }

  Future<void> setSort(String vaultId, EntrySort order) =>
      _prefs.setString('sort_order_$vaultId', order.name);

  bool orderFoldersFor(String vaultId) => _prefs.getBool('order_folders_$vaultId') ?? true;

  Future<void> setOrderFolders(String vaultId, bool value) =>
      _prefs.setBool('order_folders_$vaultId', value);
}
