import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/models/entry.dart';
import '../../core/platform/platform_bridge.dart';
import '../../core/storage/providers.dart';

class VideoViewerArgs {
  const VideoViewerArgs({
    required this.sessionId,
    required this.entry,
    required this.folderName,
  });

  final int sessionId;
  final VaultEntry entry;
  final String folderName;
}

class VideoViewerScreen extends ConsumerStatefulWidget {
  const VideoViewerScreen({super.key, required this.args});

  final VideoViewerArgs args;

  @override
  ConsumerState<VideoViewerScreen> createState() => _VideoViewerScreenState();
}

class _VideoViewerScreenState extends ConsumerState<VideoViewerScreen> {
  static const Color _mint = Color(0xFF86D4AE);
  static const Color _inkLight = Color(0xFFE9EFEA);

  late final String _id;
  late final bool _loop;
  late final bool _startMuted;
  StreamSubscription<Map<String, dynamic>>? _events;
  Timer? _ticker;
  Timer? _hideTimer;

  bool _ready = false;
  bool _playing = false;
  bool _ended = false;
  bool _muted = false;
  bool _controls = true;
  bool _dragging = false;
  int _durationMs = 0;
  int _positionMs = 0;
  int _dragMs = 0;
  String? _error;
  bool _disposed = false;

  PlatformBridge get _bridge => ref.read(platformBridgeProvider);

  @override
  void initState() {
    super.initState();
    _id = 'video-${DateTime.now().microsecondsSinceEpoch}';
    _loop = ref.read(loopVideoProvider);
    _startMuted = ref.read(startMutedVideoProvider);
    _muted = _startMuted;
    _events = _bridge.videoEvents.listen(_onEvent);
    _ticker = Timer.periodic(const Duration(milliseconds: 220), (_) => _pollPosition());
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    _hideTimer?.cancel();
    _events?.cancel();
    unawaited(_bridge.videoDispose(_id));
    unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
    super.dispose();
  }

  void _onEvent(Map<String, dynamic> event) {
    if (_disposed || !mounted || event['id'] != _id) return;
    final type = event['type'] as String?;
    switch (type) {
      case 'ready':
        final rawDuration = (event['durationMs'] as num?)?.toInt() ?? 0;
        setState(() {
          _ready = true;
          _durationMs = rawDuration > 0 ? rawDuration : 0;
          _playing = event['playing'] == true;
          _error = null;
        });
        if (_playing) _scheduleHide();
      case 'playing':
        final playing = event['playing'] == true;
        setState(() {
          _playing = playing;
          if (playing) _ended = false;
        });
        if (playing) {
          _scheduleHide();
        } else {
          _cancelHide();
          setState(() => _controls = true);
        }
      case 'ended':
        _cancelHide();
        setState(() {
          _ended = true;
          _playing = false;
          _positionMs = _durationMs;
          _controls = true;
        });
      case 'error':
        _cancelHide();
        setState(() {
          _error = (event['message'] as String?) ?? 'This video couldn’t be played.';
          _playing = false;
          _controls = true;
        });
    }
  }

  Future<void> _pollPosition() async {
    if (_disposed || !_playing || !_ready) return;
    final pos = await _bridge.videoGetPosition(_id);
    if (_disposed || !mounted || !_playing) return;
    setState(() {
      _positionMs = pos;
    });
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 3400), () {
      if (!mounted || _disposed) return;
      if (_playing && _controls && !_dragging) {
        setState(() => _controls = false);
      }
    });
  }

  void _cancelHide() {
    _hideTimer?.cancel();
    _hideTimer = null;
  }

  void _toggleControls() {
    if (_error != null) return;
    setState(() => _controls = !_controls);
    if (_controls) {
      if (_playing) _scheduleHide();
    } else {
      _cancelHide();
    }
  }

  Future<void> _togglePlay() async {
    if (!_ready || _disposed) return;
    if (_ended) {
      setState(() {
        _ended = false;
        _positionMs = 0;
      });
      await _bridge.videoSeek(_id, 0);
    }
    if (_playing) {
      await _bridge.videoPause(_id);
    } else {
      await _bridge.videoPlay(_id);
    }
  }

  Future<void> _seekTo(int ms) async {
    if (!_ready || _disposed) return;
    final target = _durationMs > 0 ? ms.clamp(0, _durationMs) : ms;
    setState(() {
      _positionMs = target;
      _dragMs = target;
      _dragging = false;
      _ended = false;
    });
    await _bridge.videoSeek(_id, target);
    if (_playing) _scheduleHide();
  }

  Future<void> _toggleMute() async {
    final next = !_muted;
    setState(() => _muted = next);
    await _bridge.videoSetMuted(_id, next);
    if (_playing) _scheduleHide();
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

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final duration = _durationMs > 0 ? _durationMs : 1;
    final current = _dragging ? _dragMs : _positionMs;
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
        body: Stack(
          fit: StackFit.expand,
          children: [
            AndroidView(
              viewType: 'dev.gocryptor.app/video_view',
              creationParams: {
                'id': _id,
                'sessionId': widget.args.sessionId,
                'path': widget.args.entry.path,
                'loop': _loop,
                'muted': _startMuted,
              },
              creationParamsCodec: const StandardMessageCodec(),
            ),
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleControls,
              ),
            ),
            if (_error == null && !_ready)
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
            if (_error != null)
              Positioned.fill(
                child: ColoredBox(
                  color: c.viewerBg,
                  child: SafeArea(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline_rounded, size: 36, color: Color(0xFF96A79C)),
                            const SizedBox(height: 14),
                            Text(
                              'Can’t play this video',
                              style: serifStyle(size: 28, color: _inkLight),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _error!,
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
              ),
            if (_error == null && _ready && !_playing && _controls)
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
                      _ended ? Icons.replay_rounded : Icons.play_arrow_rounded,
                      size: 31,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            if (_error == null) ...[
              if (_controls) ...[
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Container(
                      height: 176,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xBA040806), Color(0x00040806)],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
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
                                  widget.args.entry.name,
                                  style: uiStyle(size: 14, weight: FontWeight.w600, color: _inkLight),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  widget.args.folderName,
                                  style: uiStyle(size: 11.5, color: _inkLight.withValues(alpha: 0.62)),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 40),
                        ],
                      ),
                    ),
                  ),
                ),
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
                              onChanged: (_ready && _durationMs > 0)
                                  ? (v) {
                                      setState(() {
                                        _dragging = true;
                                        _dragMs = v.round();
                                      });
                                      _cancelHide();
                                    }
                                  : null,
                              onChangeEnd: (v) {
                                if (_ready && _durationMs > 0) _seekTo(v.round());
                              },
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Row(
                              children: [
                                _PlayerIconButton(
                                  icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  tooltip: _playing ? 'Pause' : 'Play',
                                  onTap: _togglePlay,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '${_time(current)} / ${_durationMs > 0 ? _time(_durationMs) : '--:--'}',
                                  style: uiStyle(
                                    size: 12,
                                    weight: FontWeight.w500,
                                    color: _inkLight.withValues(alpha: 0.82),
                                  ),
                                ),
                                const Spacer(),
                                _PlayerIconButton(
                                  icon: _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                                  tooltip: _muted ? 'Unmute' : 'Mute',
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
          ],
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
