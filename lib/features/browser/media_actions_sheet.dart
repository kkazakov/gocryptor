import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/models/entry.dart';

/// Returns 'move' or 'copy', or null when dismissed.
Future<String?> showMediaActionsSheet(BuildContext context, VaultEntry entry) {
  return showAdaptiveSheet<String>(
    context: context,
    builder: (_) => _MediaActionsSheet(entry: entry),
  );
}

class _MediaActionsSheet extends StatelessWidget {
  const _MediaActionsSheet({required this.entry});

  final VaultEntry entry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDialog = useDialogPresentation(context);
    return SheetSurface(
      isDialog: isDialog,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            entry.name,
            style: serifStyle(size: 27, color: c.ink),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Text(
            '${formatBytes(entry.size)} · ${entry.isVideo ? 'Video' : 'Photo'}',
            style: uiStyle(size: 12.5, color: c.muted),
          ),
          const SizedBox(height: 18),
          _ActionRow(
            icon: Icons.drive_file_move_outlined,
            label: 'Move to…',
            detail: 'Move into another folder in this vault',
            onTap: () => Navigator.of(context).pop('move'),
          ),
          const SizedBox(height: 8),
          _ActionRow(
            icon: Icons.content_copy_rounded,
            label: 'Copy to…',
            detail: 'Keep the original and add a copy elsewhere',
            onTap: () => Navigator.of(context).pop('copy'),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 44,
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
  });

  final IconData icon;
  final String label;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.paper,
      borderRadius: BorderRadius.circular(15),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: c.line),
          ),
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: c.tile, borderRadius: BorderRadius.circular(11)),
                alignment: Alignment.center,
                child: Icon(icon, size: 20, color: c.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: uiStyle(size: 14.5, weight: FontWeight.w600, color: c.ink)),
                    const SizedBox(height: 2),
                    Text(detail, style: uiStyle(size: 12, color: c.muted)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 20, color: c.faint),
            ],
          ),
        ),
      ),
    );
  }
}
