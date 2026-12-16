import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../version.dart';

class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.releaseUrl,
    this.releaseName,
  });

  final String version;
  final Uri releaseUrl;
  final String? releaseName;
}

const String _githubLatestRelease =
    'https://api.github.com/repos/kkazakov/gocryptor/releases/latest';

/// Optional override for verification or mirrors; defaults to the GitHub API.
const String _endpointOverride =
    String.fromEnvironment('GOCRYPTOR_UPDATE_ENDPOINT');

Uri get releasesEndpoint => Uri.parse(
      _endpointOverride.isNotEmpty ? _endpointOverride : _githubLatestRelease,
    );

bool isNewerVersion(String candidate, String current) {
  final a = _parseVersion(candidate);
  final b = _parseVersion(current);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

List<int>? _parseVersion(String raw) {
  var s = raw.trim();
  if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
  final plus = s.indexOf('+');
  if (plus >= 0) s = s.substring(0, plus);
  final dash = s.indexOf('-');
  if (dash >= 0) s = s.substring(0, dash);
  if (s.isEmpty) return null;
  final parts = s.split('.');
  final out = <int>[];
  for (var i = 0; i < 3; i++) {
    if (i < parts.length) {
      final n = int.tryParse(parts[i]);
      if (n == null) return null;
      out.add(n);
    } else {
      out.add(0);
    }
  }
  return out;
}

/// Returns release info when the latest stable GitHub release is newer than
/// [currentVersion]; null when up to date, offline, or on any error.
Future<UpdateInfo?> checkForUpdate({
  String currentVersion = kGocryptorVersion,
  Uri? endpoint,
  Duration timeout = const Duration(seconds: 8),
}) async {
  final uri = endpoint ?? releasesEndpoint;
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
    request.headers.set(HttpHeaders.userAgentHeader, 'Gocryptor/$currentVersion');
    final response = await request.close().timeout(timeout);
    if (response.statusCode != 200) {
      await response.drain<void>();
      return null;
    }
    final body = await response.transform(utf8.decoder).join().timeout(timeout);
    final json = jsonDecode(body);
    if (json is! Map<String, dynamic>) return null;
    if (json['draft'] == true || json['prerelease'] == true) return null;
    final tag = json['tag_name'];
    final htmlUrl = json['html_url'];
    if (tag is! String || htmlUrl is! String) return null;
    if (!isNewerVersion(tag, currentVersion)) return null;
    final parsedUrl = Uri.tryParse(htmlUrl);
    if (parsedUrl == null) return null;
    final name = json['name'];
    return UpdateInfo(
      version: tag.replaceFirst(RegExp(r'^[vV]'), ''),
      releaseUrl: parsedUrl,
      releaseName: name is String ? name : null,
    );
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}
