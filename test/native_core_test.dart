import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gocryptor/core/crypto/native_core.dart';
import 'package:gocryptor/core/models/entry.dart';

const String _password = 'test-password';

void main() {
  final fixtures = Directory('${Directory.current.path}/test/fixtures');
  final plain = Directory('${fixtures.path}/plain_basic');

  group('native core (host build)', () {
    test('vault detection and wrong password', () {
      final core = NativeCore.instance;
      expect(core.checkVault('${fixtures.path}/vault_basic'), isTrue);
      expect(core.checkVault(plain.path), isFalse);

      final wrong = core.open('${fixtures.path}/vault_basic', Uint8List.fromList(utf8.encode('nope')));
      expect(wrong.ok, isFalse);
      expect(wrong.code, -2);

      final notVault = core.open(plain.path, Uint8List.fromList(utf8.encode(_password)));
      expect(notVault.ok, isFalse);
      expect(notVault.code, -1);
      expect(notVault.message, isNotEmpty);
    });

    test('lists and decrypts reference gocryptfs volumes (AES-GCM + XChaCha20)', () {
      for (final name in ['vault_basic', 'vault_xchacha']) {
        final core = NativeCore.instance;
        final pw = Uint8List.fromList(utf8.encode(_password));
        final result = core.open('${fixtures.path}/$name', pw);
        expect(result.ok, isTrue, reason: '$name: ${result.message}');
        expect(pw.every((b) => b == 0), isTrue, reason: 'password copy is wiped');
        final sid = result.sessionId;
        try {
          final root = sortEntries(core.list(sid, '/').map((e) => VaultEntry.fromNative(e, '/')).toList());
          expect(root.map((e) => e.name).toList(), ['Photos', 'Über Ordner', 'hello.txt', 'zero.txt']);
          expect(root.map((e) => e.kind).toList(),
              [EntryKind.folder, EntryKind.folder, EntryKind.other, EntryKind.other]);

          final photos = sortEntries(core.list(sid, '/Photos/2025').map((e) => VaultEntry.fromNative(e, '/Photos/2025')).toList());
          expect(photos.firstWhere((e) => e.name.startsWith('a very long')).name,
              'a very long file name that should exceed the short name limit when encrypted by gocryptfs 0123456789 0123456789.txt');

          final hello = core.readAll(sid, '/hello.txt');
          expect(utf8.decode(hello), 'hello gocryptfs world\n');
          expect(utf8.decode(core.readAll(sid, '/Über Ordner/notiz-ü.txt')), 'unicode note\n');
          expect(core.readAll(sid, '/zero.txt'), isEmpty);

          final expected = File('${plain.path}/Photos/2025/photo-data.bin').readAsBytesSync();
          final actual = core.readAll(sid, '/Photos/2025/photo-data.bin');
          expect(actual, expected);

          final st = core.stat(sid, '/hello.txt');
          expect(st, isNotNull);
          expect(st!.size, 22);
        } finally {
          core.close(sid);
        }
        expect(() => core.list(sid, '/'), throwsA(isA<VaultException>()));
      }
    });

    test('mkdir, copy, move on a vault copy', () async {
      final tmp = Directory.systemTemp.createTempSync('gcf-write-test');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final vaultDir = '${tmp.path}/vault';
      _copyDir(Directory('${fixtures.path}/vault_basic'), Directory(vaultDir));

      final result = await openVaultInBackground(vaultDir, Uint8List.fromList(utf8.encode(_password)));
      expect(result.ok, isTrue, reason: result.message);
      final sid = result.sessionId;
      try {
        await mkdirInBackground(sid, '/New Folder');
        await mkdirInBackground(sid, '/New Folder/Deep');

        final before = await listInBackground(sid, '/New Folder');
        expect(before.map((e) => e.name).toList(), ['Deep']);

        await copyFileInBackground(sid, '/hello.txt', '/New Folder/hello copy.txt');
        var copied = await readFileInBackground(sid, '/New Folder/hello copy.txt');
        expect(utf8.decode(copied), 'hello gocryptfs world\n');

        final big = File('${plain.path}/Photos/2025/photo-data.bin').readAsBytesSync();
        await copyFileInBackground(sid, '/Photos/2025/photo-data.bin', '/New Folder/Deep/binary copy.bin');
        copied = await readFileInBackground(sid, '/New Folder/Deep/binary copy.bin');
        expect(copied, big);

        await moveFileInBackground(sid, '/New Folder/hello copy.txt', '/New Folder/Deep/moved-ü.txt');
        final top = await listInBackground(sid, '/New Folder');
        expect(top.map((e) => e.name).toList(), ['Deep']);
        final deep = await listInBackground(sid, '/New Folder/Deep');
        expect(deep.map((e) => e.name).toSet(), {'binary copy.bin', 'moved-ü.txt'});
        expect(utf8.decode(await readFileInBackground(sid, '/New Folder/Deep/moved-ü.txt')), 'hello gocryptfs world\n');

        await expectLater(mkdirInBackground(sid, '/New Folder'), throwsA(isA<VaultException>()));
        await expectLater(copyFileInBackground(sid, '/missing.txt', '/New Folder/x.txt'), throwsA(isA<VaultException>()));
        await expectLater(moveFileInBackground(sid, '/New Folder/missing.txt', '/New Folder/Deep/x.txt'), throwsA(isA<VaultException>()));
        // the original root file is untouched
        expect(utf8.decode(await readFileInBackground(sid, '/hello.txt')), 'hello gocryptfs world\n');
      } finally {
        await closeVaultInBackground(sid);
      }
      await expectLater(listInBackground(sid, '/'), throwsA(isA<VaultException>()));
    });

    test('creates a new vault that opens and stores folders', () async {
      final tmp = Directory.systemTemp.createTempSync('gcf-create-test');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final vaultDir = Directory('${tmp.path}/Fresh Vault')..createSync();

      final pw = Uint8List.fromList(utf8.encode('fresh-pass 123'));
      await createVaultInBackground(vaultDir.path, pw);
      pw.fillRange(0, pw.length, 0);
      expect(File('${vaultDir.path}/gocryptfs.conf').existsSync(), isTrue);
      expect(File('${vaultDir.path}/gocryptfs.diriv').existsSync(), isTrue);
      expect(NativeCore.instance.checkVault(vaultDir.path), isTrue);

      final wrong = await openVaultInBackground(vaultDir.path, Uint8List.fromList(utf8.encode('wrong')));
      expect(wrong.ok, isFalse);

      final opened = await openVaultInBackground(vaultDir.path, Uint8List.fromList(utf8.encode('fresh-pass 123')));
      expect(opened.ok, isTrue, reason: opened.message);
      try {
        expect(await listInBackground(opened.sessionId, '/'), isEmpty);
        await mkdirInBackground(opened.sessionId, '/Photos');
        expect((await listInBackground(opened.sessionId, '/')).single.name, 'Photos');
      } finally {
        await closeVaultInBackground(opened.sessionId);
      }

      // A second create over the same folder must fail.
      await expectLater(
        createVaultInBackground(vaultDir.path, Uint8List.fromList(utf8.encode('another'))),
        throwsA(isA<VaultException>()),
      );
    });
  });
}

void _copyDir(Directory src, Directory dst) {
  dst.createSync(recursive: true);
  for (final entity in src.listSync()) {
    final name = entity.path.split(Platform.pathSeparator).last;
    if (entity is Directory) {
      _copyDir(entity, Directory('${dst.path}/$name'));
    } else if (entity is File) {
      entity.copySync('${dst.path}/$name');
    }
  }
}
