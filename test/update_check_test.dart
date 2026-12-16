import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gocryptor/core/updates/update_checker.dart';

void main() {
  group('version comparison', () {
    test('compares semantic versions and strips v/prefix suffixes', () {
      expect(isNewerVersion('v0.5.0', '0.4.0'), isTrue);
      expect(isNewerVersion('0.4.0', '0.4.0'), isFalse);
      expect(isNewerVersion('v0.10.0', '0.9.9'), isTrue);
      expect(isNewerVersion('v0.4.0', '0.4.1'), isFalse);
      expect(isNewerVersion('1.0', '0.9.9'), isTrue);
      expect(isNewerVersion('v0.4.0+4', '0.4.0'), isFalse);
      expect(isNewerVersion('v0.4.0-beta', '0.4.0'), isFalse);
      expect(isNewerVersion('not-a-version', '0.4.0'), isFalse);
    });
  });

  group('checkForUpdate against a local HTTP endpoint', () {
    late HttpServer server;
    late Uri endpoint;
    var status = 200;
    var body = '';

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.statusCode = status;
        request.response.headers.contentType = ContentType.json;
        request.response.write(body);
        await request.response.close();
      });
      endpoint = Uri.parse('http://127.0.0.1:${server.port}/releases/latest');
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('returns update info for a newer stable release', () async {
      status = 200;
      body = jsonEncode({
        'tag_name': 'v0.5.0',
        'html_url': 'https://github.com/kkazakov/gocryptor/releases/tag/v0.5.0',
        'name': 'Gocryptor v0.5.0',
        'draft': false,
        'prerelease': false,
      });
      final info = await checkForUpdate(currentVersion: '0.4.0', endpoint: endpoint);
      expect(info, isNotNull);
      expect(info!.version, '0.5.0');
      expect(info.releaseUrl.toString(), contains('/releases/tag/v0.5.0'));
      expect(info.releaseName, 'Gocryptor v0.5.0');
    });

    test('returns null when already on the latest version', () async {
      status = 200;
      body = jsonEncode({
        'tag_name': 'v0.4.0',
        'html_url': 'https://github.com/kkazakov/gocryptor/releases/tag/v0.4.0',
        'draft': false,
        'prerelease': false,
      });
      expect(await checkForUpdate(currentVersion: '0.4.0', endpoint: endpoint), isNull);
    });

    test('ignores draft and prerelease entries', () async {
      status = 200;
      body = jsonEncode({
        'tag_name': 'v9.0.0',
        'html_url': 'https://example.com/release',
        'draft': false,
        'prerelease': true,
      });
      expect(await checkForUpdate(currentVersion: '0.4.0', endpoint: endpoint), isNull);
    });

    test('returns null on HTTP errors or malformed payloads', () async {
      status = 404;
      body = '{"message":"Not Found"}';
      expect(await checkForUpdate(currentVersion: '0.4.0', endpoint: endpoint), isNull);
      status = 200;
      body = 'not-json';
      expect(await checkForUpdate(currentVersion: '0.4.0', endpoint: endpoint), isNull);
    });
  });
}
