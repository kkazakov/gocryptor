import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/storage/providers.dart';
import '../../core/version.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final mode = ref.watch(themeModeProvider);
    final loopVideos = ref.watch(loopVideoProvider);
    final startMuted = ref.watch(startMutedVideoProvider);
    final checkUpdates = ref.watch(checkUpdatesOnStartProvider);
    final autoLock = ref.watch(autoLockInactivityProvider);
    final width = MediaQuery.sizeOf(context).width;
    final horizontal = width >= 600 ? 32.0 : 24.0;

    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 32),
              children: [
                BackHeader(
                  onBack: () => context.pop(),
                  title: const SizedBox.shrink(),
                ),
                const SizedBox(height: 10),
                Text('Settings', style: serifStyle(size: 46, color: c.ink)),
                const SizedBox(height: 30),
                Text(
                  'Appearance',
                  style: uiStyle(size: 12.5, weight: FontWeight.w500, color: c.muted),
                ),
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: c.line),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      _ThemeOption(
                        label: 'Automatic',
                        description: 'Follows your device’s light or dark theme',
                        icon: Icons.brightness_auto_outlined,
                        selected: mode == ThemeMode.system,
                        onTap: () => ref.read(themeModeProvider.notifier).setMode(ThemeMode.system),
                        showDivider: true,
                      ),
                      _ThemeOption(
                        label: 'Light',
                        description: 'Mineral paper and pine',
                        icon: Icons.light_mode_outlined,
                        selected: mode == ThemeMode.light,
                        onTap: () => ref.read(themeModeProvider.notifier).setMode(ThemeMode.light),
                        showDivider: true,
                      ),
                      _ThemeOption(
                        label: 'Dark',
                        description: 'Deep ink and mint for low light',
                        icon: Icons.dark_mode_outlined,
                        selected: mode == ThemeMode.dark,
                        onTap: () => ref.read(themeModeProvider.notifier).setMode(ThemeMode.dark),
                        showDivider: false,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 30),
                Text(
                  'Playback',
                  style: uiStyle(size: 12.5, weight: FontWeight.w500, color: c.muted),
                ),
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: c.line),
                  ),
                  padding: const EdgeInsets.fromLTRB(18, 4, 10, 4),
                  child: Column(
                    children: [
                      _SwitchRow(
                        title: 'Loop videos',
                        description: 'Replay a video from the start when it ends',
                        value: loopVideos,
                        onChanged: (value) => ref.read(loopVideoProvider.notifier).setLoop(value),
                      ),
                      Divider(color: c.line, height: 1),
                      _SwitchRow(
                        title: 'Start videos muted',
                        description: 'Open videos with sound off',
                        value: startMuted,
                        onChanged: (value) =>
                            ref.read(startMutedVideoProvider.notifier).setStartMuted(value),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 30),
                Text(
                  'Updates',
                  style: uiStyle(size: 12.5, weight: FontWeight.w500, color: c.muted),
                ),
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: c.line),
                  ),
                  padding: const EdgeInsets.fromLTRB(18, 4, 10, 4),
                  child: _SwitchRow(
                    title: 'Check for updates on start',
                    description: 'Ask when a newer GitHub release is available',
                    value: checkUpdates,
                    onChanged: (value) =>
                        ref.read(checkUpdatesOnStartProvider.notifier).setEnabled(value),
                  ),
                ),
                const SizedBox(height: 30),
                Text(
                  'Privacy',
                  style: uiStyle(size: 12.5, weight: FontWeight.w500, color: c.muted),
                ),
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: c.line),
                  ),
                  padding: const EdgeInsets.fromLTRB(18, 4, 10, 4),
                  child: _SwitchRow(
                    title: 'Lock after 5 minutes of inactivity',
                    description: 'Close the open vault when there’s no interaction',
                    value: autoLock,
                    onChanged: (value) =>
                        ref.read(autoLockInactivityProvider.notifier).setEnabled(value),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: c.line),
                  ),
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _InfoRow(
                        icon: Icons.lock_outline_rounded,
                        title: 'Locks when the app leaves the foreground',
                        detail: 'Keys are wiped, viewers close, and decrypted caches are cleared.',
                      ),
                      const SizedBox(height: 14),
                      _InfoRow(
                        icon: Icons.visibility_off_outlined,
                        title: 'Screenshots are blocked while unlocked',
                        detail: 'The app switcher shows a blank preview instead of your files.',
                      ),
                      const SizedBox(height: 14),
                      _InfoRow(
                        icon: Icons.sd_storage_outlined,
                        title: 'Vault data stays on this device',
                        detail: 'No accounts or uploads. Update checks contact GitHub only when enabled.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 30),
                Text(
                  'About',
                  style: uiStyle(size: 12.5, weight: FontWeight.w500, color: c.muted),
                ),
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: c.line),
                  ),
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  child: Column(
                    children: [
                      _AboutRow(label: 'Version', value: kGocryptorVersion),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Divider(color: c.line, height: 1),
                      ),
                      _AboutRow(label: 'Vault format', value: 'gocryptfs v2'),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Divider(color: c.line, height: 1),
                      ),
                      _AboutRow(label: 'Crypto core', value: 'libgocryptfs (MIT)'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.description,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String description;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: uiStyle(size: 14.5, weight: FontWeight.w500, color: c.ink)),
                const SizedBox(height: 3),
                Text(description, style: uiStyle(size: 12.5, color: c.muted)),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.label,
    required this.description,
    required this.icon,
    required this.selected,
    required this.onTap,
    required this.showDivider,
  });

  final String label;
  final String description;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: showDivider ? Border(bottom: BorderSide(color: c.line)) : null,
          ),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: selected ? c.accent.withValues(alpha: 0.13) : c.surface2,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 21, color: selected ? c.accent : c.muted),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: uiStyle(size: 15, weight: FontWeight.w600, color: c.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(description, style: uiStyle(size: 12.5, color: c.muted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: selected ? c.accent : Colors.transparent,
                  shape: BoxShape.circle,
                  border: Border.all(color: selected ? c.accent : c.line, width: 1.5),
                ),
                alignment: Alignment.center,
                child: selected
                    ? Icon(Icons.check_rounded, size: 15, color: c.onAccent)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.title, required this.detail});

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 19, color: c.accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: uiStyle(size: 14, weight: FontWeight.w600, color: c.ink)),
              const SizedBox(height: 2),
              Text(detail, style: uiStyle(size: 12.5, color: c.muted, height: 1.45)),
            ],
          ),
        ),
      ],
    );
  }
}

class _AboutRow extends StatelessWidget {
  const _AboutRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      children: [
        Expanded(child: Text(label, style: uiStyle(size: 14, color: c.ink))),
        Text(value, style: uiStyle(size: 13.5, weight: FontWeight.w500, color: c.muted)),
      ],
    );
  }
}
