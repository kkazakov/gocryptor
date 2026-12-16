import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/models/entry.dart';

class AddVaultSheet extends StatelessWidget {
  const AddVaultSheet({
    super.key,
    required this.path,
    required this.isVault,
  });

  final String path;
  final bool isVault;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDialog = useDialogPresentation(context);
    final name = baseName(path);
    return SheetSurface(
      isDialog: isDialog,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isVault ? 'Add this vault?' : 'Not a gocryptfs vault',
            style: serifStyle(size: isVault ? 32 : 30, color: c.ink),
          ),
          const SizedBox(height: 6),
          Text(
            isVault ? 'Selected folder' : 'Selected folder',
            style: uiStyle(size: 13, color: c.muted),
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: c.tile,
                  borderRadius: BorderRadius.circular(13),
                ),
                alignment: Alignment.center,
                child: Icon(
                  isVault ? Icons.folder_outlined : Icons.folder_off_outlined,
                  size: 24,
                  color: isVault ? c.accent : c.muted,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: uiStyle(size: 16, weight: FontWeight.w600, color: c.ink),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      path,
                      style: uiStyle(size: 12, color: c.muted, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (isVault)
            Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: c.accent.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(Icons.check_rounded, size: 14, color: c.accent),
                ),
                const SizedBox(width: 9),
                Text(
                  'gocryptfs.conf found',
                  style: uiStyle(size: 13.5, weight: FontWeight.w500, color: c.ink),
                ),
              ],
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(Icons.error_outline_rounded, size: 19, color: c.muted),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'No gocryptfs.conf in this folder. Pick the folder that contains the gocryptfs vault.',
                    style: uiStyle(size: 13, color: c.muted, height: 1.45),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 24),
          if (isVault) ...[
            PrimaryButton(
              label: 'Add vault',
              onTap: () => Navigator.of(context).pop('add'),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 46,
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  foregroundColor: c.muted,
                  textStyle: uiStyle(size: 14.5, weight: FontWeight.w500),
                ),
                child: const Text('Cancel'),
              ),
            ),
          ] else ...[
            PrimaryButton(
              label: 'Choose another folder',
              onTap: () => Navigator.of(context).pop('again'),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 46,
              width: double.infinity,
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
        ],
      ),
    );
  }
}

class AddVaultPermissionDialog extends StatelessWidget {
  const AddVaultPermissionDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Dialog(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Allow folder access', style: serifStyle(size: 30, color: c.ink)),
              const SizedBox(height: 10),
              Text(
                'Gocryptor reads your encrypted folders in place with Android\'s “All files access” permission. '
                'It only reads the vault folders you add, and never uploads anything.',
                style: uiStyle(size: 13.5, color: c.muted, height: 1.5),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    style: TextButton.styleFrom(
                      foregroundColor: c.muted,
                      textStyle: uiStyle(size: 14, weight: FontWeight.w500),
                    ),
                    child: const Text('Not now'),
                  ),
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: TextButton.styleFrom(
                      foregroundColor: c.accent,
                      textStyle: uiStyle(size: 14, weight: FontWeight.w600),
                    ),
                    child: const Text('Open settings'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
