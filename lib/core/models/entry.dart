import 'dart:math' as math;

enum EntryKind { folder, image, video, other }

const int _sIfMt = 0xF000;
const int _sIfDir = 0x4000;

const Set<String> imageExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'bmp',
};

const Set<String> videoExtensions = {
  'mp4',
  'm4v',
  'mov',
  'mkv',
  'webm',
  '3gp',
  'avi',
};

class NativeEntry {
  const NativeEntry({
    required this.name,
    required this.mode,
    required this.size,
    required this.mtime,
  });

  final String name;
  final int mode;
  final int size;
  final int mtime;

  factory NativeEntry.fromJson(Map<String, dynamic> json) => NativeEntry(
        name: json['name'] as String,
        mode: (json['mode'] as num).toInt(),
        size: (json['size'] as num).toInt(),
        mtime: (json['mtime'] as num).toInt(),
      );
}

class VaultEntry {
  const VaultEntry({
    required this.name,
    required this.path,
    required this.kind,
    required this.size,
    required this.modified,
  });

  final String name;
  final String path;
  final EntryKind kind;
  final int size;
  final DateTime? modified;

  bool get isFolder => kind == EntryKind.folder;
  bool get isImage => kind == EntryKind.image;
  bool get isVideo => kind == EntryKind.video;
  bool get isGif => extension == 'gif';

  String get extension {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  factory VaultEntry.fromNative(NativeEntry entry, String parentPath) {
    final isDir = (entry.mode & _sIfMt) == _sIfDir;
    final path = joinVaultPath(parentPath, entry.name);
    final ext = _extensionOf(entry.name);
    final EntryKind kind;
    if (isDir) {
      kind = EntryKind.folder;
    } else if (imageExtensions.contains(ext)) {
      kind = EntryKind.image;
    } else if (videoExtensions.contains(ext)) {
      kind = EntryKind.video;
    } else {
      kind = EntryKind.other;
    }
    return VaultEntry(
      name: entry.name,
      path: path,
      kind: kind,
      size: entry.size,
      modified: entry.mtime > 0
          ? DateTime.fromMillisecondsSinceEpoch(entry.mtime * 1000)
          : null,
    );
  }
}

String _extensionOf(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}

/// Joins a vault-internal directory path with a child name. Root is "/".
String joinVaultPath(String dir, String name) {
  if (dir == '/' || dir.isEmpty) return '/$name';
  return '${dir.replaceFirst(RegExp(r'/+$'), '')}/$name';
}

/// Parent of a vault-internal path; parent of "/x" is "/".
String parentVaultPath(String path) {
  if (path == '/' || path.isEmpty) return '/';
  final trimmed = path.replaceFirst(RegExp(r'/+$'), '');
  final idx = trimmed.lastIndexOf('/');
  if (idx <= 0) return '/';
  return trimmed.substring(0, idx);
}

String baseName(String path) {
  if (path == '/' || path.isEmpty) return '/';
  final trimmed = path.replaceFirst(RegExp(r'/+$'), '');
  final idx = trimmed.lastIndexOf('/');
  return idx < 0 ? trimmed : trimmed.substring(idx + 1);
}

enum EntrySort { modifiedAsc, modifiedDesc, alphabeticalAsc, alphabeticalDesc }

/// Sorts in place. Unknown dates come last, with name as the tie-breaker.
void sortEntries(
  List<VaultEntry> entries, {
  EntrySort order = EntrySort.modifiedDesc,
  bool orderFolders = true,
}) {
  if (entries.length < 2) return;
  entries.sort((a, b) {
    if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
    final by = a.isFolder && !orderFolders ? EntrySort.alphabeticalAsc : order;
    switch (by) {
      case EntrySort.alphabeticalAsc:
        return naturalCompare(a.name, b.name);
      case EntrySort.alphabeticalDesc:
        return naturalCompare(b.name, a.name);
      case EntrySort.modifiedAsc:
      case EntrySort.modifiedDesc:
        final left = a.modified;
        final right = b.modified;
        if (left != null && right != null) {
          final cmp = left.compareTo(right);
          if (cmp != 0) return by == EntrySort.modifiedAsc ? cmp : -cmp;
        } else if (left != right) {
          return left == null ? 1 : -1;
        }
        return naturalCompare(a.name, b.name);
    }
  });
}

int naturalCompare(String a, String b) {
  final la = a.toLowerCase();
  final lb = b.toLowerCase();
  var i = 0;
  var j = 0;
  while (i < la.length && j < lb.length) {
    final ca = la.codeUnitAt(i);
    final cb = lb.codeUnitAt(j);
    final da = ca >= 0x30 && ca <= 0x39;
    final db = cb >= 0x30 && cb <= 0x39;
    if (da && db) {
      var ia = i;
      while (ia < la.length && la.codeUnitAt(ia) >= 0x30 && la.codeUnitAt(ia) <= 0x39) {
        ia++;
      }
      var jb = j;
      while (jb < lb.length && lb.codeUnitAt(jb) >= 0x30 && lb.codeUnitAt(jb) <= 0x39) {
        jb++;
      }
      // Compare digit runs without overflowing on long numeric filenames.
      while (i < ia && la.codeUnitAt(i) == 0x30) {
        i++;
      }
      while (j < jb && lb.codeUnitAt(j) == 0x30) {
        j++;
      }
      final digits = (ia - i).compareTo(jb - j);
      if (digits != 0) return digits;
      while (i < ia) {
        final diff = la.codeUnitAt(i++) - lb.codeUnitAt(j++);
        if (diff != 0) return diff;
      }
      continue;
    }
    if (ca != cb) return ca.compareTo(cb);
    i++;
    j++;
  }
  final lenCmp = la.length.compareTo(lb.length);
  if (lenCmp != 0) return lenCmp;
  return a.compareTo(b);
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = value >= 10 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String formatDate(DateTime? date) {
  if (date == null) return '';
  return '${date.day} ${_months[date.month - 1]} ${date.year}';
}

String formatDuration(int milliseconds) {
  if (milliseconds <= 0) return '';
  final totalSeconds = (milliseconds / 1000).round();
  final h = totalSeconds ~/ 3600;
  final m = (totalSeconds % 3600) ~/ 60;
  final s = totalSeconds % 60;
  if (h > 0) {
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '$m:${s.toString().padLeft(2, '0')}';
}

int clampInt(int value, int min, int max) => math.min(math.max(value, min), max);
