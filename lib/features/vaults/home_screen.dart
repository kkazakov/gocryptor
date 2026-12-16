import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/models/vault.dart';
import '../../core/storage/providers.dart';
import 'add_vault_flow.dart';
import 'create_vault_flow.dart';
import 'unlock_sheet.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final vaults = ref.watch(vaultRegistryProvider);
    final width = MediaQuery.sizeOf(context).width;
    final horizontal = width >= 600 ? 32.0 : 24.0;

    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(horizontal, 14, horizontal - 8, 0),
                  child: Row(
                    children: [
                      const BrandRow(),
                      const Spacer(),
                      SquareIconButton(
                        icon: Icons.settings_outlined,
                        tooltip: 'Settings',
                        onTap: () => context.push('/settings'),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(horizontal, 24, horizontal, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Vaults', style: serifStyle(size: 48, color: c.ink)),
                      const SizedBox(height: 8),
                      Text(
                        vaults.isEmpty
                            ? 'No encrypted folders yet'
                            : '${vaults.length} encrypted ${vaults.length == 1 ? 'folder' : 'folders'} on this device',
                        style: uiStyle(size: 13.5, color: c.muted),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: vaults.isEmpty
                      ? _EmptyVaults(horizontal: horizontal)
                      : ListView.builder(
                          padding: EdgeInsets.fromLTRB(horizontal, 24, horizontal, 12),
                          itemCount: vaults.length,
                          itemBuilder: (context, index) {
                            final vault = vaults[index];
                            return _VaultRow(
                              vault: vault,
                              isFirst: index == 0,
                              onTap: () => _openVault(context, ref, vault),
                              onLongPress: () => _confirmRemove(context, ref, vault),
                            );
                          },
                        ),
                ),
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PrimaryButton(
                          label: 'Add folder',
                          leading: const Icon(Icons.add),
                          onTap: () => startAddVaultFlow(context, ref),
                        ),
                        const SizedBox(height: 9),
                        SecondaryButton(
                          label: 'New vault',
                          leading: const Icon(Icons.create_new_folder_outlined),
                          onTap: () => startCreateVaultFlow(context, ref),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openVault(BuildContext context, WidgetRef ref, Vault vault) async {
    final unlocked = await showUnlockFlow(context, vault);
    if (!unlocked || !context.mounted) return;
    context.push('/vault/${vault.id}');
  }

  Future<void> _confirmRemove(BuildContext context, WidgetRef ref, Vault vault) async {
    final c = context.colors;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: c.scrim,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        title: Text('Remove from app?', style: serifStyle(size: 28, color: c.ink)),
        content: Text(
          '“${vault.name}” will be removed from Gocryptor. The encrypted folder and its files stay on your device.',
          style: uiStyle(size: 13.5, color: c.muted, height: 1.5),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            style: TextButton.styleFrom(
              foregroundColor: c.muted,
              textStyle: uiStyle(size: 14, weight: FontWeight.w500),
            ),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: c.danger,
              textStyle: uiStyle(size: 14, weight: FontWeight.w600),
            ),
            child: const Text('Remove from app'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(vaultRegistryProvider.notifier).remove(vault.id);
    }
  }
}

class _VaultRow extends StatelessWidget {
  const _VaultRow({
    required this.vault,
    required this.isFirst,
    required this.onTap,
    required this.onLongPress,
  });

  final Vault vault;
  final bool isFirst;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              top: isFirst ? BorderSide(color: c.line) : BorderSide.none,
              bottom: BorderSide(color: c.line),
            ),
          ),
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: c.tile,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.folder_outlined, size: 25, color: c.accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      vault.name,
                      style: uiStyle(size: 16, weight: FontWeight.w600, color: c.ink),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      vault.path,
                      style: uiStyle(size: 12.5, color: c.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, size: 22, color: c.faint),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyVaults extends StatelessWidget {
  const _EmptyVaults({required this.horizontal});

  final double horizontal;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(horizontal, 28, horizontal, 20),
      child: Column(
        children: [
          const SizedBox(height: 16),
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: c.tile,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: c.tileBorder),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.folder_outlined, size: 34, color: c.accent),
          ),
          const SizedBox(height: 22),
          Text(
            'A quiet place for\nyour encrypted folders.',
            textAlign: TextAlign.center,
            style: serifStyle(size: 30, color: c.ink, height: 1.08),
          ),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 330),
            child: Text(
              'Add a gocryptfs folder you already have, or create a new vault. '
              'Gocryptor unlocks it in place, asks for the password every time, and locks as soon as you leave.',
              textAlign: TextAlign.center,
              style: uiStyle(size: 13.5, color: c.muted, height: 1.55),
            ),
          ),
        ],
      ),
    );
  }
}
