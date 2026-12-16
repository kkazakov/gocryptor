import 'package:material_ui/material_ui.dart';

const double kMinMediaZoom = 1.0;
const double kMaxMediaZoom = 6.0;

/// Keeps a zoomed media offset within the scaled viewport bounds.
Offset clampZoomOffset(Offset offset, double scale, Size viewport) {
  if (scale <= 1.001) return Offset.zero;
  final maxX = (scale - 1) * viewport.width / 2;
  final maxY = (scale - 1) * viewport.height / 2;
  return Offset(offset.dx.clamp(-maxX, maxX), offset.dy.clamp(-maxY, maxY));
}

/// Computes the offset for a zoom/pan step so the content under [startFocal]
/// follows [focal], matching a transform `C + (x - C) * scale + offset`.
Offset solveZoomOffset({
  required Offset startOffset,
  required Offset startFocal,
  required Offset focal,
  required double startScale,
  required double newScale,
  required Size viewport,
}) {
  final center = Offset(viewport.width / 2, viewport.height / 2);
  if (startScale <= 0) return Offset.zero;
  final ratio = newScale / startScale;
  final offset = focal - center - (startFocal - center - startOffset) * ratio;
  return clampZoomOffset(offset, newScale, viewport);
}

/// Full-screen gesture region for the media viewer: pinch zoom/pan from the
/// first gesture (no double-tap needed), single-finger swipe when unzoomed,
/// tap and long press.
class MediaZoomGesture extends StatefulWidget {
  const MediaZoomGesture({
    super.key,
    required this.child,
    required this.scale,
    required this.offset,
    required this.onZoomChanged,
    required this.onSwipeDrag,
    required this.onSwipeEnd,
    required this.onTap,
    required this.onLongPress,
    this.enabled = true,
  });

  final Widget child;
  final double scale;
  final Offset offset;
  final void Function(double scale, Offset offset) onZoomChanged;
  final ValueChanged<double> onSwipeDrag;
  final void Function(double dx, double velocityX) onSwipeEnd;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool enabled;

  @override
  State<MediaZoomGesture> createState() => _MediaZoomGestureState();
}

class _MediaZoomGestureState extends State<MediaZoomGesture> {
  Size _viewport = Size.zero;

  double _startScale = 1;
  Offset _startOffset = Offset.zero;
  Offset _startFocal = Offset.zero;
  double _scaleBaseline = 1;
  int _lastPointerCount = 0;

  double _liveScale = 1;
  Offset _liveOffset = Offset.zero;
  bool _zooming = false;
  bool _swiping = false;
  double _swipeDx = 0;

  void _onStart(ScaleStartDetails details) {
    _startScale = widget.scale;
    _startOffset = widget.offset;
    _liveScale = widget.scale;
    _liveOffset = widget.offset;
    _startFocal = details.localFocalPoint;
    _scaleBaseline = 1;
    _lastPointerCount = details.pointerCount;
    _swiping = false;
    _swipeDx = 0;
    _zooming = widget.scale > 1.01 || details.pointerCount >= 2;
  }

  void _onUpdate(ScaleUpdateDetails details) {
    if (!_zooming && details.pointerCount >= 2) {
      _zooming = true;
      _swiping = false;
      _swipeDx = 0;
      widget.onSwipeDrag(0);
      _startScale = _liveScale;
      _startOffset = _liveOffset;
      _startFocal = details.localFocalPoint;
      _scaleBaseline = details.scale;
      _lastPointerCount = details.pointerCount;
    } else if (_zooming && details.pointerCount != _lastPointerCount) {
      _startScale = _liveScale;
      _startOffset = _liveOffset;
      _startFocal = details.localFocalPoint;
      _scaleBaseline = details.scale;
      _lastPointerCount = details.pointerCount;
    }

    if (_zooming) {
      final baseline = _scaleBaseline == 0 ? 1.0 : _scaleBaseline;
      final ratio = details.scale / baseline;
      final newScale = (_startScale * ratio).clamp(kMinMediaZoom, kMaxMediaZoom);
      final offset = solveZoomOffset(
        startOffset: _startOffset,
        startFocal: _startFocal,
        focal: details.localFocalPoint,
        startScale: _startScale,
        newScale: newScale,
        viewport: _viewport,
      );
      _liveScale = newScale;
      _liveOffset = offset;
      widget.onZoomChanged(newScale, offset);
    } else {
      _swiping = true;
      _swipeDx += details.focalPointDelta.dx;
      widget.onSwipeDrag(_swipeDx);
    }
  }

  void _onEnd(ScaleEndDetails details) {
    if (_zooming) {
      if (_liveScale <= 1.02) {
        _liveScale = 1;
        _liveOffset = Offset.zero;
        widget.onZoomChanged(1, Offset.zero);
      } else {
        widget.onZoomChanged(_liveScale, clampZoomOffset(_liveOffset, _liveScale, _viewport));
      }
    } else if (_swiping) {
      final vx = details.velocity.pixelsPerSecond.dx;
      final dx = _swipeDx;
      _swipeDx = 0;
      widget.onSwipeEnd(dx, vx);
    }
    _zooming = false;
    _swiping = false;
    _swipeDx = 0;
    _lastPointerCount = 0;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewport = constraints.biggest;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.enabled ? widget.onTap : null,
          onLongPress: widget.enabled ? widget.onLongPress : null,
          onScaleStart: widget.enabled ? _onStart : null,
          onScaleUpdate: widget.enabled ? _onUpdate : null,
          onScaleEnd: widget.enabled ? _onEnd : null,
          child: widget.child,
        );
      },
    );
  }
}
