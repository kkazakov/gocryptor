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
    VaultEntry make(String name, int mode) => VaultEntry.fromNative(
          NativeEntry(name: name, mode: mode, size: 10, mtime: 1700000000),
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
    });

    test('sort puts folders, images, videos, other in order', () {
      final entries = [
        make('z.pdf', 0x81A4),
        make('v.mp4', 0x81A4),
        make('p2.png', 0x81A4),
        make('p10.png', 0x81A4),
        make('Folder', 0x41ED),
      ];
      final sorted = sortEntries(entries).map((e) => e.name).toList();
      expect(sorted, ['Folder', 'p2.png', 'p10.png', 'v.mp4', 'z.pdf']);
    });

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
