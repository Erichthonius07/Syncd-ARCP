import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

/// Which part of the host's screen belongs to which player, and how a touch
/// on a guest phone maps back to the host's screen.
///
/// Everything is in NORMALIZED host-screen coordinates: (0,0) is the host's
/// top-left corner and (1,1) its bottom-right, in the host's current
/// orientation. The host turns them into real pixels on the native side, so
/// different screen sizes and densities on host and guest don't matter.
///
/// Layouts (P1 is always the host):
///   2 players, landscape: P1 left half,  P2 right half
///   2 players, portrait:  P1 top half,   P2 bottom half
///   3-4 players:          P1 top-left, P2 top-right, P3 bottom-left, P4 bottom-right
///   "corners" layout:     one quadrant per player, for party games with a
///                         button in each corner ("1 2 3 4 Player Games"):
///                         2 players -> P1 top-left, P2 bottom-RIGHT (opposite
///                         corners, as that game does); 3-4 players -> quadrants above
class ScreenRegion {
  final double left, top, width, height;
  const ScreenRegion(this.left, this.top, this.width, this.height);

  static const full = ScreenRegion(0, 0, 1, 1);

  /// True for regions on the top half: in a "players around the phone" game
  /// that player sits at the top edge, so their view is shown upside down.
  bool get isTopRow => top < 0.5 && bottom <= 0.5 + 1e-9;

  double get right => left + width;
  double get bottom => top + height;

  bool contains(double nx, double ny) =>
      nx >= left && nx <= right && ny >= top && ny <= bottom;

  Offset clamp(Offset n) => Offset(
        n.dx.clamp(left, right).toDouble(),
        n.dy.clamp(top, bottom).toDouble(),
      );

  @override
  String toString() => 'ScreenRegion($left, $top, ${width}x$height)';

  /// The region a player controls.
  static ScreenRegion forSlot({
    required int slot,
    required int playerCount,
    required bool landscape,
    bool corners = false,
  }) {
    if (playerCount <= 1) return full;
    if (playerCount == 2 && corners) {
      return slot <= 1 ? const ScreenRegion(0, 0, 0.5, 0.5) : const ScreenRegion(0.5, 0.5, 0.5, 0.5);
    }
    if (playerCount == 2) {
      final first = slot <= 1;
      return landscape
          ? ScreenRegion(first ? 0 : 0.5, 0, 0.5, 1)
          : ScreenRegion(0, first ? 0 : 0.5, 1, 0.5);
    }
    final i = (slot - 1).clamp(0, 3);
    return ScreenRegion((i % 2) * 0.5, (i ~/ 2) * 0.5, 0.5, 0.5);
  }
}

/// How the full host video is laid out on a guest's screen so that only the
/// guest's region is visible, as large as possible, without distortion.
class CropLayout {
  /// Where to draw the WHOLE host video (in the guest view's coordinates).
  /// Parts of it fall outside the view and are clipped away.
  final Rect videoRect;

  /// Where the guest's region ends up inside the view (letterboxed/centered).
  final Rect regionRect;

  const CropLayout(this.videoRect, this.regionRect);

  /// [view]: size of the guest's widget. [video]: host video size in pixels.
  factory CropLayout.compute({
    required Size view,
    required Size video,
    required ScreenRegion region,
  }) {
    final regionW = region.width * video.width;
    final regionH = region.height * video.height;
    final scale = math.min(view.width / regionW, view.height / regionH);
    final shownW = regionW * scale;
    final shownH = regionH * scale;
    final regionLeft = (view.width - shownW) / 2;
    final regionTop = (view.height - shownH) / 2;
    final fullW = video.width * scale;
    final fullH = video.height * scale;
    final videoRect = Rect.fromLTWH(
      regionLeft - region.left * fullW,
      regionTop - region.top * fullH,
      fullW,
      fullH,
    );
    return CropLayout(videoRect, Rect.fromLTWH(regionLeft, regionTop, shownW, shownH));
  }

  /// Guest touch (view coordinates) -> normalized host-screen coordinates.
  Offset toNormalized(Offset local) => Offset(
        (local.dx - videoRect.left) / videoRect.width,
        (local.dy - videoRect.top) / videoRect.height,
      );

  /// Normalized host-screen coordinates -> guest view coordinates.
  Offset fromNormalized(Offset n) => Offset(
        videoRect.left + n.dx * videoRect.width,
        videoRect.top + n.dy * videoRect.height,
      );
}
