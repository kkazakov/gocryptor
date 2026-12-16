import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/models/device_media.dart';
import '../../core/storage/providers.dart';
import 'device_folder_picker_screen.dart';

class MediaImportArgs {
  const MediaImportArgs({
    required this.vaultId,
    required this.sessionId,
    required this.destPath,
    required this.folderName,
  });

  final String vaultId;
  final int sessionId;
  final String destPath;
  final String folderName;
}

/// What the picker returns to the browser: either selected media files or a device folder.
class DeviceImportPick {
  const DeviceImportPick.media({
    required this.paths,
    required this.uris,
    required this.move,
  }) : folderPath = null;

  const DeviceImportPick.folder(this.folderPath)
      : paths = const [],
        uris = const [],
        move = false;

  final List<String> paths;
  final List<String> uris;
  final bool move;
  final String? folderPath;
}

/// In-app picker for plaintext photos and videos on the device.
/// Stays inside the app on purpose: launching a system picker would background the app
/// and trigger the strict vault lock.
class DeviceMediaPickerScreen extends ConsumerStatefulWidget {
  const DeviceMediaPickerScreen({super.key, required this.args});

  final MediaImportArgs args;

  @override
  ConsumerState<DeviceMediaPickerScreen> createState() => _DeviceMediaPickerScreenState();
}

class _DeviceMediaPickerScreenState extends ConsumerState<DeviceMediaPickerScreen> {
  List<DeviceMediaItem>? _items;
  String? _error;
  final Set<String> _selected = {};
  bool _move = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _items = null;
      _error = null;
    });
    try {
      final items = await ref.read(platformBridgeProvider).listDeviceMedia();
      if (!mounted) return;
      setState(() => _items = items);
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message ?? 'Could not read photos and videos on this device.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Could not read photos and videos on this device.');
    }
  }

  void _toggle(DeviceMediaItem item) {
    setState(() {
      if (!_selected.add(item.path)) _selected.remove(item.path);
    });
  }

  Future<void> _returnSelection() async {
    if (_selected.isEmpty) return;
    final count = _selected.length;
    if (_move) {
      final c = context.colors;
      final ok = await showDialog<bool>(
        context: context,
        barrierColor: c.scrim,
        builder: (ctx) => AlertDialog(
          backgroundColor: c.surface,
          surfaceTintColor: Colors.transparent,
          title: Text('Move into the vault?', style: serifStyle(size: 26, color: c.ink)),
          content: Text(
            'The $count selected ${count == 1 ? 'item' : 'items'} will be encrypted into the vault, then removed from this device.',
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
              child: const Text('Move'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    final all = _items ?? const <DeviceMediaItem>[];
    final picked = all.where((i) => _selected.contains(i.path)).toList();
    if (picked.isEmpty) return;
    context.pop<DeviceImportPick>(DeviceImportPick.media(
      paths: picked.map((e) => e.path).toList(),
      uris: picked.map((e) => e.uri ?? '').toList(),
      move: _move,
    ));
  }

  Future<void> _importFolder() async {
    final path = await context.push<String>(
      '/vault/${widget.args.vaultId}/device-folders',
      extra: const DeviceFolderPickerArgs(
        title: 'Import folder',
        confirmLabel: 'Select this folder',
        allowCreateFolder: false,
      ),
    );
    if (path == null || !mounted) return;
    context.pop<DeviceImportPick>(DeviceImportPick.folder(path));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final width = MediaQuery.sizeOf(context).width;
    final horizontal = width >= 600 ? 32.0 : 22.0;
    final items = _items;
    final selectedCount = _selected.length;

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
                  padding: EdgeInsets.fromLTRB(12, 4, horizontal, 0),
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
                              'Add photos & videos',
                              style: serifStyle(size: 29, color: c.ink),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Into ${widget.args.folderName}',
                              style: uiStyle(size: 12.5, color: c.muted),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      SquareIconButton(
                        icon: Icons.folder_open_outlined,
                        tooltip: 'Import a folder…',
                        onTap: _importFolder,
                        iconSize: 21,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(horizontal, 14, horizontal - 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          items == null
                              ? ''
                              : '${items.length} ${items.length == 1 ? 'item' : 'items'} on this device${selectedCount > 0 ? ' · $selectedCount selected' : ''}',
                          style: uiStyle(size: 12.5, color: c.muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      _CopyMoveToggle(
                        move: _move,
                        onChanged: (v) => setState(() => _move = v),
                      ),
                    ],
                  ),
                ),
                Expanded(child: _buildBody(context, items, horizontal)),
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(horizontal, 10, horizontal, 6),
                    child: PrimaryButton(
                      label: selectedCount == 0
                          ? 'Select photos or videos'
                          : _move
                              ? 'Move $selectedCount ${selectedCount == 1 ? 'item' : 'items'} into vault'
                              : 'Copy $selectedCount ${selectedCount == 1 ? 'item' : 'items'} into vault',
                      leading: Icon(_move ? Icons.drive_file_move_outlined : Icons.file_download_outlined),
                      onTap: selectedCount == 0 ? null : _returnSelection,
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

  Widget _buildBody(BuildContext context, List<DeviceMediaItem>? items, double horizontal) {
    final c = context.colors;
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, size: 32, color: c.muted),
              const SizedBox(height: 12),
              Text('Couldn’t read device media', style: serifStyle(size: 26, color: c.ink)),
              const SizedBox(height: 8),
              Text(_error!, textAlign: TextAlign.center, style: uiStyle(size: 13, color: c.muted)),
              const SizedBox(height: 14),
              TextButton(
                onPressed: _load,
                style: TextButton.styleFrom(
                  foregroundColor: c.accent,
                  textStyle: uiStyle(size: 14, weight: FontWeight.w600),
                ),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }
    if (items == null) return const Center(child: Spinner());
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(color: c.tile, borderRadius: BorderRadius.circular(19)),
                alignment: Alignment.center,
                child: Icon(Icons.photo_library_outlined, size: 29, color: c.accent),
              ),
              const SizedBox(height: 16),
              Text('No photos or videos found', style: serifStyle(size: 26, color: c.ink)),
              const SizedBox(height: 8),
              Text(
                'Photos and videos saved on this device will appear here.',
                textAlign: TextAlign.center,
                style: uiStyle(size: 13, color: c.muted),
              ),
            ],
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 5.0;
        final avail = constraints.maxWidth - horizontal * 2;
        final cols = ((avail + gap) / (104 + gap)).floor().clamp(3, 7);
        final tileSize = (avail - gap * (cols - 1)) / cols;
        return GridView.builder(
          padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 16),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return _DeviceMediaTile(
              key: ValueKey(item.path),
              item: item,
              selected: _selected.contains(item.path),
              logicalWidth: tileSize,
              onTap: () => _toggle(item),
            );
          },
        );
      },
    );
  }
}

class _DeviceMediaTile extends StatelessWidget {
  const _DeviceMediaTile({
    super.key,
    required this.item,
    required this.selected,
    required this.logicalWidth,
    required this.onTap,
  });

  final DeviceMediaItem item;
  final bool selected;
  final double logicalWidth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = (logicalWidth * dpr).round().clamp(96, 512);
    final radius = BorderRadius.circular(11);

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (item.isVideo)
              Container(
                color: c.surface2,
                alignment: Alignment.center,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.9),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Icon(Icons.play_arrow_rounded, size: 19, color: Color(0xFF13201A)),
                ),
              )
            else
              Image.file(
                File(item.path),
                fit: BoxFit.cover,
                cacheWidth: cacheWidth,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => Container(
                  color: c.surface2,
                  alignment: Alignment.center,
                  child: Icon(Icons.broken_image_outlined, size: 22, color: c.faint),
                ),
              ),
            if (item.isVideo)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(7, 14, 7, 6),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Color(0xB3000000)],
                    ),
                  ),
                  child: Text(
                    item.name,
                    style: uiStyle(size: 10, weight: FontWeight.w500, color: Colors.white),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            if (selected)
              Container(
                decoration: BoxDecoration(
                  color: c.accent.withValues(alpha: 0.16),
                  borderRadius: radius,
                  border: Border.all(color: c.accent, width: 3),
                ),
              ),
            Positioned(
              top: 6,
              right: 6,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: selected ? c.accent : Colors.black.withValues(alpha: 0.34),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? c.accent : Colors.white.withValues(alpha: 0.85),
                    width: 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: selected ? Icon(Icons.check_rounded, size: 15, color: c.onAccent) : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class _CopyMoveToggle extends StatelessWidget {
  const _CopyMoveToggle({required this.move, required this.onChanged});

  final bool move;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget segment({required bool isMove, required String label}) {
      final active = move == isMove;
      return Material(
        color: active ? c.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        elevation: active && Theme.of(context).brightness == Brightness.light ? 1 : 0,
        shadowColor: Colors.black26,
        child: InkWell(
          onTap: () => onChanged(isMove),
          child: SizedBox(
            height: 30,
            width: 52,
            child: Center(
              child: Text(
                label,
                style: uiStyle(
                  size: 12.5,
                  weight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? c.ink : c.muted,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(11)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          segment(isMove: false, label: 'Copy'),
          const SizedBox(width: 2),
          segment(isMove: true, label: 'Move'),
        ],
      ),
    );
  }
}
