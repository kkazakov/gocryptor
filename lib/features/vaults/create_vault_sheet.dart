import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/crypto/native_core.dart';
import '../../core/crypto/session_controller.dart';
import '../../core/storage/providers.dart';

class CreateVaultIssueSheet extends StatelessWidget {
  const CreateVaultIssueSheet({super.key, required this.path, required this.issue});

  final String path;
  final String issue;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDialog = useDialogPresentation(context);
    final (title, detail) = switch (issue) {
      'already_vault' => (
          'Already a vault',
          'This folder already holds a gocryptfs vault. Use “Add folder” on the vaults screen to open it.',
        ),
      'not_empty' => (
          'Folder isn’t empty',
          'A new vault needs its own empty folder. Pick an empty folder, or create one in the folder picker first.',
        ),
      _ => (
          'Can’t use this folder',
          'Gocryptor can’t read this folder. Check folder access and choose another folder on internal storage or SD card.',
        ),
    };
    return SheetSurface(
      isDialog: isDialog,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: serifStyle(size: 31, color: c.ink)),
          const SizedBox(height: 8),
          Text(detail, style: uiStyle(size: 13.5, color: c.muted, height: 1.5)),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: c.tile, borderRadius: BorderRadius.circular(12)),
                alignment: Alignment.center,
                child: Icon(Icons.folder_outlined, size: 22, color: c.muted),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  path,
                  style: uiStyle(size: 12.5, color: c.muted),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          PrimaryButton(
            label: 'Choose another folder',
            onTap: () => Navigator.of(context).pop('again'),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 44,
            width: double.infinity,
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(
                foregroundColor: c.muted,
                textStyle: uiStyle(size: 14.5, weight: FontWeight.w500),
              ),
              child: const Text('Cancel'),
            ),
          ),
        ],
      ),
    );
  }
}

class CreateVaultSheet extends ConsumerStatefulWidget {
  const CreateVaultSheet({super.key, required this.path, required this.defaultName});

  final String path;
  final String defaultName;

  @override
  ConsumerState<CreateVaultSheet> createState() => _CreateVaultSheetState();
}

class _CreateVaultSheetState extends ConsumerState<CreateVaultSheet> {
  late final TextEditingController _name;
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  final FocusNode _nameFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();
  final FocusNode _confirmFocus = FocusNode();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.defaultName == '/' ? '' : widget.defaultName);
  }

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    _confirm.dispose();
    _nameFocus.dispose();
    _passwordFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final name = _name.text.trim();
    final password = _password.text;
    final confirm = _confirm.text;
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name for the vault.');
      _nameFocus.requestFocus();
      return;
    }
    if (password.isEmpty) {
      setState(() => _error = 'Choose a password.');
      _passwordFocus.requestFocus();
      return;
    }
    if (password != confirm) {
      setState(() => _error = 'The passwords don’t match.');
      _confirmFocus.requestFocus();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });

    final Uint8List bytes = Uint8List.fromList(utf8.encode(password));
    _password.clear();
    _confirm.clear();

    NativeOpenResult? openResult;
    try {
      await createVaultInBackground(widget.path, bytes);
      openResult = await openVaultInBackground(widget.path, bytes);
    } on VaultException catch (e) {
      bytes.fillRange(0, bytes.length, 0);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
      return;
    } catch (_) {
      bytes.fillRange(0, bytes.length, 0);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not create the vault in this folder.';
      });
      return;
    }
    bytes.fillRange(0, bytes.length, 0);

    if (!mounted) {
      if (openResult.ok) unawaited(closeVaultInBackground(openResult.sessionId));
      return;
    }
    if (!openResult.ok) {
      setState(() {
        _busy = false;
        _error = openResult!.message.isEmpty ? 'The vault was created but could not be opened.' : openResult.message;
      });
      return;
    }

    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      unawaited(closeVaultInBackground(openResult.sessionId));
      setState(() {
        _busy = false;
        _error = 'The app left the foreground, so the vault stayed locked. Unlock it from the vaults screen.';
      });
      return;
    }

    final registry = ref.read(vaultRegistryProvider.notifier);
    final existing = ref.read(vaultRegistryProvider).where((v) => v.path == widget.path).toList();
    final vault = existing.isNotEmpty
        ? existing.first
        : await registry.add(name: name, path: widget.path);
    if (vault == null) {
      unawaited(closeVaultInBackground(openResult.sessionId));
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'That folder is already in your vaults.';
        });
      }
      return;
    }
    ref.read(vaultSessionProvider.notifier).activate(openResult.sessionId, vault);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDialog = useDialogPresentation(context);

    Widget field({
      required String label,
      required TextEditingController controller,
      required FocusNode focusNode,
      bool obscure = false,
      bool revealToggle = false,
      TextInputType? keyboardType,
      TextInputAction action = TextInputAction.next,
      ValueChanged<String>? onSubmitted,
      Widget? suffix,
    }) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: uiStyle(size: 12.5, weight: FontWeight.w500, color: c.muted)),
          const SizedBox(height: 7),
          Container(
            height: 52,
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: c.line),
            ),
            padding: const EdgeInsets.only(left: 15, right: 4),
            alignment: Alignment.center,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    obscureText: obscure && _obscure,
                    enabled: !_busy,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: keyboardType ?? (obscure ? TextInputType.visiblePassword : TextInputType.text),
                    textInputAction: action,
                    onSubmitted: onSubmitted,
                    style: uiStyle(
                      size: 15,
                      weight: FontWeight.w500,
                      color: c.ink,
                      letterSpacing: (obscure && _obscure) ? 1.4 : 0,
                    ),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      isCollapsed: true,
                      hintText: obscure && revealToggle ? 'Vault password' : null,
                      hintStyle: uiStyle(size: 14.5, color: c.faint),
                      contentPadding: const EdgeInsets.symmetric(vertical: 15),
                    ),
                  ),
                ),
                if (revealToggle)
                  SquareIconButton(
                    icon: _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    tooltip: _obscure ? 'Show passwords' : 'Hide passwords',
                    foreground: c.muted,
                    iconSize: 20,
                    size: 42,
                    onTap: () => setState(() => _obscure = !_obscure),
                  ),
                ?suffix,
              ],
            ),
          ),
        ],
      );
    }

    return PopScope(
      canPop: !_busy,
      child: SheetSurface(
        isDialog: isDialog,
        padding: const EdgeInsets.fromLTRB(24, 10, 24, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Create a new vault', style: serifStyle(size: 32, color: c.ink)),
            const SizedBox(height: 6),
            Text(
              widget.path,
              style: uiStyle(size: 12, color: c.muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 20),
            field(label: 'Vault name', controller: _name, focusNode: _nameFocus),
            const SizedBox(height: 14),
            field(
              label: 'Password',
              controller: _password,
              focusNode: _passwordFocus,
              obscure: true,
              revealToggle: true,
              onSubmitted: (_) => _confirmFocus.requestFocus(),
            ),
            const SizedBox(height: 14),
            field(
              label: 'Confirm password',
              controller: _confirm,
              focusNode: _confirmFocus,
              obscure: true,
              action: TextInputAction.done,
              onSubmitted: (_) => _submit(),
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
            const SizedBox(height: 16),
            PrimaryButton(
              label: _busy ? 'Creating vault…' : 'Create vault',
              loading: _busy,
              onTap: _submit,
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(Icons.lock_outline_rounded, size: 14, color: c.faint),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'There is no password recovery. If you forget it, the files stay locked.',
                    style: uiStyle(size: 12, color: c.faint, height: 1.4),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            SizedBox(
              height: 44,
              width: double.infinity,
              child: TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  foregroundColor: c.muted,
                  textStyle: uiStyle(size: 14.5, weight: FontWeight.w500),
                ),
                child: const Text('Cancel'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
