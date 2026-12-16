import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/crypto/session_controller.dart';
import 'theme.dart';

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.accent,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      alignment: Alignment.center,
      padding: EdgeInsets.only(bottom: size * 0.06),
      child: Text(
        'G',
        style: serifStyle(
          size: size * 0.7,
          color: c.onAccent,
          height: 1,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

class BrandRow extends StatelessWidget {
  const BrandRow({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      children: [
        const BrandMark(),
        const SizedBox(width: 10),
        Text(
          'Gocryptor',
          style: uiStyle(size: 15, weight: FontWeight.w600, color: c.ink, letterSpacing: 0.01),
        ),
      ],
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onTap,
    this.leading,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onTap;
  final Widget? leading;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final enabled = onTap != null && !loading;
    return Opacity(
      opacity: (onTap == null && !loading) ? 0.45 : 1,
      child: Material(
        color: c.accent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: SizedBox(
            height: 54,
            width: double.infinity,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (loading)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      valueColor: AlwaysStoppedAnimation(c.onAccent),
                    ),
                  )
                else if (leading != null) ...[
                  IconTheme(
                    data: IconThemeData(color: c.onAccent, size: 19),
                    child: leading!,
                  ),
                ],
                if (loading || leading != null) const SizedBox(width: 9),
                Text(
                  label,
                  style: uiStyle(size: 15, weight: FontWeight.w600, color: c.onAccent),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    required this.onTap,
    this.leading,
    this.height = 48,
  });

  final String label;
  final VoidCallback? onTap;
  final Widget? leading;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: height,
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.line),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (leading != null) ...[
                IconTheme(data: IconThemeData(color: c.ink, size: 19), child: leading!),
                const SizedBox(width: 9),
              ],
              Text(
                label,
                style: uiStyle(size: 14.5, weight: FontWeight.w600, color: c.ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SquareIconButton extends StatelessWidget {
  const SquareIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.background,
    this.foreground,
    this.size = 40,
    this.iconSize = 21,
    this.radius = 13,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color? background;
  final Color? foreground;
  final double size;
  final double iconSize;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final button = Material(
      color: background ?? Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: iconSize, color: foreground ?? c.ink),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

class SheetSurface extends StatelessWidget {
  const SheetSurface({
    super.key,
    required this.child,
    this.isDialog = false,
    this.padding = const EdgeInsets.fromLTRB(24, 10, 24, 30),
  });

  final Widget child;
  final bool isDialog;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (isDialog) {
      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: EdgeInsets.fromLTRB(padding.left, 24, padding.right, padding.bottom - 4),
            child: child,
          ),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: padding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.line,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

bool useDialogPresentation(BuildContext context) => MediaQuery.sizeOf(context).width >= 840;

Future<T?> showAdaptiveSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) async {
  final dialog = useDialogPresentation(context);
  if (dialog) {
    // Material's Dialog already offsets itself by MediaQuery.viewInsets (the keyboard).
    return showDialog<T>(
      context: context,
      barrierColor: context.colors.scrim,
      builder: (ctx) => builder(ctx),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: context.colors.scrim,
    builder: (ctx) {
      final media = MediaQuery.of(ctx);
      final inset = media.viewInsets.bottom;
      return Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: media.size.height - inset),
          child: SingleChildScrollView(
            child: builder(ctx),
          ),
        ),
      );
    },
  );
}

/// Shows an image decrypted in memory (never from a file or disk cache).
class DecryptedImage extends StatelessWidget {
  const DecryptedImage({
    super.key,
    required this.sessionId,
    required this.path,
    required this.logicalWidth,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.cacheKey = 'thumb',
  });

  final int sessionId;
  final String path;
  final double logicalWidth;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final String cacheKey;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final targetWidth = (logicalWidth * dpr).round().clamp(64, 1024);
    final future = DecryptedImageCache.instance.load(
      sessionId: sessionId,
      path: path,
      cacheKey: cacheKey,
      targetWidth: targetWidth,
    );
    return FutureBuilder<ui.Image?>(
      future: future,
      builder: (context, snapshot) {
        final image = snapshot.data;
        if (image == null) {
          return Container(
            color: c.tile,
            alignment: Alignment.center,
            child: snapshot.hasError || (snapshot.connectionState == ConnectionState.done && image == null)
                ? Icon(Icons.broken_image_outlined, size: 22, color: c.faint)
                : null,
          );
        }
        return RawImage(
          image: image,
          fit: fit,
          filterQuality: FilterQuality.medium,
        );
      },
    );
  }
}

class TileFolderIcon extends StatelessWidget {
  const TileFolderIcon({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Icon(Icons.folder_outlined, size: size, color: context.colors.accent);
  }
}

class Spinner extends StatelessWidget {
  const Spinner({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: 2.4,
        valueColor: AlwaysStoppedAnimation(context.colors.accent),
      ),
    );
  }
}

void showAppSnack(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Adaptive top bar used by secondary screens.
class BackHeader extends StatelessWidget {
  const BackHeader({
    super.key,
    required this.onBack,
    this.trailing,
    this.title,
  });

  final VoidCallback onBack;
  final Widget? trailing;
  final Widget? title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SquareIconButton(
          icon: Icons.arrow_back,
          onTap: onBack,
          tooltip: 'Back',
          iconSize: 22,
        ),
        if (title != null) Expanded(child: title!),
        if (title == null) const Spacer(),
        ?trailing,
      ],
    );
  }
}
