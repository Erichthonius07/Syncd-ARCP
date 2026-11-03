import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_sync_d/realtime/screen_regions.dart';

void main() {
  group('ScreenRegion.forSlot', () {
    test('2 players landscape split left/right', () {
      expect(ScreenRegion.forSlot(slot: 1, playerCount: 2, landscape: true).left, 0);
      final p2 = ScreenRegion.forSlot(slot: 2, playerCount: 2, landscape: true);
      expect([p2.left, p2.top, p2.width, p2.height], [0.5, 0, 0.5, 1]);
    });

    test('2 players portrait split top/bottom', () {
      final p2 = ScreenRegion.forSlot(slot: 2, playerCount: 2, landscape: false);
      expect([p2.left, p2.top, p2.width, p2.height], [0, 0.5, 1, 0.5]);
    });

    test('corners layout, 2 players: opposite corners (top-left, bottom-right)', () {
      final p1 = ScreenRegion.forSlot(slot: 1, playerCount: 2, landscape: false, corners: true);
      final p2 = ScreenRegion.forSlot(slot: 2, playerCount: 2, landscape: false, corners: true);
      expect([p1.left, p1.top, p1.width, p1.height], [0, 0, 0.5, 0.5]);
      expect([p2.left, p2.top, p2.width, p2.height], [0.5, 0.5, 0.5, 0.5]);
      expect(p1.isTopRow, isTrue);
      expect(p2.isTopRow, isFalse);
    });

    test('4 players quadrants', () {
      final p4 = ScreenRegion.forSlot(slot: 4, playerCount: 4, landscape: true);
      expect([p4.left, p4.top], [0.5, 0.5]);
      final p3 = ScreenRegion.forSlot(slot: 3, playerCount: 3, landscape: true);
      expect([p3.left, p3.top], [0, 0.5]);
      expect(p3.contains(0.25, 0.75), isTrue);
      expect(p3.contains(0.75, 0.25), isFalse);
    });
  });

  group('CropLayout', () {
    // Host phone landscape 2400x1080, guest phone landscape 2340x1080 view.
    const video = Size(2400, 1080);
    const view = Size(2340, 1080);

    test('guest corner fills the view and maps touches back to the host', () {
      final region = ScreenRegion.forSlot(slot: 4, playerCount: 4, landscape: true);
      final layout = CropLayout.compute(view: view, video: video, region: region);

      // Region 1200x540 scaled by min(2340/1200, 1080/540)=1.95 -> 2340x1053.
      expect(layout.regionRect.width, closeTo(2340, 0.001));
      expect(layout.regionRect.height, closeTo(1053, 0.001));

      // Center of the guest view == center of the bottom-right quadrant.
      final n = layout.toNormalized(const Offset(1170, 540));
      expect(n.dx, closeTo(0.75, 1e-9));
      expect(n.dy, closeTo(0.75, 1e-9));

      // Top-left of the visible region == top-left of the quadrant.
      final tl = layout.toNormalized(layout.regionRect.topLeft);
      expect(tl.dx, closeTo(0.5, 1e-9));
      expect(tl.dy, closeTo(0.5, 1e-9));
    });

    test('round trip is exact', () {
      final region = ScreenRegion.forSlot(slot: 2, playerCount: 2, landscape: true);
      final layout = CropLayout.compute(view: const Size(800, 1200), video: video, region: region);
      const p = Offset(0.8, 0.3);
      final back = layout.toNormalized(layout.fromNormalized(p));
      expect(back.dx, closeTo(p.dx, 1e-9));
      expect(back.dy, closeTo(p.dy, 1e-9));
      expect(region.contains(back.dx, back.dy), isTrue);
    });
  });
}
