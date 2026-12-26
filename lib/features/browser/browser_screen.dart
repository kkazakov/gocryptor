import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/crypto/native_core.dart';
import '../../core/crypto/session_controller.dart';
import '../../core/models/entry.dart';
import '../../core/storage/providers.dart';
import '../viewer/media_viewer_screen.dart';
import 'device_folder_picker_screen.dart';
import 'device_media_picker_screen.dart';
import 'entry_action_dialogs.dart';
import 'folder_destination_sheet.dart';
import 'import_folder_sheet.dart';
import 'media_actions_sheet.dart';
import 'new_folder_sheet.dart';

class VaultBrowserScreen extends ConsumerStatefulWidget {
  const VaultBrowserScreen({super.key, required this.vaultId});

  final String vaultId;

  @override
  ConsumerState<VaultBrowserScreen> createState() => _VaultBrowserScreenState();
}

class _VaultBrowserScreenState extends ConsumerState<VaultBrowserScreen> {
  static const double _wideBreakpoint = 840;

  String _path = '/';
  List<VaultEntry> _entries = const [];
  bool _loading = true;
  String? _error;
  int _seq = 0;
  String? _operation;
  late BrowserViewMode _viewMode;
  late EntrySort _order;
  late bool _orderFolders;

  final Map<String, int> _videoDurations = {};
  final Map<String, Uint8List> _videoThumbs = {};
  final Set<String> _probedVideos = {};
  final Queue<String> _probeQueue = Queue();
  bool _probing = false;

  final Map<String, List<VaultEntry>> _treeChildren = {};
  final Set<String> _treeLoading = {};
  final Set<String> _expanded = {'/'};

  @override
  void initState() {
    super.initState();
    final store = ref.read(viewModeStoreProvider);
    _viewMode = store.modeFor(widget.vaultId);
    _order = store.sortFor(widget.vaultId);
    _orderFolders = store.orderFoldersFor(widget.vaultId);
    _load('/');
  }

  String _folderTitle(String vaultName) => _path == '/' ? vaultName : baseName(_path);

  void _lock() {
    unawaited(ref.read(vaultSessionProvider.notifier).lock());
  }

  void _handleBack() {
    if (_path != '/') {
      _load(parentVaultPath(_path));
    } else {
      _lock();
    }
  }

  void _setMode(BrowserViewMode mode) {
    if (_viewMode == mode) return;
    setState(() => _viewMode = mode);
    unawaited(ref.read(viewModeStoreProvider).setMode(widget.vaultId, mode));
  }

  void _sort(List<VaultEntry> entries) {
    sortEntries(entries, order: _order, orderFolders: _orderFolders);
  }

  void _setSort(EntrySort order, bool orderFolders) {
    if (_order == order && _orderFolders == orderFolders) return;
    final store = ref.read(viewModeStoreProvider);
    if (_order != order) unawaited(store.setSort(widget.vaultId, order));
    if (_orderFolders != orderFolders) unawaited(store.setOrderFolders(widget.vaultId, orderFolders));
    final oldFolderOrder = _orderFolders ? _order : EntrySort.alphabeticalAsc;
    final newFolderOrder = orderFolders ? order : EntrySort.alphabeticalAsc;
    setState(() {
      if (_order != order || oldFolderOrder != newFolderOrder) {
        sortEntries(_entries, order: order, orderFolders: orderFolders);
      }
      if (oldFolderOrder != newFolderOrder) {
        for (final children in _treeChildren.values) {
          sortEntries(children, order: newFolderOrder);
        }
      }
      _order = order;
      _orderFolders = orderFolders;
    });
  }

  Future<void> _load(String path) async {
    final session = ref.read(vaultSessionProvider).session;
    if (session == null) return;
    final seq = ++_seq;
    setState(() {
      _path = path;
      _loading = true;
      _error = null;
    });
    _ensureTreeChain(path);
    try {
      final entries = await listInBackground(session.sessionId, path);
      if (!mounted || seq != _seq) return;
      _sort(entries);
      setState(() {
        _entries = entries;
        _loading = false;
      });
      for (final entry in entries) {
        if (entry.isVideo) _enqueueProbe(entry.path);
      }
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _entries = const [];
        _loading = false;
        _error = e is VaultException ? e.message : 'Could not read this folder.';
      });
    }
  }

  // ---------------- tree ----------------

  void _ensureTreeChain(String path) {
    final dirs = <String>['/'];
    if (path != '/') {
      final parts = path.split('/').where((s) => s.isNotEmpty).toList();
      var cur = '';
      for (final part in parts) {
        cur = '$cur/$part';
        dirs.add(cur);
      }
    }
    _expanded.addAll(dirs);
    for (final dir in dirs) {
      unawaited(_ensureTreeChildren(dir));
    }
  }

  Future<void> _ensureTreeChildren(String dir) async {
    if (_treeChildren.containsKey(dir) || _treeLoading.contains(dir)) return;
    final session = ref.read(vaultSessionProvider).session;
    if (session == null) return;
    _treeLoading.add(dir);
    try {
      final entries = await listInBackground(session.sessionId, dir);
      if (!mounted) return;
      final folders = entries.where((e) => e.isFolder).toList();
      _sort(folders);
      setState(() => _treeChildren[dir] = folders);
    } catch (_) {
      if (mounted) setState(() => _treeChildren[dir] = const []);
    } finally {
      _treeLoading.remove(dir);
    }
  }

  List<Widget> _treeRowsFor(String dir, int depth) {
    final children = _treeChildren[dir];
    if (children == null || children.isEmpty) return const [];
    final rows = <Widget>[];
    for (final folder in children) {
      final expanded = _expanded.contains(folder.path);
      final loaded = _treeChildren[folder.path];
      final hasChildren = loaded == null ? true : loaded.isNotEmpty;
      rows.add(_TreeRow(
        depth: depth,
        label: folder.name,
        expanded: expanded,
        showChevron: hasChildren,
        selected: folder.path == _path,
        onTap: () {
          _expanded.add(folder.path);
          _load(folder.path);
        },
        onToggle: () {
          setState(() {
            if (_expanded.contains(folder.path)) {
              _expanded.remove(folder.path);
            } else {
              _expanded.add(folder.path);
              unawaited(_ensureTreeChildren(folder.path));
            }
          });
        },
      ));
      if (expanded) rows.addAll(_treeRowsFor(folder.path, depth + 1));
    }
    return rows;
  }

  // ---------------- video duration probes ----------------

  void _enqueueProbe(String path) {
    if (_probedVideos.contains(path) || _probeQueue.contains(path)) return;
    _probeQueue.add(path);
    unawaited(_drainProbes());
  }

  Future<void> _drainProbes() async {
    if (_probing) return;
    _probing = true;
    final session = ref.read(vaultSessionProvider).session;
    try {
      while (_probeQueue.isNotEmpty && mounted) {
        final path = _probeQueue.removeFirst();
        _probedVideos.add(path);
        if (session == null) continue;
        final info = await ref.read(platformBridgeProvider).probeVideoInfo(session.sessionId, path);
        if (!mounted) return;
        if (info.durationMs > 0 || info.thumbnail != null) {
          setState(() {
            if (info.durationMs > 0) _videoDurations[path] = info.durationMs;
            if (info.thumbnail != null) _videoThumbs[path] = info.thumbnail!;
          });
        }
      }
    } finally {
      _probing = false;
    }
  }

  // ---------------- open entries ----------------

  Future<void> _openEntry(VaultEntry entry) async {
    final session = ref.read(vaultSessionProvider).session;
    if (session == null) return;
    if (entry.isFolder) {
      await _load(entry.path);
      return;
    }
    if (entry.isImage || entry.isVideo) {
      final media = _entries.where((e) => e.isImage || e.isVideo).toList();
      final index = media.indexWhere((e) => e.path == entry.path);
      final videoThumbs = <String, Uint8List>{
        for (final e in media)
          if (e.isVideo && _videoThumbs[e.path] != null) e.path: _videoThumbs[e.path]!,
      };
      await context.push(
        '/vault/${session.vault.id}/media',
        extra: MediaViewerArgs(
          sessionId: session.sessionId,
          vaultId: session.vault.id,
          vaultName: session.vault.name,
          folderName: _folderTitle(session.vault.name),
          entries: media,
          initialIndex: index < 0 ? 0 : index,
          videoThumbnails: videoThumbs,
        ),
      );
      if (!mounted) return;
      await _refreshAfterChange();
      return;
    }
    showAppSnack(context, 'Can’t preview this file type');
  }

  // ---------------- mutations ----------------

  Future<void> _refreshAfterChange() async {
    if (!mounted) return;
    setState(() {
      _treeChildren.clear();
      _treeLoading.clear();
    });
    await _load(_path);
  }

  String _friendlyError(String message, {required String fallback}) {
    final m = message.toLowerCase();
    if (m.contains('file exists')) return 'Something with that name already exists here.';
    if (message.isEmpty) return fallback;
    return message;
  }

  Future<void> _createFolder() async {
    if (_operation != null) return;
    final session = ref.read(vaultSessionProvider).session;
    if (session == null) return;
    final name = await showNewFolderSheet(
      context,
      insideName: _folderTitle(session.vault.name),
    );
    if (name == null || !mounted) return;
    final live = ref.read(vaultSessionProvider).session;
    if (live == null) return;
    try {
      await mkdirInBackground(live.sessionId, joinVaultPath(_path, name));
      if (!mounted) return;
      await _refreshAfterChange();
    } on VaultException catch (e) {
      if (mounted) {
        showAppSnack(context, _friendlyError(e.message, fallback: 'Could not create the folder.'));
      }
    } catch (_) {
      if (mounted) showAppSnack(context, 'Could not create the folder.');
    }
  }

  Future<void> _openImportPicker() async {
    if (_operation != null) return;
    final session = ref.read(vaultSessionProvider).session;
    if (session == null) return;
    final args = MediaImportArgs(
      vaultId: session.vault.id,
      sessionId: session.sessionId,
      destPath: _path,
      folderName: _folderTitle(session.vault.name),
    );
    final pick = await context.push<DeviceImportPick>('/vault/${session.vault.id}/import', extra: args);
    if (!mounted || pick == null) return;
    final live = ref.read(vaultSessionProvider).session;
    if (live == null) return;
    if (pick.folderPath != null) {
      await _importDeviceFolder(live, pick.folderPath!);
      return;
    }
    if (pick.paths.isEmpty) return;
    final count = pick.paths.length;
    final moving = pick.move;
    setState(() => _operation = '${moving ? 'Moving' : 'Copying'} $count ${count == 1 ? 'item' : 'items'} into the vault…');
    try {
      final created = await ref.read(platformBridgeProvider).importMedia(
        live.sessionId,
        _path,
        pick.paths,
        uris: pick.uris,
        move: moving,
      );
      if (!mounted) return;
      await _refreshAfterChange();
      if (!mounted) return;
      final n = created.length;
      showAppSnack(context, '${moving ? 'Moved' : 'Copied'} $n ${n == 1 ? 'item' : 'items'} into ${_folderTitle(live.vault.name)}.');
    } on PlatformException catch (e) {
      if (!mounted) return;
      await _refreshAfterChange();
      if (mounted) showAppSnack(context, e.message ?? (moving ? 'Move failed.' : 'Import failed.'));
    } catch (_) {
      if (!mounted) return;
      await _refreshAfterChange();
      if (mounted) showAppSnack(context, moving ? 'Move failed.' : 'Import failed.');
    } finally {
      if (mounted) setState(() => _operation = null);
    }
  }

  Future<void> _importDeviceFolder(UnlockedSession session, String folderPath) async {
    final folderName = baseName(folderPath);
    final choice = await showFolderImportSheet(
      context,
      folderName: folderName,
      insideName: _folderTitle(session.vault.name),
    );
    if (choice == null || !mounted) return;
    final moving = choice == 'move';
    final live = ref.read(vaultSessionProvider).session;
    if (live == null) return;
    var sourceFiles = <String>[];
    if (moving) {
      try {
        sourceFiles = await collectDeviceFilesInBackground(folderPath);
      } catch (_) {
        sourceFiles = <String>[];
      }
    }
    setState(() => _operation = '${moving ? 'Moving' : 'Copying'} “$folderName” into the vault…');
    try {
      await importFolderInBackground(live.sessionId, folderPath, _path, move: moving);
      if (moving) unawaited(ref.read(platformBridgeProvider).scanPaths(sourceFiles));
      if (!mounted) return;
      await _refreshAfterChange();
      if (!mounted) return;
      showAppSnack(context, '${moving ? 'Moved' : 'Copied'} “$folderName” into ${_folderTitle(live.vault.name)}.');
    } on VaultException catch (e) {
      if (!mounted) return;
      await _refreshAfterChange();
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (!mounted) return;
      await _refreshAfterChange();
      if (mounted) showAppSnack(context, moving ? 'Could not move the folder.' : 'Could not copy the folder.');
    } finally {
      if (mounted) setState(() => _operation = null);
    }
  }

  Future<void> _showEntryActions(VaultEntry entry) async {
    if (_operation != null) return;
    final action = await showEntryActionsSheet(context, entry);
    if (action == null || !mounted) return;
    switch (action) {
      case 'move_in':
      case 'copy_in':
        await _moveOrCopyEntry(entry, moving: action == 'move_in');
      case 'copy_out':
      case 'move_out':
        await _exportEntry(entry, moving: action == 'move_out');
      case 'delete':
        await _deleteEntry(entry);
    }
  }

  Future<void> _moveOrCopyEntry(VaultEntry entry, {required bool moving}) async {
    final session = ref.read(vaultSessionProvider).session;
    if (session == null) return;
    final forbidden = entry.isFolder ? entry.path : parentVaultPath(entry.path);
    final dest = await showFolderDestinationSheet(
      context,
      sessionId: session.sessionId,
      vaultName: session.vault.name,
      title: moving ? 'Move to…' : 'Copy to…',
      actionLabel: moving ? 'Move here' : 'Copy here',
      forbiddenPath: forbidden,
    );
    if (dest == null || !mounted) return;
    final live = ref.read(vaultSessionProvider).session;
    if (live == null) return;
    final kind = entry.isFolder ? 'folder' : 'file';
    setState(() => _operation = moving ? 'Moving “${entry.name}”…' : 'Copying “${entry.name}”…');
    try {
      final existing = await listInBackground(live.sessionId, dest);
      final targetName = _uniqueName(existing.map((e) => e.name).toSet(), entry.name);
      final targetPath = joinVaultPath(dest, targetName);
      if (moving) {
        await moveFileInBackground(live.sessionId, entry.path, targetPath);
      } else {
        await copyFileInBackground(live.sessionId, entry.path, targetPath);
      }
      if (!mounted) return;
      await _refreshAfterChange();
      if (!mounted) return;
      final where = dest == '/' ? live.vault.name : baseName(dest);
      showAppSnack(context, moving ? 'Moved $kind to $where.' : 'Copied $kind to $where.');
    } on VaultException catch (e) {
      if (!mounted) return;
      await _refreshAfterChange();
      if (mounted) {
        showAppSnack(
          context,
          _friendlyError(e.message, fallback: moving ? 'Could not move the $kind.' : 'Could not copy the $kind.'),
        );
      }
    } catch (_) {
      if (!mounted) return;
      await _refreshAfterChange();
      if (mounted) showAppSnack(context, moving ? 'Could not move the $kind.' : 'Could not copy the $kind.');
    } finally {
      if (mounted) setState(() => _operation = null);
    }
  }

  Future<void> _exportEntry(VaultEntry entry, {required bool moving}) async {
    if (_operation != null) return;
    final session = ref.read(vaultSessionProvider).session;
    if (session == null) return;
    final dest = await context.push<String>(
      '/vault/${session.vault.id}/device-folders',
      extra: DeviceFolderPickerArgs(
        title: moving ? 'Move out of vault' : 'Copy out of vault',
        confirmLabel: moving ? 'Move here' : 'Copy here',
      ),
    );
    if (dest == null || !mounted) return;
    final live = ref.read(vaultSessionProvider).session;
    if (live == null) return;
    final confirmed = await showExportEntryDialog(context, entry, dest, moving: moving);
    if (confirmed != true || !mounted) return;
    final live2 = ref.read(vaultSessionProvider).session;
    if (live2 == null) return;
    final kind = entry.isFolder ? 'folder' : 'file';
    setState(() => _operation = '${moving ? 'Moving' : 'Copying'} “${entry.name}” out of the vault…');
    try {
      await exportEntryInBackground(live2.sessionId, entry.path, dest, move: moving);
      if (!mounted) return;
      await _refreshAfterChange();
      if (!mounted) return;
      showAppSnack(
        context,
        moving
            ? 'Moved $kind “${entry.name}” to ${baseName(dest)}.'
            : 'Copied $kind “${entry.name}” to ${baseName(dest)}.',
      );
    } on VaultException catch (e) {
      if (!mounted) return;
      await _refreshAfterChange();
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (!mounted) return;
      await _refreshAfterChange();
      if (mounted) {
        showAppSnack(context, moving ? 'Could not move the $kind out of the vault.' : 'Could not copy the $kind out of the vault.');
      }
    } finally {
      if (mounted) setState(() => _operation = null);
    }
  }

  Future<void> _deleteEntry(VaultEntry entry) async {
    if (_operation != null || entry.isFolder) return;
    final confirmed = await showDeleteEntryDialog(context, entry);
    if (confirmed != true || !mounted) return;
    final live = ref.read(vaultSessionProvider).session;
    if (live == null) return;
    setState(() => _operation = 'Deleting “${entry.name}”…');
    try {
      await deleteFileInBackground(live.sessionId, entry.path);
      if (!mounted) return;
      await _refreshAfterChange();
      if (!mounted) return;
      showAppSnack(context, 'Deleted “${entry.name}”.');
    } on VaultException catch (e) {
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (mounted) showAppSnack(context, 'Could not delete the item.');
    } finally {
      if (mounted) setState(() => _operation = null);
    }
  }

  String _uniqueName(Set<String> existing, String desired) {
    if (!existing.contains(desired)) return desired;
    final dot = desired.lastIndexOf('.');
    final base = dot > 0 ? desired.substring(0, dot) : desired;
    final ext = dot > 0 ? desired.substring(dot) : '';
    var i = 1;
    while (true) {
      final candidate = '$base ($i)$ext';
      if (!existing.contains(candidate)) return candidate;
      i++;
    }
  }

  // ---------------- build ----------------

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final session = ref.watch(vaultSessionProvider).session;
    if (session == null || session.vault.id != widget.vaultId) {
      return Scaffold(backgroundColor: c.paper, body: const SizedBox.expand());
    }
    final wide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        backgroundColor: c.paper,
        body: Stack(
          children: [
            Positioned.fill(
              child: wide ? _buildWide(context, session) : _buildPhone(context, session),
            ),
            if (_operation != null)
              Positioned.fill(child: _OperationOverlay(label: _operation!)),
          ],
        ),
      ),
    );
  }

  Widget _buildPhone(BuildContext context, UnlockedSession session) {
    final c = context.colors;
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Row(
              children: [
                SquareIconButton(
                  icon: Icons.arrow_back,
                  tooltip: 'Back',
                  onTap: _handleBack,
                  iconSize: 22,
                ),
                Expanded(
                  child: Center(
                    child: _Breadcrumb(
                      vaultName: session.vault.name,
                      folderName: _path == '/' ? null : baseName(_path),
                    ),
                  ),
                ),
                SquareIconButton(
                  icon: Icons.create_new_folder_outlined,
                  tooltip: 'New folder',
                  onTap: _createFolder,
                  iconSize: 21,
                ),
                SquareIconButton(
                  icon: Icons.add_photo_alternate_outlined,
                  tooltip: 'Add photos & videos',
                  onTap: _openImportPicker,
                  iconSize: 21,
                ),
                SquareIconButton(
                  icon: Icons.lock_outline_rounded,
                  tooltip: 'Lock vault',
                  onTap: _lock,
                  iconSize: 21,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _folderTitle(session.vault.name),
                  style: serifStyle(size: 38, color: c.ink),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(_countLabel(), style: uiStyle(size: 12.5, color: c.muted)),
                    ),
                    _sortMenu(),
                    const SizedBox(width: 6),
                    _ViewModeToggle(mode: _viewMode, onChanged: _setMode),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: _buildContent(
              context,
              session,
              horizontal: 16,
              gap: 7,
              wide: false,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWide(BuildContext context, UnlockedSession session) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: 292, child: _buildSidebar(context, session)),
        Container(width: 1, color: c.line),
        Expanded(
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(34, 20, 34, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _Breadcrumb(
                            vaultName: session.vault.name,
                            folderName: _path == '/' ? null : baseName(_path),
                          ),
                        ),
                      ),
                      SquareIconButton(
                        icon: Icons.create_new_folder_outlined,
                        tooltip: 'New folder',
                        onTap: _createFolder,
                        iconSize: 21,
                        size: 38,
                      ),
                      SquareIconButton(
                        icon: Icons.add_photo_alternate_outlined,
                        tooltip: 'Add photos & videos',
                        onTap: _openImportPicker,
                        iconSize: 21,
                        size: 38,
                      ),
                      _sortMenu(),
                      const SizedBox(width: 6),
                      _ViewModeToggle(mode: _viewMode, onChanged: _setMode),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(34, 16, 34, 0),
                  child: Text(
                    _folderTitle(session.vault.name),
                    style: serifStyle(size: 44, color: c.ink),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(34, 8, 34, 0),
                  child: Text(_countLabel(), style: uiStyle(size: 13, color: c.muted)),
                ),
                const SizedBox(height: 22),
                Expanded(
                  child: _buildContent(
                    context,
                    session,
                    horizontal: 34,
                    gap: 14,
                    wide: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSidebar(BuildContext context, UnlockedSession session) {
    final c = context.colors;
    final vault = session.vault;
    final rootChildren = _treeChildren['/'];
    final hasRootChildren = rootChildren == null ? true : rootChildren.isNotEmpty;
    return Container(
      color: c.surface,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 12, 0),
              child: Row(
                children: [
                  const BrandRow(),
                  const Spacer(),
                  SquareIconButton(
                    icon: Icons.lock_outline_rounded,
                    tooltip: 'Lock vault',
                    onTap: _lock,
                    background: c.surface2,
                    size: 36,
                    iconSize: 19,
                    radius: 11,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    vault.name,
                    style: serifStyle(size: 30, color: c.ink),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    vault.path,
                    style: uiStyle(size: 12, color: c.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 20, 18, 12),
                children: [
                  _TreeRow(
                    depth: 0,
                    label: vault.name,
                    icon: Icons.folder_open_outlined,
                    expanded: true,
                    showChevron: hasRootChildren,
                    selected: _path == '/',
                    onTap: () => _load('/'),
                  ),
                  ..._treeRowsFor('/', 1),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
              child: Material(
                color: c.surface,
                borderRadius: BorderRadius.circular(13),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _lock,
                  child: Container(
                    height: 46,
                    decoration: BoxDecoration(
                      border: Border.all(color: c.line),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.lock_outline_rounded, size: 18, color: c.ink),
                        const SizedBox(width: 8),
                        Text(
                          'Lock vault',
                          style: uiStyle(size: 14, weight: FontWeight.w600, color: c.ink),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sortMenu() {
    final c = context.colors;
    return MenuAnchor(
      consumeOutsideTap: true,
      reservedPadding: const EdgeInsets.all(16),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surface),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: c.line),
        )),
      ),
      builder: (context, controller, child) => SquareIconButton(
        icon: Icons.sort_rounded,
        tooltip: 'Sort by',
        size: 44,
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
      ),
      menuChildren: [
        for (final order in EntrySort.values)
          RadioMenuButton<EntrySort>(
            value: order,
            groupValue: _order,
            onChanged: (value) => _setSort(value!, _orderFolders),
            child: Text(switch (order) {
              EntrySort.modifiedAsc => 'Modified: oldest first',
              EntrySort.modifiedDesc => 'Modified: newest first',
              EntrySort.alphabeticalAsc => 'Alphabetical: A–Z',
              EntrySort.alphabeticalDesc => 'Alphabetical: Z–A',
            }),
          ),
        const Divider(),
        CheckboxMenuButton(
          value: _orderFolders,
          closeOnActivate: false,
          onChanged: (value) => _setSort(_order, value!),
          child: const Text('Order folders, too'),
        ),
      ],
    );
  }

  String _countLabel() {
    final n = _entries.length;
    return '$n ${n == 1 ? 'item' : 'items'}';
  }

  Widget _buildContent(
    BuildContext context,
    UnlockedSession session, {
    required double horizontal,
    required double gap,
    required bool wide,
  }) {
    if (_loading) return const Center(child: Spinner());
    if (_error != null) {
      return _ErrorState(message: _error!, onRetry: () => _load(_path));
    }
    if (_entries.isEmpty) return _EmptyFolder(path: _path);

    if (_viewMode == BrowserViewMode.grid) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final avail = constraints.maxWidth - horizontal * 2;
          final cols = wide
              ? (avail / 175).floor().clamp(4, 6)
              : (avail / 120).floor().clamp(3, 5);
          final tileWidth = (avail - gap * (cols - 1)) / cols;
          return GridView.builder(
            padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 24 + MediaQuery.paddingOf(context).bottom),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
            ),
            itemCount: _entries.length,
            itemBuilder: (context, index) {
              final entry = _entries[index];
              return _GridTile(
                key: ValueKey('${entry.path}:${_viewMode.name}'),
                entry: entry,
                sessionId: session.sessionId,
                tileWidth: tileWidth,
                wide: wide,
                videoDurationMs: _videoDurations[entry.path],
                videoThumbnail: _videoThumbs[entry.path],
                onTap: () => _openEntry(entry),
                onLongPress: (entry.isFolder || entry.isImage || entry.isVideo) ? () => _showEntryActions(entry) : null,
              );
            },
          );
        },
      );
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 24 + MediaQuery.paddingOf(context).bottom),
      itemCount: _entries.length,
      itemBuilder: (context, index) {
        final entry = _entries[index];
        return _ListRow(
          key: ValueKey('${entry.path}:list'),
          entry: entry,
          sessionId: session.sessionId,
          isFirst: index == 0,
          wide: wide,
          videoDurationMs: _videoDurations[entry.path],
          videoThumbnail: _videoThumbs[entry.path],
          onTap: () => _openEntry(entry),
          onLongPress: (entry.isFolder || entry.isImage || entry.isVideo) ? () => _showEntryActions(entry) : null,
        );
      },
    );
  }
}

// ---------------- small widgets ----------------

class _Breadcrumb extends StatelessWidget {
  const _Breadcrumb({required this.vaultName, required this.folderName});

  final String vaultName;
  final String? folderName;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            vaultName,
            style: uiStyle(
              size: 12.5,
              weight: folderName == null ? FontWeight.w500 : FontWeight.w400,
              color: folderName == null ? c.ink : c.muted,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (folderName != null) ...[
          const SizedBox(width: 4),
          Icon(Icons.chevron_right_rounded, size: 15, color: c.muted),
          const SizedBox(width: 2),
          Flexible(
            child: Text(
              folderName!,
              style: uiStyle(size: 12.5, weight: FontWeight.w500, color: c.ink),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    );
  }
}

class _ViewModeToggle extends StatelessWidget {
  const _ViewModeToggle({required this.mode, required this.onChanged});

  final BrowserViewMode mode;
  final ValueChanged<BrowserViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget button(BrowserViewMode m, IconData icon, String tooltip) {
      final active = mode == m;
      return Tooltip(
        message: tooltip,
        child: Material(
          color: active ? c.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          clipBehavior: Clip.antiAlias,
          elevation: active && Theme.of(context).brightness == Brightness.light ? 1 : 0,
          shadowColor: Colors.black26,
          child: InkWell(
            onTap: () => onChanged(m),
            child: SizedBox(
              width: 40,
              height: 31,
              child: Icon(icon, size: 18, color: active ? c.ink : c.muted),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(BrowserViewMode.grid, Icons.grid_view_rounded, 'Grid view'),
          const SizedBox(width: 2),
          button(BrowserViewMode.list, Icons.view_list_rounded, 'List view'),
        ],
      ),
    );
  }
}

class _TreeRow extends StatelessWidget {
  const _TreeRow({
    required this.depth,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon = Icons.folder_outlined,
    this.showChevron = false,
    this.expanded = false,
    this.onToggle,
  });

  final int depth;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData icon;
  final bool showChevron;
  final bool expanded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = selected ? c.accent : c.ink;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? c.accent.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 37,
            child: Row(
              children: [
                const SizedBox(width: 6),
                SizedBox(
                  width: 22,
                  height: 37,
                  child: showChevron
                      ? InkWell(
                          onTap: onToggle,
                          borderRadius: BorderRadius.circular(6),
                          child: Icon(
                            expanded ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
                            size: 17,
                            color: c.faint,
                          ),
                        )
                      : null,
                ),
                SizedBox(width: depth == 0 ? 0 : depth * 14.0),
                Padding(
                  padding: EdgeInsets.only(left: depth == 0 ? 4 : 0),
                  child: Icon(icon, size: 18, color: selected ? c.accent : c.muted),
                ),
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
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GridTile extends StatelessWidget {
  const _GridTile({
    super.key,
    required this.entry,
    required this.sessionId,
    required this.tileWidth,
    required this.wide,
    required this.onTap,
    this.onLongPress,
    this.videoDurationMs,
    this.videoThumbnail,
  });

  final VaultEntry entry;
  final int sessionId;
  final double tileWidth;
  final bool wide;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final int? videoDurationMs;
  final Uint8List? videoThumbnail;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(14);
    final isFolder = entry.isFolder;
    final isVideo = entry.isVideo;

    if (isFolder || entry.kind == EntryKind.other) {
      return Material(
        color: isFolder ? c.tile : c.surface2,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: isFolder ? c.tileBorder : c.line),
            ),
            padding: EdgeInsets.all(wide ? 14 : 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  isFolder ? Icons.folder_outlined : Icons.insert_drive_file_outlined,
                  size: wide ? 26 : 23,
                  color: isFolder ? c.accent : c.faint,
                ),
                const Spacer(),
                Text(
                  entry.name,
                  style: uiStyle(
                    size: wide ? 13.5 : 12,
                    weight: FontWeight.w600,
                    color: c.ink,
                    height: 1.18,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: radius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (isVideo)
            videoThumbnail != null
                ? Image.memory(
                    videoThumbnail!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.medium,
                  )
                : Container(color: c.tile)
          else
            DecryptedImage(
              sessionId: sessionId,
              path: entry.path,
              logicalWidth: tileWidth,
              fit: BoxFit.cover,
            ),
          if (isVideo) ...[
            IgnorePointer(
              child: Center(
                child: Container(
                  width: wide ? 36 : 30,
                  height: wide ? 36 : 30,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    shape: BoxShape.circle,
                    boxShadow: const [
                      BoxShadow(color: Color(0x40000000), blurRadius: 10, offset: Offset(0, 3)),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.play_arrow_rounded,
                    size: wide ? 21 : 18,
                    color: const Color(0xFF13201A),
                  ),
                ),
              ),
            ),
            if (videoDurationMs != null && videoDurationMs! > 0)
              Positioned(
                right: wide ? 9 : 7,
                bottom: wide ? 9 : 7,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xBD090F0C),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      formatDuration(videoDurationMs!),
                      style: uiStyle(
                        size: 10.5,
                        weight: FontWeight.w600,
                        color: Colors.white,
                        letterSpacing: 0.01,
                      ),
                    ),
                  ),
                ),
              ),
          ],
          Material(
            color: Colors.transparent,
            child: InkWell(onTap: onTap, onLongPress: onLongPress),
          ),
        ],
      ),
    );
  }
}

class _ListRow extends StatelessWidget {
  const _ListRow({
    super.key,
    required this.entry,
    required this.sessionId,
    required this.isFirst,
    required this.wide,
    required this.onTap,
    this.onLongPress,
    this.videoDurationMs,
    this.videoThumbnail,
  });

  final VaultEntry entry;
  final int sessionId;
  final bool isFirst;
  final bool wide;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final int? videoDurationMs;
  final Uint8List? videoThumbnail;

  String _meta() {
    final date = formatDate(entry.modified);
    switch (entry.kind) {
      case EntryKind.folder:
        return 'Folder';
      case EntryKind.image:
        return [date, formatBytes(entry.size)].where((s) => s.isNotEmpty).join(' · ');
      case EntryKind.video:
        final duration =
            (videoDurationMs != null && videoDurationMs! > 0) ? formatDuration(videoDurationMs!) : '';
        return [date, duration, formatBytes(entry.size)].where((s) => s.isNotEmpty).join(' · ');
      case EntryKind.other:
        return [date, formatBytes(entry.size), 'Not previewable'].where((s) => s.isNotEmpty).join(' · ');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final thumbSize = wide ? 50.0 : 46.0;
    final radius = BorderRadius.circular(11);
    Widget thumb;
    if (entry.isFolder) {
      thumb = Container(
        width: thumbSize,
        height: thumbSize,
        decoration: BoxDecoration(color: c.tile, borderRadius: radius),
        alignment: Alignment.center,
        child: Icon(Icons.folder_outlined, size: 24, color: c.accent),
      );
    } else if (entry.isImage || entry.isVideo) {
      thumb = ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: thumbSize,
          height: thumbSize,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (entry.isVideo)
                videoThumbnail != null
                    ? Image.memory(
                        videoThumbnail!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                      )
                    : Container(color: c.tile)
              else
                DecryptedImage(
                  sessionId: sessionId,
                  path: entry.path,
                  logicalWidth: thumbSize,
                  fit: BoxFit.cover,
                ),
              if (entry.isVideo)
                Center(
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.92),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      size: 14,
                      color: Color(0xFF13201A),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    } else {
      thumb = Container(
        width: thumbSize,
        height: thumbSize,
        decoration: BoxDecoration(color: c.surface2, borderRadius: radius),
        alignment: Alignment.center,
        child: Icon(Icons.insert_drive_file_outlined, size: 22, color: c.muted),
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              top: isFirst ? BorderSide(color: c.line) : BorderSide.none,
              bottom: BorderSide(color: c.line),
            ),
          ),
          padding: EdgeInsets.symmetric(vertical: wide ? 10 : 9),
          child: Row(
            children: [
              thumb,
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      entry.name,
                      style: uiStyle(size: wide ? 15 : 14.5, weight: FontWeight.w500, color: c.ink),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _meta(),
                      style: uiStyle(size: 12, color: c.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (entry.isFolder) ...[
                const SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, size: 20, color: c.faint),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyFolder extends StatelessWidget {
  const _EmptyFolder({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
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
              child: Icon(Icons.folder_outlined, size: 30, color: c.accent),
            ),
            const SizedBox(height: 18),
            Text('This folder is empty', style: serifStyle(size: 27, color: c.ink)),
            const SizedBox(height: 8),
            Text(
              'Nothing inside yet.',
              style: uiStyle(size: 13, color: c.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 34, color: c.muted),
            const SizedBox(height: 14),
            Text('Couldn’t open this folder', style: serifStyle(size: 27, color: c.ink)),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center, style: uiStyle(size: 13, color: c.muted)),
            const SizedBox(height: 18),
            TextButton(
              onPressed: onRetry,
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
}


class _OperationOverlay extends StatelessWidget {
  const _OperationOverlay({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.28),
      child: AbsorbPointer(
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 320),
            padding: const EdgeInsets.fromLTRB(20, 16, 22, 16),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.line),
              boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, 10))],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Spinner(size: 20),
                const SizedBox(width: 14),
                Flexible(
                  child: Text(
                    label,
                    style: uiStyle(size: 13.5, weight: FontWeight.w500, color: c.ink),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
