import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/models/entry.dart';
import 'device_folder_picker_screen.dart';

Future<bool?> showExportEntryDialog(
  BuildContext context,
  VaultEntry entry,
  String destDir, {
  required bool moving,
}) {
  final c = context.colors;
  final destLabel = destDir == kDeviceStorageRoot ? 'Internal storage' : baseName(destDir);
  return showDialog<bool>(
    context: context,
    barrierColor: c.scrim,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      title: Text(
        moving ? 'Move out of vault?' : 'Copy out of vault?',
        style: serifStyle(size: 26, color: c.ink),
      ),
      content: Text(
        'A decrypted copy of “${entry.name}” will be saved to $destLabel. Anyone with access to this device can open it.'
        '${moving ? ' The original will be removed from the vault after the copy succeeds.' : ''}',
        style: uiStyle(size: 13.5, color: c.muted, height: 1.5),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          style: TextButton.styleFrom(
            foregroundColor: c.muted,
            textStyle: uiStyle(size: 14, weight: FontWeight.w500),
          ),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: TextButton.styleFrom(
            foregroundColor: c.accent,
            textStyle: uiStyle(size: 14, weight: FontWeight.w600),
          ),
          child: Text(moving ? 'Move out' : 'Copy out'),
        ),
      ],
    ),
  );
}

Future<bool?> showDeleteEntryDialog(BuildContext context, VaultEntry entry) {
  final c = context.colors;
  final label = entry.isVideo ? 'video' : 'photo';
  return showDialog<bool>(
    context: context,
    barrierColor: c.scrim,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      title: Text('Delete $label?', style: serifStyle(size: 26, color: c.ink)),
      content: Text(
        '“${entry.name}” will be removed from the vault permanently. This can’t be undone.',
        style: uiStyle(size: 13.5, color: c.muted, height: 1.5),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          style: TextButton.styleFrom(
            foregroundColor: c.muted,
            textStyle: uiStyle(size: 14, weight: FontWeight.w500),
          ),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: TextButton.styleFrom(
            foregroundColor: c.danger,
            textStyle: uiStyle(size: 14, weight: FontWeight.w600),
          ),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
}
