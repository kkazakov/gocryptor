import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/models/entry.dart';

/// Actions for a folder or a photo/video.
/// Returns one of 'move_in', 'copy_in', 'copy_out', 'move_out', 'delete', or null.
Future<String?> showEntryActionsSheet(BuildContext context, VaultEntry entry) {
  return showAdaptiveSheet<String>(
    context: context,
    builder: (_) => _EntryActionsSheet(entry: entry),
  );
}

class _EntryActionsSheet extends StatelessWidget {
  const _EntryActionsSheet({required this.entry});

  final VaultEntry entry;

  String get _kindLabel {
    if (entry.isFolder) return 'Folder';
    if (entry.isVideo) return 'Video';
    if (entry.isImage) return 'Photo';
    return 'File';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDialog = useDialogPresentation(context);
    return SheetSurface(
      isDialog: isDialog,
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            entry.name,
            style: serifStyle(size: 26, color: c.ink),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 5),
          Text(
            entry.isFolder ? 'Folder' : '${formatBytes(entry.size)} · $_kindLabel',
            style: uiStyle(size: 12.5, color: c.muted),
          ),
          const SizedBox(height: 14),
          _ActionRow(
            icon: Icons.drive_file_move_outlined,
            label: 'Move to…',
            detail: 'Move into another folder in this vault',
            onTap: () => Navigator.of(context).pop('move_in'),
          ),
          const SizedBox(height: 6),
          _ActionRow(
            icon: Icons.copy_rounded,
            label: 'Copy to…',
            detail: 'Copy into another folder in this vault',
            onTap: () => Navigator.of(context).pop('copy_in'),
          ),
          const SizedBox(height: 10),
          _ActionRow(
            icon: Icons.save_alt_rounded,
            label: 'Copy out of vault…',
            detail: 'Decrypt a copy into device storage',
            onTap: () => Navigator.of(context).pop('copy_out'),
          ),
          const SizedBox(height: 6),
          _ActionRow(
            icon: Icons.drive_file_move_rounded,
            label: 'Move out of vault…',
            detail: 'Decrypt into device storage and remove from this vault',
            onTap: () => Navigator.of(context).pop('move_out'),
          ),
          if (!entry.isFolder) ...[
            const SizedBox(height: 10),
            _ActionRow(
              icon: Icons.delete_outline_rounded,
              label: 'Delete from vault',
              detail: 'Remove permanently from the vault',
              danger: true,
              onTap: () => Navigator.of(context).pop('delete'),
            ),
          ],
          const SizedBox(height: 4),
          SizedBox(
            height: 42,
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(
                foregroundColor: c.muted,
                textStyle: uiStyle(size: 14.5, weight: FontWeight.w500),
              ),
              child: const Text('Cancel'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.label,
    required this.detail,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final String detail;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final iconColor = danger ? c.danger : c.accent;
    final labelColor = danger ? c.danger : c.ink;
    return Material(
      color: c.paper,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.line),
          ),
          padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: danger ? c.danger.withValues(alpha: 0.12) : c.tile,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 18, color: iconColor),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: uiStyle(size: 14, weight: FontWeight.w600, color: labelColor)),
                    const SizedBox(height: 1),
                    Text(detail, style: uiStyle(size: 11.5, color: c.muted, height: 1.35)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 19, color: c.faint),
            ],
          ),
        ),
      ),
    );
  }
}
