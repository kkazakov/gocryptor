import 'package:flutter_test/flutter_test.dart';
import 'package:gocryptor/features/viewer/media_zoom_gesture.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('zoom math', () {
    test('clampZoomOffset keeps content within scaled bounds', () {
      const viewport = Size(400, 800);
      expect(clampZoomOffset(const Offset(10, 10), 1, viewport), Offset.zero);
      expect(clampZoomOffset(const Offset(500, 900), 2, viewport), const Offset(200, 400));
      expect(clampZoomOffset(const Offset(-500, -900), 2, viewport), const Offset(-200, -400));
      expect(clampZoomOffset(const Offset(30, -25), 2, viewport), const Offset(30, -25));
    });

    test('solveZoomOffset anchors the focal point (pinch in and out)', () {
      const viewport = Size(400, 800);
      final center = Offset(viewport.width / 2, viewport.height / 2);
      final focal = center + const Offset(60, -40);
      final offset = solveZoomOffset(
        startOffset: Offset.zero,
        startFocal: focal,
        focal: focal,
        startScale: 1,
        newScale: 2,
        viewport: viewport,
      );
      // The content point under the focal point must remain under it:
      // F = C + (F - C) * 2 + offset  ->  offset = -(F - C)
      expect(offset, -const Offset(60, -40));
    });
  });

  testWidgets('pinch zooms in directly without a double tap', (tester) async {
    var scale = 1.0;
    var offset = Offset.zero;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return Center(
                child: SizedBox(
                  width: 400,
                  height: 700,
                  child: MediaZoomGesture(
                    scale: scale,
                    offset: offset,
                    onZoomChanged: (s, o) => setState(() {
                      scale = s;
                      offset = o;
                    }),
                    onSwipeDrag: (_) {},
                    onSwipeEnd: (_, _) {},
                    onTap: () {},
                    onLongPress: () {},
                    child: const ColoredBox(color: Colors.black),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );

    final center = tester.getCenter(find.byType(MediaZoomGesture));
    final g1 = await tester.startGesture(center - const Offset(50, 0));
    final g2 = await tester.startGesture(center + const Offset(50, 0));
    await tester.pump(const Duration(milliseconds: 20));
    await g1.moveBy(const Offset(-70, 0));
    await g2.moveBy(const Offset(70, 0));
    await tester.pump(const Duration(milliseconds: 20));
    expect(scale, greaterThan(1.3));

    await g1.up();
    await g2.up();
    await tester.pump(const Duration(milliseconds: 20));
    expect(scale, greaterThan(1.3));

    // Pan while zoomed with one finger.
    final before = offset;
    final pan = await tester.startGesture(center);
    await pan.moveBy(const Offset(30, 20));
    await tester.pump(const Duration(milliseconds: 20));
    await pan.moveBy(const Offset(30, 20));
    await tester.pump(const Duration(milliseconds: 20));
    await pan.up();
    await tester.pump(const Duration(milliseconds: 20));
    expect(offset, isNot(before));
  });

  testWidgets('single-finger swipe reports direction when unzoomed, plus tap and long press', (tester) async {
    double? swipeDx;
    double? swipeVelocity;
    var taps = 0;
    var longs = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              height: 700,
              child: MediaZoomGesture(
                scale: 1,
                offset: Offset.zero,
                onZoomChanged: (_, _) {},
                onSwipeDrag: (_) {},
                onSwipeEnd: (dx, vx) {
                  swipeDx = dx;
                  swipeVelocity = vx;
                },
                onTap: () => taps++,
                onLongPress: () => longs++,
                child: const ColoredBox(color: Colors.black),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.byType(MediaZoomGesture), const Offset(-220, 0));
    await tester.pump(const Duration(milliseconds: 20));
    expect(swipeDx, isNotNull);
    expect(swipeDx!, lessThan(-150));
    expect(swipeVelocity, isNotNull);

    swipeDx = null;
    await tester.drag(find.byType(MediaZoomGesture), const Offset(220, 0));
    await tester.pump(const Duration(milliseconds: 20));
    expect(swipeDx!, greaterThan(150));

    await tester.tap(find.byType(MediaZoomGesture));
    await tester.pump(const Duration(milliseconds: 400));
    expect(taps, 1);

    await tester.longPress(find.byType(MediaZoomGesture));
    await tester.pump(const Duration(milliseconds: 50));
    expect(longs, 1);
  });

  testWidgets('swipe still works after pinching in and out back to 1x', (tester) async {
    var scale = 1.0;
    var offset = Offset.zero;
    double? swipeDx;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return Center(
                child: SizedBox(
                  width: 400,
                  height: 700,
                  child: MediaZoomGesture(
                    scale: scale,
                    offset: offset,
                    onZoomChanged: (s, o) => setState(() {
                      scale = s;
                      offset = o;
                    }),
                    onSwipeDrag: (_) {},
                    onSwipeEnd: (dx, _) => swipeDx = dx,
                    onTap: () {},
                    onLongPress: () {},
                    child: const ColoredBox(color: Colors.black),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    final center = tester.getCenter(find.byType(MediaZoomGesture));
    // Pinch in (zoom).
    final a = await tester.startGesture(center - const Offset(40, 0));
    final b = await tester.startGesture(center + const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 20));
    await a.moveBy(const Offset(-60, 0));
    await b.moveBy(const Offset(60, 0));
    await tester.pump(const Duration(milliseconds: 20));
    await a.up();
    await b.up();
    await tester.pump(const Duration(milliseconds: 20));
    expect(scale, greaterThan(1.2));

    // Pinch out (zoom back to 1x).
    final c = await tester.startGesture(center - const Offset(120, 0));
    final d = await tester.startGesture(center + const Offset(120, 0));
    await tester.pump(const Duration(milliseconds: 20));
    await c.moveBy(const Offset(100, 0));
    await d.moveBy(const Offset(-100, 0));
    await tester.pump(const Duration(milliseconds: 20));
    await c.up();
    await d.up();
    await tester.pump(const Duration(milliseconds: 20));
    expect(scale, 1.0);

    // Now a single-finger drag must page again.
    await tester.drag(find.byType(MediaZoomGesture), const Offset(-200, 0));
    await tester.pump(const Duration(milliseconds: 20));
    expect(swipeDx, isNotNull);
    expect(swipeDx!, lessThan(-150));
  });
}
