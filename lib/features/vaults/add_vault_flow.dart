import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/crypto/native_core.dart';
import '../../core/models/entry.dart';
import '../../core/storage/providers.dart';
import 'add_vault_sheet.dart';

String cleanPickedPath(String raw) {
  if (raw.length <= 1) return raw;
  return raw.replaceFirst(RegExp(r'/+$'), '');
}

/// Ensures "All files access" (or legacy read permission) before touching shared storage.
Future<bool> ensureStoragePermission(BuildContext context, WidgetRef ref) async {
  final bridge = ref.read(platformBridgeProvider);
  if (await bridge.hasStoragePermission()) return true;
  if (!context.mounted) return false;
  final proceed = await showDialog<bool>(
    context: context,
    barrierColor: context.colors.scrim,
    builder: (_) => const AddVaultPermissionDialog(),
  );
  if (proceed != true) return false;
  final granted = await bridge.requestStoragePermission();
  if (!granted && context.mounted) {
    showAppSnack(context, 'Folder access is needed to read vault folders in place.');
  }
  return granted;
}

Future<void> startAddVaultFlow(BuildContext context, WidgetRef ref) async {
  if (!await ensureStoragePermission(context, ref)) return;
  final bridge = ref.read(platformBridgeProvider);

  while (true) {
    if (!context.mounted) return;
    String? chosen;
    try {
      chosen = await bridge.pickFolder();
    } on PlatformException catch (e) {
      if (context.mounted) {
        showAppSnack(context, e.message ?? 'Could not use that folder.');
      }
      return;
    } catch (_) {
      if (context.mounted) {
        showAppSnack(context, 'Could not open the folder picker.');
      }
      return;
    }
    if (chosen == null) return; // user cancelled the system picker
    final path = cleanPickedPath(chosen);
    if (!context.mounted) return;

    bool isVault;
    try {
      isVault = await checkVaultInBackground(path);
    } catch (_) {
      isVault = false;
    }
    if (!context.mounted) return;

    if (isVault && ref.read(vaultRegistryProvider.notifier).containsPath(path)) {
      showAppSnack(context, 'That folder is already in your vaults.');
      return;
    }

    final choice = await showAdaptiveSheet<String>(
      context: context,
      builder: (_) => AddVaultSheet(path: path, isVault: isVault),
    );
    if (choice == 'add' && isVault) {
      final added = await ref
          .read(vaultRegistryProvider.notifier)
          .add(name: baseName(path), path: path);
      if (!context.mounted) return;
      if (added == null) {
        showAppSnack(context, 'That folder is already in your vaults.');
      }
      return;
    }
    if (choice == 'again') {
      continue;
    }
    return;
  }
}
