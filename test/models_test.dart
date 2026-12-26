import 'package:flutter_test/flutter_test.dart';
import 'package:gocryptor/core/models/entry.dart';
import 'package:gocryptor/core/models/vault.dart';

void main() {
  group('path helpers', () {
    test('join and parent', () {
      expect(joinVaultPath('/', 'Photos'), '/Photos');
      expect(joinVaultPath('/Photos', '2025'), '/Photos/2025');
      expect(joinVaultPath('/Photos/', 'a.jpg'), '/Photos/a.jpg');
      expect(parentVaultPath('/Photos/2025'), '/Photos');
      expect(parentVaultPath('/Photos'), '/');
      expect(parentVaultPath('/'), '/');
      expect(baseName('/Photos/2025'), '2025');
      expect(baseName('/hello.txt'), 'hello.txt');
      expect(baseName('/'), '/');
    });
  });

  group('entries', () {
    VaultEntry make(String name, int mode, [int mtime = 1700000000]) => VaultEntry.fromNative(
          NativeEntry(name: name, mode: mode, size: 10, mtime: mtime),
          '/',
        );

    test('classifies folders, images, videos and other files', () {
      expect(make('Photos', 0x41ED).kind, EntryKind.folder);
      expect(make('a.JPG', 0x81A4).kind, EntryKind.image);
      expect(make('b.webp', 0x81A4).kind, EntryKind.image);
      expect(make('anim.GIF', 0x81A4).kind, EntryKind.image);
      expect(make('anim.GIF', 0x81A4).isGif, isTrue);
      expect(make('a.JPG', 0x81A4).isGif, isFalse);
      expect(make('c.MP4', 0x81A4).kind, EntryKind.video);
      expect(make('d.mkv', 0x81A4).kind, EntryKind.video);
      expect(make('e.pdf', 0x81A4).kind, EntryKind.other);
      expect(make('noext', 0x81A4).kind, EntryKind.other);
      expect(make('.hidden', 0x81A4).kind, EntryKind.other);
    });

    test('natural compare orders numbers', () {
      expect(naturalCompare('IMG_2.jpg', 'IMG_10.jpg'), lessThan(0));
      expect(naturalCompare('file10', 'file10'), 0);
      expect(naturalCompare('a', 'B'), lessThan(0));
      expect(naturalCompare('clip99999999999999999999', 'clip100000000000000000000'), lessThan(0));
    });

    test('defaults to newest first, with ties by name and missing dates last', () {
      final entries = [
        make('a.mp4', 0x81A4, 0),
        make('p10.png', 0x81A4, 2),
        make('A', 0x41ED, 1),
        make('p2.png', 0x81A4, 2),
        make('z.pdf', 0x81A4, 3),
        make('Z', 0x41ED, 2),
      ];
      sortEntries(entries);
      expect(entries.map((e) => e.name), ['Z', 'A', 'z.pdf', 'p2.png', 'p10.png', 'a.mp4']);
      sortEntries(entries, order: EntrySort.modifiedAsc);
      expect(entries.map((e) => e.name), ['A', 'Z', 'p2.png', 'p10.png', 'z.pdf', 'a.mp4']);
    });

    for (final (order, folders, files) in [
      (EntrySort.modifiedAsc, ['Z', 'X', 'Y'], ['b.jpg', 'c.pdf', 'a.mp4']),
      (EntrySort.modifiedDesc, ['Y', 'X', 'Z'], ['a.mp4', 'c.pdf', 'b.jpg']),
      (EntrySort.alphabeticalAsc, ['X', 'Y', 'Z'], ['a.mp4', 'b.jpg', 'c.pdf']),
      (EntrySort.alphabeticalDesc, ['Z', 'Y', 'X'], ['c.pdf', 'b.jpg', 'a.mp4']),
    ]) {
      test('$order keeps folders first and only overrides their order when unchecked', () {
        final entries = [
          make('a.mp4', 0x81A4, 6),
          make('X', 0x41ED, 3),
          make('b.jpg', 0x81A4, 2),
          make('Z', 0x41ED, 1),
          make('c.pdf', 0x81A4, 4),
          make('Y', 0x41ED, 5),
        ];
        sortEntries(entries, order: order);
        expect(entries.map((e) => e.name), [...folders, ...files]);
        sortEntries(entries, order: order, orderFolders: false);
        expect(entries.map((e) => e.name), ['X', 'Y', 'Z', ...files]);
      });
    }

    test('format helpers', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(1023), '1023 B');
      expect(formatBytes(1024), '1.0 KB');
      expect(formatBytes(300000), '293 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
      expect(formatDate(DateTime(2025, 8, 12)), '12 Aug 2025');
      expect(formatDuration(42000), '0:42');
      expect(formatDuration(3723000), '1:02:03');
    });
  });

  test('Vault JSON round trip', () {
    final vault = Vault(
      id: 'v1',
      name: 'Field Notes',
      path: '/storage/emulated/0/Documents/Field Notes',
      addedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
      lastOpenedAt: DateTime.fromMillisecondsSinceEpoch(1700000100000),
    );
    final decoded = Vault.decodeList(Vault.encodeList([vault]));
    expect(decoded, hasLength(1));
    expect(decoded.single.id, 'v1');
    expect(decoded.single.name, 'Field Notes');
    expect(decoded.single.path, vault.path);
    expect(decoded.single.lastOpenedAt, vault.lastOpenedAt);
    expect(Vault.decodeList('not json'), isEmpty);
    expect(Vault.decodeList(null), isEmpty);
  });
}
