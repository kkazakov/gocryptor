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
          final root = core.list(sid, '/').map((e) => VaultEntry.fromNative(e, '/')).toList();
          sortEntries(root, order: EntrySort.alphabeticalAsc);
          expect(root.map((e) => e.name).toList(), ['Photos', 'Über Ordner', 'hello.txt', 'zero.txt']);
          expect(root.map((e) => e.kind).toList(),
              [EntryKind.folder, EntryKind.folder, EntryKind.other, EntryKind.other]);

          final photos = core.list(sid, '/Photos/2025').map((e) => VaultEntry.fromNative(e, '/Photos/2025'));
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

    test('copies and moves whole folders inside the vault, exports and imports folders', () async {
      final tmp = Directory.systemTemp.createTempSync('gcf-tree-test');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final vaultDir = '${tmp.path}/vault';
      _copyDir(Directory('${fixtures.path}/vault_basic'), Directory(vaultDir));

      final opened = await openVaultInBackground(vaultDir, Uint8List.fromList(utf8.encode(_password)));
      expect(opened.ok, isTrue, reason: opened.message);
      final sid = opened.sessionId;
      try {
        // Copy a whole folder tree inside the vault.
        await copyFileInBackground(sid, '/Photos', '/Photos Copy');
        final copiedRoot = await listInBackground(sid, '/');
        expect(copiedRoot.map((e) => e.name).toSet(), {'Photos', 'Photos Copy', 'Über Ordner', 'hello.txt', 'zero.txt'});
        final copiedTree = await listInBackground(sid, '/Photos Copy/2025');
        expect(copiedTree, hasLength(2));
        final expectedPhoto = File('${plain.path}/Photos/2025/photo-data.bin').readAsBytesSync();
        expect(await readFileInBackground(sid, '/Photos Copy/2025/photo-data.bin'), expectedPhoto);
        // Copying a folder into itself must fail.
        await expectLater(copyFileInBackground(sid, '/Photos', '/Photos/Sub'), throwsA(isA<VaultException>()));

        // Move a whole folder inside the vault.
        await moveFileInBackground(sid, '/Photos Copy', '/Über Ordner/Photos Moved');
        expect((await listInBackground(sid, '/')).map((e) => e.name).toSet().contains('Photos Copy'), isFalse);
        expect(await readFileInBackground(sid, '/Über Ordner/Photos Moved/2025/photo-data.bin'), expectedPhoto);

        // Export a file copy to device storage.
        final exportDir = Directory('${tmp.path}/export')..createSync(recursive: true);
        await exportEntryInBackground(sid, '/hello.txt', exportDir.path);
        expect(File('${exportDir.path}/hello.txt').readAsStringSync(), 'hello gocryptfs world\n');
        // Exporting again auto-renames instead of overwriting.
        await exportEntryInBackground(sid, '/hello.txt', exportDir.path);
        expect(File('${exportDir.path}/hello (1).txt').readAsStringSync(), 'hello gocryptfs world\n');
        expect(await readFileInBackground(sid, '/hello.txt'), isNotEmpty);

        // Export a whole folder copy to device storage.
        await exportEntryInBackground(sid, '/Photos', exportDir.path);
        expect(File('${exportDir.path}/Photos/2025/photo-data.bin').readAsBytesSync(), expectedPhoto);
        expect((await listInBackground(sid, '/')).map((e) => e.name).contains('Photos'), isTrue);

        // Move a file out of the vault.
        await exportEntryInBackground(sid, '/zero.txt', exportDir.path, move: true);
        expect(File('${exportDir.path}/zero.txt').existsSync(), isTrue);
        expect((await listInBackground(sid, '/')).map((e) => e.name).contains('zero.txt'), isFalse);

        // Move a whole folder out of the vault.
        await exportEntryInBackground(sid, '/Über Ordner', exportDir.path, move: true);
        expect(File('${exportDir.path}/Über Ordner/Photos Moved/2025/photo-data.bin').readAsBytesSync(), expectedPhoto);
        expect(File('${exportDir.path}/Über Ordner/notiz-ü.txt').readAsStringSync(), 'unicode note\n');
        expect((await listInBackground(sid, '/')).map((e) => e.name).contains('Über Ordner'), isFalse);

        // Import a device folder tree copy into the vault.
        final sourceDir = Directory('${tmp.path}/Device Folder/Sub')..createSync(recursive: true);
        File('${tmp.path}/Device Folder/a.txt').writeAsStringSync('alpha');
        File('${sourceDir.path}/b.bin').writeAsBytesSync(expectedPhoto);
        await importFolderInBackground(sid, '${tmp.path}/Device Folder', '/');
        expect(Directory('${tmp.path}/Device Folder').existsSync(), isTrue);
        expect(utf8.decode(await readFileInBackground(sid, '/Device Folder/a.txt')), 'alpha');
        expect(await readFileInBackground(sid, '/Device Folder/Sub/b.bin'), expectedPhoto);
        // Importing again creates a uniquely named folder.
        await importFolderInBackground(sid, '${tmp.path}/Device Folder', '/');
        expect(utf8.decode(await readFileInBackground(sid, '/Device Folder (1)/a.txt')), 'alpha');

        // Import a device folder tree as a move (source removed after success).
        Directory('${tmp.path}/Move Me').createSync();
        File('${tmp.path}/Move Me/c.txt').writeAsStringSync('gamma');
        await importFolderInBackground(sid, '${tmp.path}/Move Me', '/', move: true);
        expect(Directory('${tmp.path}/Move Me').existsSync(), isFalse);
        expect(utf8.decode(await readFileInBackground(sid, '/Move Me/c.txt')), 'gamma');

        // Delete a file from the vault.
        await deleteFileInBackground(sid, '/hello.txt');
        expect((await listInBackground(sid, '/')).map((e) => e.name).contains('hello.txt'), isFalse);
        await expectLater(deleteFileInBackground(sid, '/hello.txt'), throwsA(isA<VaultException>()));
      } finally {
        await closeVaultInBackground(sid);
      }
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
