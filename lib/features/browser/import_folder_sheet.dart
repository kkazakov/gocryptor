import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';

/// Returns 'copy' or 'move', or null when dismissed.
Future<String?> showFolderImportSheet(
  BuildContext context, {
  required String folderName,
  required String insideName,
}) {
  return showAdaptiveSheet<String>(
    context: context,
    builder: (_) => _FolderImportSheet(folderName: folderName, insideName: insideName),
  );
}

class _FolderImportSheet extends StatelessWidget {
  const _FolderImportSheet({required this.folderName, required this.insideName});

  final String folderName;
  final String insideName;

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
            folderName,
            style: serifStyle(size: 28, color: c.ink),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Text(
            'Into $insideName',
            style: uiStyle(size: 12.5, color: c.muted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 18),
          _ChoiceRow(
            icon: Icons.copy_rounded,
            label: 'Copy into vault',
            detail: 'Encrypt a copy; the folder stays on this device',
            onTap: () => Navigator.of(context).pop('copy'),
          ),
          const SizedBox(height: 8),
          _ChoiceRow(
            icon: Icons.drive_file_move_outlined,
            label: 'Move into vault',
            detail: 'Encrypt into the vault, then remove the folder from this device',
            onTap: () => Navigator.of(context).pop('move'),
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

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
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
          padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: c.tile, borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center,
                child: Icon(icon, size: 19, color: c.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: uiStyle(size: 14, weight: FontWeight.w600, color: c.ink)),
                    const SizedBox(height: 2),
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
