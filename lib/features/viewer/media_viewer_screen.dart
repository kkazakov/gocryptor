import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/crypto/native_core.dart';
import '../../core/crypto/session_controller.dart';
import '../../core/models/entry.dart';
import '../../core/platform/platform_bridge.dart';
import '../../core/storage/providers.dart';
import '../browser/device_folder_picker_screen.dart';
import '../browser/entry_action_dialogs.dart';
import '../browser/folder_destination_sheet.dart';
import '../browser/media_actions_sheet.dart';
import 'media_zoom_gesture.dart';

class MediaViewerArgs {
  const MediaViewerArgs({
    required this.sessionId,
    required this.vaultId,
    required this.vaultName,
    required this.folderName,
    required this.entries,
    required this.initialIndex,
    this.videoThumbnails = const {},
  });

  final int sessionId;
  final String vaultId;
  final String vaultName;
  final String folderName;
  final List<VaultEntry> entries;
  final int initialIndex;
  final Map<String, Uint8List> videoThumbnails;
}

class MediaViewerScreen extends ConsumerStatefulWidget {
  const MediaViewerScreen({super.key, required this.args});

  final MediaViewerArgs args;

  @override
  ConsumerState<MediaViewerScreen> createState() => _MediaViewerScreenState();
}

class _MediaViewerScreenState extends ConsumerState<MediaViewerScreen> {
  static const Color _mint = Color(0xFF86D4AE);
  static const Color _inkLight = Color(0xFFE9EFEA);
  static const Duration _pageAnim = Duration(milliseconds: 240);

  late final PageController _pageController;
  late List<VaultEntry> _entries;
  late int _index;
  late final bool _loop;
  late final bool _startMuted;

  bool _chrome = true;
  bool _disposed = false;
  bool _busy = false;
  String? _busyLabel;

  // Zoom / swipe state for the current page.
  double _scale = 1.0;
  Offset _offset = Offset.zero;
  double _swipeDx = 0;
  Size _viewport = Size.zero;

  // Active video state (only one video is live at a time).
  String? _activeVideoId;
  StreamSubscription<Map<String, dynamic>>? _videoEvents;
  Timer? _videoTicker;
  bool _videoReady = false;
  bool _videoPlaying = false;
  bool _videoEnded = false;
  bool _videoMuted = false;
  bool _videoDragging = false;
  int _videoDurationMs = 0;
  int _videoPositionMs = 0;
  int _videoDragMs = 0;
  String? _videoError;

  VaultEntry get _current => _entries[_index];
  bool get _currentIsVideo => _current.isVideo;
  late final PlatformBridge _bridge;

  @override
  void initState() {
    super.initState();
    _bridge = ref.read(platformBridgeProvider);
    _entries = List<VaultEntry>.of(widget.args.entries);
    final last = _entries.length - 1;
    _index = last <= 0 ? 0 : widget.args.initialIndex.clamp(0, last);
    _pageController = PageController(initialPage: _index);
    _loop = ref.read(loopVideoProvider);
    _startMuted = ref.read(startMutedVideoProvider);
    _videoEvents = _bridge.videoEvents.listen(_onVideoEvent);
    _videoTicker = Timer.periodic(const Duration(milliseconds: 220), (_) => _pollVideoPosition());
    _onIndexChanged();
  }

  @override
  void dispose() {
    _disposed = true;
    _videoTicker?.cancel();
    _videoEvents?.cancel();
    final id = _activeVideoId;
    if (id != null) unawaited(_bridge.videoDispose(id));
    unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
    _pageController.dispose();
    super.dispose();
  }

  // ---------------- page / video lifecycle ----------------

  void _onIndexChanged() {
    final oldId = _activeVideoId;
    if (oldId != null) unawaited(_bridge.videoDispose(oldId));
    _activeVideoId = null;
    _videoReady = false;
    _videoPlaying = false;
    _videoEnded = false;
    _videoDragging = false;
    _videoDurationMs = 0;
    _videoPositionMs = 0;
    _videoDragMs = 0;
    _videoError = null;
    _videoMuted = _startMuted;
    _scale = 1.0;
    _offset = Offset.zero;
    _swipeDx = 0;
    if (_currentIsVideo) {
      _activeVideoId = 'mv-${DateTime.now().microsecondsSinceEpoch}-$_index';
    }
  }

  void _onPageChanged(int i) {
    if (i == _index || i < 0 || i >= _entries.length) return;
    setState(() {
      _index = i;
      // Keep the current chrome visibility: if the user hid the top bar and
      // filmstrip with a tap, swiping must not bring them back.
      _onIndexChanged();
    });
  }

  void _goToPage(int i, {bool animate = true}) {
    if (i < 0 || i >= _entries.length || i == _index) return;
    setState(() {
      _index = i;
      _onIndexChanged();
    });
    if (!_pageController.hasClients) return;
    if (animate) {
      _pageController.animateToPage(i, duration: _pageAnim, curve: Curves.easeOutCubic);
    } else {
      _pageController.jumpToPage(i);
    }
  }

  void _autoplayActiveVideo() {
    final id = _activeVideoId;
    if (id == null || _disposed) return;
    unawaited(_bridge.videoPlay(id));
  }

  void _onVideoEvent(Map<String, dynamic> event) {
    if (_disposed || !mounted) return;
    final id = _activeVideoId;
    if (id == null || event['id'] != id) return;
    final type = event['type'] as String?;
    switch (type) {
      case 'ready':
        final rawDuration = (event['durationMs'] as num?)?.toInt() ?? 0;
        setState(() {
          _videoReady = true;
          _videoDurationMs = rawDuration > 0 ? rawDuration : 0;
          _videoPlaying = event['playing'] == true;
          _videoError = null;
        });
      case 'playing':
        final playing = event['playing'] == true;
        setState(() {
          _videoPlaying = playing;
          if (playing) _videoEnded = false;
        });
        if (!playing && !_videoEnded && mounted) setState(() => _chrome = true);
      case 'ended':
        setState(() {
          _videoEnded = true;
          _videoPlaying = false;
          _videoPositionMs = _videoDurationMs;
          _chrome = true;
        });
      case 'error':
        setState(() {
          _videoError = (event['message'] as String?) ?? 'This video couldn’t be played.';
          _videoPlaying = false;
          _chrome = true;
        });
    }
  }

  Future<void> _pollVideoPosition() async {
    final id = _activeVideoId;
    if (_disposed || !_videoPlaying || !_videoReady || id == null) return;
    final pos = await _bridge.videoGetPosition(id);
    if (_disposed || !mounted || !_videoPlaying || id != _activeVideoId) return;
    setState(() => _videoPositionMs = pos);
  }

  // ---------------- zoom / swipe gestures ----------------

  void _applyNativeVideoZoom() {
    final id = _activeVideoId;
    if (id == null) return;
    unawaited(_bridge.videoSetZoom(id, scale: _scale, tx: _offset.dx, ty: _offset.dy));
  }

  void _onZoomChanged(double scale, Offset offset) {
    final clamped = clampZoomOffset(offset, scale, _viewport);
    setState(() {
      _scale = scale;
      _offset = clamped;
    });
    if (_currentIsVideo) _applyNativeVideoZoom();
  }

  void _onSwipeDrag(double dx) {
    if (_currentIsVideo) return;
    setState(() => _swipeDx = dx);
  }

  void _onSwipeEnd(double dx, double velocityX) {
    setState(() => _swipeDx = 0);
    if (_scale > 1.01) return;
    final threshold = _viewport.width * 0.16;
    final fling = velocityX.abs() > 420;
    final next = dx < -threshold || (fling && velocityX < 0);
    final prev = dx > threshold || (fling && velocityX > 0);
    if (next && _index < _entries.length - 1) {
      _goToPage(_index + 1);
    } else if (prev && _index > 0) {
      _goToPage(_index - 1);
    }
  }

  // ---------------- viewer controls ----------------

  void _toggleChrome() {
    if (_busy) return;
    setState(() => _chrome = !_chrome);
  }

  Future<void> _togglePlay() async {
    final id = _activeVideoId;
    if (!_videoReady || _disposed || id == null) return;
    if (_videoEnded) {
      setState(() {
        _videoEnded = false;
        _videoPositionMs = 0;
      });
      await _bridge.videoSeek(id, 0);
    }
    if (_videoPlaying) {
      await _bridge.videoPause(id);
    } else {
      await _bridge.videoPlay(id);
    }
  }

  Future<void> _seekTo(int ms) async {
    final id = _activeVideoId;
    if (!_videoReady || _disposed || id == null) return;
    final target = _videoDurationMs > 0 ? ms.clamp(0, _videoDurationMs) : ms;
    setState(() {
      _videoPositionMs = target;
      _videoDragMs = target;
      _videoDragging = false;
      _videoEnded = false;
    });
    await _bridge.videoSeek(id, target);
  }

  Future<void> _toggleMute() async {
    final id = _activeVideoId;
    if (id == null) return;
    final next = !_videoMuted;
    setState(() => _videoMuted = next);
    await _bridge.videoSetMuted(id, next);
  }

  Future<void> _toggleFullscreen() async {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    if (landscape) {
      await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    } else {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    if (mounted) setState(() {});
  }

  String _time(int ms) {
    if (ms < 0) ms = 0;
    final total = (ms / 1000).floor();
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  // ---------------- fullscreen actions ----------------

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

  void _removeCurrentEntry() {
    if (!mounted) return;
    final nextEntries = List<VaultEntry>.of(_entries)..removeAt(_index);
    if (nextEntries.isEmpty) {
      final id = _activeVideoId;
      _activeVideoId = null;
      if (id != null) unawaited(_bridge.videoDispose(id));
      context.pop();
      return;
    }
    final newIndex = _index >= nextEntries.length ? nextEntries.length - 1 : _index;
    setState(() {
      _entries = nextEntries;
      _index = newIndex;
      _chrome = true;
      _onIndexChanged();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageController.hasClients) return;
      _pageController.jumpToPage(_index);
    });
  }

  Future<void> _showActionsForCurrent() async {
    if (_busy) return;
    final entry = _current;
    final action = await showEntryActionsSheet(context, entry);
    if (action == null || !mounted) return;
    switch (action) {
      case 'move_in':
      case 'copy_in':
        await _moveOrCopyCurrent(entry, moving: action == 'move_in');
      case 'copy_out':
      case 'move_out':
        await _exportCurrent(entry, moving: action == 'move_out');
      case 'delete':
        await _deleteCurrent(entry);
    }
  }

  Future<void> _moveOrCopyCurrent(VaultEntry entry, {required bool moving}) async {
    final session = ref.read(vaultSessionProvider).session;
    if (session == null) return;
    final dest = await showFolderDestinationSheet(
      context,
      sessionId: session.sessionId,
      vaultName: session.vault.name,
      title: moving ? 'Move to…' : 'Copy to…',
      actionLabel: moving ? 'Move here' : 'Copy here',
      forbiddenPath: parentVaultPath(entry.path),
    );
    if (dest == null || !mounted) return;
    final live = ref.read(vaultSessionProvider).session;
    if (live == null) return;
    setState(() {
      _busy = true;
      _busyLabel = moving ? 'Moving “${entry.name}”…' : 'Copying “${entry.name}”…';
    });
    var removed = false;
    var success = false;
    String message = '';
    try {
      final existing = await listInBackground(live.sessionId, dest);
      final targetName = _uniqueName(existing.map((e) => e.name).toSet(), entry.name);
      final targetPath = joinVaultPath(dest, targetName);
      if (moving) {
        await moveFileInBackground(live.sessionId, entry.path, targetPath);
        removed = true;
      } else {
        await copyFileInBackground(live.sessionId, entry.path, targetPath);
      }
      success = true;
      final where = dest == '/' ? live.vault.name : baseName(dest);
      message = moving ? 'Moved to $where.' : 'Copied to $where.';
    } on VaultException catch (e) {
      message = e.message;
    } catch (_) {
      message = moving ? 'Could not move the item.' : 'Could not copy the item.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyLabel = null;
    });
    if (message.isNotEmpty) showAppSnack(context, message);
    if (success && removed) _removeCurrentEntry();
  }

  Future<void> _exportCurrent(VaultEntry entry, {required bool moving}) async {
    final dest = await context.push<String>(
      '/vault/${widget.args.vaultId}/device-folders',
      extra: DeviceFolderPickerArgs(
        title: moving ? 'Move out of vault' : 'Copy out of vault',
        confirmLabel: moving ? 'Move here' : 'Copy here',
      ),
    );
    if (dest == null || !mounted) return;
    final confirmed = await showExportEntryDialog(context, entry, dest, moving: moving);
    if (confirmed != true || !mounted) return;
    final live = ref.read(vaultSessionProvider).session;
    if (live == null) return;
    setState(() {
      _busy = true;
      _busyLabel = moving ? 'Moving “${entry.name}” out of the vault…' : 'Copying “${entry.name}” out of the vault…';
    });
    var removed = false;
    var success = false;
    String message = '';
    try {
      await exportEntryInBackground(live.sessionId, entry.path, dest, move: moving);
      removed = moving;
      success = true;
      message = moving
          ? 'Moved “${entry.name}” to ${baseName(dest)}.'
          : 'Copied “${entry.name}” to ${baseName(dest)}.';
    } on VaultException catch (e) {
      message = e.message;
    } catch (_) {
      message = moving ? 'Could not move the item out of the vault.' : 'Could not copy the item out of the vault.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyLabel = null;
    });
    if (message.isNotEmpty) showAppSnack(context, message);
    if (success && removed) _removeCurrentEntry();
  }

  Future<void> _deleteCurrent(VaultEntry entry) async {
    final confirmed = await showDeleteEntryDialog(context, entry);
    if (confirmed != true || !mounted) return;
    final live = ref.read(vaultSessionProvider).session;
    if (live == null) return;
    setState(() {
      _busy = true;
      _busyLabel = 'Deleting “${entry.name}”…';
    });
    var removed = false;
    String message = '';
    try {
      await deleteFileInBackground(live.sessionId, entry.path);
      removed = true;
      message = 'Deleted “${entry.name}”.';
    } on VaultException catch (e) {
      message = e.message;
    } catch (_) {
      message = 'Could not delete the item.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyLabel = null;
    });
    if (message.isNotEmpty) showAppSnack(context, message);
    if (removed) _removeCurrentEntry();
  }

  // ---------------- build ----------------

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (_entries.isEmpty) {
      return Scaffold(backgroundColor: c.viewerBg, body: const SizedBox.expand());
    }
    final entry = _current;
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final duration = _videoDurationMs > 0 ? _videoDurationMs : 1;
    final current = _videoDragging ? _videoDragMs : _videoPositionMs;
    final sliderValue = current.clamp(0, duration).toDouble();
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Color(0xFF050806),
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: c.viewerBg,
        body: LayoutBuilder(
          builder: (context, constraints) {
            _viewport = constraints.biggest;
            return Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _entries.length,
                  onPageChanged: _onPageChanged,
                  itemBuilder: (context, i) => _buildPage(context, i),
                ),
                MediaZoomGesture(
                  enabled: !_busy,
                  scale: _scale,
                  offset: _offset,
                  onZoomChanged: _onZoomChanged,
                  onSwipeDrag: _onSwipeDrag,
                  onSwipeEnd: _onSwipeEnd,
                  onTap: _toggleChrome,
                  onLongPress: _showActionsForCurrent,
                  child: const SizedBox.expand(),
                ),
                if (_currentIsVideo) _buildVideoOverlays(context, landscape, sliderValue, duration, current),
                _buildTopBar(entry),
                if (wide) ..._buildTabletChrome(entry),
                if (_busy && _busyLabel != null)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.35),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(20, 16, 24, 16),
                          decoration: BoxDecoration(
                            color: c.surface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: c.line),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2.2),
                              ),
                              const SizedBox(width: 14),
                              Flexible(
                                child: Text(
                                  _busyLabel!,
                                  style: uiStyle(size: 13.5, weight: FontWeight.w500, color: c.ink),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPage(BuildContext context, int i) {
    final entry = _entries[i];
    final isCurrent = i == _index;
    if (entry.isVideo) {
      if (!isCurrent) {
        final thumb = widget.args.videoThumbnails[entry.path];
        return ColoredBox(
          color: const Color(0xFF050806),
          child: Center(
            child: thumb != null
                ? Image.memory(thumb, fit: BoxFit.contain, gaplessPlayback: true)
                : const SizedBox.shrink(),
          ),
        );
      }
      final id = _activeVideoId;
      if (id == null) return const ColoredBox(color: Color(0xFF050806));
      return AndroidView(
        key: ValueKey('video-$id'),
        viewType: 'dev.gocryptor.app/video_view',
        creationParams: {
          'id': id,
          'sessionId': widget.args.sessionId,
          'path': entry.path,
          'loop': _loop,
          'muted': _startMuted,
        },
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (_) => _autoplayActiveVideo(),
      );
    }

    final content = _MediaImageContent(
      key: ValueKey('image-${entry.path}'),
      sessionId: widget.args.sessionId,
      entry: entry,
    );
    // Keep the same widget tree while zooming/swiping so the decoded image and
    // scroll state are never torn down and rebuilt mid-gesture (which could
    // flash a placeholder or lose the frame).
    final scale = isCurrent ? _scale : 1.0;
    final offset = isCurrent ? _offset : Offset.zero;
    final swipeDx = isCurrent ? _swipeDx : 0.0;
    final matrix = (scale <= 1.001 && offset == Offset.zero && swipeDx.abs() < 0.001)
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translateByDouble(offset.dx + swipeDx, offset.dy, 0, 1)
          ..scaleByDouble(scale, scale, 1, 1));
    return ClipRect(
      child: Transform(
        alignment: Alignment.center,
        transform: matrix,
        child: content,
      ),
    );
  }

  Widget _buildVideoOverlays(BuildContext context, bool landscape, double sliderValue, int duration, int current) {
    if (_videoError != null) {
      return Positioned.fill(
        child: ColoredBox(
          color: const Color(0xFF050806),
          child: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded, size: 36, color: Color(0xFF96A79C)),
                    const SizedBox(height: 14),
                    Text('Can’t play this video', style: serifStyle(size: 28, color: _inkLight)),
                    const SizedBox(height: 8),
                    Text(
                      _videoError!,
                      textAlign: TextAlign.center,
                      style: uiStyle(size: 13, color: const Color(0xFF96A79C)),
                    ),
                    const SizedBox(height: 18),
                    TextButton(
                      onPressed: () => context.pop(),
                      style: TextButton.styleFrom(
                        foregroundColor: _mint,
                        textStyle: uiStyle(size: 14, weight: FontWeight.w600),
                      ),
                      child: const Text('Go back'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!_videoReady)
          const Center(
            child: SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                valueColor: AlwaysStoppedAnimation(_mint),
              ),
            ),
          ),
        if (_videoReady && !_videoPlaying && _chrome)
          Center(
            child: GestureDetector(
              onTap: _togglePlay,
              child: Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white.withValues(alpha: 0.55), width: 1.5),
                ),
                alignment: Alignment.center,
                child: Icon(
                  _videoEnded ? Icons.replay_rounded : Icons.play_arrow_rounded,
                  size: 31,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        if (_chrome) ...[
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Container(
                height: 196,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00040806), Color(0xD1040806)],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SliderTheme(
                      data: SliderThemeData(
                        trackHeight: 3,
                        activeTrackColor: _mint,
                        inactiveTrackColor: Colors.white.withValues(alpha: 0.24),
                        thumbColor: Colors.white,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                        overlayColor: Colors.white.withValues(alpha: 0.12),
                        trackShape: const RoundedRectSliderTrackShape(),
                      ),
                      child: Slider(
                        value: sliderValue,
                        max: duration.toDouble(),
                        onChanged: (_videoReady && _videoDurationMs > 0)
                            ? (v) {
                                setState(() {
                                  _videoDragging = true;
                                  _videoDragMs = v.round();
                                });
                              }
                            : null,
                        onChangeEnd: (v) {
                          if (_videoReady && _videoDurationMs > 0) _seekTo(v.round());
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        children: [
                          _PlayerIconButton(
                            icon: _videoPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            tooltip: _videoPlaying ? 'Pause' : 'Play',
                            onTap: _togglePlay,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${_time(current)} / ${_videoDurationMs > 0 ? _time(_videoDurationMs) : '--:--'}',
                            style: uiStyle(
                              size: 12,
                              weight: FontWeight.w500,
                              color: _inkLight.withValues(alpha: 0.82),
                            ),
                          ),
                          const Spacer(),
                          _PlayerIconButton(
                            icon: _videoMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                            tooltip: _videoMuted ? 'Unmute' : 'Mute',
                            onTap: _toggleMute,
                          ),
                          const SizedBox(width: 2),
                          _PlayerIconButton(
                            icon: landscape ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                            tooltip: landscape ? 'Exit full screen' : 'Full screen',
                            onTap: _toggleFullscreen,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTopBar(VaultEntry entry) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: IgnorePointer(
        ignoring: !_chrome,
        child: AnimatedOpacity(
          opacity: _chrome ? 1 : 0,
          duration: const Duration(milliseconds: 160),
          child: Stack(
            children: [
              Container(
                height: 180,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xB8040806), Color(0x00040806)],
                  ),
                ),
              ),
              SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: Row(
                    children: [
                      SquareIconButton(
                        icon: Icons.arrow_back,
                        foreground: _inkLight,
                        tooltip: 'Back',
                        onTap: () => context.pop(),
                        iconSize: 22,
                      ),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              entry.name,
                              style: uiStyle(size: 14, weight: FontWeight.w600, color: _inkLight),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${_index + 1} of ${_entries.length}',
                              style: uiStyle(
                                size: 11.5,
                                color: _inkLight.withValues(alpha: 0.62),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 40),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildTabletChrome(VaultEntry entry) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    if (!wide) return const [];
    // Build only a small centered window of thumbnails around the current
    // item. Folders can hold hundreds of photos/videos; building one widget
    // per item would decode everything at once and stall the viewer.
    const windowSize = 11;
    final total = _entries.length;
    final start = total <= windowSize
        ? 0
        : (_index - windowSize ~/ 2).clamp(0, total - windowSize);
    final end = start + windowSize < total ? start + windowSize : total;
    final compact = MediaQuery.sizeOf(context).width < 1000;
    final reservedBottom = _currentIsVideo && _chrome ? 104.0 : 14.0;
    return [
      // Filmstrip + bottom gradient follow the same chrome visibility as the
      // top bar: a tap on the media hides them, a second tap brings them back.
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: IgnorePointer(
          ignoring: !_chrome,
          child: AnimatedOpacity(
            opacity: _chrome ? 1 : 0,
            duration: const Duration(milliseconds: 160),
            child: Container(
              height: 150,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00040806), Color(0xB8040806)],
                ),
              ),
            ),
          ),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: IgnorePointer(
          ignoring: !_chrome || _busy,
          child: AnimatedOpacity(
            opacity: _chrome ? 1 : 0,
            duration: const Duration(milliseconds: 160),
            child: SafeArea(
              top: false,
              child: AnimatedPadding(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                padding: EdgeInsets.fromLTRB(16, 0, 16, reservedBottom),
                child: SizedBox(
                  height: 66,
                  child: Center(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = start; i < end; i++)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4.5),
                              child: _FilmstripThumb(
                                sessionId: widget.args.sessionId,
                                entry: _entries[i],
                                videoThumbnail: widget.args.videoThumbnails[_entries[i].path],
                                selected: i == _index,
                                onTap: () => _goToPage(i, animate: false),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      if (!compact && _scale <= 1.01)
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !_chrome,
            child: AnimatedOpacity(
              opacity: _chrome ? 1 : 0,
              duration: const Duration(milliseconds: 160),
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 24),
                    child: _GalleryArrow(
                      icon: Icons.chevron_left_rounded,
                      tooltip: 'Previous',
                      visible: _index > 0,
                      onTap: () => _goToPage(_index - 1),
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.only(right: 24),
                    child: _GalleryArrow(
                      icon: Icons.chevron_right_rounded,
                      tooltip: 'Next',
                      visible: _index < _entries.length - 1,
                      onTap: () => _goToPage(_index + 1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    ];
  }
}

class _MediaImageContent extends StatefulWidget {
  const _MediaImageContent({
    super.key,
    required this.sessionId,
    required this.entry,
  });

  final int sessionId;
  final VaultEntry entry;

  @override
  State<_MediaImageContent> createState() => _MediaImageContentState();
}

class _MediaImageContentState extends State<_MediaImageContent> {
  Future<ui.Image?>? _future;
  Future<Uint8List>? _gifFuture;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.entry.isGif) {
      _gifFuture ??= readFileInBackground(widget.sessionId, widget.entry.path);
      return;
    }
    if (_future == null) {
      final size = MediaQuery.sizeOf(context);
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final longest = (size.longestSide * dpr * 1.8).round().clamp(1024, 3072);
      _future = DecryptedImageCache.instance.load(
        sessionId: widget.sessionId,
        path: widget.entry.path,
        cacheKey: 'viewer',
        targetWidth: longest,
      );
    }
  }

  Widget _spinner() => const Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            valueColor: AlwaysStoppedAnimation(Color(0xFF86D4AE)),
          ),
        ),
      );

  Widget _errorWidget() => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined, size: 34, color: Color(0xFF96A79C)),
            const SizedBox(height: 12),
            Text(
              'Couldn’t decode this image',
              style: uiStyle(size: 13.5, color: const Color(0xFFE9EFEA)),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: widget.entry.isGif
          ? FutureBuilder<Uint8List>(
              future: _gifFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) return _spinner();
                final bytes = snapshot.data;
                if (bytes == null || bytes.isEmpty) return _errorWidget();
                return Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  width: double.infinity,
                  height: double.infinity,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, _, _) => _errorWidget(),
                );
              },
            )
          : FutureBuilder<ui.Image?>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) return _spinner();
                final decoded = snapshot.data;
                if (decoded == null) return _errorWidget();
                return RawImage(image: decoded, fit: BoxFit.contain, filterQuality: FilterQuality.medium);
              },
            ),
    );
  }
}

class _GalleryArrow extends StatelessWidget {
  const _GalleryArrow({
    required this.icon,
    required this.tooltip,
    required this.visible,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool visible;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Visibility(
      visible: visible,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: const Color(0x73090F0C),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: visible ? onTap : null,
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 24, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilmstripThumb extends StatelessWidget {
  const _FilmstripThumb({
    required this.sessionId,
    required this.entry,
    required this.videoThumbnail,
    required this.selected,
    required this.onTap,
  });

  final int sessionId;
  final VaultEntry entry;
  final Uint8List? videoThumbnail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final thumb = entry.isVideo
        ? (videoThumbnail != null
            ? Image.memory(videoThumbnail!, fit: BoxFit.cover, gaplessPlayback: true, filterQuality: FilterQuality.medium)
            : Container(color: const Color(0xFF13201A), alignment: Alignment.center, child: const Icon(Icons.movie_outlined, size: 18, color: Color(0xFF96A79C))))
        : DecryptedImage(
            sessionId: sessionId,
            path: entry.path,
            logicalWidth: 58,
            fit: BoxFit.cover,
          );
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedOpacity(
        opacity: selected ? 1 : 0.58,
        duration: const Duration(milliseconds: 140),
        child: Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: selected ? Border.all(color: const Color(0xFF86D4AE), width: 2) : null,
          ),
          padding: selected ? const EdgeInsets.all(2) : EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(selected ? 8 : 11),
            child: Stack(
              fit: StackFit.expand,
              children: [
                thumb,
                if (entry.isVideo)
                  const Center(
                    child: Icon(Icons.play_arrow_rounded, size: 20, color: Colors.white),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerIconButton extends StatelessWidget {
  const _PlayerIconButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(icon, size: 23, color: const Color(0xFFE9EFEA)),
          ),
        ),
      ),
    );
  }
}
