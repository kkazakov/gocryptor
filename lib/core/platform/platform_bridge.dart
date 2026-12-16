import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/device_media.dart';

/// Set with `--dart-define=GOCRYPTOR_ALLOW_SCREENSHOTS=true` only for UI screenshot builds.
/// Normal builds keep FLAG_SECURE on while a vault is unlocked.
const bool kAllowScreenshotsForVerification =
    bool.fromEnvironment('GOCRYPTOR_ALLOW_SCREENSHOTS', defaultValue: false);

class PlatformBridge {
  PlatformBridge() {
    _videoChannel.setMethodCallHandler((call) async {
      if (call.method == 'onVideoEvent' && call.arguments is Map) {
        _videoEvents.add(Map<String, dynamic>.from(call.arguments as Map));
      }
      return null;
    });
  }

  static const MethodChannel _platformChannel = MethodChannel('dev.gocryptor.app/platform');
  static const MethodChannel _videoChannel = MethodChannel('dev.gocryptor.app/video');

  final StreamController<Map<String, dynamic>> _videoEvents =
      StreamController<Map<String, dynamic>>.broadcast(sync: true);

  Stream<Map<String, dynamic>> get videoEvents => _videoEvents.stream;

  bool get _isAndroid => Platform.isAndroid;

  Future<bool> hasStoragePermission() async {
    if (!_isAndroid) return true;
    try {
      return await _platformChannel.invokeMethod<bool>('hasStoragePermission') ?? false;
    } on MissingPluginException {
      return true;
    }
  }

  Future<bool> requestStoragePermission() async {
    if (!_isAndroid) return true;
    try {
      return await _platformChannel.invokeMethod<bool>('requestStoragePermission') ?? false;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    }
  }

  /// Opens the system folder picker. Returns null when cancelled.
  /// Throws [PlatformException] when the chosen folder cannot be mapped to a local path.
  Future<String?> pickFolder() async {
    if (!_isAndroid) return null;
    return _platformChannel.invokeMethod<String>('pickFolder');
  }

  Future<void> setSecureFlag(bool enabled) async {
    if (!_isAndroid || kAllowScreenshotsForVerification) return;
    try {
      await _platformChannel.invokeMethod('setSecureFlag', {'enabled': enabled});
    } on MissingPluginException {
      // Host tests / non-Android platforms do not have a window flag.
    }
  }

  Future<bool> openUrl(String url) async {
    if (!_isAndroid) return false;
    try {
      return await _platformChannel.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<VideoProbeInfo> probeVideoInfo(int sessionId, String path) async {
    if (!_isAndroid) return const VideoProbeInfo(-1, null);
    try {
      final raw = await _videoChannel.invokeMethod<Map<dynamic, dynamic>>('probeVideoInfo', {
        'sessionId': sessionId,
        'path': path,
      });
      if (raw == null) return const VideoProbeInfo(-1, null);
      final thumb = raw['thumbnail'];
      return VideoProbeInfo(
        (raw['durationMs'] as num?)?.toInt() ?? -1,
        thumb is Uint8List ? thumb : null,
      );
    } on PlatformException {
      return const VideoProbeInfo(-1, null);
    } on MissingPluginException {
      return const VideoProbeInfo(-1, null);
    }
  }

  Future<void> videoPlay(String id) => _videoInvoke('play', id);

  Future<void> videoPause(String id) => _videoInvoke('pause', id);

  Future<void> videoSeek(String id, int ms) => _videoInvoke('seek', id, extra: {'ms': ms});

  Future<void> videoSetMuted(String id, bool muted) =>
      _videoInvoke('setMuted', id, extra: {'muted': muted});

  Future<void> videoSetZoom(String id, {required double scale, required double tx, required double ty}) =>
      _videoInvoke('setZoom', id, extra: {'scale': scale, 'tx': tx, 'ty': ty});

  Future<void> videoDispose(String id) => _videoInvoke('dispose', id);

  Future<int> videoGetPosition(String id) async {
    if (!_isAndroid) return 0;
    try {
      return await _videoChannel.invokeMethod<int>('getPosition', {'id': id}) ?? 0;
    } on PlatformException {
      return 0;
    } on MissingPluginException {
      return 0;
    }
  }

  Future<List<DeviceMediaItem>> listDeviceMedia() async {
    if (!_isAndroid) return const [];
    final raw = await _platformChannel.invokeMethod<List<dynamic>>('listDeviceMedia');
    if (raw == null) return const [];
    return raw
        .whereType<Map>()
        .map((e) => DeviceMediaItem.fromMap(e))
        .toList(growable: false);
  }

  /// Copies or moves the selected device files into the vault folder on a background thread.
  /// Returns the vault-relative names that were created.
  Future<List<String>> importMedia(
    int sessionId,
    String dirPath,
    List<String> paths, {
    List<String> uris = const [],
    bool move = false,
  }) async {
    if (!_isAndroid) {
      throw PlatformException(code: 'unsupported', message: 'Import requires Android.');
    }
    final raw = await _platformChannel.invokeMethod<List<dynamic>>('importMedia', {
      'sessionId': sessionId,
      'dirPath': dirPath,
      'paths': paths,
      'uris': uris,
      'move': move,
    });
    return raw?.cast<String>() ?? const [];
  }

  /// Asks the Android media scanner to refresh entries for the given paths.
  Future<void> scanPaths(List<String> paths) async {
    if (!_isAndroid || paths.isEmpty) return;
    try {
      await _platformChannel.invokeMethod('scanPaths', {'paths': paths});
    } on PlatformException {
      // Index refresh is best-effort; files are already encrypted in the vault.
    } on MissingPluginException {
      // Host tests.
    }
  }

  Future<void> _videoInvoke(String method, String id, {Map<String, dynamic>? extra}) async {
    if (!_isAndroid) return;
    try {
      await _videoChannel.invokeMethod(method, {'id': id, ...?extra});
    } on PlatformException {
      // Player may already be disposed when the viewer closes.
    } on MissingPluginException {
      // Host tests.
    }
  }
}


class VideoProbeInfo {
  const VideoProbeInfo(this.durationMs, this.thumbnail);

  final int durationMs;
  final Uint8List? thumbnail;
}
