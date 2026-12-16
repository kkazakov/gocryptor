import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/widgets.dart';
import '../../core/crypto/native_core.dart';
import '../../core/crypto/session_controller.dart';
import '../../core/models/entry.dart';
import '../../core/storage/providers.dart';
import 'add_vault_flow.dart';
import 'create_vault_sheet.dart';

Future<void> startCreateVaultFlow(BuildContext context, WidgetRef ref) async {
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
      if (context.mounted) showAppSnack(context, 'Could not open the folder picker.');
      return;
    }
    if (chosen == null) return;
    final path = cleanPickedPath(chosen);
    if (!context.mounted) return;

    String? issue;
    try {
      if (await checkVaultInBackground(path)) {
        issue = 'already_vault';
      } else {
        final dir = Directory(path);
        if (!dir.existsSync() || dir.listSync(followLinks: false).isNotEmpty) {
          issue = 'not_empty';
        }
      }
    } catch (_) {
      issue = 'unreadable';
    }
    if (!context.mounted) return;

    if (issue != null) {
      final choice = await showAdaptiveSheet<String>(
        context: context,
        builder: (_) => CreateVaultIssueSheet(path: path, issue: issue!),
      );
      if (choice == 'again') continue;
      return;
    }

    final created = await showAdaptiveSheet<bool>(
      context: context,
      builder: (_) => CreateVaultSheet(path: path, defaultName: baseName(path)),
    );
    if (created == true && context.mounted) {
      final session = ref.read(vaultSessionProvider).session;
      if (session != null) {
        context.push('/vault/${session.vault.id}');
      }
    }
    return;
  }
}
