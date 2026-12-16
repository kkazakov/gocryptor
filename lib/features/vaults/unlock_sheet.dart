import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/crypto/native_core.dart';
import '../../core/crypto/session_controller.dart';
import '../../core/models/vault.dart';

/// Shows the unlock sheet/dialog and returns true when the vault was unlocked.
Future<bool> showUnlockFlow(BuildContext context, Vault vault) async {
  final result = await showAdaptiveSheet<bool>(
    context: context,
    builder: (ctx) => UnlockSheet(vault: vault),
  );
  return result ?? false;
}

class UnlockSheet extends ConsumerStatefulWidget {
  const UnlockSheet({super.key, required this.vault});

  final Vault vault;

  @override
  ConsumerState<UnlockSheet> createState() => _UnlockSheetState();
}

class _UnlockSheetState extends ConsumerState<UnlockSheet> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final password = _controller.text;
    if (password.isEmpty) {
      setState(() => _error = 'Enter the vault password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });

    final Uint8List bytes = Uint8List.fromList(utf8.encode(password));
    _controller.clear();

    NativeOpenResult result;
    try {
      result = await openVaultInBackground(widget.vault.path, bytes);
    } catch (e) {
      bytes.fillRange(0, bytes.length, 0);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not unlock this vault.';
      });
      return;
    }

    if (!mounted) {
      if (result.ok) unawaited(closeVaultInBackground(result.sessionId));
      return;
    }

    if (!result.ok) {
      final message = result.code == -2
          ? 'Wrong password. Check it and try again.'
          : (result.message.isEmpty ? 'Could not unlock this vault.' : result.message);
      setState(() {
        _busy = false;
        _error = message;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
      return;
    }

    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      unawaited(closeVaultInBackground(result.sessionId));
      setState(() {
        _busy = false;
        _error = 'The app left the foreground, so the vault stayed locked. Tap Unlock again.';
      });
      return;
    }

    ref.read(vaultSessionProvider.notifier).activate(result.sessionId, widget.vault);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final vault = widget.vault;
    final isDialog = useDialogPresentation(context);

    return PopScope(
      canPop: !_busy,
      child: SheetSurface(
        isDialog: isDialog,
        padding: const EdgeInsets.fromLTRB(24, 10, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              vault.name,
              style: serifStyle(size: 32, color: c.ink),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 6),
            Text(
              vault.path,
              style: uiStyle(size: 12, color: c.muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 22),
            Text(
              'Password',
              style: uiStyle(size: 12.5, weight: FontWeight.w500, color: c.muted),
            ),
            const SizedBox(height: 8),
            Container(
              height: 56,
              decoration: BoxDecoration(
                color: c.surface2,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _error != null ? c.danger.withValues(alpha: 0.7) : c.line,
                ),
              ),
              padding: const EdgeInsets.only(left: 16, right: 4),
              alignment: Alignment.center,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      obscureText: _obscure,
                      enabled: !_busy,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.visiblePassword,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _submit(),
                      style: uiStyle(
                        size: 15.5,
                        weight: FontWeight.w500,
                        color: c.ink,
                        letterSpacing: _obscure ? 1.5 : 0,
                      ),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        isCollapsed: true,
                        hintText: 'Vault password',
                        contentPadding: EdgeInsets.symmetric(vertical: 16),
                      ),
                    ),
                  ),
                  SquareIconButton(
                    icon: _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    onTap: () => setState(() => _obscure = !_obscure),
                    tooltip: _obscure ? 'Show password' : 'Hide password',
                    foreground: c.muted,
                    iconSize: 21,
                    size: 44,
                  ),
                ],
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              alignment: Alignment.topLeft,
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Icon(Icons.error_outline_rounded, size: 17, color: c.danger),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              _error!,
                              style: uiStyle(size: 12.5, color: c.danger, height: 1.4),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
            const SizedBox(height: 18),
            PrimaryButton(
              label: _busy ? 'Unlocking…' : 'Unlock',
              loading: _busy,
              onTap: _submit,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(Icons.lock_outline_rounded, size: 14, color: c.faint),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Checked on this device · nothing is uploaded',
                    style: uiStyle(size: 12, color: c.faint),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
