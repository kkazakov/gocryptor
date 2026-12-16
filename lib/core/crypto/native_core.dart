import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../models/entry.dart';

class VaultException implements Exception {
  const VaultException(this.message, {this.code});

  final String message;
  final int? code;

  @override
  String toString() => message;
}

class NativeOpenResult {
  const NativeOpenResult({required this.sessionId, required this.code, required this.message});

  final int sessionId;
  final int code;
  final String message;

  bool get ok => sessionId >= 0;
}

class NativeStat {
  const NativeStat({required this.mode, required this.size, required this.mtime});

  final int mode;
  final int size;
  final int mtime;
}

typedef _CheckVaultC = Int32 Function(Pointer<Utf8> path);
typedef _CheckVaultD = int Function(Pointer<Utf8> path);

typedef _OpenC = Int32 Function(
    Pointer<Utf8> path, Pointer<Uint8> password, Int32 passwordLen, Pointer<Uint8> err, Int32 errLen);
typedef _OpenD = int Function(
    Pointer<Utf8> path, Pointer<Uint8> password, int passwordLen, Pointer<Uint8> err, int errLen);

typedef _CloseC = Void Function(Int32 sid);
typedef _CloseD = void Function(int sid);

typedef _ListC = Pointer<Utf8> Function(Int32 sid, Pointer<Utf8> dir, Pointer<Uint8> err, Int32 errLen);
typedef _ListD = Pointer<Utf8> Function(int sid, Pointer<Utf8> dir, Pointer<Uint8> err, int errLen);

typedef _StatC = Int32 Function(
    Int32 sid, Pointer<Utf8> path, Pointer<Uint32> mode, Pointer<Uint64> size, Pointer<Int64> mtime);
typedef _StatD = int Function(
    int sid, Pointer<Utf8> path, Pointer<Uint32> mode, Pointer<Uint64> size, Pointer<Int64> mtime);

typedef _OpenFileC = Int32 Function(Int32 sid, Pointer<Utf8> path, Pointer<Uint8> err, Int32 errLen);
typedef _OpenFileD = int Function(int sid, Pointer<Utf8> path, Pointer<Uint8> err, int errLen);

typedef _ReadC = Int32 Function(Int32 sid, Int32 handle, Uint64 offset, Pointer<Uint8> buf, Int32 length);
typedef _ReadD = int Function(int sid, int handle, int offset, Pointer<Uint8> buf, int length);

typedef _CloseFileC = Void Function(Int32 sid, Int32 handle);
typedef _CloseFileD = void Function(int sid, int handle);

typedef _FreeC = Void Function(Pointer<Void> ptr);
typedef _FreeD = void Function(Pointer<Void> ptr);

typedef _CreateVolumeC = Int32 Function(
    Pointer<Utf8> path, Pointer<Uint8> password, Int32 passwordLen, Pointer<Uint8> err, Int32 errLen);
typedef _CreateVolumeD = int Function(
    Pointer<Utf8> path, Pointer<Uint8> password, int passwordLen, Pointer<Uint8> err, int errLen);

typedef _MkdirC = Int32 Function(Int32 sid, Pointer<Utf8> path, Uint32 mode, Pointer<Uint8> err, Int32 errLen);
typedef _MkdirD = int Function(int sid, Pointer<Utf8> path, int mode, Pointer<Uint8> err, int errLen);

typedef _TwoPathC = Int32 Function(
    Int32 sid, Pointer<Utf8> a, Pointer<Utf8> b, Pointer<Uint8> err, Int32 errLen);
typedef _TwoPathD = int Function(
    int sid, Pointer<Utf8> a, Pointer<Utf8> b, Pointer<Uint8> err, int errLen);

typedef _ExportC = Int32 Function(
    Int32 sid, Pointer<Utf8> vaultPath, Pointer<Utf8> destDir, Int32 move, Pointer<Uint8> err, Int32 errLen);
typedef _ExportD = int Function(
    int sid, Pointer<Utf8> vaultPath, Pointer<Utf8> destDir, int move, Pointer<Uint8> err, int errLen);

typedef _UnlinkC = Int32 Function(Int32 sid, Pointer<Utf8> path, Pointer<Uint8> err, Int32 errLen);
typedef _UnlinkD = int Function(int sid, Pointer<Utf8> path, Pointer<Uint8> err, int errLen);

const int _errBufLen = 512;
const int _readChunk = 64 * 1024; // below gocryptfs MAX_KERNEL_WRITE (128 KiB)
const int _maxPreviewBytes = 512 * 1024 * 1024;

class NativeCore {
  NativeCore._(DynamicLibrary lib)
      : _checkVault = lib.lookupFunction<_CheckVaultC, _CheckVaultD>('gcf_api_check_vault'),
        _open = lib.lookupFunction<_OpenC, _OpenD>('gcf_api_open'),
        _close = lib.lookupFunction<_CloseC, _CloseD>('gcf_api_close'),
        _list = lib.lookupFunction<_ListC, _ListD>('gcf_api_list'),
        _stat = lib.lookupFunction<_StatC, _StatD>('gcf_api_stat'),
        _openFile = lib.lookupFunction<_OpenFileC, _OpenFileD>('gcf_api_open_file'),
        _read = lib.lookupFunction<_ReadC, _ReadD>('gcf_api_read'),
        _closeFile = lib.lookupFunction<_CloseFileC, _CloseFileD>('gcf_api_close_file'),
        _free = lib.lookupFunction<_FreeC, _FreeD>('gcf_api_free'),
        _createVolume = lib.lookupFunction<_CreateVolumeC, _CreateVolumeD>('gcf_api_create_volume'),
        _mkdir = lib.lookupFunction<_MkdirC, _MkdirD>('gcf_api_mkdir'),
        _copy = lib.lookupFunction<_TwoPathC, _TwoPathD>('gcf_api_copy'),
        _rename = lib.lookupFunction<_TwoPathC, _TwoPathD>('gcf_api_rename'),
        _export = lib.lookupFunction<_ExportC, _ExportD>('gcf_api_export'),
        _importFolder = lib.lookupFunction<_ExportC, _ExportD>('gcf_api_import_folder'),
        _unlink = lib.lookupFunction<_UnlinkC, _UnlinkD>('gcf_api_unlink');

  static NativeCore? _instance;

  static NativeCore get instance => _instance ??= NativeCore._(_openLibrary());

  static DynamicLibrary _openLibrary() {
    if (Platform.isAndroid) {
      return DynamicLibrary.open('libgocryptfs.so');
    }
    final envPath = Platform.environment['GOCRYPTOR_CORE_LIB'];
    if (envPath != null && envPath.isNotEmpty) {
      return DynamicLibrary.open(envPath);
    }
    final candidates = [
      '${Directory.current.path}/native/build/linux-x64/libgocryptfs_core.so',
      '${File(Platform.resolvedExecutable).parent.path}/native/build/linux-x64/libgocryptfs_core.so',
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return DynamicLibrary.open(path);
    }
    throw StateError(
      'Native core library not found. Run native/build_linux.sh or set GOCRYPTOR_CORE_LIB.',
    );
  }

  final _CheckVaultD _checkVault;
  final _OpenD _open;
  final _CloseD _close;
  final _ListD _list;
  final _StatD _stat;
  final _OpenFileD _openFile;
  final _ReadD _read;
  final _CloseFileD _closeFile;
  final _FreeD _free;
  final _CreateVolumeD _createVolume;
  final _MkdirD _mkdir;
  final _TwoPathD _copy;
  final _TwoPathD _rename;
  final _ExportD _export;
  final _ExportD _importFolder;
  final _UnlinkD _unlink;

  bool checkVault(String vaultPath) {
    final pathPtr = vaultPath.toNativeUtf8();
    try {
      return _checkVault(pathPtr) == 1;
    } finally {
      malloc.free(pathPtr);
    }
  }

  NativeOpenResult open(String vaultPath, Uint8List password) {
    final pathPtr = vaultPath.toNativeUtf8();
    final errPtr = calloc<Uint8>(_errBufLen);
    final passLen = password.length;
    final passPtr = calloc<Uint8>(passLen == 0 ? 1 : passLen);
    try {
      if (passLen > 0) {
        passPtr.asTypedList(passLen).setAll(0, password);
      }
      // Wipe the caller's password copy as soon as the native side has one.
      password.fillRange(0, password.length, 0);
      final sid = _open(pathPtr, passPtr, passLen, errPtr, _errBufLen);
      final message = _readErr(errPtr);
      return NativeOpenResult(sessionId: sid, code: sid, message: message);
    } finally {
      if (passLen > 0) {
        passPtr.asTypedList(passLen).fillRange(0, passLen, 0);
      }
      malloc.free(passPtr);
      malloc.free(pathPtr);
      calloc.free(errPtr);
    }
  }

  void close(int sessionId) {
    _close(sessionId);
  }

  List<NativeEntry> list(int sessionId, String dir) {
    final dirPtr = (dir.isEmpty ? '/' : dir).toNativeUtf8();
    final errPtr = calloc<Uint8>(_errBufLen);
    try {
      final ptr = _list(sessionId, dirPtr, errPtr, _errBufLen);
      if (ptr.address == 0) {
        final msg = _readErr(errPtr);
        throw VaultException(msg.isEmpty ? 'Could not read folder' : msg);
      }
      try {
        final jsonStr = ptr.toDartString();
        final decoded = jsonDecode(jsonStr) as List<dynamic>;
        return decoded
            .map((e) => NativeEntry.fromJson(e as Map<String, dynamic>))
            .toList(growable: false);
      } finally {
        _free(ptr.cast<Void>());
      }
    } finally {
      malloc.free(dirPtr);
      calloc.free(errPtr);
    }
  }

  NativeStat? stat(int sessionId, String path) {
    final pathPtr = path.toNativeUtf8();
    final mode = calloc<Uint32>();
    final size = calloc<Uint64>();
    final mtime = calloc<Int64>();
    try {
      final rc = _stat(sessionId, pathPtr, mode, size, mtime);
      if (rc != 0) return null;
      return NativeStat(mode: mode.value, size: size.value, mtime: mtime.value);
    } finally {
      malloc.free(pathPtr);
      calloc.free(mode);
      calloc.free(size);
      calloc.free(mtime);
    }
  }

  int openFile(int sessionId, String path) {
    final pathPtr = path.toNativeUtf8();
    final errPtr = calloc<Uint8>(_errBufLen);
    try {
      final h = _openFile(sessionId, pathPtr, errPtr, _errBufLen);
      if (h < 0) {
        final msg = _readErr(errPtr);
        throw VaultException(msg.isEmpty ? 'Could not open file' : msg);
      }
      return h;
    } finally {
      malloc.free(pathPtr);
      calloc.free(errPtr);
    }
  }

  void closeFile(int sessionId, int handle) {
    _closeFile(sessionId, handle);
  }

  Uint8List readAll(int sessionId, String path) {
    final handle = openFile(sessionId, path);
    final buf = calloc<Uint8>(_readChunk);
    final view = buf.asTypedList(_readChunk);
    final builder = BytesBuilder(copy: true);
    try {
      var offset = 0;
      while (true) {
        final n = _read(sessionId, handle, offset, buf, _readChunk);
        if (n < 0) {
          throw const VaultException('Could not decrypt file');
        }
        if (n == 0) break;
        builder.add(view.sublist(0, n));
        offset += n;
        if (offset > _maxPreviewBytes) {
          throw const VaultException('File is too large to preview');
        }
      }
      return builder.takeBytes();
    } finally {
      calloc.free(buf);
      closeFile(sessionId, handle);
    }
  }

  void createVault(String vaultPath, Uint8List password) {
    final pathPtr = vaultPath.toNativeUtf8();
    final errPtr = calloc<Uint8>(_errBufLen);
    final passLen = password.length;
    final passPtr = calloc<Uint8>(passLen == 0 ? 1 : passLen);
    try {
      if (passLen > 0) passPtr.asTypedList(passLen).setAll(0, password);
      password.fillRange(0, password.length, 0);
      final rc = _createVolume(pathPtr, passPtr, passLen, errPtr, _errBufLen);
      if (rc != 0) {
        final msg = _readErr(errPtr);
        throw VaultException(msg.isEmpty ? 'Could not create the vault.' : msg);
      }
    } finally {
      if (passLen > 0) passPtr.asTypedList(passLen).fillRange(0, passLen, 0);
      malloc.free(passPtr);
      malloc.free(pathPtr);
      calloc.free(errPtr);
    }
  }

  void mkdir(int sessionId, String path) {
    final pathPtr = path.toNativeUtf8();
    final errPtr = calloc<Uint8>(_errBufLen);
    try {
      final rc = _mkdir(sessionId, pathPtr, 0x1ED, errPtr, _errBufLen); // 0755
      if (rc != 0) {
        final msg = _readErr(errPtr);
        throw VaultException(msg.isEmpty ? 'Could not create folder.' : msg);
      }
    } finally {
      malloc.free(pathPtr);
      calloc.free(errPtr);
    }
  }

  void copy(int sessionId, String srcPath, String dstPath) {
    final srcPtr = srcPath.toNativeUtf8();
    final dstPtr = dstPath.toNativeUtf8();
    final errPtr = calloc<Uint8>(_errBufLen);
    try {
      final rc = _copy(sessionId, srcPtr, dstPtr, errPtr, _errBufLen);
      if (rc != 0) {
        final msg = _readErr(errPtr);
        throw VaultException(msg.isEmpty ? 'Could not copy file.' : msg);
      }
    } finally {
      malloc.free(srcPtr);
      malloc.free(dstPtr);
      calloc.free(errPtr);
    }
  }

  void rename(int sessionId, String oldPath, String newPath) {
    final oldPtr = oldPath.toNativeUtf8();
    final newPtr = newPath.toNativeUtf8();
    final errPtr = calloc<Uint8>(_errBufLen);
    try {
      final rc = _rename(sessionId, oldPtr, newPtr, errPtr, _errBufLen);
      if (rc != 0) {
        final msg = _readErr(errPtr);
        throw VaultException(msg.isEmpty ? 'Could not move file.' : msg);
      }
    } finally {
      malloc.free(oldPtr);
      malloc.free(newPtr);
      calloc.free(errPtr);
    }
  }

  void exportEntry(int sessionId, String vaultPath, String destDir, {bool move = false}) {
    final srcPtr = vaultPath.toNativeUtf8();
    final dstPtr = destDir.toNativeUtf8();
    final errPtr = calloc<Uint8>(_errBufLen);
    try {
      final rc = _export(sessionId, srcPtr, dstPtr, move ? 1 : 0, errPtr, _errBufLen);
      if (rc != 0) {
        final msg = _readErr(errPtr);
        throw VaultException(msg.isEmpty ? 'Could not export this item.' : msg);
      }
    } finally {
      malloc.free(srcPtr);
      malloc.free(dstPtr);
      calloc.free(errPtr);
    }
  }

  void importFolder(int sessionId, String srcDir, String vaultDestDir, {bool move = false}) {
    final srcPtr = srcDir.toNativeUtf8();
    final dstPtr = vaultDestDir.toNativeUtf8();
    final errPtr = calloc<Uint8>(_errBufLen);
    try {
      final rc = _importFolder(sessionId, srcPtr, dstPtr, move ? 1 : 0, errPtr, _errBufLen);
      if (rc != 0) {
        final msg = _readErr(errPtr);
        throw VaultException(msg.isEmpty ? 'Could not import this folder.' : msg);
      }
    } finally {
      malloc.free(srcPtr);
      malloc.free(dstPtr);
      calloc.free(errPtr);
    }
  }

  void deleteFile(int sessionId, String vaultPath) {
    final pathPtr = vaultPath.toNativeUtf8();
    final errPtr = calloc<Uint8>(_errBufLen);
    try {
      final rc = _unlink(sessionId, pathPtr, errPtr, _errBufLen);
      if (rc != 0) {
        final msg = _readErr(errPtr);
        throw VaultException(msg.isEmpty ? 'Could not delete this file.' : msg);
      }
    } finally {
      malloc.free(pathPtr);
      calloc.free(errPtr);
    }
  }

  String _readErr(Pointer<Uint8> errPtr) {
    if (errPtr.address == 0 || errPtr[0] == 0) return '';
    return errPtr.cast<Utf8>().toDartString();
  }
}

// ---- Isolate entry points (each isolate opens its own handle to the process-wide library) ----

Future<bool> checkVaultInBackground(String vaultPath) {
  return Isolate.run(() => NativeCore.instance.checkVault(vaultPath));
}

Future<NativeOpenResult> openVaultInBackground(String vaultPath, Uint8List password) {
  return Isolate.run(() => NativeCore.instance.open(vaultPath, password));
}

Future<void> closeVaultInBackground(int sessionId) {
  return Isolate.run(() => NativeCore.instance.close(sessionId));
}

Future<List<VaultEntry>> listInBackground(int sessionId, String dir) async {
  final native = await Isolate.run<List<NativeEntry>>(() => NativeCore.instance.list(sessionId, dir));
  final entries = native.map((e) => VaultEntry.fromNative(e, dir)).toList();
  return sortEntries(entries);
}

Future<Uint8List> readFileInBackground(int sessionId, String path) async {
  final data = await Isolate.run<TransferableTypedData>(() {
    final bytes = NativeCore.instance.readAll(sessionId, path);
    return TransferableTypedData.fromList([bytes]);
  });
  return data.materialize().asUint8List();
}


Future<void> createVaultInBackground(String vaultPath, Uint8List password) {
  return Isolate.run(() => NativeCore.instance.createVault(vaultPath, password));
}

Future<void> mkdirInBackground(int sessionId, String path) {
  return Isolate.run(() => NativeCore.instance.mkdir(sessionId, path));
}

Future<void> copyFileInBackground(int sessionId, String srcPath, String dstPath) {
  return Isolate.run(() => NativeCore.instance.copy(sessionId, srcPath, dstPath));
}

Future<void> moveFileInBackground(int sessionId, String oldPath, String newPath) {
  return Isolate.run(() => NativeCore.instance.rename(sessionId, oldPath, newPath));
}


Future<void> exportEntryInBackground(int sessionId, String vaultPath, String destDir, {bool move = false}) {
  return Isolate.run(() => NativeCore.instance.exportEntry(sessionId, vaultPath, destDir, move: move));
}

Future<void> importFolderInBackground(int sessionId, String srcDir, String vaultDestDir, {bool move = false}) {
  return Isolate.run(() => NativeCore.instance.importFolder(sessionId, srcDir, vaultDestDir, move: move));
}

Future<void> deleteFileInBackground(int sessionId, String vaultPath) {
  return Isolate.run(() => NativeCore.instance.deleteFile(sessionId, vaultPath));
}
