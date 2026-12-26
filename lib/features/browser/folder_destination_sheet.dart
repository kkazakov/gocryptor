import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/crypto/native_core.dart';
import '../../core/models/entry.dart';

Future<String?> showFolderDestinationSheet(
  BuildContext context, {
  required int sessionId,
  required String vaultName,
  required String title,
  required String actionLabel,
  required String forbiddenPath,
}) {
  return showAdaptiveSheet<String>(
    context: context,
    builder: (_) => _FolderDestinationSheet(
      sessionId: sessionId,
      vaultName: vaultName,
      title: title,
      actionLabel: actionLabel,
      forbiddenPath: forbiddenPath,
    ),
  );
}

class _FolderDestinationSheet extends StatefulWidget {
  const _FolderDestinationSheet({
    required this.sessionId,
    required this.vaultName,
    required this.title,
    required this.actionLabel,
    required this.forbiddenPath,
  });

  final int sessionId;
  final String vaultName;
  final String title;
  final String actionLabel;
  final String forbiddenPath;

  @override
  State<_FolderDestinationSheet> createState() => _FolderDestinationSheetState();
}

class _FolderDestinationSheetState extends State<_FolderDestinationSheet> {
  final Map<String, List<VaultEntry>> _children = {};
  final Set<String> _loading = {};
  final Set<String> _expanded = {'/'};
  String? _selected;
  bool _initialLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadChildren('/'));
  }

  Future<void> _loadChildren(String dir) async {
    if (_children.containsKey(dir) || _loading.contains(dir)) return;
    _loading.add(dir);
    try {
      final entries = await listInBackground(widget.sessionId, dir);
      if (!mounted) return;
      setState(() {
        final folders = entries.where((e) => e.isFolder).toList();
        sortEntries(folders, order: EntrySort.alphabeticalAsc);
        _children[dir] = folders;
        if (dir == '/') _initialLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (dir == '/') {
          _initialLoading = false;
          _error = 'Could not read the folders in this vault.';
        } else {
          _children[dir] = const [];
        }
      });
    } finally {
      _loading.remove(dir);
    }
  }

  bool _isForbidden(String path) {
    final f = widget.forbiddenPath;
    if (f == '/' || f.isEmpty) return true;
    return path == f || path.startsWith('$f/');
  }

  List<Widget> _rowsFor(String dir, int depth) {
    final children = _children[dir];
    if (children == null) return const [];
    final rows = <Widget>[];
    for (final folder in children) {
      final expanded = _expanded.contains(folder.path);
      final loaded = _children[folder.path];
      final hasChildren = loaded == null ? true : loaded.isNotEmpty;
      rows.add(_DestinationRow(
        depth: depth,
        label: folder.name,
        selected: _selected == folder.path,
        disabled: _isForbidden(folder.path),
        expanded: expanded,
        showChevron: hasChildren,
        onToggle: () {
          setState(() {
            if (_expanded.contains(folder.path)) {
              _expanded.remove(folder.path);
            } else {
              _expanded.add(folder.path);
              unawaited(_loadChildren(folder.path));
            }
          });
        },
        onSelect: () => setState(() => _selected = folder.path),
      ));
      if (expanded) rows.addAll(_rowsFor(folder.path, depth + 1));
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDialog = useDialogPresentation(context);
    final rootSelectable = !_isForbidden('/');
    return SheetSurface(
      isDialog: isDialog,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.title, style: serifStyle(size: 29, color: c.ink), maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 6),
          Text('Pick a destination folder', style: uiStyle(size: 12.5, color: c.muted)),
          const SizedBox(height: 14),
          Container(
            constraints: const BoxConstraints(maxHeight: 300, minHeight: 160),
            decoration: BoxDecoration(
              color: c.paper,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: _initialLoading
                ? const Center(child: Padding(padding: EdgeInsets.all(28), child: Spinner()))
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(_error!, style: uiStyle(size: 13, color: c.muted)),
                        ),
                      )
                    : ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        children: [
                          _DestinationRow(
                            depth: 0,
                            label: widget.vaultName,
                            icon: Icons.folder_open_outlined,
                            selected: _selected == '/',
                            disabled: !rootSelectable,
                            expanded: true,
                            showChevron: false,
                            onSelect: () => setState(() => _selected = '/'),
                          ),
                          ..._rowsFor('/', 1),
                          if ((_children['/'] ?? const []).isEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                              child: Text(
                                'No subfolders — pick the vault root.',
                                style: uiStyle(size: 12.5, color: c.muted),
                              ),
                            ),
                        ],
                      ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: widget.actionLabel,
            onTap: _selected == null ? null : () => Navigator.of(context).pop(_selected),
          ),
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

class _DestinationRow extends StatelessWidget {
  const _DestinationRow({
    required this.depth,
    required this.label,
    required this.selected,
    required this.disabled,
    required this.expanded,
    required this.showChevron,
    required this.onSelect,
    this.onToggle,
    this.icon = Icons.folder_outlined,
  });

  final int depth;
  final String label;
  final bool selected;
  final bool disabled;
  final bool expanded;
  final bool showChevron;
  final VoidCallback onSelect;
  final VoidCallback? onToggle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = disabled ? c.faint : (selected ? c.accent : c.ink);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? c.accent.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: disabled ? null : onSelect,
          child: SizedBox(
            height: 40,
            child: Row(
              children: [
                const SizedBox(width: 4),
                SizedBox(
                  width: 24,
                  height: 40,
                  child: showChevron
                      ? InkWell(
                          onTap: onToggle,
                          borderRadius: BorderRadius.circular(6),
                          child: Icon(
                            expanded ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
                            size: 18,
                            color: c.faint,
                          ),
                        )
                      : null,
                ),
                SizedBox(width: depth == 0 ? 0 : depth * 14.0),
                Icon(icon, size: 18, color: selected ? c.accent : c.muted),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    label,
                    style: uiStyle(
                      size: 13.5,
                      weight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: fg,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (selected)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(Icons.check_circle_rounded, size: 18, color: c.accent),
                  ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
