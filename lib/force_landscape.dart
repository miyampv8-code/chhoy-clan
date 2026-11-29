import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

/// Keeps the game horizontal in a browser.
///
/// Browsers (especially iOS Safari and Chrome without fullscreen) ignore
/// SystemChrome.setPreferredOrientations, so a phone held upright would show
/// the game in portrait. When the page is taller than it is wide, this turns
/// the whole game 90 degrees so it still looks horizontal: the player just
/// turns the phone sideways to read it. Touches are rotated with it.
/// Does nothing on Android / iOS apps or on a wide window.
class ForceLandscape extends StatelessWidget {
  const ForceLandscape({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return child;
    final mq = MediaQuery.of(context);
    final size = mq.size;
    if (size.height <= size.width) return child; // already horizontal

    final p = mq.padding;
    final vi = mq.viewInsets;
    final vp = mq.viewPadding;
    EdgeInsets turn(EdgeInsets e) => EdgeInsets.fromLTRB(
      e.bottom, // screen bottom becomes the game's left
      e.left, // screen left becomes the game's top
      e.top, // screen top becomes the game's right
      e.right, // screen right becomes the game's bottom
    );

    return RotatedBox(
      quarterTurns: 1,
      child: MediaQuery(
        data: mq.copyWith(
          size: Size(size.height, size.width),
          padding: turn(p),
          viewInsets: turn(vi),
          viewPadding: turn(vp),
        ),
        child: child,
      ),
    );
  }
}
