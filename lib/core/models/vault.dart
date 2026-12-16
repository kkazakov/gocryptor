import 'dart:convert';

class Vault {
  const Vault({
    required this.id,
    required this.name,
    required this.path,
    required this.addedAt,
    this.lastOpenedAt,
  });

  final String id;
  final String name;
  final String path;
  final DateTime addedAt;
  final DateTime? lastOpenedAt;

  Vault copyWith({String? name, String? path, DateTime? lastOpenedAt}) {
    return Vault(
      id: id,
      name: name ?? this.name,
      path: path ?? this.path,
      addedAt: addedAt,
      lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'path': path,
        'addedAt': addedAt.millisecondsSinceEpoch,
        if (lastOpenedAt != null) 'lastOpenedAt': lastOpenedAt!.millisecondsSinceEpoch,
      };

  static Vault fromJson(Map<String, dynamic> json) {
    return Vault(
      id: json['id'] as String,
      name: json['name'] as String,
      path: json['path'] as String,
      addedAt: DateTime.fromMillisecondsSinceEpoch(json['addedAt'] as int),
      lastOpenedAt: json['lastOpenedAt'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(json['lastOpenedAt'] as int),
    );
  }

  static String encodeList(List<Vault> vaults) => jsonEncode(vaults.map((v) => v.toJson()).toList());

  static List<Vault> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((e) => Vault.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return const [];
    }
  }
}
