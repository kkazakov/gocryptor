import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/vault.dart';
import '../storage/providers.dart';
import 'native_core.dart';

class UnlockedSession {
  const UnlockedSession({required this.sessionId, required this.vault});

  final int sessionId;
  final Vault vault;
}

class VaultSessionState {
  const VaultSessionState({this.session});

  final UnlockedSession? session;

  bool get isUnlocked => session != null;
}

final vaultSessionProvider =
    NotifierProvider<VaultSessionController, VaultSessionState>(VaultSessionController.new);

class VaultSessionController extends Notifier<VaultSessionState> {
  @override
  VaultSessionState build() => const VaultSessionState();

  void activate(int sessionId, Vault vault) {
    state = VaultSessionState(session: UnlockedSession(sessionId: sessionId, vault: vault));
    final bridge = ref.read(platformBridgeProvider);
    unawaited(bridge.setSecureFlag(true));
    unawaited(ref.read(vaultRegistryProvider.notifier).touch(vault.id));
  }

  /// Locks immediately: state flips synchronously, decrypted caches are dropped,
  /// then the native session (keys, handles) is closed off the UI thread.
  Future<void> lock() async {
    final session = state.session;
    if (session == null) return;
    state = const VaultSessionState();
    DecryptedImageCache.instance.clear();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    final bridge = ref.read(platformBridgeProvider);
    unawaited(bridge.setSecureFlag(false));
    try {
      await closeVaultInBackground(session.sessionId);
    } catch (_) {
      // Process teardown or a double lock can make the session already gone.
    }
  }
}

/// Memory-only decoded image cache. Nothing is ever written to disk.
class DecryptedImageCache {
  DecryptedImageCache._();

  static final DecryptedImageCache instance = DecryptedImageCache._();

  static const int _maxImages = 96;
  static const int _maxConcurrent = 3;

  final LinkedHashMap<String, ui.Image> _images = LinkedHashMap<String, ui.Image>();
  final Map<String, Future<ui.Image?>> _pending = {};
  final Queue<_DecodeJob> _queue = Queue<_DecodeJob>();
  int _active = 0;
  int _generation = 0;

  /// Returns a decoded image for [sessionId] + [path], downscaled to [targetWidth] px if given.
  /// [cacheKey] distinguishes thumbnail vs full-viewer decodes.
  Future<ui.Image?> load({
    required int sessionId,
    required String path,
    required String cacheKey,
    int? targetWidth,
  }) {
    final key = '$sessionId:$cacheKey:$path:${targetWidth ?? 'full'}';
    final cached = _images.remove(key);
    if (cached != null) {
      _images[key] = cached; // refresh LRU position
      return Future.value(cached);
    }
    final inFlight = _pending[key];
    if (inFlight != null) return inFlight;

    final completer = Completer<ui.Image?>();
    final future = completer.future;
    _pending[key] = future;
    _queue.add(_DecodeJob(
      key: key,
      sessionId: sessionId,
      path: path,
      targetWidth: targetWidth,
      generation: _generation,
      completer: completer,
    ));
    _drain();
    return future;
  }

  void _drain() {
    while (_active < _maxConcurrent && _queue.isNotEmpty) {
      final job = _queue.removeFirst();
      _active++;
      _run(job);
    }
  }

  Future<void> _run(_DecodeJob job) async {
    ui.Image? image;
    try {
      if (job.generation == _generation) {
        image = await decodeDecryptedImage(
          sessionId: job.sessionId,
          path: job.path,
          targetWidth: job.targetWidth,
        );
      }
    } catch (_) {
      image = null;
    }
    _active--;
    if (job.generation == _generation) {
      _pending.remove(job.key);
      if (image != null) {
        if (_images.length >= _maxImages) {
          // Drop the reference only. Widgets may still be painting this
          // decoded image (e.g. a filmstrip or a grid tile); disposing it here
          // turns those widgets grey. The GC finalizer releases the native
          // image once nothing references it anymore.
          _images.remove(_images.keys.first);
        }
        _images[job.key] = image;
      }
      if (!job.completer.isCompleted) job.completer.complete(image);
    } else {
      image?.dispose();
      if (!job.completer.isCompleted) job.completer.complete(null);
    }
    _drain();
  }

  void clear() {
    _generation++;
    // Do not dispose here: widgets may still paint these images during the
    // route transition out of a vault. Letting them become unreachable frees
    // the native memory via GC finalizers.
    _images.clear();
    _pending.clear();
    while (_queue.isNotEmpty) {
      final job = _queue.removeFirst();
      if (!job.completer.isCompleted) job.completer.complete(null);
    }
  }
}

class _DecodeJob {
  _DecodeJob({
    required this.key,
    required this.sessionId,
    required this.path,
    required this.targetWidth,
    required this.generation,
    required this.completer,
  });

  final String key;
  final int sessionId;
  final String path;
  final int? targetWidth;
  final int generation;
  final Completer<ui.Image?> completer;
}

Future<ui.Image> decodeDecryptedImage({
  required int sessionId,
  required String path,
  int? targetWidth,
}) async {
  final Uint8List bytes = await readFileInBackground(sessionId, path);
  final ui.Codec codec = await ui.instantiateImageCodec(bytes, targetWidth: targetWidth);
  try {
    final frame = await codec.getNextFrame();
    return frame.image;
  } finally {
    codec.dispose();
  }
}
