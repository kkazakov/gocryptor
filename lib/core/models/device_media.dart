class DeviceMediaItem {
  const DeviceMediaItem({
    required this.path,
    this.uri,
    required this.name,
    required this.size,
    required this.mtime,
    required this.isVideo,
  });

  final String path;
  final String? uri;
  final String name;
  final int size;
  final DateTime mtime;
  final bool isVideo;

  factory DeviceMediaItem.fromMap(Map<dynamic, dynamic> map) {
    return DeviceMediaItem(
      path: map['path'] as String,
      uri: map['uri'] as String?,
      name: (map['name'] as String?) ?? '',
      size: (map['size'] as num?)?.toInt() ?? 0,
      mtime: DateTime.fromMillisecondsSinceEpoch((map['mtime'] as num?)?.toInt() ?? 0),
      isVideo: map['isVideo'] == true,
    );
  }
}
