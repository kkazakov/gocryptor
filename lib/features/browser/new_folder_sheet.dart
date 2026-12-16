import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';

Future<String?> showNewFolderSheet(BuildContext context, {required String insideName}) {
  return showAdaptiveSheet<String>(
    context: context,
    builder: (_) => _NewFolderSheet(insideName: insideName),
  );
}

class _NewFolderSheet extends StatefulWidget {
  const _NewFolderSheet({required this.insideName});

  final String insideName;

  @override
  State<_NewFolderSheet> createState() => _NewFolderSheetState();
}

class _NewFolderSheetState extends State<_NewFolderSheet> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a folder name.');
      return;
    }
    if (name == '.' || name == '..' || name.contains('/') || name.contains('\u0000')) {
      setState(() => _error = 'That name can’t be used for a folder.');
      return;
    }
    Navigator.of(context).pop(name);
  }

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
          Text('New folder', style: serifStyle(size: 31, color: c.ink)),
          const SizedBox(height: 6),
          Text('Inside ${widget.insideName}', style: uiStyle(size: 12.5, color: c.muted)),
          const SizedBox(height: 20),
          Text('Folder name', style: uiStyle(size: 12.5, weight: FontWeight.w500, color: c.muted)),
          const SizedBox(height: 8),
          Container(
            height: 54,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: _error != null ? c.danger.withValues(alpha: 0.7) : c.line),
            ),
            child: TextField(
              controller: _controller,
              focusNode: _focus,
              autocorrect: false,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              style: uiStyle(size: 15, weight: FontWeight.w500, color: c.ink),
              decoration: const InputDecoration(
                border: InputBorder.none,
                isCollapsed: true,
                hintText: 'Folder name',
                contentPadding: EdgeInsets.symmetric(vertical: 15),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(Icons.error_outline_rounded, size: 17, color: c.danger),
                ),
                const SizedBox(width: 7),
                Expanded(child: Text(_error!, style: uiStyle(size: 12.5, color: c.danger))),
              ],
            ),
          ],
          const SizedBox(height: 18),
          PrimaryButton(label: 'Create folder', onTap: _submit),
          const SizedBox(height: 4),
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
