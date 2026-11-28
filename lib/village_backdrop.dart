import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'ambience.dart';
import 'main.dart' show cell, gridSize;

// The scenery around the village (forest, mountains, river, lake, rocks).
// It is painted once into a Picture and replayed every frame, so it is cheap.
// Everything is drawn OUTSIDE the village grid (negative coordinates too).

/// How far (in pixels) the scenery reaches beyond each side of the grid.
const double backdropPad = 900;

class VillageBackdrop {
  /// x of the river centre at height [y] (so a ship can follow the river)
  static double riverX(double y) => _riverX(y);

  static ui.Picture? _picture;
  static final Float64List _skew = Float64List.fromList([
    1,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    1,
  ]);

  /// [time] is the game's 20 second animation loop (0..20). Everything
  /// animated here repeats evenly inside it, so the loop is seamless.
  static void paint(Canvas canvas, [double time = 0]) {
    canvas.drawPicture(_picture ??= _build()); // ground
    canvas.drawPicture(_mtnPic!); // mountains + foothills
    canvas.drawPicture(_restPic!); // terraces, river, lake, hills, plot
    final view = canvas.getLocalClipBounds().inflate(120);
    final t = time / 20 * 2 * pi; // one full turn = the 20 s loop

    _water(canvas, view, time / 20, t);
    if (view.overlaps(
      Rect.fromLTWH(_wfX - 90, _wfY - _wfDrop - 30, 180, 220),
    )) {
      _waterfall(canvas, _wfX, _wfY, time / 20);
    }

    // trees, bushes and flowers sway in the wind
    for (final it in _items) {
      if (!view.contains(it.pos)) continue;
      if (it.sway == 0) {
        canvas.drawPicture(it.pic);
        continue;
      }
      final wave = sin(t * 8 + it.phase) + 0.5 * sin(t * 3 + it.phase * 1.7);
      final gust = 0.65 + 0.35 * sin(t + it.pos.dx * 0.004); // wind rolls past
      _skew[4] = it.sway * wave * gust;
      canvas.save();
      canvas.translate(it.pos.dx, it.pos.dy);
      canvas.transform(_skew);
      canvas.translate(-it.pos.dx, -it.pos.dy);
      canvas.drawPicture(it.pic);
      canvas.restore();
    }
  }

  // ------------------------------------------------------------------------
  // ISOMETRIC VERSION (45 degrees, used by the raid battle screen)
  //
  // The flat ground (grass, river, lake, cliffs, the village fence) is turned
  // into the diamond view; mountains, trees, bushes, rocks and flowers are
  // moved to their diamond position but stay upright, so they look right.
  // [center] = where the middle of the village plot is on the screen and
  // [a] = the same zoom as the diamond map (see isoA in battle_sim.dart).
  // ------------------------------------------------------------------------
  static Offset _isoPoint(Offset p, Offset center, double a) {
    final x = p.dx - _g / 2, y = p.dy - _g / 2;
    return Offset(center.dx + (x - y) * a, center.dy + (x + y) * a * 0.5);
  }

  static void _isoTransform(Canvas canvas, Offset center, double a) {
    canvas.translate(center.dx, center.dy);
    canvas.transform(
      Float64List.fromList([
        a,
        a * 0.5,
        0,
        0,
        -a,
        a * 0.5,
        0,
        0,
        0,
        0,
        1,
        0,
        0,
        0,
        0,
        1,
      ]),
    );
    canvas.translate(-_g / 2, -_g / 2);
  }

  static List<_Item>? _isoItems; // the trees etc. sorted far to near

  static void _drawIsoItem(Canvas canvas, _Item it, Offset p, double t) {
    canvas.save();
    if (it.sway == 0) {
      canvas.translate(p.dx - it.pos.dx, p.dy - it.pos.dy);
    } else {
      final wave = sin(t * 8 + it.phase) + 0.5 * sin(t * 3 + it.phase * 1.7);
      final gust = 0.65 + 0.35 * sin(t + it.pos.dx * 0.004);
      _skew[4] = it.sway * wave * gust;
      canvas.translate(p.dx, p.dy);
      canvas.transform(_skew);
      canvas.translate(-it.pos.dx, -it.pos.dy);
    }
    canvas.drawPicture(it.pic);
    canvas.restore();
  }

  static void _isoItemsPass(
    Canvas canvas,
    double time,
    Offset center,
    double a,
    bool front,
  ) {
    final view = canvas.getLocalClipBounds().inflate(120);
    final t = time / 20 * 2 * pi;
    final list = _isoItems ??= (List<_Item>.of(_items)
      ..sort((p, q) => (p.pos.dx + p.pos.dy).compareTo(q.pos.dx + q.pos.dy)));
    for (final it in list) {
      // in front of the village (nearer to us than its middle) or behind it
      if ((it.pos.dx + it.pos.dy > _g) != front) continue;
      final p = _isoPoint(it.pos, center, a);
      if (!view.contains(p)) continue;
      _drawIsoItem(canvas, it, p, t);
    }
  }

  /// Everything that is BEHIND the village map. Paint the map after it.
  static void paintIsoBack(
    Canvas canvas,
    double time,
    Offset center,
    double a,
  ) {
    _picture ??= _build(); // makes sure all layers exist

    // 1. the flat ground, turned into the diamond view
    canvas.save();
    _isoTransform(canvas, center, a);
    canvas.drawPicture(_picture!);
    canvas.restore();

    // 2. mountains: upright, standing at their diamond position
    final view = canvas.getLocalClipBounds().inflate(400);
    for (final m in _mtns) {
      final base = _isoPoint(Offset(m[0], m[1]), center, a);
      if (!view.contains(base)) continue;
      canvas.save();
      canvas.translate(base.dx - m[0], base.dy - m[1]);
      _mountain(canvas, m[0], m[1], m[2], m[3]);
      canvas.restore();
    }

    // 3. terraces, river, lake, hills, the village fence + moving water
    canvas.save();
    _isoTransform(canvas, center, a);
    canvas.drawPicture(_restPic!);
    final flatView = canvas.getLocalClipBounds().inflate(120);
    _water(canvas, flatView, time / 20, time / 20 * 2 * pi);
    canvas.restore();

    // 3b. the waterfall: upright, at its diamond position
    final wf = _isoPoint(Offset(_wfX, _wfY), center, a);
    if (view.contains(wf)) {
      canvas.save();
      canvas.translate(wf.dx - _wfX, wf.dy - _wfY);
      _waterfall(canvas, _wfX, _wfY, time / 20);
      canvas.restore();
    }

    // 4. trees, bushes, rocks and flowers behind the village
    _isoItemsPass(canvas, time, center, a, false);
  }

  /// The trees etc. in FRONT of the village map (paint them after the map and
  /// the soldiers, so a tree can stand in front of the edge of the map).
  static void paintIsoFront(
    Canvas canvas,
    double time,
    Offset center,
    double a,
  ) {
    _picture ??= _build();
    _isoItemsPass(canvas, time, center, a, true);
  }

  /// Things that live in the air: drawn on top of the village.
  static void paintSky(Canvas canvas, double time) {
    final view = canvas.getLocalClipBounds().inflate(60);
    final u = time / 20;
    final t = u * 2 * pi;
    _clouds(canvas, view);
    _leaves(canvas, view, u, t);
    _butterflies(canvas, view, t);
    _birds(canvas, view, u, t);
    if (Ambience.isNight) _fireflies(canvas, view, t);
  }
}

double _hash(num a, num b) => _frac(sin(a * 12.9898 + b * 78.233) * 43758.5453);

// Seconds since the game started. Clouds and birds use this (not the 20 s
// loop) so they never repeat in an obvious pattern.
final Stopwatch _clock = Stopwatch()..start();
double get _now => _clock.elapsedMilliseconds / 1000.0;

// Soft cloud shadows drifting over the land. Every cloud has its own speed,
// and each time one drifts off the map it comes back as a NEW random cloud
// (different height, size and shape), so it never looks like a loop.
void _clouds(Canvas c, Rect view) {
  const count = 12;
  const left = -800.0;
  const span = _g + 1600; // far enough that the wrap happens off screen
  final now = _now;
  final p = Paint();
  for (var i = 0; i < count; i++) {
    final speed = 14 + _hash(i, 1) * 26; // px per second, each its own pace
    final travel = now * speed + _hash(i, 2) * span;
    final pass = (travel / span).floor();
    final x = left + travel % span;
    final h1 = _hash(i * 31 + 5, pass);
    final h2 = _hash(i * 17 + 9, pass);
    final h3 = _hash(i * 7 + 2, pass);
    final y = -450 + h1 * (_g + 900);
    final w = 180 + h2 * 260;
    final h = w * (0.38 + h3 * 0.2);
    if (!view.overlaps(
      Rect.fromCenter(center: Offset(x, y), width: w * 1.6, height: h * 2),
    )) {
      continue;
    }
    p.color = Color.fromRGBO(0, 0, 0, 0.045 + h3 * 0.02);
    // a cloud = 4 to 6 overlapping puffs
    final puffs = 4 + (h2 * 3).floor();
    for (var k = 0; k < puffs; k++) {
      final dx = (_hash(i + k * 3, pass + 11) - 0.5) * w * 0.9;
      final dy = (_hash(i + k * 5, pass + 23) - 0.5) * h * 0.7;
      final pw = w * (0.35 + _hash(i + k, pass + 41) * 0.3);
      c.drawOval(
        Rect.fromCenter(
          center: Offset(x + dx, y + dy),
          width: pw,
          height: pw * 0.62,
        ),
        p,
      );
    }
  }
}

// a few leaves and petals drifting down in the breeze
void _leaves(Canvas c, Rect view, double u, double t) {
  const tile = 420.0;
  const cols = [
    Color(0xFF9CCC65),
    Color(0xFFCDDC39),
    Color(0xFFFFB74D),
    Color(0xFFF8BBD0),
  ];
  final p = Paint();
  for (
    var gy = (view.top / tile).floor();
    gy <= (view.bottom / tile).ceil();
    gy++
  ) {
    for (
      var gx = (view.left / tile).floor();
      gx <= (view.right / tile).ceil();
      gx++
    ) {
      final h = _hash(gx, gy);
      final ph = (h + u) % 1.0;
      final x = gx * tile + _hash(gy, gx) * tile + sin(t * 3 + h * 6.28) * 24;
      final y = gy * tile + ph * tile;
      if (!view.contains(Offset(x, y))) continue;
      p.color = cols[(h * 40).floor() % cols.length].withAlpha(
        (sin(pi * ph) * 0.9 * 255).round(),
      );
      c.save();
      c.translate(x, y);
      c.rotate(t * 2 + h * 6);
      c.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 8, height: 3.6),
        p,
      );
      c.restore();
    }
  }
}

// butterflies fluttering over the grass
void _butterflies(Canvas c, Rect view, double t) {
  const cols = [
    Color(0xFFFF9800),
    Color(0xFFFFFFFF),
    Color(0xFFFFEB3B),
    Color(0xFFF48FB1),
    Color(0xFF64B5F6),
  ];
  final wing = Paint();
  final body = Paint()
    ..color = const Color(0xFF3E2723)
    ..strokeWidth = 1.6
    ..strokeCap = StrokeCap.round;
  for (var i = 0; i < 14; i++) {
    final cx = -300 + _frac(i * 0.618) * (_g + 600);
    final cy = -300 + _frac(i * 0.414 + 0.2) * (_g + 600);
    final a = 2 + i % 3, b = 3 + i % 3;
    final x = cx + sin(t * a + i) * 80;
    final y = cy + cos(t * b + i * 1.3) * 50 + sin(t * 9 + i) * 3;
    if (!view.contains(Offset(x, y))) continue;
    final flap = sin(t * 80 + i * 2).abs();
    wing.color = cols[i % cols.length];
    for (final side in [-1.0, 1.0]) {
      c.drawOval(
        Rect.fromCenter(
          center: Offset(x + side * (1.5 + 3 * flap), y - 1),
          width: 2 + 7 * flap,
          height: 8,
        ),
        wing,
      );
    }
    c.drawLine(Offset(x, y - 4), Offset(x, y + 4), body);
  }
}

// birds flying across the sky, with a faint shadow on the ground
void _birds(Canvas c, Rect view, double u, double t) {
  const w = _g + 2 * backdropPad;
  final wingP = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.2
    ..strokeCap = StrokeCap.round
    ..color = const Color(0xFF37474F);
  final shadow = Paint()..color = const Color(0x1F000000);
  final clock = _now / 20; // one crossing every 20 s, but never the same
  for (var i = 0; i < 12; i++) {
    final cyc = clock + _frac(i * 0.173);
    final pass = cyc.floor();
    final ph = cyc - pass;
    final dir = _hash(i, pass) > 0.5 ? 1.0 : -1.0;
    final x = dir > 0 ? -backdropPad + ph * w : _g + backdropPad - ph * w;
    final y = -300 + _hash(i + 50, pass) * (_g + 600) + sin(t * 3 + i) * 18;
    for (var k = 0; k < 2; k++) {
      final bx = x - dir * k * 22;
      final by = y + k * 12;
      if (!view.contains(Offset(bx, by))) continue;
      final f = sin(t * 50 + i + k * 1.7);
      final path = Path()
        ..moveTo(bx - 9, by - 5 * f)
        ..quadraticBezierTo(bx - 4.5, by - 1.5 * f - 3, bx, by)
        ..quadraticBezierTo(bx + 4.5, by - 1.5 * f - 3, bx + 9, by - 5 * f);
      c.drawPath(path, wingP);
      c.drawOval(
        Rect.fromCenter(center: Offset(bx + 12, by + 80), width: 14, height: 5),
        shadow,
      );
    }
  }
}

// fireflies glowing softly at night
void _fireflies(Canvas c, Rect view, double t) {
  final glow = Paint();
  for (var i = 0; i < 30; i++) {
    final cx = -300 + _frac(i * 0.7548) * (_g + 600);
    final cy = -300 + _frac(i * 0.5698 + 0.3) * (_g + 600);
    final x = cx + sin(t * (2 + i % 3) + i) * 45;
    final y = cy + cos(t * (3 + i % 2) + i * 1.7) * 32;
    if (!view.contains(Offset(x, y))) continue;
    final a = pow(max(0.0, sin(t * (4 + i % 3) + i * 2.1)), 2).toDouble();
    if (a < 0.03) continue;
    glow.color = Color.fromRGBO(255, 235, 59, a * 0.22);
    c.drawCircle(Offset(x, y), 8, glow);
    glow.color = Color.fromRGBO(255, 249, 196, a * 0.95);
    c.drawCircle(Offset(x, y), 2.2, glow);
  }
}

class _Obj {
  _Obj(this.y, this.draw, this.pos, this.sway);
  final double y;
  final void Function(Canvas) draw;
  final Offset pos;
  final double sway; // 0 = does not move
}

class _Item {
  _Item(this.pos, this.pic, this.sway, this.phase);
  final Offset pos;
  final ui.Picture pic;
  final double sway;
  final double phase;
}

List<_Item> _items = [];

const Offset _lakeC = Offset(_g + 330, _g + 300);

double _frac(double v) => v - v.floorToDouble();

// Flowing river streaks, twinkling sparkles and rings on the lake.
void _water(Canvas c, Rect view, double u, double t) {
  const spacing = 46.0;
  const top = -backdropPad;
  const len = _g + 2 * backdropPad;
  final count = (len / spacing).floor();
  final loopLen = count * spacing;
  final shift = u * spacing * 12; // 12 streaks pass in each 20 s loop
  final streak = Paint()
    ..strokeWidth = 2.4
    ..strokeCap = StrokeCap.round;
  for (var i = 0; i < count; i++) {
    final y = top + (i * spacing + shift) % loopLen;
    if (y < view.top || y > view.bottom) continue;
    if (y < _wfY + 20) continue; // the river starts at the waterfall
    final x = _riverX(y) + (_frac(i * 0.618) - 0.5) * 58;
    final a = 0.35 + 0.35 * sin(t * 4 + i * 1.7);
    streak.color = Color.fromRGBO(255, 255, 255, a.clamp(0.1, 0.8).toDouble());
    final l = 8 + _frac(i * 0.37) * 10;
    c.drawLine(Offset(x - l, y), Offset(x + l, y + 4), streak);
  }
  final spark = Paint();
  for (var i = 0; i < count * 2; i++) {
    final y = top + _frac(i * 0.7548) * len;
    if (y < view.top || y > view.bottom) continue;
    if (y < _wfY + 20) continue;
    final x = _riverX(y) + (_frac(i * 0.5698) - 0.5) * 70;
    final a = pow(max(0.0, sin(t * 6 + i * 2.3)), 3).toDouble();
    if (a < 0.05) continue;
    spark.color = Color.fromRGBO(255, 255, 255, a * 0.9);
    c.drawCircle(Offset(x, y), 1.6 + a, spark);
  }
  // fish leaping out of the river
  final fish = Paint()..color = const Color(0xFFCFD8DC);
  final splash = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6;
  for (var i = 0; i < 5; i++) {
    final py = -150 + i * 480.0 + _frac(i * 0.37) * 120;
    if (py < view.top - 40 || py > view.bottom + 40) continue;
    final px = _riverX(py) + (i.isEven ? -16 : 18);
    final ph = (u * 2 + i * 0.23) % 1.0;
    if (ph < 0.10) {
      final s = ph / 0.10;
      final fx = px + (s - 0.5) * 46;
      final fy = py - 26 * sin(pi * s);
      c.save();
      c.translate(fx, fy);
      c.rotate((s - 0.5) * 2.2);
      c.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 15, height: 6),
        fish,
      );
      c.drawPath(
        Path()
          ..moveTo(-6, 0)
          ..lineTo(-12, -4)
          ..lineTo(-12, 4)
          ..close(),
        fish,
      );
      c.restore();
    }
    if (ph > 0.07 && ph < 0.35) {
      final k = (ph - 0.07) / 0.28;
      splash.color = Color.fromRGBO(255, 255, 255, (1 - k) * 0.6);
      c.drawOval(
        Rect.fromCenter(
          center: Offset(px + 23, py),
          width: 10 + k * 40,
          height: (10 + k * 40) * 0.45,
        ),
        splash,
      );
    }
  }
  // lake: expanding rings and sparkles
  if (view.overlaps(Rect.fromCenter(center: _lakeC, width: 470, height: 310))) {
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    for (var i = 0; i < 4; i++) {
      final ph = (u * 2 + i / 4) % 1.0;
      final o = Offset(sin(i * 2.1) * 120, cos(i * 3.3) * 60);
      ring.color = Color.fromRGBO(255, 255, 255, (1 - ph) * 0.55);
      c.drawOval(
        Rect.fromCenter(
          center: _lakeC + o,
          width: 16 + ph * 90,
          height: (16 + ph * 90) * 0.55,
        ),
        ring,
      );
    }
    for (var i = 0; i < 14; i++) {
      final o = Offset(
        (_frac(i * 0.6180) - 0.5) * 340,
        (_frac(i * 0.4142) - 0.5) * 190,
      );
      final a = pow(max(0.0, sin(t * 5 + i * 1.9)), 3).toDouble();
      if (a < 0.05) continue;
      spark.color = Color.fromRGBO(255, 255, 255, a * 0.85);
      c.drawCircle(_lakeC + o, 1.6 + a, spark);
    }
  }
}

const double _g = gridSize * cell;

// how wide the river is at height y (half width): it breathes in and out
double _riverHW(double y) => 50 + 9 * sin(y / 130) + 6 * sin(y / 47 + 1.3);

// rough, uneven bank edge (a few px in and out)
double _bankNoise(double y, int side) =>
    3.5 * sin(y / 23 + side * 2.1) + 2.5 * sin(y / 11 + side * 0.7);

// here and there the sand spreads out into a little beach (0..12 px)
double _sandBar(double y, int side) {
  final v = sin(y / 85 + side * 1.9);
  return v > 0 ? v * 12 : 0;
}

// the outline of one river layer: [out] px outwards, or [inFrac] of the
// width inwards; the rough edge and the sand bars fade with [noiseK], [barK]
Path _riverShape(
  double y0,
  double y1,
  double out,
  double inFrac,
  double barK,
  double noiseK,
) {
  double edge(double y, int side) {
    final hw = _riverHW(y);
    final e =
        out +
        _sandBar(y, side) * barK +
        _bankNoise(y, side) * noiseK -
        inFrac * hw;
    return max(2.0, hw + e);
  }

  final p = Path();
  p.moveTo(_riverX(y0) - edge(y0, -1), y0);
  for (var y = y0 + 8; y <= y1; y += 8) {
    p.lineTo(_riverX(y) - edge(y, -1), y);
  }
  for (var y = y1; y >= y0; y -= 8) {
    p.lineTo(_riverX(y) + edge(y, 1), y);
  }
  p.close();
  return p;
}

// the river runs down the left side of the village
double _riverX(double y) => -300 + 70 * sin(y / 210) + 30 * sin(y / 90);

// The river is born at the foot of a mountain: a waterfall falls down the
// rock into a small pool and the river flows on from there.
const double _wfY = -backdropPad + 400; // foot of the waterfall (the pool)
double get _wfX => _riverX(_wfY);
const double _wfCliffH = 260; // height of the mountain behind the waterfall
const double _wfCliffW = 130;
const double _wfDrop = 156; // how far the water falls

// The waterfall: water pours over a ledge, runs down the rock, splashes into
// the pool. [u] = 0..1 over the 20 s loop (all the motion repeats evenly).
void _waterfall(Canvas c, double x, double baseY, double u) {
  final topY = baseY - _wfDrop;
  // dark wet rock around the water + the ledge it pours from
  c.drawPath(
    Path()
      ..moveTo(x - 20, topY)
      ..lineTo(x + 20, topY)
      ..lineTo(x + 40, baseY)
      ..lineTo(x - 40, baseY)
      ..close(),
    Paint()..color = const Color(0x55263238),
  );
  c.drawOval(
    Rect.fromCenter(center: Offset(x, topY), width: 46, height: 10),
    Paint()..color = const Color(0xFF455A64),
  );
  // the falling water (a ribbon that gets wider toward the bottom)
  final ribbon = Path()
    ..moveTo(x - 13, topY)
    ..lineTo(x + 13, topY)
    ..lineTo(x + 25, baseY)
    ..lineTo(x - 25, baseY)
    ..close();
  c.drawPath(
    ribbon,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(x, topY),
        Offset(x, baseY),
        const [Color(0xFFE1F5FE), Color(0xFF81D4FA), Color(0xFF4FC3F7)],
        const [0.0, 0.5, 1.0],
      ),
  );
  // streaks of white water racing down
  final streak = Paint()
    ..strokeWidth = 2.4
    ..strokeCap = StrokeCap.round;
  for (var k = 0; k < 9; k++) {
    final ph = _frac(u * 6 + k / 9 + _frac(k * 0.37) * 0.1);
    final y = topY + ph * _wfDrop;
    final hw = 13 + 12 * ph;
    final xk = x + (_frac(k * 0.618) - 0.5) * 2 * hw * 0.8;
    final y2 = min(baseY, y + 16 + 10 * ph);
    streak.color = Color.fromRGBO(255, 255, 255, 0.35 + 0.45 * ph);
    c.drawLine(Offset(xk, y), Offset(xk, y2), streak);
  }
  // bright edges
  final edge = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..color = const Color(0x66FFFFFF);
  c.drawLine(Offset(x - 13, topY), Offset(x - 25, baseY), edge);
  c.drawLine(Offset(x + 13, topY), Offset(x + 25, baseY), edge);

  // splash: foam on the pool, rings going outward and a bit of mist
  c.drawOval(
    Rect.fromCenter(center: Offset(x, baseY + 4), width: 84, height: 22),
    Paint()..color = const Color(0x55FFFFFF),
  );
  final ring = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6;
  for (var i = 0; i < 3; i++) {
    final p = _frac(u * 4 + i / 3);
    ring.color = Color.fromRGBO(255, 255, 255, (1 - p) * 0.6);
    c.drawOval(
      Rect.fromCenter(
        center: Offset(x, baseY + 6),
        width: 50 + p * 70,
        height: 12 + p * 18,
      ),
      ring,
    );
  }
  final mist = Paint();
  for (var i = 0; i < 6; i++) {
    final p = _frac(u * 3 + i / 6);
    final mx = x + (_frac(i * 0.43) - 0.5) * 50;
    mist.color = Color.fromRGBO(255, 255, 255, 0.28 * sin(pi * p));
    c.drawCircle(Offset(mx, baseY - 4 - p * 30), 8 + p * 12, mist);
  }
}

// wavy edge of a raised terrace (the ground rises toward the mountains)
double _edgeY(double base, double x) =>
    base + 16 * sin(x / 140) + 9 * sin(x / 53 + 1);

const List<double> _terraces = [-330, -190];

// A raised terrace: lighter grass on top, a rocky cliff face, a shadow below.
void _terrace(Canvas c, Rect world, double base, Random r) {
  const faceH = 34.0;
  final xs = <double>[];
  for (var x = world.left; x <= world.right + 12; x += 12) {
    xs.add(x);
  }
  // grass on top of the terrace (lighter = higher)
  final top = Path()..moveTo(world.left, base - 160);
  for (final x in xs) {
    top.lineTo(x, base - 160);
  }
  for (final x in xs.reversed) {
    top.lineTo(x, _edgeY(base, x));
  }
  top.close();
  c.drawPath(top, Paint()..color = const Color(0x2EE6F5C8));

  // shadow on the ground below the cliff
  final shadow = Path()..moveTo(xs.first, _edgeY(base, xs.first) + faceH);
  for (final x in xs) {
    shadow.lineTo(x, _edgeY(base, x) + faceH);
  }
  for (final x in xs.reversed) {
    shadow.lineTo(x, _edgeY(base, x) + faceH + 26);
  }
  shadow.close();
  c.drawPath(
    shadow,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, base + faceH),
        Offset(0, base + faceH + 26),
        const [Color(0x66000000), Color(0x00000000)],
      ),
  );

  // the cliff face
  final face = Path()..moveTo(xs.first, _edgeY(base, xs.first));
  for (final x in xs) {
    face.lineTo(x, _edgeY(base, x));
  }
  for (final x in xs.reversed) {
    face.lineTo(x, _edgeY(base, x) + faceH);
  }
  face.close();
  c.drawPath(
    face,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, base - 30),
        Offset(0, base + faceH + 30),
        const [Color(0xFFA1887F), Color(0xFF6D4C41), Color(0xFF4E342E)],
        const [0.0, 0.55, 1.0],
      ),
  );
  // rock layers and cracks
  final layer = Paint()
    ..color = const Color(0x33000000)
    ..strokeWidth = 1.2
    ..style = PaintingStyle.stroke;
  for (final k in [0.34, 0.68]) {
    final path = Path()..moveTo(xs.first, _edgeY(base, xs.first) + faceH * k);
    for (final x in xs) {
      path.lineTo(x, _edgeY(base, x) + faceH * k);
    }
    c.drawPath(path, layer);
  }
  for (var x = world.left + 10; x < world.right; x += 20 + r.nextInt(40)) {
    final y = _edgeY(base, x);
    c.drawLine(
      Offset(x, y + 3),
      Offset(
        x + r.nextDouble() * 4 - 2,
        y + faceH * (0.4 + r.nextDouble() * 0.5),
      ),
      Paint()
        ..color = const Color(0x2A000000)
        ..strokeWidth = 1.4,
    );
  }
  // bright grass lip on the edge
  final lip = Path()..moveTo(xs.first, _edgeY(base, xs.first));
  for (final x in xs) {
    lip.lineTo(x, _edgeY(base, x));
  }
  c.drawPath(
    lip,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFF9CCC65),
  );
}

// Rolling hills at the bottom: round domes lit from the top left.
void _hills(Canvas c, Rect world, Random r) {
  for (final row in [0, 1]) {
    for (
      var x = world.left - 120;
      x < world.right + 120;
      x += 170 + r.nextDouble() * 60
    ) {
      final cy = _g + 560 + row * 190 + r.nextDouble() * 40;
      final rx = 150 + r.nextDouble() * 90;
      final ry = 70 + r.nextDouble() * 50 + row * 12;
      final rect = Rect.fromCenter(
        center: Offset(x, cy),
        width: rx * 2,
        height: ry * 2,
      );
      c.drawOval(
        rect.translate(0, ry * 0.45).deflate(4),
        Paint()..color = const Color(0x33000000),
      );
      c.drawOval(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            rect.topLeft,
            rect.bottomRight,
            row == 0
                ? const [Color(0xFF9CCC65), Color(0xFF558B2F)]
                : const [Color(0xFF7CB342), Color(0xFF33691E)],
          ),
      );
      c.drawOval(
        Rect.fromCenter(
          center: Offset(x - rx * 0.3, cy - ry * 0.4),
          width: rx * 0.7,
          height: ry * 0.4,
        ),
        Paint()..color = const Color(0x33FFFFFF),
      );
    }
  }
}

// The scenery is recorded in three layers (ground / mountains / the rest) that
// together look exactly like one picture. The isometric view needs them apart.
ui.Picture? _mtnPic, _restPic;
List<List<double>> _mtns = []; // [x, baseY, height, halfWidth] of each mountain

void _mountain(Canvas c, double x, double baseY, double h, double w) {
  final peak = Offset(x, baseY - h);
  final body = Path()
    ..moveTo(x - w, baseY)
    ..lineTo(peak.dx, peak.dy)
    ..lineTo(x + w, baseY)
    ..close();
  c.drawPath(
    body,
    Paint()
      ..shader = ui.Gradient.linear(peak, Offset(x, baseY), const [
        Color(0xFF90A4AE),
        Color(0xFF546E7A),
      ]),
  );
  c.drawPath(
    Path()
      ..moveTo(peak.dx, peak.dy)
      ..lineTo(x + w * 0.35, peak.dy + h * 0.38)
      ..lineTo(x + w, baseY)
      ..lineTo(x + w * 0.2, baseY)
      ..close(),
    Paint()..color = const Color(0x33263238),
  );
  c.drawPath(
    Path()
      ..moveTo(peak.dx, peak.dy)
      ..lineTo(x - w * 0.22, peak.dy + h * 0.28)
      ..lineTo(x - w * 0.06, peak.dy + h * 0.24)
      ..lineTo(x + w * 0.06, peak.dy + h * 0.3)
      ..lineTo(x + w * 0.2, peak.dy + h * 0.27)
      ..close(),
    Paint()..color = const Color(0xFFF5F5F5),
  );
}

ui.Picture _build() {
  final rec = ui.PictureRecorder();
  final recMtn = ui.PictureRecorder();
  final recRest = ui.PictureRecorder();
  var c = Canvas(rec);
  _mtns = [];
  _isoItemsReset();
  final r = Random(11);
  final world = Rect.fromLTRB(
    -backdropPad,
    -backdropPad,
    _g + backdropPad,
    _g + backdropPad,
  );

  // ---- ground: deep green that gets darker far away, with soft patches
  c.drawRect(
    world,
    Paint()
      ..shader = ui.Gradient.radial(
        const Offset(_g / 2, _g / 2),
        backdropPad + _g * 0.7,
        const [Color(0xFF7DB247), Color(0xFF4C8A32), Color(0xFF2F6B2A)],
        const [0.0, 0.55, 1.0],
      ),
  );
  for (var i = 0; i < 320; i++) {
    final p = Offset(
      world.left + r.nextDouble() * world.width,
      world.top + r.nextDouble() * world.height,
    );
    final light = r.nextBool();
    c.drawOval(
      Rect.fromCenter(
        center: p,
        width: 60 + r.nextDouble() * 140,
        height: 30 + r.nextDouble() * 70,
      ),
      Paint()
        ..color = light ? const Color(0x1AC5E1A5) : const Color(0x1A1B5E20),
    );
  }

  // ---- mountains along the far top edge
  c = Canvas(recMtn);
  for (var x = world.left - 40; x < world.right + 40; x += 85) {
    final h = 150 + r.nextDouble() * 170;
    final w = 120 + r.nextDouble() * 70;
    final baseY = world.top + 330 + r.nextDouble() * 40;
    _mtns.add([x, baseY, h, w]);
    _mountain(c, x, baseY, h, w);
  }
  // foothills: green rolling band in front of the mountains
  c.drawRect(
    Rect.fromLTRB(world.left, world.top + 340, world.right, world.top + 420),
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, world.top + 340),
        Offset(0, world.top + 420),
        const [Color(0x00304F2A), Color(0xFF2F6B2A)],
      ),
  );
  // the big mountain the waterfall comes from (the river starts at its foot)
  _mtns.add([_wfX, _wfY, _wfCliffH, _wfCliffW]);
  _mountain(c, _wfX, _wfY, _wfCliffH, _wfCliffW);

  // ---- everything else on the ground (terraces, river, lake, hills, plot)
  _mtnPic = recMtn.endRecording();
  c = Canvas(recRest);

  // ---- stepped terraces: the ground rises toward the mountains
  for (final base in _terraces) {
    _terrace(c, world, base, r);
  }

  // ---- river (left side): the width changes, the banks are rough, there
  // are sand bars, mud and pebbles, and the water fades shallow -> deep
  const riverLayers = <(double, double, double, double, Color, double)>[
    // (out px, inwards fraction of width, sand-bar k, rough-edge k, colour, blur)
    (40.0, 0.0, 0.6, 1.0, Color(0x2E1B3A12), 14.0), // shadow on the grass
    (25.0, 0.0, 1.0, 1.0, Color(0xFF7A6840), 0.0), // muddy earth bank
    (16.0, 0.0, 1.0, 1.0, Color(0xFFDCC893), 0.0), // dry sand
    (8.0, 0.0, 0.5, 1.0, Color(0xFFBDA76E), 0.0), // wet sand
    (2.0, 0.0, 0.0, 1.0, Color(0xFFF1FBFD), 0.0), // foam on the edge
    (0.0, 0.04, 0.0, 0.8, Color(0xFF9ADFF0), 0.0), // very shallow
    (0.0, 0.12, 0.0, 0.6, Color(0xFF72CBEC), 0.0),
    (0.0, 0.24, 0.0, 0.4, Color(0xFF4DB1E4), 0.0),
    (0.0, 0.38, 0.0, 0.3, Color(0xFF3799D9), 0.0),
    (0.0, 0.52, 0.0, 0.2, Color(0xFF2D86CA), 0.0),
    (0.0, 0.66, 0.0, 0.1, Color(0xFF2873B6), 0.0), // the deep middle
    (0.0, 0.88, 0.0, 0.0, Color(0x3D9BD9F5), 0.0), // light on the water
  ];
  for (final l in riverLayers) {
    c.drawPath(
      _riverShape(_wfY, world.bottom, l.$1, l.$2, l.$3, l.$4),
      Paint()
        ..color = l.$5
        ..maskFilter = l.$6 > 0
            ? MaskFilter.blur(BlurStyle.normal, l.$6)
            : null,
    );
  }
  // pebbles, dry earth and grass tufts hanging over the banks
  for (var y = _wfY + 30; y < world.bottom - 20; y += 9) {
    for (final side in const [-1, 1]) {
      final cx = _riverX(y);
      final hw = _riverHW(y);
      final bar = _sandBar(y, side);
      final roll = r.nextDouble();
      if (roll < 0.34) {
        final d = hw + 4 + bar * 0.8 + r.nextDouble() * 12;
        final col = const [
          Color(0xFF9E9E9E),
          Color(0xFFBCAAA4),
          Color(0xFF8D6E63),
          Color(0xFFCFD8DC),
        ][r.nextInt(4)];
        final ps = 1.4 + r.nextDouble() * 2.2;
        c.drawOval(
          Rect.fromCenter(
            center: Offset(cx + side * d, y),
            width: ps * 2,
            height: ps * 1.4,
          ),
          Paint()..color = col,
        );
      } else if (roll < 0.52) {
        final d = hw + 26 + bar + r.nextDouble() * 8;
        final tp = Offset(cx + side * d, y);
        final g = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xDD33691E);
        for (var j = -1; j <= 1; j++) {
          c.drawLine(tp, tp + Offset(j * 2.2, -5 + j.abs() * 1.5), g);
        }
      }
    }
  }
  for (var y = world.top + 40; y < world.bottom; y += 55) {
    r.nextDouble(); // (shine now animated in _water)
  }
  // the pool under the waterfall (the river flows out of it)
  _pond(c, Offset(_wfX, _wfY + 6), 176, 104);

  // ---- lake bottom right
  const lake = Offset(_g + 330, _g + 300);
  _pond(c, lake, 490, 330);
  for (var i = 0; i < 6; i++) {
    r.nextDouble();
    r.nextDouble(); // (shine now animated in _water)
  }
  // water lilies floating on the lake and near the river banks
  for (var i = 0; i < 16; i++) {
    final a2 = r.nextDouble() * 2 * pi;
    final d = 0.35 + r.nextDouble() * 0.45;
    _lily(
      c,
      lake + Offset(cos(a2) * 215 * d, sin(a2) * 140 * d),
      5 + r.nextDouble() * 4,
      r.nextDouble() < 0.4,
    );
  }
  for (var i = 0; i < 26; i++) {
    final y = _wfY + 80 + r.nextDouble() * (world.bottom - _wfY - 160);
    final side = i.isEven ? -1 : 1;
    _lily(
      c,
      Offset(
        _riverX(y) + side * (_riverHW(y) * (0.3 + r.nextDouble() * 0.25)),
        y,
      ),
      4 + r.nextDouble() * 3,
      r.nextDouble() < 0.35,
    );
  }

  // ---- rolling hills along the bottom
  _hills(c, world, r);

  // ---- the village plot: shadow + dirt border + fence posts
  final plot = const Rect.fromLTWH(0, 0, _g, _g);
  c.drawRRect(
    RRect.fromRectAndRadius(plot.inflate(10), const Radius.circular(18)),
    Paint()
      ..color = const Color(0x55000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
  );
  c.drawRRect(
    RRect.fromRectAndRadius(plot.inflate(9), const Radius.circular(14)),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 18
      ..color = const Color(0xFFA1887F),
  );
  c.drawRRect(
    RRect.fromRectAndRadius(plot.inflate(9), const Radius.circular(14)),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..color = const Color(0xFFBCAAA4),
  );
  final post = Paint()..color = const Color(0xFF5D4037);
  for (var i = 0; i <= gridSize; i += 2) {
    final d = i * cell;
    for (final o in [
      Offset(d, -15),
      Offset(d, _g + 7),
      Offset(-15, d),
      Offset(_g + 7, d),
    ]) {
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(o.dx - 3.5, o.dy - 3.5, 8, 8),
          const Radius.circular(2),
        ),
        post,
      );
    }
  }

  // ---- trees, bushes, rocks, flowers (sorted by y so they overlap right)
  bool blocked(Offset p, double margin) {
    if (p.dx > -margin - 22 &&
        p.dx < _g + margin + 22 &&
        p.dy > -margin - 22 &&
        p.dy < _g + margin + 22) {
      return true; // village plot
    }
    if ((p.dx - _riverX(p.dy)).abs() < _riverHW(p.dy) + 50)
      return true; // river
    if (((p.dx - lake.dx) / 260).abs() * ((p.dx - lake.dx) / 260).abs() +
            ((p.dy - lake.dy) / 190).abs() * ((p.dy - lake.dy) / 190).abs() <
        1) {
      return true; // lake
    }
    if (p.dy < world.top + 420) return true; // mountains
    for (final base in _terraces) {
      if ((p.dy - _edgeY(base, p.dx)).abs() < 44) return true; // cliff
    }
    return false;
  }

  final objs = <_Obj>[];
  // dark, middle, light
  const greens = [
    [Color(0xFF1B5E20), Color(0xFF2E7D32), Color(0xFF66BB6A)],
    [Color(0xFF256D2A), Color(0xFF388E3C), Color(0xFF7CCB7F)],
    [Color(0xFF33691E), Color(0xFF558B2F), Color(0xFF9CCC65)],
    [Color(0xFF2E7D32), Color(0xFF43A047), Color(0xFFA5D6A7)],
  ];
  const autumn = [Color(0xFFBF360C), Color(0xFFEF6C00), Color(0xFFFFB300)];
  const blossom = [Color(0xFFC2185B), Color(0xFFF06292), Color(0xFFF8BBD0)];

  // grass tufts and little weeds scattered over the meadow (fine detail you
  // see when you zoom in)
  final tuft = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5
    ..strokeCap = StrokeCap.round;
  var tn = 0;
  for (var i = 0; i < 6000 && tn < 2200; i++) {
    final p = Offset(
      -700 + r.nextDouble() * (_g + 1400),
      -700 + r.nextDouble() * (_g + 1400),
    );
    if (blocked(p, 6)) continue;
    tn++;
    final h = 4 + r.nextDouble() * 6;
    final k = r.nextInt(3);
    tuft.color = k == 0
        ? const Color(0xCC9CCC65)
        : k == 1
        ? const Color(0xCC33691E)
        : const Color(0xCC689F38);
    for (var j = -1; j <= 1; j++) {
      c.drawLine(p, p + Offset(j * 2.4, -h + j.abs() * 1.6), tuft);
    }
  }
  // big soft patches of light and shade on the grass
  for (var i = 0; i < 60; i++) {
    final p = Offset(
      -800 + r.nextDouble() * (_g + 1600),
      -500 + r.nextDouble() * (_g + 1300),
    );
    if (blocked(p, -20)) continue;
    c.drawOval(
      Rect.fromCenter(
        center: p,
        width: 160 + r.nextDouble() * 260,
        height: 80 + r.nextDouble() * 140,
      ),
      Paint()
        ..color = r.nextBool()
            ? const Color(0x14E6F4B8)
            : const Color(0x141B5E20)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24),
    );
  }

  var tries = 0;
  while (objs.length < 600 && tries < 4000) {
    tries++;
    final p = Offset(
      world.left + 20 + r.nextDouble() * (world.width - 40),
      world.top + 20 + r.nextDouble() * (world.height - 40),
    );
    if (blocked(p, 38)) continue;
    final s = 9 + r.nextDouble() * 9;
    var pal = greens[r.nextInt(greens.length)];
    if (r.nextDouble() < 0.72) {
      final pine = r.nextDouble() < 0.4;
      if (!pine) {
        final q = r.nextDouble();
        if (q < 0.07) {
          pal = autumn; // a few autumn trees
        } else if (q < 0.12) {
          pal = blossom; // and some blossom trees
        }
      }
      objs.add(
        _Obj(p.dy, (cv) => _tree(cv, p, s, pal, pine), p, pine ? 0.045 : 0.07),
      );
    } else {
      objs.add(_Obj(p.dy, (cv) => _bush(cv, p, s * 0.8, pal), p, 0.035));
    }
  }
  // reeds, cattails and stones along the river banks
  for (var y = _wfY + 60; y < world.bottom - 60; y += 46 + r.nextInt(50)) {
    final side = r.nextBool() ? -1 : 1;
    final bp = Offset(
      _riverX(y) + side * (_riverHW(y) + 18 + r.nextDouble() * 14),
      y,
    );
    final sz = 6 + r.nextDouble() * 6;
    if (r.nextDouble() < 0.55) {
      objs.add(_Obj(bp.dy, (cv) => _reeds(cv, bp, sz), bp, 0.12));
    } else {
      objs.add(_Obj(bp.dy, (cv) => _rock(cv, bp, sz), bp, 0));
      final bp2 = bp + Offset(side * 12.0, 5);
      final sz2 = sz * 0.6;
      objs.add(_Obj(bp2.dy, (cv) => _rock(cv, bp2, sz2), bp2, 0));
    }
  }
  // flower meadows: small groups of the same colour
  for (var g = 0; g < 26; g++) {
    final centre = Offset(
      -420 + r.nextDouble() * (_g + 840),
      -420 + r.nextDouble() * (_g + 840),
    );
    if (blocked(centre, 24)) continue;
    final col = const [
      Color(0xFFFFEB3B),
      Color(0xFFFFFFFF),
      Color(0xFFFF80AB),
      Color(0xFFCE93D8),
      Color(0xFF81D4FA),
    ][r.nextInt(5)];
    for (var k = 0; k < 7; k++) {
      final fp =
          centre +
          Offset((r.nextDouble() - 0.5) * 60, (r.nextDouble() - 0.5) * 34);
      if (blocked(fp, 20)) continue;
      objs.add(_Obj(fp.dy, (cv) => _flowers(cv, fp, col), fp, 0.18));
    }
  }
  // rocks and flowers close to the village
  tries = 0;
  var extra = 0;
  while (extra < 200 && tries < 3000) {
    tries++;
    final p = Offset(
      -330 + r.nextDouble() * (_g + 660),
      -330 + r.nextDouble() * (_g + 660),
    );
    if (blocked(p, 20)) continue;
    extra++;
    if (r.nextDouble() < 0.35) {
      final s = 6 + r.nextDouble() * 9;
      objs.add(_Obj(p.dy, (cv) => _rock(cv, p, s), p, 0));
    } else {
      final col = const [
        Color(0xFFFFEB3B),
        Color(0xFFFFFFFF),
        Color(0xFFFF80AB),
        Color(0xFFCE93D8),
      ][r.nextInt(4)];
      objs.add(_Obj(p.dy, (cv) => _flowers(cv, p, col), p, 0.18));
    }
  }
  objs.sort((a, b) => a.y.compareTo(b.y));
  _items = [];
  var n = 0;
  for (final o in objs) {
    final pr = ui.PictureRecorder();
    o.draw(Canvas(pr));
    _items.add(_Item(o.pos, pr.endRecording(), o.sway, (n++) * 0.917));
  }
  _restPic = recRest.endRecording();
  return rec.endRecording();
}

void _isoItemsReset() => VillageBackdrop._isoItems = null;

// one thick line of the river / one ring of a pond
void _band(Canvas c, Path path, double w, Color col, [double blur = 0]) {
  final p = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeJoin = StrokeJoin.round
    ..color = col;
  if (blur > 0) p.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
  c.drawPath(path, p);
}

// a pool / lake: sand, foam, then shallow -> deep water
void _pond(Canvas c, Offset m, double w, double h) {
  c.drawOval(
    Rect.fromCenter(
      center: m + const Offset(0, 4),
      width: w + 34,
      height: h + 30,
    ),
    Paint()
      ..color = const Color(0x331B5E20)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
  );
  const rings = <(double, Color)>[
    (1.0, Color(0xFFEADCAB)),
    (0.94, Color(0xFFCDB985)),
    (0.9, Color(0xFFEAF7FB)),
    (0.87, Color(0xFF93D8EE)),
    (0.78, Color(0xFF66C2E8)),
    (0.66, Color(0xFF45ABE0)),
    (0.52, Color(0xFF3295D6)),
    (0.38, Color(0xFF2B82C6)),
    (0.24, Color(0xFF2972B4)),
  ];
  for (final r in rings) {
    c.drawOval(
      Rect.fromCenter(center: m, width: w * r.$1, height: h * r.$1),
      Paint()..color = r.$2,
    );
  }
}

// a floating water lily (a green pad, sometimes with a flower)
void _lily(Canvas c, Offset p, double s, bool flower) {
  final pad = Rect.fromCenter(center: p, width: s * 2.6, height: s * 1.5);
  c.drawOval(
    pad.shift(const Offset(0, 1.5)),
    Paint()..color = const Color(0x40000000),
  );
  c.drawOval(pad, Paint()..color = const Color(0xFF2E7D32));
  c.drawOval(
    pad.deflate(s * 0.25).shift(Offset(-s * 0.1, -s * 0.1)),
    Paint()..color = const Color(0xFF66BB6A),
  );
  c.drawLine(
    p,
    p + Offset(s * 1.2, -s * 0.2),
    Paint()
      ..color = const Color(0xFF2972B4)
      ..strokeWidth = 1.2,
  );
  if (flower) {
    for (var i = 0; i < 5; i++) {
      final a = i / 5 * 2 * pi;
      c.drawCircle(
        p + Offset(cos(a) * s * 0.45, sin(a) * s * 0.28 - s * 0.15),
        s * 0.32,
        Paint()..color = const Color(0xFFF8BBD0),
      );
    }
    c.drawCircle(
      p + Offset(0, -s * 0.15),
      s * 0.22,
      Paint()..color = const Color(0xFFFFEB3B),
    );
  }
}

void _tree(Canvas c, Offset p, double s, List<Color> pal, bool pine) {
  final dark = pal[0];
  final mid = pal[1];
  final light = pal.length > 2
      ? pal[2]
      : Color.lerp(pal[1], const Color(0xFFFFFFFF), 0.28)!;
  // soft shadow on the ground (the sun is top left)
  c.drawOval(
    Rect.fromCenter(
      center: p + Offset(s * 0.55, s * 0.12),
      width: s * 2.9,
      height: s * 0.95,
    ),
    Paint()
      ..color = const Color(0x47000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
  );
  // trunk: lit left side, shaded right side, little roots
  final trunk = Path()
    ..moveTo(p.dx - s * 0.3, p.dy + s * 0.06)
    ..lineTo(p.dx - s * 0.14, p.dy - s * 0.95)
    ..lineTo(p.dx + s * 0.14, p.dy - s * 0.95)
    ..lineTo(p.dx + s * 0.3, p.dy + s * 0.06)
    ..close();
  c.drawPath(trunk, Paint()..color = const Color(0xFF7B5644));
  c.drawPath(
    Path()
      ..moveTo(p.dx + s * 0.04, p.dy + s * 0.06)
      ..lineTo(p.dx + s * 0.04, p.dy - s * 0.95)
      ..lineTo(p.dx + s * 0.14, p.dy - s * 0.95)
      ..lineTo(p.dx + s * 0.3, p.dy + s * 0.06)
      ..close(),
    Paint()..color = const Color(0xFF4E342E),
  );
  if (pine) {
    // four layers of needles: lit on the left, shaded on the right
    for (var i = 0; i < 4; i++) {
      final w = s * (1.5 - i * 0.3);
      final base = p.dy - s * (0.45 + i * 0.7);
      final top = base - s * 1.15;
      c.drawPath(
        Path()
          ..moveTo(p.dx, top)
          ..lineTo(p.dx - w, base)
          ..lineTo(p.dx, base + s * 0.14)
          ..close(),
        Paint()..color = i.isEven ? mid : light,
      );
      c.drawPath(
        Path()
          ..moveTo(p.dx, top)
          ..lineTo(p.dx + w, base)
          ..lineTo(p.dx, base + s * 0.14)
          ..close(),
        Paint()..color = dark,
      );
      // a bright edge on the lit side
      c.drawLine(
        Offset(p.dx, top),
        Offset(p.dx - w, base),
        Paint()
          ..color = const Color(0x33FFFFFF)
          ..strokeWidth = 1,
      );
    }
  } else {
    final cc = p + Offset(0, -s * 1.4);
    // dark lower lobes, a round middle, a lit top-left and highlights
    c.drawCircle(
      cc + Offset(s * 0.62, s * 0.38),
      s * 0.88,
      Paint()..color = dark,
    );
    c.drawCircle(
      cc + Offset(-s * 0.62, s * 0.34),
      s * 0.88,
      Paint()..color = dark,
    );
    c.drawCircle(cc + Offset(0, s * 0.55), s * 0.8, Paint()..color = dark);
    c.drawCircle(cc, s * 1.18, Paint()..color = mid);
    c.drawCircle(
      cc + Offset(-s * 0.38, -s * 0.38),
      s * 0.82,
      Paint()..color = light,
    );
    c.drawCircle(
      cc + Offset(-s * 0.55, -s * 0.6),
      s * 0.36,
      Paint()..color = const Color(0x40FFFFFF),
    );
    // leaf clusters
    for (var i = 0; i < 8; i++) {
      final a = i * 2.4 + s;
      final o = cc + Offset(cos(a) * s * 0.85, sin(a * 1.3) * s * 0.7);
      c.drawCircle(
        o,
        s * 0.2,
        Paint()..color = (i.isEven ? dark : light).withValues(alpha: 0.7),
      );
    }
  }
}

void _bush(Canvas c, Offset p, double s, List<Color> pal) {
  final dark = pal[0];
  final mid = pal[1];
  final light = pal.length > 2
      ? pal[2]
      : Color.lerp(pal[1], const Color(0xFFFFFFFF), 0.28)!;
  c.drawOval(
    Rect.fromCenter(
      center: p + Offset(s * 0.3, s * 0.1),
      width: s * 2.9,
      height: s * 0.8,
    ),
    Paint()
      ..color = const Color(0x40000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
  );
  c.drawCircle(
    p + Offset(-s * 0.65, -s * 0.4),
    s * 0.72,
    Paint()..color = dark,
  );
  c.drawCircle(p + Offset(s * 0.65, -s * 0.4), s * 0.72, Paint()..color = dark);
  c.drawCircle(p + Offset(0, -s * 0.5), s * 0.85, Paint()..color = mid);
  c.drawCircle(
    p + Offset(-s * 0.25, -s * 0.85),
    s * 0.5,
    Paint()..color = light,
  );
  // little berries on some bushes
  if (s.floor().isEven) {
    for (var i = 0; i < 4; i++) {
      c.drawCircle(
        p + Offset((i - 1.5) * s * 0.4, -s * (0.3 + (i % 2) * 0.35)),
        s * 0.12,
        Paint()..color = const Color(0xFFE53935),
      );
    }
  }
}

void _rock(Canvas c, Offset p, double s) {
  c.drawOval(
    Rect.fromCenter(
      center: p + Offset(s * 0.35, s * 0.15),
      width: s * 2.7,
      height: s * 0.8,
    ),
    Paint()
      ..color = const Color(0x47000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
  );
  final body = Path()
    ..moveTo(p.dx - s, p.dy)
    ..lineTo(p.dx - s * 0.85, p.dy - s * 0.75)
    ..lineTo(p.dx - s * 0.2, p.dy - s * 1.25)
    ..lineTo(p.dx + s * 0.6, p.dy - s * 1.05)
    ..lineTo(p.dx + s * 1.0, p.dy - s * 0.35)
    ..lineTo(p.dx + s * 0.85, p.dy)
    ..close();
  c.drawPath(body, Paint()..color = const Color(0xFF8D9AA0));
  // lit facet (top left), shaded facet (right)
  c.drawPath(
    Path()
      ..moveTo(p.dx - s, p.dy)
      ..lineTo(p.dx - s * 0.85, p.dy - s * 0.75)
      ..lineTo(p.dx - s * 0.2, p.dy - s * 1.25)
      ..lineTo(p.dx - s * 0.05, p.dy - s * 0.3)
      ..close(),
    Paint()..color = const Color(0xFFB4C0C6),
  );
  c.drawPath(
    Path()
      ..moveTo(p.dx + s * 0.6, p.dy - s * 1.05)
      ..lineTo(p.dx + s * 1.0, p.dy - s * 0.35)
      ..lineTo(p.dx + s * 0.85, p.dy)
      ..lineTo(p.dx - s * 0.05, p.dy)
      ..lineTo(p.dx - s * 0.05, p.dy - s * 0.3)
      ..close(),
    Paint()..color = const Color(0xFF68767C),
  );
  // moss on top and a crack
  c.drawOval(
    Rect.fromCenter(
      center: p + Offset(-s * 0.1, -s * 1.15),
      width: s * 1.0,
      height: s * 0.4,
    ),
    Paint()..color = const Color(0xAA7CB342),
  );
  c.drawLine(
    p + Offset(s * 0.2, -s * 0.9),
    p + Offset(s * 0.35, -s * 0.4),
    Paint()
      ..color = const Color(0x55263238)
      ..strokeWidth = 0.9,
  );
}

void _flowers(Canvas c, Offset p, Color col) {
  final stem = Paint()
    ..color = const Color(0xFF558B2F)
    ..strokeWidth = 1.1
    ..strokeCap = StrokeCap.round;
  for (var i = 0; i < 3; i++) {
    final o = p + Offset(i * 6.0 - 6, (i % 2) * 4.0);
    c.drawLine(o, o + const Offset(0, 6), stem);
    for (var k = 0; k < 5; k++) {
      final a = k / 5 * 2 * pi;
      c.drawCircle(
        o + Offset(cos(a) * 2.3, sin(a) * 2.3),
        1.7,
        Paint()..color = col,
      );
    }
    c.drawCircle(o, 1.3, Paint()..color = const Color(0xFFF9A825));
  }
}

// reeds with brown cattail tops growing at the water's edge
void _reeds(Canvas c, Offset p, double s) {
  final stem = Paint()
    ..color = const Color(0xFF558B2F)
    ..strokeWidth = 1.6
    ..strokeCap = StrokeCap.round;
  for (var i = 0; i < 5; i++) {
    final dx = (i - 2) * s * 0.35;
    final h = s * (1.6 + (i % 3) * 0.5);
    final top = p + Offset(dx + (i - 2) * s * 0.12, -h);
    c.drawLine(p + Offset(dx * 0.5, 0), top, stem);
    if (i.isOdd) {
      c.drawOval(
        Rect.fromCenter(
          center: top + Offset(0, s * 0.3),
          width: s * 0.38,
          height: s * 0.8,
        ),
        Paint()..color = const Color(0xFF6D4C41),
      );
    }
  }
}
