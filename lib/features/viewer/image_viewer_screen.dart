import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../core/crypto/native_core.dart';
import '../../core/crypto/session_controller.dart';
import '../../core/models/entry.dart';

class ImageViewerArgs {
  const ImageViewerArgs({
    required this.sessionId,
    required this.images,
    required this.initialIndex,
    required this.folderName,
  });

  final int sessionId;
  final List<VaultEntry> images;
  final int initialIndex;
  final String folderName;
}

class ImageViewerScreen extends StatefulWidget {
  const ImageViewerScreen({super.key, required this.args});

  final ImageViewerArgs args;

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen> {
  late final PageController _pageController;
  late int _index;
  bool _chrome = true;
  bool _zoomed = false;
  Offset _zoomOrigin = Offset.zero;

  @override
  void initState() {
    super.initState();
    final last = widget.args.images.length - 1;
    _index = last <= 0 ? 0 : widget.args.initialIndex.clamp(0, last);
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _toggleChrome() {
    setState(() => _chrome = !_chrome);
  }

  static const Duration _pageAnim = Duration(milliseconds: 220);

  void _goToPage(int index, {bool animate = true}) {
    if (index < 0 || index >= widget.args.images.length) return;
    if (animate) {
      _pageController.animateToPage(index, duration: _pageAnim, curve: Curves.easeOutCubic);
    } else {
      _pageController.jumpToPage(index);
    }
    setState(() {
      _index = index;
      _zoomed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final images = widget.args.images;
    if (images.isEmpty) {
      return Scaffold(backgroundColor: c.viewerBg, body: const SizedBox.expand());
    }
    final entry = images[_index];
    final wide = MediaQuery.sizeOf(context).width >= 840;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Color(0xFF050806),
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: c.viewerBg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: _pageController,
              physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
              itemCount: images.length,
              onPageChanged: (i) {
                setState(() {
                  _index = i;
                  _zoomed = false;
                });
              },
              itemBuilder: (context, i) {
                return _ZoomablePage(
                  key: ValueKey('img-$i-${images[i].path}'),
                  sessionId: widget.args.sessionId,
                  entry: images[i],
                  zoomed: _zoomed && i == _index,
                  zoomOrigin: _zoomOrigin,
                  onTap: _toggleChrome,
                  onDoubleTapAt: (localPosition) {
                    setState(() {
                      _zoomed = true;
                      _zoomOrigin = localPosition;
                    });
                  },
                  onExitZoom: () {
                    if (_zoomed) setState(() => _zoomed = false);
                  },
                );
              },
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                ignoring: !_chrome,
                child: Container(
                  height: 180,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xB8040806), Color(0x00040806)],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: IgnorePointer(
                  ignoring: !_chrome,
                  child: AnimatedOpacity(
                    opacity: _chrome ? 1 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                      child: Row(
                        children: [
                          SquareIconButton(
                            icon: Icons.arrow_back,
                            foreground: const Color(0xFFE9EFEA),
                            tooltip: 'Back',
                            onTap: () => context.pop(),
                            iconSize: 22,
                          ),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  entry.name,
                                  style: uiStyle(
                                    size: 14,
                                    weight: FontWeight.w600,
                                    color: const Color(0xFFE9EFEA),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${_index + 1} of ${images.length}',
                                  style: uiStyle(
                                    size: 11.5,
                                    color: const Color(0xFFE9EFEA).withValues(alpha: 0.62),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 40),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (wide) ...[
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !_chrome,
                  child: AnimatedOpacity(
                    opacity: _chrome ? 1 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: Container(
                      height: 190,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00040806), Color(0xD1040806)],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: IgnorePointer(
                    ignoring: !_chrome,
                    child: AnimatedOpacity(
                      opacity: _chrome ? 1 : 0,
                      duration: const Duration(milliseconds: 160),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                        child: SizedBox(
                          height: 66,
                          child: Center(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (var i = 0; i < images.length; i++)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 4.5),
                                      child: _FilmstripThumb(
                                        sessionId: widget.args.sessionId,
                                        entry: images[i],
                                        selected: i == _index,
                                        onTap: () => _goToPage(i, animate: false),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (!_zoomed)
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: !_chrome,
                    child: AnimatedOpacity(
                      opacity: _chrome ? 1 : 0,
                      duration: const Duration(milliseconds: 160),
                      child: Row(
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 24),
                            child: _GalleryArrow(
                              icon: Icons.chevron_left_rounded,
                              tooltip: 'Previous image',
                              visible: _index > 0,
                              onTap: () => _goToPage(_index - 1),
                            ),
                          ),
                          const Spacer(),
                          Padding(
                            padding: const EdgeInsets.only(right: 24),
                            child: _GalleryArrow(
                              icon: Icons.chevron_right_rounded,
                              tooltip: 'Next image',
                              visible: _index < images.length - 1,
                              onTap: () => _goToPage(_index + 1),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _GalleryArrow extends StatelessWidget {
  const _GalleryArrow({
    required this.icon,
    required this.tooltip,
    required this.visible,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool visible;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Visibility(
      visible: visible,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: const Color(0x73090F0C),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: visible ? onTap : null,
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 24, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilmstripThumb extends StatelessWidget {
  const _FilmstripThumb({
    required this.sessionId,
    required this.entry,
    required this.selected,
    required this.onTap,
  });

  final int sessionId;
  final VaultEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedOpacity(
        opacity: selected ? 1 : 0.58,
        duration: const Duration(milliseconds: 140),
        child: Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: selected ? Border.all(color: const Color(0xFF86D4AE), width: 2) : null,
          ),
          padding: selected ? const EdgeInsets.all(2) : EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(selected ? 8 : 11),
            child: DecryptedImage(
              sessionId: sessionId,
              path: entry.path,
              logicalWidth: 58,
              fit: BoxFit.cover,
            ),
          ),
        ),
      ),
    );
  }
}

class _ZoomablePage extends StatefulWidget {
  const _ZoomablePage({
    super.key,
    required this.sessionId,
    required this.entry,
    required this.zoomed,
    required this.zoomOrigin,
    required this.onTap,
    required this.onDoubleTapAt,
    required this.onExitZoom,
  });

  final int sessionId;
  final VaultEntry entry;
  final bool zoomed;
  final Offset zoomOrigin;
  final VoidCallback onTap;
  final ValueChanged<Offset> onDoubleTapAt;
  final VoidCallback onExitZoom;

  @override
  State<_ZoomablePage> createState() => _ZoomablePageState();
}

class _ZoomablePageState extends State<_ZoomablePage> {
  static const double _zoomScale = 2.4;
  final TransformationController _controller = TransformationController();
  Future<ui.Image?>? _future;
  Future<Uint8List>? _gifFuture;
  Offset _tapPosition = Offset.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.entry.isGif) {
      _gifFuture ??= readFileInBackground(widget.sessionId, widget.entry.path);
      return;
    }
    if (_future == null) {
      final size = MediaQuery.sizeOf(context);
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final longest = (size.longestSide * dpr * 1.4).round().clamp(1024, 2800);
      _future = DecryptedImageCache.instance.load(
        sessionId: widget.sessionId,
        path: widget.entry.path,
        cacheKey: 'viewer',
        targetWidth: longest,
      );
    }
  }

  Widget _spinner() => const Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            valueColor: AlwaysStoppedAnimation(Color(0xFF86D4AE)),
          ),
        ),
      );

  Widget _errorWidget() => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined, size: 34, color: Color(0xFF96A79C)),
            const SizedBox(height: 12),
            Text(
              'Couldn’t decode this image',
              style: uiStyle(size: 13.5, color: const Color(0xFFE9EFEA)),
            ),
          ],
        ),
      );

  @override
  void didUpdateWidget(covariant _ZoomablePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.zoomed && widget.zoomed) {
      final p = widget.zoomOrigin;
      _controller.value = Matrix4.identity()
        ..translateByDouble(-p.dx * (_zoomScale - 1), -p.dy * (_zoomScale - 1), 0, 1)
        ..scaleByDouble(_zoomScale, _zoomScale, 1, 1);
    } else if (oldWidget.zoomed && !widget.zoomed) {
      _controller.value = Matrix4.identity();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = SizedBox.expand(
      child: widget.entry.isGif
          ? FutureBuilder<Uint8List>(
              future: _gifFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) return _spinner();
                final bytes = snapshot.data;
                if (bytes == null || bytes.isEmpty) return _errorWidget();
                // Image.memory drives Flutter's multi-frame GIF decoder (loops indefinitely).
                return Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  width: double.infinity,
                  height: double.infinity,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, _, _) => _errorWidget(),
                );
              },
            )
          : FutureBuilder<ui.Image?>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) return _spinner();
                final decoded = snapshot.data;
                if (decoded == null) return _errorWidget();
                return RawImage(image: decoded, fit: BoxFit.contain, filterQuality: FilterQuality.medium);
              },
            ),
    );

    if (!widget.zoomed) {
      // No drag recognizers here: PageView owns horizontal swipes while unzoomed.
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onDoubleTapDown: (details) => _tapPosition = details.localPosition,
        onDoubleTap: () => widget.onDoubleTapAt(_tapPosition),
        child: image,
      );
    }

    // Zoomed: InteractiveViewer handles pinch + pan; page swiping is disabled by the parent.
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: widget.onTap,
      onDoubleTap: widget.onExitZoom,
      child: InteractiveViewer(
        transformationController: _controller,
        minScale: 1,
        maxScale: 6,
        clipBehavior: Clip.none,
        child: image,
      ),
    );
  }
}
