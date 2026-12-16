import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/models/entry.dart';
import 'new_folder_sheet.dart';

const String kDeviceStorageRoot = '/storage/emulated/0';

class DeviceFolderPickerArgs {
  const DeviceFolderPickerArgs({
    required this.title,
    required this.confirmLabel,
    this.initialPath = kDeviceStorageRoot,
    this.allowCreateFolder = true,
  });

  final String title;
  final String confirmLabel;
  final String initialPath;
  final bool allowCreateFolder;
}

class DeviceFolderInfo {
  const DeviceFolderInfo({required this.name, required this.path});

  final String name;
  final String path;
}

Future<List<DeviceFolderInfo>> listDeviceFoldersInBackground(String path) {
  return Isolate.run(() {
    final dir = Directory(path);
    final result = <DeviceFolderInfo>[];
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is! Directory) continue;
      final name = entity.path.split(Platform.pathSeparator).last;
      if (name.startsWith('.')) continue;
      result.add(DeviceFolderInfo(name: name, path: entity.path));
    }
    result.sort((a, b) => naturalCompare(a.name, b.name));
    return result;
  });
}

Future<List<String>> collectDeviceFilesInBackground(String dirPath) {
  return Isolate.run(() {
    final out = <String>[];
    for (final entity in Directory(dirPath).listSync(recursive: true, followLinks: false)) {
      if (entity is File) out.add(entity.path);
    }
    return out;
  });
}

Future<void> createDeviceFolderInBackground(String path) {
  return Isolate.run(() {
    final dir = Directory(path);
    if (dir.existsSync()) {
      throw const FileSystemException('A folder with that name already exists.');
    }
    dir.createSync(recursive: false);
  });
}

/// In-app folder browser for device storage (stays inside the app so strict locking holds).
/// Returns the chosen folder path, or null when cancelled.
class DeviceFolderPickerScreen extends ConsumerStatefulWidget {
  const DeviceFolderPickerScreen({super.key, required this.args});

  final DeviceFolderPickerArgs args;

  @override
  ConsumerState<DeviceFolderPickerScreen> createState() => _DeviceFolderPickerScreenState();
}

class _DeviceFolderPickerScreenState extends ConsumerState<DeviceFolderPickerScreen> {
  late String _path;
  List<DeviceFolderInfo>? _folders;
  String? _error;
  bool _busy = false;

  String get _root => kDeviceStorageRoot;

  @override
  void initState() {
    super.initState();
    _path = widget.args.initialPath;
    _load(_path);
  }

  Future<void> _load(String path, {bool reset = true}) async {
    if (reset) {
      setState(() {
        _path = path;
        _folders = null;
        _error = null;
      });
    } else {
      setState(() => _error = null);
    }
    try {
      final folders = await listDeviceFoldersInBackground(path);
      if (!mounted || _path != path) return;
      setState(() => _folders = folders);
    } catch (_) {
      if (!mounted || _path != path) return;
      setState(() {
        _folders = const [];
        _error = 'Could not read this folder.';
      });
    }
  }

  bool get _canGoUp {
    if (_path == _root) return false;
    return _path.startsWith('$_root/');
  }

  String get _relativeLabel {
    if (_path == _root) return 'Internal storage';
    if (_path.startsWith('$_root/')) {
      return 'Internal storage / ${_path.substring(_root.length + 1)}';
    }
    return _path;
  }

  Future<void> _goUp() async {
    if (!_canGoUp) return;
    final parent = parentVaultPath(_path);
    await _load(parent);
  }

  Future<void> _createFolder() async {
    if (_busy) return;
    final name = await showNewFolderSheet(context, insideName: _path == _root ? 'Internal storage' : baseName(_path));
    if (name == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await createDeviceFolderInBackground(joinVaultPath(_path, name));
      if (!mounted) return;
      await _load(_path, reset: false);
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, e is FileSystemException && e.message.isNotEmpty ? e.message : 'Could not create the folder.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final width = MediaQuery.sizeOf(context).width;
    final horizontal = width >= 600 ? 32.0 : 22.0;
    final folders = _folders;

    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(12, 4, horizontal - 8, 0),
                  child: Row(
                    children: [
                      SquareIconButton(
                        icon: Icons.arrow_back,
                        tooltip: 'Back',
                        onTap: () => context.pop(),
                        iconSize: 22,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.args.title,
                              style: serifStyle(size: 29, color: c.ink),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _relativeLabel,
                              style: uiStyle(size: 12.5, color: c.muted),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      SquareIconButton(
                        icon: Icons.arrow_upward_rounded,
                        tooltip: 'Up one folder',
                        onTap: _canGoUp ? _goUp : null,
                        foreground: _canGoUp ? c.ink : c.faint,
                        iconSize: 21,
                      ),
                      if (widget.args.allowCreateFolder)
                        SquareIconButton(
                          icon: Icons.create_new_folder_outlined,
                          tooltip: 'New folder',
                          onTap: _busy ? null : _createFolder,
                          iconSize: 21,
                        ),
                    ],
                  ),
                ),
                SizedBox(height: 14),
                Expanded(child: _buildList(context, folders, horizontal)),
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(horizontal, 10, horizontal, 6),
                    child: PrimaryButton(
                      label: widget.args.confirmLabel,
                      leading: const Icon(Icons.check_rounded),
                      onTap: _busy ? null : () => context.pop<String>(_path),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildList(BuildContext context, List<DeviceFolderInfo>? folders, double horizontal) {
    final c = context.colors;
    if (folders == null) return const Center(child: Spinner());
    return ListView(
      padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 20 + MediaQuery.paddingOf(context).bottom),
      children: [
        if (_error != null)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.line),
            ),
            child: Row(
              children: [
                Icon(Icons.error_outline_rounded, size: 19, color: c.muted),
                const SizedBox(width: 10),
                Expanded(child: Text(_error!, style: uiStyle(size: 13, color: c.muted))),
                TextButton(
                  onPressed: () => _load(_path),
                  style: TextButton.styleFrom(
                    foregroundColor: c.accent,
                    textStyle: uiStyle(size: 13, weight: FontWeight.w600),
                  ),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        if (folders.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 36),
            child: Column(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(color: c.tile, borderRadius: BorderRadius.circular(18)),
                  alignment: Alignment.center,
                  child: Icon(Icons.folder_open_outlined, size: 28, color: c.accent),
                ),
                const SizedBox(height: 16),
                Text('No folders here', style: serifStyle(size: 26, color: c.ink)),
                const SizedBox(height: 8),
                Text(
                  'You can pick this folder as it is.',
                  style: uiStyle(size: 13, color: c.muted),
                ),
              ],
            ),
          )
        else
          for (var i = 0; i < folders.length; i++)
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => _load(folders[i].path),
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(
                      top: i == 0 ? BorderSide(color: c.line) : BorderSide.none,
                      bottom: BorderSide(color: c.line),
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(color: c.tile, borderRadius: BorderRadius.circular(12)),
                        alignment: Alignment.center,
                        child: Icon(Icons.folder_outlined, size: 22, color: c.accent),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Text(
                          folders[i].name,
                          style: uiStyle(size: 14.5, weight: FontWeight.w500, color: c.ink),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 20, color: c.faint),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
