import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'battle_sim.dart';
import 'game_icons.dart';
import 'main.dart';

// The raid map: a big sea with one island per enemy village. Your home island
// is at the bottom, the villages get harder the further up you sail.
// You must win the villages ONE BY ONE: only the next village (the glowing
// island) can be attacked, the ones behind it are hidden in the fog. When you
// win, a new island appears at the top, so the sea never ends.
// Pan with a finger (no zoom).

const double _mapW = 720;
const double _rowGap = 230;
const int _lookahead = 2; // locked (fog) islands shown after the next village
const double _seaSpan = 36 * _rowGap + 760; // height of the sea colour fade

GIcon? _iconOf(BType t) {
  for (final g in GIcon.values) {
    if (g.name == t.name) return g;
  }
  return null;
}

double _hash(int a, int b) =>
    (sin(a * 127.1 + b * 311.7) * 43758.5453).abs() % 1.0;

TextPainter _text(
  String s,
  double size,
  Color color, {
  FontWeight weight = FontWeight.w800,
  double spacing = 0,
  bool shadow = true,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(
        fontSize: size,
        color: color,
        fontWeight: weight,
        letterSpacing: spacing,
        shadows: shadow
            ? const [
                Shadow(color: Color(0xCC000000), blurRadius: 3),
                Shadow(color: Color(0x99000000), offset: Offset(0, 1)),
              ]
            : null,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  return tp;
}

Path _blob(Random r, double rad, double wide, double tall, double rough) {
  const n = 14;
  final pts = <Offset>[];
  for (var i = 0; i < n; i++) {
    final a = i * 2 * pi / n;
    final k = 1 - rough + r.nextDouble() * rough * 2;
    pts.add(Offset(cos(a) * rad * wide * k, sin(a) * rad * tall * k));
  }
  Offset mid(Offset a, Offset b) =>
      Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
  final p = Path();
  final s = mid(pts[n - 1], pts[0]);
  p.moveTo(s.dx, s.dy);
  for (var i = 0; i < n; i++) {
    final m = mid(pts[i], pts[(i + 1) % n]);
    p.quadraticBezierTo(pts[i].dx, pts[i].dy, m.dx, m.dy);
  }
  p.close();
  return p;
}

Path _scaled(Path p, double s) =>
    p.transform((Matrix4.identity()..scale(s, s)).storage);

class _Island {
  _Island({
    required this.index,
    required this.v,
    required this.c,
    required this.rad,
    required this.grassA,
    required this.grassB,
    required this.label,
  }) {
    final r = Random(index * 7919 + 13);
    land = _blob(r, rad, 1.2, 0.78, 0.13);
    sand = _scaled(land, 1.1);
    shallow = _scaled(land, 1.42);
    foam = _scaled(land, 1.22);
    name = _text(label, 15, Colors.white);
    if (v != null) {
      badge = _text('${index + 1}', 14, Colors.white, shadow: false);
      final boss = v!.boss;
      final treasure = (index + 1) % 10 == 0;
      if (boss || treasure) {
        tag = _text(
          boss && treasure
              ? 'BOSS + TREASURE'
              : boss
              ? 'BOSS'
              : 'TREASURE',
          13,
          boss ? const Color(0xFFFF8A80) : const Color(0xFFFFE082),
          spacing: 1.5,
        );
      }
    }
    // buildings on the island (a real picture of what is inside)
    final types = <GIcon>[];
    if (v != null) {
      for (final e in v!.counts.keys) {
        final g = _iconOf(e);
        if (g != null && g != GIcon.townHall) types.add(g);
      }
      types.sort((a, b) => a.index.compareTo(b.index));
    } else {
      types.addAll([
        GIcon.armyHall,
        GIcon.coinMine,
        GIcon.foodFarm,
        GIcon.coinHall,
      ]);
    }
    final show = types.length > 5 ? types.sublist(0, 5) : types;
    for (var i = 0; i < show.length; i++) {
      final a = -pi * 0.85 + i * (2 * pi) / max(1, show.length) + 0.4;
      props.add(
        MapEntry(show[i], Offset(cos(a) * rad * 0.66, sin(a) * rad * 0.42 + 4)),
      );
    }
    final nTrees = 3 + r.nextInt(3);
    for (var i = 0; i < nTrees; i++) {
      final a = r.nextDouble() * 2 * pi;
      trees.add(Offset(cos(a) * rad * 0.92, sin(a) * rad * 0.58));
    }
  }

  final int index;
  final EnemyVillage? v; // null = your home island
  final Offset c;
  final double rad;
  final int grassA, grassB;
  final String label;
  late final Path land, sand, shallow, foam;
  late final TextPainter name;
  TextPainter? badge;
  TextPainter? tag; // BOSS / TREASURE
  late final TextPainter mystery = _text('???', 15, const Color(0xCCFFFFFF));
  late final TextPainter qmark = _text('?', 46, const Color(0xBBFFFFFF));
  final List<MapEntry<GIcon, Offset>> props = [];
  final List<Offset> trees = [];

  Offset get dock => Offset(c.dx + rad * 1.05, c.dy + rad * 0.62);
}

class _Ship {
  Offset pos = Offset.zero;
  bool flip = false;
  bool sailing = false;
  Offset from = Offset.zero, ctrl = Offset.zero, to = Offset.zero;
  double start = 0, dur = 1;
  double lastWake = 0;
  final List<_Wake> wake = [];
}

class _Wake {
  _Wake(this.p, this.born);
  final Offset p;
  final double born;
}

/// The sea map with all the villages.
class SeaMap extends StatefulWidget {
  const SeaMap({
    super.key,
    required this.stars,
    required this.selected,
    required this.onSelect,
    required this.ratingColor,
    this.onLocked,
    this.recenter,
  });
  final ValueNotifier<int>? recenter; // +1 = fly the camera to the next village
  final void Function(int)? onLocked; // tapped an island you may not attack
  final Map<int, int> stars; // best stars per village
  final int? selected; // village the ship is sailing to
  final void Function(int?) onSelect;
  final Color Function(String rating) ratingColor;

  @override
  State<SeaMap> createState() => _SeaMapState();
}

class _SeaMapState extends State<SeaMap> with SingleTickerProviderStateMixin {
  final ctrl = TransformationController();
  final clock = ValueNotifier<double>(0);
  final ship = _Ship();
  late final Ticker ticker;
  late _Island home;
  int frontier = 0; // the village you must beat now (the only open one)
  int count = 0; // islands on the map: won + next + a few in the fog
  double worldH = 1000;
  final Map<int, _Island> _islands = {}; // made when first needed
  final Map<int, List<Offset>> _roadCache = {};
  final Map<int, TextPainter> _regionCache = {};
  Size viewport = Size.zero;
  bool placed = false;

  // camera animation
  double camStart = -1;
  double camDur = 0.7;
  Offset camFromT = Offset.zero, camToT = Offset.zero;
  double camFromS = 1, camToS = 1;

  double get fitScale => viewport.width <= 0 ? 0.5 : viewport.width / _mapW;
  double get baseY => worldH - 420;
  double _rowY(int r) => baseY - r * _rowGap;

  /// (Re)build the map for the current progress. The map grows upwards: when
  /// a new row is needed the whole world gets taller (see _advance).
  void _layout() {
    frontier = raidFrontier(widget.stars);
    count = frontier + 1 + _lookahead;
    final rows = (count / 3).ceil();
    worldH = rows * _rowGap + 760;
    _islands.clear();
    _roadCache.clear();
    _regionCache.clear();
    home = _Island(
      index: -1,
      v: null,
      c: Offset(_mapW / 2, worldH - 190),
      rad: 78,
      grassA: 0xFF7CB342,
      grassB: 0xFF9CCC65,
      label: 'Your Village',
    );
  }

  Offset _centerOf(int i) {
    final r = i ~/ 3;
    var col = i % 3;
    if (r.isOdd) col = 2 - col;
    final x = _mapW * (0.17 + 0.33 * col) + (_hash(i, 1) - 0.5) * 46;
    final y = _rowY(r) + (_hash(i, 2) - 0.5) * 50;
    return Offset(x, y);
  }

  _Island island(int i) {
    return _islands.putIfAbsent(i, () {
      final v = villageAt(i);
      return _Island(
        index: i,
        v: v,
        c: _centerOf(i),
        rad: 40 + v.level * 1.6,
        grassA: v.grassA,
        grassB: v.grassB,
        label: v.name,
      );
    });
  }

  /// The little dashes of the road that leads to village [i] (from the
  /// village before it, or from home for the first one).
  List<Offset> road(int i) {
    return _roadCache.putIfAbsent(i, () {
      final a = i == 0 ? home.c : _centerOf(i - 1);
      final b = _centerOf(i);
      final list = <Offset>[];
      final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      final d = b - a;
      final len = d.distance;
      final nx = len == 0 ? 0.0 : -d.dy / len;
      final ny = len == 0 ? 0.0 : d.dx / len;
      final bend = ((i - 1).isEven ? 1 : -1) * 34.0;
      final cp = Offset(mid.dx + nx * bend, mid.dy + ny * bend);
      final steps = max(6, (len / 14).round());
      for (var s = 0; s <= steps; s++) {
        final t = s / steps;
        final u = 1 - t;
        list.add(
          Offset(
            u * u * a.dx + 2 * u * t * cp.dx + t * t * b.dx,
            u * u * a.dy + 2 * u * t * cp.dy + t * t * b.dy,
          ),
        );
      }
      return list;
    });
  }

  /// Name of the sea that starts at village [i] (or null).
  TextPainter? seaName(int i) {
    const seaNames = {
      'Easy': 'CALM SHALLOWS',
      'Medium': 'OPEN WATERS',
      'Hard': 'ROUGH SEAS',
      'Very hard': 'DRAGON SEA',
      'Brutal': 'STORM WALL',
      'Legendary': 'EDGE OF THE WORLD',
    };
    String? name;
    if (i >= campaignCount) {
      final k = i - campaignCount;
      if (k % 50 == 0) {
        name = k == 0
            ? 'THE ENDLESS SEA'
            : 'ENDLESS SEA  -  DEPTH ${k ~/ 50 + 1}';
      }
    } else {
      final rt = villageAt(i).rating;
      final prev = i == 0 ? null : villageAt(i - 1).rating;
      if (rt != prev) name = seaNames[rt];
    }
    if (name == null) return null;
    return _regionCache.putIfAbsent(
      i,
      () =>
          _text(name!, 26, const Color(0x66FFFFFF), spacing: 6, shadow: false),
    );
  }

  /// Numbers of the islands that can be seen in [view] (highest first).
  Iterable<int> visible(Rect view) sync* {
    final r0 = max(0, ((baseY - view.bottom) / _rowGap).floor() - 1);
    final r1 = ((baseY - view.top) / _rowGap).ceil() + 1;
    final hi = min(count - 1, r1 * 3 + 2);
    for (var i = hi; i >= r0 * 3; i--) {
      yield i;
    }
  }

  @override
  void initState() {
    super.initState();
    _layout();

    // the ship starts at the last village you won (or at home)
    final from = frontier == 0 ? home.dock : island(frontier - 1).dock;
    ship.pos = from;
    ship.from = from;
    ship.to = from;

    ticker = createTicker(_tick)..start();
    widget.recenter?.addListener(_recenter);
  }

  void _recenter() {
    if (mounted) _focus(island(frontier).c, scale: fitScale);
  }

  /// You won a village: the map gets one more island at the top. Everything
  /// moves down by the extra height, so the ship and the camera move with it
  /// and the player sees nothing jump.
  void _advance() {
    final oldH = worldH;
    _layout();
    final shift = worldH - oldH;
    if (shift != 0) {
      final d = Offset(0, shift);
      ship.pos += d;
      ship.from += d;
      ship.ctrl += d;
      ship.to += d;
      ship.wake.clear();
      final s = ctrl.value.storage[0];
      final t = Offset(ctrl.value.storage[12], ctrl.value.storage[13]);
      camFromT = Offset(camFromT.dx, camFromT.dy - shift * camFromS);
      camToT = Offset(camToT.dx, camToT.dy - shift * camToS);
      _setCam(s, Offset(t.dx, t.dy - shift * s));
    }
  }

  @override
  void didUpdateWidget(covariant SeaMap old) {
    super.didUpdateWidget(old);
    final advanced = raidFrontier(widget.stars) != frontier;
    if (advanced) _advance();
    if (widget.selected != old.selected && widget.selected != null) {
      final isl = island(widget.selected!);
      _sailTo(isl.dock);
      _focus(isl.c, keepZoom: true);
    } else if (advanced) {
      _focus(island(frontier).c, keepZoom: true);
    }
  }

  @override
  void dispose() {
    widget.recenter?.removeListener(_recenter);
    ticker.dispose();
    ctrl.dispose();
    clock.dispose();
    super.dispose();
  }

  void _sailTo(Offset to) {
    final from = ship.pos;
    final d = to - from;
    final len = d.distance;
    if (len < 4) return;
    final mid = Offset((from.dx + to.dx) / 2, (from.dy + to.dy) / 2);
    final nx = -d.dy / len, ny = d.dx / len;
    final side = (from.dx < to.dx) ? 1.0 : -1.0;
    ship.from = from;
    ship.to = to;
    ship.ctrl = Offset(mid.dx + nx * 50 * side, mid.dy + ny * 50 * side);
    ship.start = clock.value;
    ship.dur = (len / 240).clamp(1.2, 4.5).toDouble();
    ship.sailing = true;
  }

  void _focus(Offset world, {bool keepZoom = false, double? scale}) {
    if (viewport.isEmpty) return;
    final s = scale ?? (keepZoom ? ctrl.value.storage[0] : fitScale);
    final tx = viewport.width / 2 - world.dx * s;
    final ty = viewport.height * 0.38 - world.dy * s;
    camFromS = ctrl.value.storage[0];
    camFromT = Offset(ctrl.value.storage[12], ctrl.value.storage[13]);
    camToS = s;
    camToT = Offset(tx, ty);
    camStart = clock.value;
  }

  void _setCam(double s, Offset t) {
    ctrl.value = Matrix4.identity()
      ..translate(t.dx, t.dy)
      ..scale(s);
  }

  void _tick(Duration d) {
    final t = d.inMicroseconds / 1e6;
    clock.value = t;

    if (ship.sailing) {
      final u = ((t - ship.start) / ship.dur).clamp(0.0, 1.0).toDouble();
      final e = Curves.easeInOut.transform(u);
      Offset at(double k) {
        final q = 1 - k;
        return Offset(
          q * q * ship.from.dx + 2 * q * k * ship.ctrl.dx + k * k * ship.to.dx,
          q * q * ship.from.dy + 2 * q * k * ship.ctrl.dy + k * k * ship.to.dy,
        );
      }

      final p = at(e);
      final ahead = at((e + 0.02).clamp(0.0, 1.0).toDouble());
      if ((ahead.dx - p.dx).abs() > 0.05) ship.flip = ahead.dx < p.dx;
      ship.pos = p;
      if (t - ship.lastWake > 0.06) {
        ship.lastWake = t;
        ship.wake.add(_Wake(p + Offset(ship.flip ? 22 : -22, 24), t));
      }
      if (u >= 1) ship.sailing = false;
    }
    ship.wake.removeWhere((w) => t - w.born > 1.6);

    if (camStart >= 0) {
      final u = ((t - camStart) / camDur).clamp(0.0, 1.0).toDouble();
      final e = Curves.easeInOutCubic.transform(u);
      _setCam(
        camFromS + (camToS - camFromS) * e,
        Offset(
          camFromT.dx + (camToT.dx - camFromT.dx) * e,
          camFromT.dy + (camToT.dy - camFromT.dy) * e,
        ),
      );
      if (u >= 1) camStart = -1;
    }
  }

  void _tap(Offset p) {
    _Island? best;
    var bestD = 1e9;
    final r = ((baseY - p.dy) / _rowGap).round();
    final lo = max(0, (r - 1) * 3), hi = min(count - 1, (r + 1) * 3 + 2);
    for (var n = lo; n <= hi; n++) {
      final i = island(n);
      final dx = (p.dx - i.c.dx) / 1.35;
      final dy = (p.dy - i.c.dy) / 0.95;
      final d = sqrt(dx * dx + dy * dy);
      if (d < i.rad * 1.15 && d < bestD) {
        bestD = d;
        best = i;
      }
    }
    if (best == null) {
      widget.onSelect(null);
    } else if (best.index == frontier) {
      widget.onSelect(best.index); // the only village you may attack
    } else {
      widget.onSelect(null);
      widget.onLocked?.call(best.index); // already won, or still in the fog
    }
  }

  void _firstPlacement() {
    if (placed || viewport.isEmpty) return;
    placed = true;
    // show the ship and the next village you must beat
    final next = island(frontier).c;
    final target = Offset(
      (ship.pos.dx + next.dx) / 2,
      (ship.pos.dy + next.dy) / 2,
    );
    final s = fitScale;
    _setCam(
      s,
      Offset(
        viewport.width / 2 - target.dx * s,
        viewport.height * 0.5 - target.dy * s,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        viewport = Size(box.maxWidth, box.maxHeight);
        if (!placed) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _firstPlacement();
          });
        }
        final fit = fitScale;
        final painter = _SeaPainter(this, widget);
        return ClipRect(
          child: InteractiveViewer(
            transformationController: ctrl,
            constrained: false,
            scaleEnabled: false, // the sea map cannot be zoomed, only moved
            minScale: fit,
            maxScale: fit,
            boundaryMargin: const EdgeInsets.all(80),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _tap(d.localPosition),
              child: SizedBox(
                width: _mapW,
                height: worldH,
                child: CustomPaint(painter: painter),
              ),
            ),
          ),
        );
      },
    );
  }
}

// =================================================================== painter

class _SeaPainter extends CustomPainter {
  _SeaPainter(this.s, this.w)
    : super(repaint: Listenable.merge([s.clock, s.ctrl]));
  final _SeaMapState s;
  final SeaMap w;

  double get t => s.clock.value;

  Rect _view() {
    if (s.viewport.isEmpty) {
      return Rect.fromLTWH(0, 0, _mapW, 1600);
    }
    final inv = Matrix4.inverted(s.ctrl.value);
    final a = MatrixUtils.transformPoint(inv, Offset.zero);
    final b = MatrixUtils.transformPoint(
      inv,
      Offset(s.viewport.width, s.viewport.height),
    );
    return Rect.fromPoints(a, b).inflate(160);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final view = _view();
    _sea(canvas, view);
    _waves(canvas, view);
    _regions(canvas, view);
    _roads(canvas, view);

    // far islands first so the near ones overlap them
    for (final n in s.visible(view)) {
      final i = s.island(n);
      if (!view.inflate(120).contains(i.c)) continue;
      _island(canvas, i, selected: w.selected == i.index);
    }
    if (view.inflate(120).contains(s.home.c)) _island(canvas, s.home);

    _wake(canvas);
    _ship(canvas);
    _clouds(canvas, view);
  }

  // ------------------------------------------------------------------ sea
  void _sea(Canvas canvas, Rect view) {
    final shader = ui.Gradient.linear(
      Offset(0, s.worldH),
      Offset(0, s.worldH - _seaSpan),
      const [
        Color(0xFF4DD0E1),
        Color(0xFF29A8E0),
        Color(0xFF1E6FC0),
        Color(0xFF16457F),
        Color(0xFF0C2442),
        Color(0xFF080F22),
      ],
      const [0.0, 0.18, 0.42, 0.66, 0.86, 1.0],
    );
    canvas.drawRect(view, Paint()..shader = shader);
  }

  void _waves(Canvas canvas, Rect view) {
    const cw = 84.0, ch = 62.0;
    final oy = s.worldH; // waves are placed from the bottom (home)
    final x0 = (view.left / cw).floor(), x1 = (view.right / cw).ceil();
    final y0 = ((view.top - oy) / ch).floor(),
        y1 = ((view.bottom - oy) / ch).ceil();
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    for (var gy = y0; gy <= y1; gy++) {
      for (var gx = x0; gx <= x1; gx++) {
        final h1 = _hash(gx, gy), h2 = _hash(gy, gx + 9);
        final ph = t * 0.8 + h1 * 6.28;
        final x = gx * cw + h1 * cw + sin(ph) * 6;
        final y = oy + gy * ch + h2 * ch;
        final a = (0.10 + 0.14 * (0.5 + 0.5 * sin(ph * 0.7))).clamp(0.0, 1.0);
        p.color = Color.fromRGBO(255, 255, 255, a);
        final path = Path()
          ..moveTo(x - 15, y)
          ..quadraticBezierTo(x - 7.5, y - 6, x, y)
          ..quadraticBezierTo(x + 7.5, y + 6, x + 15, y);
        canvas.drawPath(path, p);
      }
    }
  }

  void _regions(Canvas canvas, Rect view) {
    for (final n in s.visible(view)) {
      if (n % 3 != 0) {
        // the sea name sits at the start of a row: look at the row's first
        // village that begins a new sea
        if (s.seaName(n) == null) continue;
      }
      final tp = s.seaName(n);
      if (tp == null) continue;
      final y = s._rowY(n ~/ 3) + _rowGap * 0.52;
      if (y < view.top - 40 || y > view.bottom + 40) continue;
      tp.paint(canvas, Offset((_mapW - tp.width) / 2, y - tp.height / 2));
      final line = Paint()
        ..color = const Color(0x33FFFFFF)
        ..strokeWidth = 1.5;
      canvas.drawLine(
        Offset(30, y),
        Offset(_mapW / 2 - tp.width / 2 - 12, y),
        line,
      );
      canvas.drawLine(
        Offset(_mapW / 2 + tp.width / 2 + 12, y),
        Offset(_mapW - 30, y),
        line,
      );
    }
  }

  // ---------------------------------------------------------------- roads
  void _roads(Canvas canvas, Rect view) {
    final plain = Paint()
      ..color = const Color(0x44FFFFFF)
      ..style = PaintingStyle.fill;
    final gold = Paint()
      ..color = const Color(0xFFFFD54F)
      ..style = PaintingStyle.fill;
    for (final i in s.visible(view)) {
      final seg = s.road(i);
      if (seg.isEmpty) continue;
      if (!view.inflate(60).contains(seg[seg.length ~/ 2])) continue;
      // the road is gold up to the village you must beat now
      final done = i <= s.frontier;
      for (var k = 0; k < seg.length; k += 2) {
        canvas.drawCircle(seg[k], done ? 3.0 : 2.2, done ? gold : plain);
      }
    }
  }

  // --------------------------------------------------------------- island
  void _island(Canvas canvas, _Island i, {bool selected = false}) {
    final v = i.v;
    final home = v == null;
    final conquered = !home && i.index < s.frontier;
    final locked = !home && i.index > s.frontier;
    final current = !home && i.index == s.frontier;
    canvas.save();
    canvas.translate(i.c.dx, i.c.dy);

    // shallow water, animated foam
    canvas.drawPath(i.shallow, Paint()..color = const Color(0x4D80F0F0));
    final breathe = 0.5 + 0.5 * sin(t * 1.6 + i.index);
    canvas.drawPath(
      _scaled(i.foam, 1 + 0.025 * breathe),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Color.fromRGBO(255, 255, 255, 0.35 + 0.25 * breathe),
    );
    // soft shadow under the land
    canvas.save();
    canvas.translate(4, 8);
    canvas.drawPath(i.sand, Paint()..color = const Color(0x33000000));
    canvas.restore();
    // sand and grass
    canvas.drawPath(i.sand, Paint()..color = const Color(0xFFF2DDA4));
    canvas.drawPath(
      i.sand,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = const Color(0xFFC9AE6B),
    );
    final b = i.land.getBounds();
    canvas.drawPath(
      i.land,
      Paint()
        ..shader = ui.Gradient.linear(b.topLeft, b.bottomRight, [
          locked ? const Color(0xFF90A4AE) : Color(i.grassB),
          locked ? const Color(0xFF607D8B) : Color(i.grassA),
        ]),
    );
    canvas.drawPath(
      i.land,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = const Color(0x44000000),
    );

    if (locked) {
      // fog: you can not see what is on this island yet
      canvas.drawPath(i.land, Paint()..color = const Color(0x66263238));
      i.qmark.paint(
        canvas,
        Offset(-i.qmark.width / 2, -i.qmark.height / 2 - 4),
      );
    }
    // trees, then buildings (sorted by height so they overlap nicely)
    for (final p in locked ? const <Offset>[] : i.trees) {
      _palm(canvas, p, 0.9 + 0.2 * _hash(p.dx.round(), p.dy.round()));
    }
    final lvl = home ? 1 : min(10, v!.level);
    final props = [...i.props]
      ..sort((a, b) => a.value.dy.compareTo(b.value.dy));
    if (!locked) {
      for (final e in props) {
        paintGameIcon(canvas, e.key, e.value, 30, t: t, level: lvl);
      }
      paintGameIcon(
        canvas,
        GIcon.townHall,
        const Offset(0, -2),
        46,
        t: t,
        level: lvl,
      );
    }

    final pole = Offset(i.rad * 0.12, -i.rad * 0.30);
    if (!locked) {
      // flag on a pole (rating color; green once conquered)
      final fc = home
          ? const Color(0xFF42A5F5)
          : conquered
          ? const Color(0xFF66BB6A)
          : w.ratingColor(v!.rating);
      canvas.drawLine(
        pole,
        pole + const Offset(0, -46),
        Paint()
          ..color = const Color(0xFF5D4037)
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round,
      );
      final fl = Path()..moveTo(pole.dx, pole.dy - 46);
      for (var k = 1; k <= 6; k++) {
        final f = k / 6;
        fl.lineTo(
          pole.dx + f * 26,
          pole.dy - 46 + sin(t * 5 - f * 3 + i.index) * 2.6 * f,
        );
      }
      for (var k = 6; k >= 0; k--) {
        final f = k / 6;
        fl.lineTo(
          pole.dx + f * 26,
          pole.dy - 34 + sin(t * 5 - f * 3 + i.index) * 2.6 * f,
        );
      }
      fl.close();
      canvas.drawPath(fl, Paint()..color = fc);
      canvas.drawPath(
        fl,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const Color(0x66000000),
      );
    }

    // the next village glows gold so the player knows where to go
    if (current && !selected) {
      final pulse = 0.5 + 0.5 * sin(t * 3);
      canvas.drawPath(
        _scaled(i.shallow, 1.1 + 0.03 * pulse),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = Color.fromRGBO(255, 213, 79, 0.45 + 0.45 * pulse),
      );
    }
    if (i.tag != null) {
      final tg = i.tag!;
      tg.paint(canvas, Offset(pole.dx + 13 - tg.width / 2, pole.dy - 92));
    }

    // selection ring (the ship is on its way here)
    if (selected) {
      final ring = _scaled(i.shallow, 1.12);
      final pulse = 0.5 + 0.5 * sin(t * 4);
      canvas.drawPath(
        ring,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = Color.fromRGBO(255, 82, 82, 0.55 + 0.4 * pulse),
      );
      // crossed swords-ish marker above the flag
      canvas.drawCircle(
        Offset(pole.dx + 13, pole.dy - 62 - 3 * pulse),
        7,
        Paint()..color = const Color(0xFFE53935),
      );
      canvas.drawLine(
        Offset(pole.dx + 9, pole.dy - 66 - 3 * pulse),
        Offset(pole.dx + 17, pole.dy - 58 - 3 * pulse),
        Paint()
          ..color = Colors.white
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        Offset(pole.dx + 17, pole.dy - 66 - 3 * pulse),
        Offset(pole.dx + 9, pole.dy - 58 - 3 * pulse),
        Paint()
          ..color = Colors.white
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }

    // number badge, name and stars
    if (!home) {
      final bc = Offset(-i.rad * 1.02, -i.rad * 0.55);
      canvas.drawCircle(bc, 14, Paint()..color = const Color(0xFFFFFFFF));
      canvas.drawCircle(bc, 12, Paint()..color = w.ratingColor(v!.rating));
      final np = i.badge!;
      np.paint(canvas, bc - Offset(np.width / 2, np.height / 2));
    }
    final ny = i.rad * 0.78 + 8;
    final nm = locked ? i.mystery : i.name;
    nm.paint(canvas, Offset(-nm.width / 2, ny));
    if (!home && !locked) {
      final st = w.stars[i.index] ?? 0;
      for (var k = 0; k < 3; k++) {
        _star(canvas, Offset((k - 1) * 17.0, ny + nm.height + 9), 7.5, k < st);
      }
    }
    if (conquered) {
      canvas.drawCircle(
        Offset(i.rad * 1.0, -i.rad * 0.5),
        12,
        Paint()..color = const Color(0xFF43A047),
      );
      final ck = Path()
        ..moveTo(i.rad * 1.0 - 6, -i.rad * 0.5)
        ..lineTo(i.rad * 1.0 - 1.5, -i.rad * 0.5 + 4.5)
        ..lineTo(i.rad * 1.0 + 6, -i.rad * 0.5 - 4);
      canvas.drawPath(
        ck,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = Colors.white,
      );
    }
    canvas.restore();
  }

  void _palm(Canvas canvas, Offset p, double k) {
    canvas.save();
    canvas.translate(p.dx, p.dy);
    canvas.scale(k);
    final sway = sin(t * 1.4 + p.dx) * 1.5;
    final trunk = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(2 + sway * 0.4, -9, 1 + sway, -17);
    canvas.drawPath(
      trunk,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF6D4C41),
    );
    final top = Offset(1 + sway, -17);
    final leaf = Paint()..color = const Color(0xFF2E7D32);
    final leaf2 = Paint()..color = const Color(0xFF43A047);
    for (var a = 0; a < 6; a++) {
      final ang = a * pi / 3 + 0.3 + sway * 0.04;
      final tip = top + Offset(cos(ang) * 11, sin(ang) * 6 - 2);
      final path = Path()
        ..moveTo(top.dx, top.dy)
        ..quadraticBezierTo(
          (top.dx + tip.dx) / 2,
          (top.dy + tip.dy) / 2 - 5,
          tip.dx,
          tip.dy,
        )
        ..quadraticBezierTo(
          (top.dx + tip.dx) / 2,
          (top.dy + tip.dy) / 2 + 1,
          top.dx,
          top.dy,
        );
      canvas.drawPath(path, a.isEven ? leaf : leaf2);
    }
    canvas.restore();
  }

  void _star(Canvas canvas, Offset c, double r, bool on) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final rr = i.isEven ? r : r * 0.45;
      final a = -pi / 2 + i * pi / 5;
      final pt = Offset(c.dx + cos(a) * rr, c.dy + sin(a) * rr);
      if (i == 0) {
        p.moveTo(pt.dx, pt.dy);
      } else {
        p.lineTo(pt.dx, pt.dy);
      }
    }
    p.close();
    canvas.drawPath(
      p,
      Paint()..color = on ? const Color(0xFFFFC107) : const Color(0x66000000),
    );
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = on ? const Color(0xFFB77900) : const Color(0x55FFFFFF),
    );
  }

  // ----------------------------------------------------------------- ship
  void _wake(Canvas canvas) {
    for (final k in s.ship.wake) {
      final age = (t - k.born) / 1.6;
      canvas.drawOval(
        Rect.fromCenter(center: k.p, width: 22 + 26 * age, height: 7 + 6 * age),
        Paint()..color = Color.fromRGBO(255, 255, 255, 0.5 * (1 - age)),
      );
    }
  }

  void _ship(Canvas canvas) {
    final sh = s.ship;
    const size = 112.0;
    // little shadow ring so the ship stands out on the water
    canvas.drawOval(
      Rect.fromCenter(
        center: sh.pos + const Offset(0, 38),
        width: 80,
        height: 12,
      ),
      Paint()..color = const Color(0x33000000),
    );
    canvas.save();
    if (sh.flip) {
      canvas.translate(sh.pos.dx, 0);
      canvas.scale(-1, 1);
      canvas.translate(-sh.pos.dx, 0);
    }
    paintSailingShip(
      canvas,
      sh.pos,
      size,
      t,
      sailing: sh.sailing ? 1.0 : 0.0,
      cannons: ShipUpgrade.cannons,
    );
    canvas.restore();
  }

  // --------------------------------------------------------------- clouds
  void _clouds(Canvas canvas, Rect view) {
    // clouds are placed in bands of 1600 px counted from home, so the sea
    // has clouds everywhere, however high the map grows
    const band = 1600.0;
    final b0 = ((s.worldH - view.bottom - 80) / band).floor();
    final b1 = ((s.worldH - view.top + 80) / band).floor();
    for (var bd = max(0, b0); bd <= b1; bd++) {
      for (var j = 0; j < 9; j++) {
        final i = j + bd * 53; // cloud number (same every time)
        final speed = 6 + 8 * _hash(i, 3);
        final x =
            ((_hash(i, 5) * (_mapW + 500)) + t * speed) % (_mapW + 500) - 250;
        final y = s.worldH - (bd * band + _hash(i, 7) * band);
        if (y < view.top - 80 || y > view.bottom + 80) continue;
        final storm = s.worldH - y > 5600; // the far sea is stormy
        final sc = 0.8 + _hash(i, 9) * 0.9;
        final col = storm ? const Color(0xFF37474F) : Colors.white;
        final a = storm ? 0.55 : 0.42;
        // cloud shadow on the sea
        final sh = Paint()..color = const Color(0x18000000);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(x + 30, y + 70),
            width: 120 * sc,
            height: 26 * sc,
          ),
          sh,
        );
        final p = Paint()..color = col.withAlpha((a * 255).round());
        for (final o in const [
          Offset(0, 0),
          Offset(26, -8),
          Offset(52, 0),
          Offset(24, 6),
        ]) {
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(x + o.dx * sc, y + o.dy * sc),
              width: 52 * sc,
              height: 26 * sc,
            ),
            p,
          );
        }
        // lightning in the storm
        if (storm && _hash(i, 11) > 0.55) {
          final flash = (sin(t * 0.9 + i * 2.1) * 8).clamp(0.0, 1.0);
          if (flash > 0.85) {
            final bolt = Path()
              ..moveTo(x + 24 * sc, y + 8)
              ..lineTo(x + 18 * sc, y + 30)
              ..lineTo(x + 28 * sc, y + 30)
              ..lineTo(x + 20 * sc, y + 54);
            canvas.drawPath(
              bolt,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 3
                ..strokeJoin = StrokeJoin.round
                ..color = const Color(0xFFFFF59D),
            );
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SeaPainter old) => true;
}
