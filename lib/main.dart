import 'dart:ui' show FontFeature, ImageFilter;
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'battle.dart';
import 'battle_sim.dart'
    show
        BattleResult,
        Fx,
        ShipUpgrade,
        TrainJob,
        UnitTraining,
        bhp,
        defCd,
        defDmg,
        homeDefRange,
        isDefense,
        isRuler,
        rulerDmgMul,
        rulerHpMul,
        rulerLevel,
        raidFails,
        raidFrontier,
        ustats,
        villageAt,
        winBonus,
        winStars;
import 'defense.dart';
import 'defense_paint.dart';
import 'force_landscape.dart';
import 'game_icons.dart';
import 'lawn.dart';
import 'perks.dart';
import 'ambience.dart';
import 'profile.dart';
import 'quests.dart';
import 'save_game.dart';
import 'sounds.dart';
import 'start_screen.dart';
import 'splash_screen.dart';
import 'village_backdrop.dart';

// Clash-style base builder, step 3.
// - Tap a mine/farm to collect instantly (or use "Collect all")
// - Slower food drain
// - Icons everywhere: buildings, units, resources
// - Long-press a building, then drag to move it
// Sounds are synthesized in sounds.dart (needs the audioplayers package).

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // the whole game is horizontal (start screen, village, raid map, battle)
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  // fullscreen: hide the status bar (clock / wifi / battery) and the Android
  // buttons. Swipe from the edge to show them for a moment.
  await enterFullscreen();
  await SaveGame.init(); // finds the saved game (if there is one)
  runApp(const MyApp());
}

/// Action icons you understand at a glance, without reading the label:
///   [ArmyAction]   crossed swords over a shield  = ARMY
///   [HammerAction] (destroy: false) hammer + green arrow badge  = UPGRADE
///   [HammerAction] (destroy: true)  hammer smashing a brick     = DESTROY
/// (the class keeps its old name so every button that uses it still works)
class HammerAction extends StatelessWidget {
  const HammerAction({super.key, required this.destroy, this.size = 30});
  final bool destroy;
  final double size;

  @override
  Widget build(BuildContext context) => _LoopIcon(
    size: size,
    ms: destroy ? 900 : 1400,
    painter: (t) => _HammerIconPainter(t, destroy),
  );
}

/// Crossed swords over a shield: the ARMY button.
class ArmyAction extends StatelessWidget {
  const ArmyAction({super.key, this.size = 30});
  final double size;

  @override
  Widget build(BuildContext context) =>
      _LoopIcon(size: size, ms: 1800, painter: (t) => _ArmyIconPainter(t));
}

/// Repeats a tiny animation (bobbing arrow, flickering fuse, twinkling star).
class _LoopIcon extends StatefulWidget {
  const _LoopIcon({required this.size, required this.painter, this.ms = 1500});
  final double size;
  final int ms;
  final CustomPainter Function(double t) painter;

  @override
  State<_LoopIcon> createState() => _LoopIconState();
}

class _LoopIconState extends State<_LoopIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.ms),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.size,
    height: widget.size,
    child: AnimatedBuilder(
      animation: _c,
      builder: (context, child) =>
          CustomPaint(painter: widget.painter(_c.value)),
    ),
  );
}

/// A button that shrinks a little while it is pressed.
class _PressScale extends StatefulWidget {
  const _PressScale({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: widget.onTap == null ? null : (_) => _set(true),
    onTapUp: (_) => _set(false),
    onTapCancel: () => _set(false),
    onTap: widget.onTap,
    child: AnimatedScale(
      scale: _down ? 0.88 : 1,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

// ---- little drawing helpers shared by the action icons

/// A star with [n] points (a burst / spark).
Path _starPath(Offset c, double ro, double ri, int n, [double rot = -pi / 2]) {
  final p = Path();
  for (var i = 0; i < n * 2; i++) {
    final r = i.isEven ? ro : ri;
    final a = rot + i * pi / n;
    final pt = Offset(c.dx + cos(a) * r, c.dy + sin(a) * r);
    if (i == 0) {
      p.moveTo(pt.dx, pt.dy);
    } else {
      p.lineTo(pt.dx, pt.dy);
    }
  }
  return p..close();
}

/// The HAMMER: with a green arrow badge = UPGRADE, smashing a cracked
/// brick = DESTROY. It swings a little.
class _HammerIconPainter extends CustomPainter {
  _HammerIconPainter(this.t, this.destroy);
  final double t;
  final bool destroy;

  static const _ink = Color(0xFF2B1B10);

  void _brick(Canvas canvas, double w) {
    final r = Rect.fromLTWH(w * .03, w * .60, w * .50, w * .35);
    final rr = RRect.fromRectAndRadius(r, Radius.circular(w * .05));
    canvas.drawRRect(
      rr,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF1E6DD), Color(0xFFC9B6A8)],
        ).createShader(r),
    );
    // mortar lines
    final mortar = Paint()
      ..color = const Color(0xFF8D6E63)
      ..strokeWidth = w * .03;
    canvas.drawLine(
      Offset(w * .03, w * .775),
      Offset(w * .53, w * .775),
      mortar,
    );
    canvas.drawLine(
      Offset(w * .28, w * .60),
      Offset(w * .28, w * .775),
      mortar,
    );
    canvas.drawLine(
      Offset(w * .16, w * .775),
      Offset(w * .16, w * .95),
      mortar,
    );
    canvas.drawLine(
      Offset(w * .40, w * .775),
      Offset(w * .40, w * .95),
      mortar,
    );
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * .045
        ..color = _ink,
    );
    // the crack
    canvas.drawPath(
      Path()
        ..moveTo(w * .30, w * .58)
        ..lineTo(w * .22, w * .70)
        ..lineTo(w * .33, w * .78)
        ..lineTo(w * .24, w * .88)
        ..lineTo(w * .30, w * .97),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.miter
        ..strokeWidth = w * .055
        ..color = const Color(0xFF3E2723),
    );
    // flying chips
    final k = (t * 2) % 1.0;
    void chip(double x, double y, double s, double a) {
      canvas.save();
      canvas.translate(w * x, w * y - k * w * .05);
      canvas.rotate(a + k);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: w * s, height: w * s),
        Paint()..color = const Color(0xFFD7C4B7),
      );
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: w * s, height: w * s),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * .02
          ..color = _ink,
      );
      canvas.restore();
    }

    chip(.06, .52, .09, .3);
    chip(.56, .60, .08, .9);
    chip(.40, .50, .06, .5);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final swing = sin(t * 2 * pi) * (destroy ? .16 : .06);
    if (destroy) _brick(canvas, w);

    canvas.save();
    canvas.translate(w * .5, w * .5);
    canvas.rotate(-35 * pi / 180 + swing);
    canvas.translate(-w * .5, -w * .5);
    // wooden handle
    final handle = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * .43, w * .26, w * .14, w * .70),
      Radius.circular(w * .05),
    );
    canvas.drawRRect(
      handle,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFD9A066), Color(0xFF8D5524)],
        ).createShader(Rect.fromLTWH(w * .43, 0, w * .14, w)),
    );
    canvas.drawRRect(
      handle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * .045
        ..color = _ink,
    );
    // steel head
    final headRect = Rect.fromLTWH(w * .20, w * .05, w * .60, w * .28);
    final head = RRect.fromRectAndRadius(headRect, Radius.circular(w * .06));
    canvas.drawRRect(
      head,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF2F6F9), Color(0xFF9FB1BA), Color(0xFF546E7A)],
        ).createShader(headRect),
    );
    canvas.drawRRect(
      head,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * .045
        ..color = _ink,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * .26, w * .09, w * .48, w * .05),
        Radius.circular(w * .025),
      ),
      Paint()..color = const Color(0xAAFFFFFF),
    );
    for (final x in [.32, .68]) {
      canvas.drawLine(
        Offset(w * x, w * .06),
        Offset(w * x, w * .32),
        Paint()
          ..strokeWidth = w * .025
          ..color = const Color(0x66263238),
      );
    }
    canvas.restore();

    if (destroy) {
      // impact burst where the head hits the brick
      final k = 1 + .25 * sin(t * 4 * pi);
      final c = Offset(w * .30, w * .58);
      canvas.drawPath(
        _starPath(c, w * .13 * k, w * .05 * k, 8, t * pi),
        Paint()..color = const Color(0xFFFFD740),
      );
      canvas.drawCircle(c, w * .035, Paint()..color = Colors.white);
    } else {
      // green arrow badge
      final c = Offset(w * .79, w * .24);
      final br = w * .21;
      canvas.drawCircle(
        c,
        br,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFB2F26B), Color(0xFF2E9E3A)],
          ).createShader(Rect.fromCircle(center: c, radius: br)),
      );
      canvas.drawCircle(
        c,
        br,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * .05
          ..color = Colors.white,
      );
      canvas.drawCircle(
        c,
        br + w * .025,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * .02
          ..color = const Color(0xFF1B5E20),
      );
      final bob = sin(t * 2 * pi) * w * .015;
      final a = Path()
        ..moveTo(c.dx, c.dy - w * .12 - bob)
        ..lineTo(c.dx + w * .11, c.dy - bob)
        ..lineTo(c.dx + w * .045, c.dy - bob)
        ..lineTo(c.dx + w * .045, c.dy + w * .11 - bob)
        ..lineTo(c.dx - w * .045, c.dy + w * .11 - bob)
        ..lineTo(c.dx - w * .045, c.dy - bob)
        ..lineTo(c.dx - w * .11, c.dy - bob)
        ..close();
      canvas.drawPath(a, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _HammerIconPainter old) => old.t != t;
}

/// ARMY: two crossed swords over a blue shield with a gold star.
class _ArmyIconPainter extends CustomPainter {
  _ArmyIconPainter(this.t);
  final double t;

  static const _ink = Color(0xFF1F2A44);

  void _sword(Canvas canvas, double w, Offset tip, Offset pommel) {
    final d = pommel - tip;
    final len = d.distance;
    final u = d / len;
    final perp = Offset(-u.dy, u.dx);
    final guard = tip + u * (len * .77);
    Paint line(Color c, double sw) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = sw
      ..color = c;
    // handle
    canvas.drawLine(guard, pommel, line(_ink, w * .13));
    canvas.drawLine(guard, pommel, line(const Color(0xFF9A5B2B), w * .07));
    // blade
    canvas.drawLine(tip, guard, line(_ink, w * .15));
    canvas.drawLine(tip, guard, line(const Color(0xFFF4F7FA), w * .085));
    canvas.drawLine(tip, guard, line(const Color(0x66607D8B), w * .025));
    // cross guard
    final g1 = guard - perp * (w * .13);
    final g2 = guard + perp * (w * .13);
    canvas.drawLine(g1, g2, line(_ink, w * .14));
    canvas.drawLine(g1, g2, line(const Color(0xFFFFC107), w * .08));
    // pommel
    canvas.drawCircle(pommel, w * .075, Paint()..color = _ink);
    canvas.drawCircle(
      pommel,
      w * .045,
      Paint()..color = const Color(0xFFFFC107),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final shield = Path()
      ..moveTo(w * .50, w * .08)
      ..lineTo(w * .86, w * .22)
      ..quadraticBezierTo(w * .86, w * .68, w * .50, w * .97)
      ..quadraticBezierTo(w * .14, w * .68, w * .14, w * .22)
      ..close();
    canvas.drawPath(
      shield,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF5AA9F5), Color(0xFF1565C0), Color(0xFF0D3B8C)],
        ).createShader(Rect.fromLTWH(0, 0, w, w)),
    );
    canvas.save();
    canvas.clipPath(shield);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w * .5, w),
      Paint()..color = const Color(0x2EFFFFFF),
    );
    canvas.restore();
    canvas.drawPath(
      shield,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * .06
        ..strokeJoin = StrokeJoin.round
        ..color = _ink,
    );

    _sword(canvas, w, Offset(w * .92, w * .08), Offset(w * .25, w * .86));
    _sword(canvas, w, Offset(w * .08, w * .08), Offset(w * .75, w * .86));

    // gold star between the blades, twinkling
    final k = .85 + .15 * sin(t * 2 * pi);
    final star = _starPath(
      Offset(w * .5, w * .27),
      w * .12 * k,
      w * .05 * k,
      5,
    );
    canvas.drawPath(star, Paint()..color = const Color(0xFFFFD54F));
    canvas.drawPath(
      star,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * .025
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFFB26A00),
    );
  }

  @override
  bool shouldRepaint(covariant _ArmyIconPainter old) => old.t != t;
}

/// Hides the phone's top bar and bottom buttons (immersive sticky mode).
Future<void> enterFullscreen() =>
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

const int gridSize = 20;
const int maxLevel = 12;
const double cell = 40;

// resources
const GIcon coinIcon = GIcon.coin;
const GIcon foodIcon = GIcon.food;
const Color coinColor = Color(0xFFFFC107);
const Color foodColor = Color(0xFFFF7043);
const Color barColor = Color(0xFF263238);

// ------------------------------------------------------------- game tuning
// Every balance number lives here so you can tweak the pace in one place.
class Tune {
  // upgrade time = base * growth^(level-1) seconds (level 1->2 = 1 min,
  // level 11->12 = about 6 hours; one building 1->12 = about 13.5 hours)
  static const double upgradeBaseSecs = 60;
  static const double upgradeGrowth = 1.8;
  // upgrade price = base * growth^(level-1) coins
  static const double costBase = 100;
  static const double costGrowth = 1.6;
  // demolishing a building gives back this share of everything it cost
  // (build price + every upgrade paid)
  static const double refundShare = 0.5;
  // soldiers with no Army Hall bed eat this much more (0.5 = +50%)
  static const double homelessEatBonus = 0.5;
  // price of the smallest food pack (coin): below this we cannot buy food
  static const int minFoodPack = 50;
  // the Food Hall man goes shopping when food would last less than this
  static const int lowFoodSecs = 120;
  // a full farm / mine that nobody emptied for this long gets a collector
  static const int autoCollectSecs = 60;
  // walking speed of the helpers (pixels per second)
  static const double helperSpeed = 70;
  // soldiers leave one by one: every N seconds while nothing can feed them
  static const int leaveEverySecs = 30;
}

// 75s / 12m 05s / 5h 56m
String fmtDur(int secs) {
  secs = max(0, secs);
  if (secs < 60) return '${secs}s';
  if (secs < 3600) {
    return '${secs ~/ 60}m ${(secs % 60).toString().padLeft(2, '0')}s';
  }
  if (secs < 86400) return '${secs ~/ 3600}h ${(secs % 3600) ~/ 60}m';
  return '${secs ~/ 86400}d ${(secs % 86400) ~/ 3600}h';
}

// ---------------------------------------------------------------- buildings

enum BType {
  townHall,
  coinMine,
  foodFarm,
  armyHall,
  coinHall,
  foodHall,
  cannon,
  archerTower,
  laboratory,
}

class BInfo {
  const BInfo({
    required this.name,
    required this.size,
    required this.coin,
    required this.food,
    required this.color,
    required this.icon,
    this.produces,
    this.w,
    this.h,
  });
  final String name;
  final int size; // size x size cells (the longer side for a rectangle)
  final int? w, h; // only for rectangles: width x height in cells
  int get cw => w ?? size; // width in cells
  int get ch => h ?? size; // height in cells
  final int coin; // build cost
  final int food; // build cost
  final Color color;
  final GIcon icon;
  final String? produces; // 'coin' | 'food' | null
}

const Map<BType, BInfo> infos = {
  BType.townHall: BInfo(
    name: 'Town Hall',
    size: 2,
    coin: 0,
    food: 0,
    color: Color(0xFF8D6E63),
    icon: GIcon.townHall,
  ),
  BType.coinMine: BInfo(
    name: 'Coin Mine',
    size: 1,
    coin: 0,
    food: 75,
    color: Color(0xFFF9A825),
    icon: GIcon.coinMine,
    produces: 'coin',
  ),
  BType.foodFarm: BInfo(
    name: 'Food Farm',
    size: 1,
    coin: 75,
    food: 0,
    color: Color(0xFF43A047),
    icon: GIcon.foodFarm,
    produces: 'food',
  ),
  BType.armyHall: BInfo(
    name: 'Army Hall',
    size: 2,
    coin: 200,
    food: 0,
    color: Color(0xFFC62828),
    icon: GIcon.armyHall,
  ),
  BType.coinHall: BInfo(
    name: 'Coin Hall',
    size: 2,
    coin: 150,
    food: 0,
    color: Color(0xFFEF6C00),
    icon: GIcon.coinHall,
  ),
  BType.foodHall: BInfo(
    name: 'Food Hall',
    size: 2,
    coin: 150,
    food: 0,
    color: Color(0xFF6D4C41),
    icon: GIcon.foodHall,
  ),
  BType.cannon: BInfo(
    name: 'Cannon',
    size: 1,
    coin: 150,
    food: 0,
    color: Color(0xFF546E7A),
    icon: GIcon.cannon,
  ),
  BType.archerTower: BInfo(
    name: 'Archer Tower',
    size: 1,
    coin: 200,
    food: 0,
    color: Color(0xFF2E7D32),
    icon: GIcon.archerTower,
  ),
  // Train your soldiers to three levels (UnitTraining in battle_sim.dart).
  BType.laboratory: BInfo(
    name: 'Laboratory',
    size: 4, // the longer side
    w: 4, // 4 x 3 = 12 cells: 1 for the lab house + 11 for training
    h: 3,
    coin: 300,
    food: 0,
    color: Color(0xFF5C6BC0),
    icon: GIcon.laboratory,
  ),
};

class Building {
  Building(this.type, this.x, this.y) : lastCollect = DateTime.now();
  final BType type;
  int x, y; // not final: buildings can be moved
  int level = 1;
  DateTime lastCollect;
  DateTime? upgradeEnd;
  DateTime? upgradedAt; // when the last upgrade finished (level-up burst)

  BInfo get info => infos[type]!;
  bool get upgrading => upgradeEnd != null;
  // Storage of mines / farms. It grows with the level AND the perks, as does
  // the production speed, so a mine always takes the same time (200 s) to fill:
  // higher levels give MORE per load, not faster loads.
  int get capacity => (200 * level * prodMul(type, level)).round();
  // the "ready to collect" bubble shows after about 20 s of work (at least 10
  // coins), so it does not hide a high level building all the time
  int get readyAmount => max(10, (rate * 20).round());
  int get hallCap =>
      5 * level + hallHousingBonus(level); // units one Army Hall can hold
  int get storageCap =>
      (1000 * level * storageMul(type, level)).round(); // Coin / Food Hall
  // coins or food per second: the level times the perk bonus
  double get rate => level * prodMul(type, level);

  int get stored {
    if (info.produces == null) return 0;
    final secs = DateTime.now().difference(lastCollect).inSeconds;
    return min((secs * rate).floor(), capacity); // 1 per second per level
  }

  static int costAt(int lvl) =>
      ((Tune.costBase * pow(Tune.costGrowth, lvl - 1)) / 10).round() * 10;
  int get upgradeCost => costAt(level);
  // everything this building cost so far: build price + paid upgrades
  int get investedCoin {
    var c = info.coin;
    for (var l = 1; l < level; l++) {
      c += costAt(l);
    }
    return c;
  }

  int get refundCoin => (investedCoin * Tune.refundShare).floor();
  int get refundFood => (info.food * Tune.refundShare).floor();
  // slow, so the whole village takes days: x1.8 longer for every level
  Duration get upgradeTime => Duration(
    seconds: (Tune.upgradeBaseSecs * pow(Tune.upgradeGrowth, level - 1))
        .round(),
  );
  // when a producer became full (null = not full); used by the auto-collector
  DateTime? fullSince;

  // extra builders hired for the current upgrade (0 = just the first one)
  int builders = 0;
  static const int maxBuilders = 2; // 1 + 2 = 3 builders at most
  // like in real life more builders = faster: 1 builder x1.0, 2 -> x1.5, 3 -> x2.0
  static double speedFor(int extra) => 1.0 + 0.5 * extra;
  double get buildSpeed => speedFor(builders);

  /// Coin you get back if the running upgrade is cancelled now. The builders
  /// have already worked for part of the time and must be paid for it, so only
  /// the price of the work that is still LEFT comes back (hired builders are
  /// not refunded).
  int get cancelRefund {
    final end = upgradeEnd;
    if (end == null) return 0;
    final total = upgradeTime.inMilliseconds;
    if (total <= 0) return 0;
    final workLeft = end.difference(DateTime.now()).inMilliseconds * buildSpeed;
    return (upgradeCost * (workLeft / total).clamp(0.0, 1.0)).floor();
  }

  int get hireCost => (50 + 25 * level) * (builders + 1);
}

// -------------------------------------------------------------------- units

enum UType {
  swordsman,
  spearman,
  archer,
  rifleman,
  artillery,
  cavalry,
  elephant,
  dragon,
  king,
  queen,
}

class UInfo {
  const UInfo({
    required this.name,
    required this.role,
    required this.cost,
    required this.eat,
    required this.make,
    required this.limit,
    required this.icon,
    required this.color,
  });
  final String name;
  final String role; // short description shown in the shop
  final int cost; // coin
  final double eat; // food eaten per second
  final double make; // food produced per second
  final int limit; // max owned, 0 = no limit
  final GIcon icon;
  final Color color;
}

final Map<UType, UInfo> uinfos = {
  UType.swordsman: UInfo(
    name: 'Swordsman',
    role: 'Sturdy fighter with sword and shield',
    cost: 50,
    eat: 0.10,
    make: 0,
    limit: 0,
    icon: GIcon.swordsman,
    color: Color(0xFF1E88E5),
  ),
  UType.spearman: UInfo(
    name: 'Spearman',
    role: 'Long reach, thrusts at foes',
    cost: 60,
    eat: 0.10,
    make: 0,
    limit: 0,
    icon: GIcon.spearman,
    color: Color(0xFF00897B),
  ),
  UType.archer: UInfo(
    name: 'Archer',
    role: 'Shoots arrows from far away',
    cost: 70,
    eat: 0.12,
    make: 0,
    limit: 0,
    icon: GIcon.archer,
    color: Color(0xFF43A047),
  ),
  UType.rifleman: UInfo(
    name: 'Rifleman',
    role: 'Fires a rifle from far away, hits hard',
    cost: 110,
    eat: 0.15,
    make: 0,
    limit: 0,
    icon: GIcon.rifleman,
    color: Color(0xFF8D7B4A),
  ),
  UType.artillery: UInfo(
    name: 'Artilleryman',
    role: 'Cannon crew, fires cannon balls',
    cost: 120,
    eat: 0.18,
    make: 0,
    limit: 0,
    icon: GIcon.artillery,
    color: Color(0xFFE64A19),
  ),
  UType.cavalry: UInfo(
    name: 'Cavalryman',
    role: 'Fast knight on a horse with a lance',
    cost: 150,
    eat: 0.25,
    make: 0,
    limit: 0,
    icon: GIcon.cavalry,
    color: Color(0xFF7E57C2),
  ),
  UType.elephant: UInfo(
    name: 'Elephant Rider',
    role: 'Mighty war elephant with a rider',
    cost: 300,
    eat: 0.35,
    make: 0,
    limit: 0,
    icon: GIcon.elephant,
    color: Color(0xFF78909C),
  ),
  UType.dragon: UInfo(
    name: 'Dragon',
    role: 'Flying beast that breathes fire',
    cost: 400,
    eat: 0.40,
    make: 0,
    limit: 0,
    icon: GIcon.dragon,
    color: Color(0xFF43A047),
  ),
  UType.king: UInfo(
    name: 'King',
    role: 'Rules the village (only one)',
    cost: 500,
    eat: 0.25,
    make: 0,
    limit: 1,
    icon: GIcon.king,
    color: Color(0xFFFFA000),
  ),
  UType.queen: UInfo(
    name: 'Queen',
    role: 'Rules the village (only one)',
    cost: 500,
    eat: 0.25,
    make: 0,
    limit: 1,
    icon: GIcon.queen,
    color: Color(0xFFF06292),
  ),
};

// ---- The Laboratory is a training AREA of 4 x 3 = 12 cells and it moves as
// ONE piece (BInfo has w: 4, h: 3, so nothing else can be built on it):
//   1 cell  (top-left): the Laboratory house itself
//   11 cells: the training yard. Eight cells are the zones of the eight
//             soldier types (one cell each); the last three cells hold a
//             well, a weapon rack and a banner.
//   . L 1 2 | the L cell is the house, the numbers are the zones
//   3 4 5 6 | (the cells after zone 8 are decoration)
//   7 d d d
const int labW = 4, labH = 3; // the whole area, in cells
const int labCells = labW * labH; // 12
const int labYardCells = labCells - 1; // 11 cells for training
/// The 11 yard cells as [column, row], in reading order (cell 0,0 is the house).
const List<List<int>> labYard = [
  [1, 0],
  [2, 0],
  [3, 0],
  [0, 1],
  [1, 1],
  [2, 1],
  [3, 1],
  [0, 2],
  [1, 2],
  [2, 2],
  [3, 2],
];

/// The whole Laboratory area of [lab] in world pixels.
Rect labAreaRect(Building lab) =>
    Rect.fromLTWH(lab.x * cell, lab.y * cell, labW * cell, labH * cell);

/// The Laboratory house itself: one cell.
Rect labHouseRect(Building lab) =>
    Rect.fromLTWH(lab.x * cell, lab.y * cell, cell, cell);

/// Yard cell number [i] (0..10) of [lab] in world pixels.
Rect labYardCell(Building lab, int i) => Rect.fromLTWH(
  (lab.x + labYard[i][0]) * cell,
  (lab.y + labYard[i][1]) * cell,
  cell,
  cell,
);

/// Where soldier number [k] of type [t] stands while it trains.
Offset trainSlot(Building lab, UType t, int k) {
  final z = labYardCell(
    lab,
    UType.values.where((u) => !isRuler(u)).toList().indexOf(t),
  );
  final shift = min(k ~/ 6, 2) * 5.0; // more than 6: a second line
  return Offset(
    z.left + 9 + (k % 3) * 11 + shift,
    z.top + 19 + ((k ~/ 3) % 2) * 13,
  );
}

// One little person walking around the village (the army you can see).
class Agent {
  Agent(this.type, this.home);
  final UType type;
  final int home; // which hall / farm it belongs to
  Offset pos = Offset.zero; // feet position, world pixels
  Offset target = Offset.zero;
  bool flip = false; // true = facing left
  double aim = 0; // weapon angle while shooting (battles)
  bool moving = false;
  double walk = 0; // gait phase
  double wait = 0.4; // seconds of standing still left
  double act = -1; // 0..1 attack / work animation, -1 = none
  double age = 0; // seconds since it appeared (pop-in)
  bool training = false; // chosen to train at the Laboratory right now
  Offset? trainAt; // its training place
  double trainPct = -1; // 0..1 training progress (-1 = none)
  bool boarded = false; // on the ship (not drawn on the map)
  int boardStep = -1; // >= 0: walking along the road / pier to or from the ship
  bool returning = false; // true = walking home from the ship

  void place(double x, double y) => pos = Offset(x, y);

  bool get big =>
      type == UType.cavalry ||
      type == UType.artillery ||
      type == UType.elephant ||
      type == UType.dragon;

  double get speed {
    switch (type) {
      case UType.cavalry:
        return 90;
      case UType.dragon:
        return 55;
      case UType.elephant:
        return 32;
      case UType.artillery:
        return 30;
      case UType.king:
      case UType.queen:
        return 28;
      default:
        return 40;
    }
  }

  double get actLen {
    switch (type) {
      case UType.swordsman:
        return 1.1;
      case UType.spearman:
        return 1.2;
      case UType.archer:
        return 2.2;
      case UType.rifleman:
        return 1.7;
      case UType.artillery:
        return 2.8;
      case UType.cavalry:
        return 1.6;
      case UType.dragon:
        return 2.4;
      case UType.elephant:
        return 2.0;
      case UType.king:
      case UType.queen:
        return 1.8; // the same for both, so they swing together
    }
  }
}

// A villager with a job: walks from stop to stop, then does something.
// kind 'food' = the Food Hall man who fetches coin and buys food,
// kind 'collect' = the helper who empties a farm / mine nobody visited.
class Helper {
  Helper(this.kind, this.body, this.stops, this.onArrive, {this.target});
  final String kind;
  final Agent body;
  final List<Offset> stops;
  final void Function(int stop) onArrive;
  final Building? target;
  int i = 0;
  double speed = Tune.helperSpeed; // pixels per second
  double wait = 0; // seconds to stand still (loading the cart)
  String cargo = ''; // '', 'coin' or 'food': what the cart carries
  int carried = 0; // amount on the cart, not yet in the hall
  void Function()? cancel; // drop the load in the hall (raid starts)
  bool get pushesCart => kind == 'collect';
  bool get rides => kind == 'food'; // horse-drawn cart
}

// floating "+N" that pops out of a building when you collect
class Floater {
  Floater(this.pos, this.icon, this.amount) : start = DateTime.now();
  final Offset pos; // world position (pixels on the map)
  final GIcon icon;
  final int amount;
  final DateTime start;
}

// ----------------------------------------------------------------- widgets

Widget badge(GIcon icon, Color color, {double size = 24}) =>
    GameIcon(icon, size: size);

/// A small name tag above the King/Queen. In a fight [hp] (0..1) adds a
/// health bar inside the tag.
void nameTag(
  Canvas canvas,
  String text,
  Offset above,
  Color accent, {
  double? hp,
  int? level, // the royal's level (= Town Hall level)
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: level != null ? 'Lv $level  $text' : text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 10,
        fontWeight: FontWeight.w800,
      ),
    ),
    maxLines: 1,
    ellipsis: '…',
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: 90);
  final w = max(tp.width + 12, hp != null ? 40.0 : 0.0);
  final h = hp != null ? 20.0 : 14.0;
  final rect = Rect.fromCenter(
    center: above - Offset(0, hp != null ? 3 : 0),
    width: w,
    height: h,
  );
  final rr = RRect.fromRectAndRadius(rect, const Radius.circular(8));
  canvas.drawRRect(rr, Paint()..color = const Color(0xCC263238));
  canvas.drawRRect(
    rr,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = accent,
  );
  tp.paint(canvas, Offset(rect.center.dx - tp.width / 2, rect.top + 1.5));
  if (hp != null) {
    final f = hp.clamp(0.0, 1.0).toDouble();
    final bar = Rect.fromLTWH(rect.left + 4, rect.bottom - 7, w - 8, 4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bar, const Radius.circular(2)),
      Paint()..color = const Color(0xFF000000),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(bar.left, bar.top, bar.width * f, bar.height),
        const Radius.circular(2),
      ),
      Paint()
        ..color = f > 0.5
            ? const Color(0xFF66BB6A)
            : f > 0.25
            ? const Color(0xFFFFCA28)
            : const Color(0xFFEF5350),
    );
  }
}

String perMin(double perSec) => (perSec * 60).toStringAsFixed(0);

// ---------------------------------------------------------------------- app

class MyApp extends StatefulWidget {
  const MyApp({super.key});
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  late final Widget firstScreen;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Sound.prewarm(); // phone: prepare all sounds before any fight
    // a saved game: go straight into it (no start screen). The start screen
    // only shows the very first time, or after a save is cleared.
    final d = SaveGame.data;
    if (d != null) {
      Profile.name = (d['name'] as String?) ?? 'Player';
      Profile.isQueen = (d['queen'] as bool?) ?? false;
      Profile.difficulty = 1; // one level only: Normal
      Profile.seenGuide = true;
      applyProfile();
      SaveGame.resume = true;
      firstScreen = const GameScreen();
    } else {
      firstScreen = const StartScreen();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Android shows the bars again after a dialog, the keyboard or when you
  // come back to the app: hide them again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      enterFullscreen();
      Sound.resume();
    } else {
      Sound.suspend(); // phone left alone: no sound at all
    }
  }

  @override
  void didChangeMetrics() => enterFullscreen();

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme:
        ThemeData(
          colorSchemeSeed: Colors.green,
          useMaterial3: true,
          // normal (proportional) digits and no extra letter gaps, so numbers
          // like 2301 do not look spaced out
        ).copyWith(
          textTheme:
              ThemeData(
                colorSchemeSeed: Colors.green,
                useMaterial3: true,
              ).textTheme.apply(
                fontFamilyFallback: const ['Roboto', 'Arial', 'sans-serif'],
              ),
        ),
    // every touch / click also wakes up the sound (browsers block sound until
    // the player touches the page once)
    builder: (context, child) => Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => Sound.wake(),
      child: DefaultTextStyle.merge(
        style: const TextStyle(
          letterSpacing: 0,
          fontFeatures: [FontFeature.proportionalFigures()],
        ),
        // browser held upright: turn the game so it stays horizontal
        child: ForceLandscape(child: child!),
      ),
    ),
    home: SplashScreen(next: firstScreen), // loading picture first
  );
}

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  int coin = 500;
  double food = 300;
  final Map<UType, int> units = {
    UType.swordsman: 1,
    UType.spearman: 1,
    UType.archer: 1,
    UType.rifleman: 0,
    UType.artillery: 0,
    UType.cavalry: 0,
    UType.elephant: 0,
    UType.dragon: 0,
    // only the ruler you chose lives in the Town Hall (see Profile.owns)
    UType.king: Profile.isQueen ? 0 : 1,
    UType.queen: Profile.isQueen ? 1 : 0,
  };
  final List<Agent> agents = []; // the people you can see on the map
  final Random rng = Random();
  late final Ticker ticker; // moves the agents every frame
  Duration lastFrame = Duration.zero;
  final List<Building> buildings = [
    Building(BType.townHall, 9, 9),
    Building(BType.armyHall, 6, 9),
    Building(BType.coinMine, 12, 9),
    Building(BType.foodFarm, 12, 11),
    Building(BType.coinHall, 9, 12),
    Building(BType.foodHall, 6, 12),
  ];

  final List<Floater> floaters = [];
  // level-up reward cards waiting to be shown (the first one is on screen)
  final List<LevelUpReward> rewardQueue = [];
  LevelUpReward? get levelReward =>
      rewardQueue.isEmpty ? null : rewardQueue.first;
  final Map<int, int> raidStars = {}; // best stars for each enemy village

  // enemy armies that attack YOUR village every 5-10 minutes (defense.dart)
  DefenseSim? defense;
  late DateTime nextRaid;
  bool raidWarned = false;
  int raidsFaced = 0;
  Building? tagged; // building whose level tag is showing
  Building? menuB; // building whose action bubbles are showing
  Building? detailB; // building whose glass detail card is open
  bool detailRight = true; // which side the detail card sits on
  DateTime? taggedAt;
  // what the player tapped last: its attack range is drawn as a circle
  Building? rangeB; // a cannon / archer tower
  Agent? rangeA; // a soldier, archer, cannon crew, knight or the king

  BType? selected; // building type currently being placed
  Timer? timer;
  late final AnimationController anim; // drives the building animations
  int starveSecs = 0;
  final List<Helper> helpers = []; // food man / collectors on the map
  bool menuOpen = false; // menu / help open = the game is paused
  int lastLostBuildings = 0; // smashed for good in the last raid

  // dragging state
  Building? dragging;
  int grabDx = 0, grabDy = 0, oldX = 0, oldY = 0;
  bool dragValid = true;

  final TransformationController tc = TransformationController();

  // zoom-to-fit helpers (so you can zoom out and see the whole village)
  static const double gridPx = gridSize * cell;
  static const double worldMargin = 8 * cell; // scenery you can zoom out to see
  static const double fitPadX = 40; // scenery on the right when fitted
  static const double fitPadL = 250; // left: river bank, shop stall and ship
  static const double fitPadY = 2 * cell; // scenery above and below when fitted
  double fitScale = 0.5;
  double viewW = 0, viewH = 0;
  bool viewReady = false;
  // the village is centred inside the safe area, below the floating HUD
  double fitInL = 0, fitInR = 0, fitInT = 0, fitInB = 0;

  Matrix4 fitMatrix() {
    final total = (fitPadL + gridPx + fitPadX) * fitScale;
    final availW = viewW - fitInL - fitInR;
    final availH = viewH - fitInT - fitInB;
    var dx = fitInL + (availW - total) / 2 + fitPadL * fitScale;
    var dy = fitInT + (availH - gridPx * fitScale) / 2;
    // never show past the painted scenery (that would be black)
    final loX = viewW - (gridPx + backdropPad) * fitScale;
    final hiX = backdropPad * fitScale;
    final loY = viewH - (gridPx + backdropPad) * fitScale;
    final hiY = backdropPad * fitScale;
    if (loX <= hiX) dx = dx.clamp(loX, hiX).toDouble();
    if (loY <= hiY) dy = dy.clamp(loY, hiY).toDouble();
    return Matrix4.identity()
      ..translate(dx, dy)
      ..scale(fitScale);
  }

  // ------------------------------------------------------------ army maths

  /// The level of your King and Queen is the level of your Town Hall: upgrade
  /// the Town Hall and both become stronger (hit points and damage).
  int get townHallLevel {
    for (final b in buildings) {
      if (b.type == BType.townHall) return b.level;
    }
    return 1;
  }

  int get totalUnits {
    var n = 0;
    units.forEach((t, c) {
      if (!isRuler(t)) n += c; // the King and the Queen live in the Town Hall
    });
    return n;
  }

  // the highest Army Hall level decides which units you may buy
  int get bestHallLevel => buildings
      .where((b) => b.type == BType.armyHall)
      .fold(0, (a, b) => max(a, b.level));

  int get totalCap => buildings
      .where((b) => b.type == BType.armyHall)
      .fold(0, (a, b) => a + b.hallCap);

  // soldiers without a bed (Army Hall lost or too small) eat extra
  double get eatMul {
    final count = totalUnits;
    if (count == 0) return 1.0;
    final homeless = max(0, count - totalCap);
    return 1.0 + Tune.homelessEatBonus * homeless / count;
  }

  double get netFood {
    double n = 0;
    final mul = eatMul;
    units.forEach((t, c) => n += c * (uinfos[t]!.make - uinfos[t]!.eat * mul));
    // soldiers that train eat more while they train
    for (final e in UnitTraining.jobs.entries) {
      n -= uinfos[e.key]!.eat * UnitTraining.extraEat * e.value.n * mul;
    }
    return n;
  }

  // storage: the Town Hall holds 500, every Coin / Food Hall adds more
  int get coinCap =>
      500 +
      townHallStorageBonus(townHallLevel) +
      buildings
          .where((b) => b.type == BType.coinHall)
          .fold(0, (a, b) => a + b.storageCap);

  int get foodCap =>
      500 +
      townHallStorageBonus(townHallLevel) +
      buildings
          .where((b) => b.type == BType.foodHall)
          .fold(0, (a, b) => a + b.storageCap);

  // how many units live in this hall (halls fill in order)
  int housedIn(Building hall) {
    var before = 0;
    for (final h in buildings.where((b) => b.type == BType.armyHall)) {
      if (identical(h, hall)) break;
      before += h.hallCap;
    }
    return min(hall.hallCap, max(0, totalUnits - before));
  }

  bool get anyReady => buildings.any(
    (b) =>
        b.info.produces != null &&
        b.stored >= b.readyAmount &&
        !helpers.any((h) => h.target == b),
  );

  // ---------------------------------------------------------------- saving

  int _saveCountdown = 0;

  Map<String, dynamic> toSave() => {
    'v': 1,
    'name': Profile.name,
    'queen': Profile.isQueen,
    'difficulty': Profile.difficulty,
    'coin': coin,
    'food': food,
    'units': {for (final e in units.entries) e.key.name: e.value},
    'buildings': [
      for (final b in buildings)
        {
          't': b.type.name,
          'x': b.x,
          'y': b.y,
          'l': b.level,
          'c': b.lastCollect.millisecondsSinceEpoch,
          'u': b.upgradeEnd?.millisecondsSinceEpoch,
          'b': b.builders,
        },
    ],
    'stars': {for (final e in raidStars.entries) '${e.key}': e.value},
    'fails': {for (final e in raidFails.entries) '${e.key}': e.value},
    'raids': raidsFaced,
    'frontier': raidFrontier(raidStars),
    'ship': ShipUpgrade.level,
    'training': UnitTraining.toJson(),
    'daily': DailyQuests.toJson(),
  };

  void saveNow() {
    SaveGame.recordBest(raidFrontier(raidStars));
    SaveGame.write(toSave());
  }

  /// Puts the saved game back. Mines and farms keep filling while the game is
  /// closed, and upgrades finish in the meantime.
  void restoreSave(Map<String, dynamic> d) {
    coin = (d['coin'] as num).toInt();
    food = (d['food'] as num).toDouble();
    (d['units'] as Map).forEach((k, v) {
      final t = UType.values.asNameMap()[k as String];
      if (t != null) units[t] = (v as num).toInt();
    });
    final list = <Building>[];
    for (final m in (d['buildings'] as List)) {
      final t = BType.values.asNameMap()[m['t'] as String];
      if (t == null) continue;
      final b = Building(t, (m['x'] as num).toInt(), (m['y'] as num).toInt());
      b.level = (m['l'] as num).toInt();
      b.lastCollect = DateTime.fromMillisecondsSinceEpoch(
        (m['c'] as num).toInt(),
      );
      if (m['u'] != null) {
        b.upgradeEnd = DateTime.fromMillisecondsSinceEpoch(
          (m['u'] as num).toInt(),
        );
      }
      b.builders = (m['b'] as num?)?.toInt() ?? 0;
      list.add(b);
    }
    if (list.isNotEmpty) {
      buildings
        ..clear()
        ..addAll(list);
    }
    raidStars.clear();
    (d['stars'] as Map).forEach((k, v) {
      raidStars[int.parse(k as String)] = (v as num).toInt();
    });
    raidFails.clear();
    (d['fails'] as Map).forEach((k, v) {
      raidFails[int.parse(k as String)] = (v as num).toInt();
    });
    raidsFaced = (d['raids'] as num?)?.toInt() ?? 0;
    ShipUpgrade.level = ((d['ship'] as num?)?.toInt() ?? 0).clamp(
      0,
      ShipUpgrade.maxLevel,
    );
    UnitTraining.fromJson(d['training'], units);
    DailyQuests.fromJson(d['daily']);
  }

  // ------------------------------------------------------------- lifecycle

  @override
  void initState() {
    super.initState();
    anim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 20),
    )..repeat();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    ticker = createTicker(onFrame)..start();
    if (SaveGame.resume && SaveGame.data != null) {
      SaveGame.resume = false;
      try {
        restoreSave(SaveGame.data!);
      } catch (_) {
        // a broken save: just play with the new village
      }
    }
    DailyQuests.ensureToday(hasLab: hasLab, townHallLevel: townHallLevel);
    syncAgents();
    scheduleRaid();
    Ambience.start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !Profile.seenGuide) {
        Profile.seenGuide = true;
        showGuide();
      } else if (mounted && DailyQuests.canClaimDaily) {
        showQuests(); // the daily gift is waiting
      }
    });
  }

  // --------------------------------------------------------- army on the map

  void onFrame(Duration elapsed) {
    if (menuOpen || Sound.suspended) {
      lastFrame = elapsed; // paused
      return;
    }
    final dt = ((elapsed - lastFrame).inMicroseconds / 1e6)
        .clamp(0.0, 0.1)
        .toDouble();
    lastFrame = elapsed;
    rulerLevel = townHallLevel;
    final d = defense;
    if (d != null) {
      var left = dt;
      while (left > 0) {
        final h = min(0.05, left);
        d.step(h);
        left -= h;
      }
      playDefenseFx(d);
      if (d.done) endDefense();
    }
    stepAgents(dt);
    stepHelpers(dt);
  }

  bool freeAt(Offset p) {
    final cx = (p.dx / cell).floor();
    final cy = (p.dy / cell).floor();
    if (cx < 0 || cy < 0 || cx >= gridSize || cy >= gridSize) return false;
    final b = buildingAt(cx, cy);
    if (b == null) return true;
    // the training yard of the Laboratory is open ground: only the house blocks
    return b.type == BType.laboratory && !(cx == b.x && cy == b.y);
  }

  Offset freeSpot(Offset p) {
    if (freeAt(p)) return p;
    for (var ring = 1; ring <= 8; ring++) {
      for (var k = 0; k < 8; k++) {
        final ang = k * pi / 4;
        final q = p + Offset(cos(ang), sin(ang)) * (ring * cell * 0.8);
        if (freeAt(q)) return q;
      }
    }
    return p;
  }

  // the building an agent hangs around: army -> Army Hall,
  // king -> Town Hall
  Offset anchorOf(Agent a) {
    final halls = buildings.where((x) => x.type == BType.armyHall).toList();
    final hall = buildings.where((x) => x.type == BType.townHall).toList();
    Building? b;
    if (isRuler(a.type)) {
      b = hall.isEmpty ? null : hall.first;
    } else {
      b = halls.isNotEmpty ? halls[a.home % halls.length] : null;
      b ??= hall.isEmpty ? null : hall.first;
    }
    if (b == null) return const Offset(gridPx / 2, gridPx / 2);
    return Offset((b.x + b.info.cw / 2) * cell, (b.y + b.info.ch / 2) * cell);
  }

  void pickTarget(Agent a) {
    final c = anchorOf(a);
    final isKing = isRuler(a.type);
    final minR = isKing ? 38.0 : 44.0;
    final maxR = isKing ? 62.0 : 160.0; // the king never goes far from home
    for (var i = 0; i < 14; i++) {
      final ang = rng.nextDouble() * 2 * pi;
      final r = minR + rng.nextDouble() * (maxR - minR);
      final p = c + Offset(cos(ang), sin(ang)) * r;
      if (freeAt(p)) {
        a.target = p;
        return;
      }
    }
    a.target = a.pos;
    a.wait = 1;
  }

  // make the number of people on the map match the unit counts
  void syncAgents() {
    for (final t in UType.values) {
      final have = agents.where((a) => a.type == t).toList();
      final want = Profile.owns(t) ? units[t]! : 0;
      for (var i = have.length; i < want; i++) {
        final a = Agent(t, rng.nextInt(1000));
        // they walk out of the door of their hall
        a.pos = freeSpot(anchorOf(a) + const Offset(0, cell * 1.4));
        a.target = a.pos;
        agents.add(a);
      }
      for (var i = have.length; i > want; i--) {
        agents.remove(have[i - 1]);
      }
    }
  }

  // the way to the ship: out of the village, along the road, down the pier
  static final List<Offset> pierOut = [
    const Offset(-12, 259),
    const Offset(-146, 257),
    Offset(GamePainter.dockPos.dx, 257),
    Offset(GamePainter.dockPos.dx, 228), // the deck
  ];
  // ... and back home again
  static final List<Offset> pierBack = [
    Offset(GamePainter.dockPos.dx, 257),
    const Offset(-146, 257),
    const Offset(-12, 259),
    const Offset(12, 259),
  ];

  // soldiers run to the ship (they climb aboard at the end) or walk home
  void walkPier(Agent a, double dt) {
    final path = a.returning ? pierBack : pierOut;
    a.act = -1;
    a.moving = false;
    if (a.boardStep >= path.length) {
      a.boardStep = -1;
      if (a.returning) {
        a.returning = false;
        a.wait = 0.2;
      } else {
        a.boarded = true;
      }
      return;
    }
    // a little spread so they do not all walk on one single line
    final j = Offset((a.home % 7 - 3) * 2.5, (a.home % 5 - 2) * 2.0);
    final goal = path[a.boardStep] + j;
    final to = goal - a.pos;
    final dist = to.distance;
    final sp = max(a.speed, 40.0) * 2.2; // they run
    final step = sp * dt;
    if (dist <= step) {
      a.pos = goal;
      a.boardStep++;
      return;
    }
    a.pos += to / dist * step;
    a.moving = true;
    a.walk += dt * sp * 0.25;
    if (to.dx.abs() > 0.5) a.flip = to.dx < 0;
  }

  void stepAgents(double dt) {
    for (final a in agents) {
      a.age += dt;
      if (defense?.inFight(a) ?? false) continue; // defense.dart moves it
      if (a.boarded) continue; // sailing with the ship
      if (a.boardStep >= 0) {
        walkPier(a, dt); // running to / from the ship
        continue;
      }
      if (royalLinked(a)) continue; // the Queen is moved by syncRoyals
      if (a.training && a.trainAt != null) {
        stepTrainee(a, dt); // walks to the Laboratory and trains
        continue;
      }
      if (!freeAt(a.pos))
        a.pos = freeSpot(a.pos); // a building was dropped on it
      a.moving = false;
      if (a.act >= 0) {
        a.act += dt / a.actLen;
        if (a.act >= 1) {
          if (rng.nextDouble() < 0.4) {
            a.act = 0; // do it once more
          } else {
            a.act = -1;
            a.wait = 0.5 + rng.nextDouble() * 1.5;
          }
        }
        continue;
      }
      if (a.wait > 0) {
        a.wait -= dt;
        if (a.wait <= 0) pickTarget(a);
        continue;
      }
      final to = a.target - a.pos;
      final dist = to.distance;
      final step = a.speed * dt;
      if (dist <= step) {
        a.pos = a.target;
        if (rng.nextDouble() < 0.75) {
          a.act = 0; // show off: slash, thrust, shoot, fire...
          a.flip = rng.nextBool();
        } else {
          a.wait = 1 + rng.nextDouble() * 2;
        }
        continue;
      }
      final next = a.pos + to / dist * step;
      if (!freeAt(next)) {
        a.wait = 0.3; // a building is in the way: pick another spot
        continue;
      }
      a.pos = next;
      a.moving = true;
      a.walk += dt * a.speed * 0.25;
      if (to.dx.abs() > 0.5) a.flip = to.dx < 0;
    }
    syncRoyals(dt);
  }

  // ---- the King and the Queen move as a pair
  Agent? _royal(UType t) {
    for (final a in agents) {
      if (a.type == t) return a;
    }
    return null;
  }

  /// True while the Queen simply follows the King (not in a fight, not
  /// running to the ship).
  bool royalLinked(Agent a) {
    if (a.type != UType.queen) return false;
    final k = _royal(UType.king);
    if (k == null) return false;
    for (final r in [a, k]) {
      if (r.boarded || r.boardStep >= 0 || (defense?.inFight(r) ?? false)) {
        return false;
      }
    }
    return true;
  }

  /// The King leads. The Queen stays at his side and copies his walk, his
  /// weapon wave and the way he faces, so the two always move in unison.
  void syncRoyals(double dt) {
    final k = _royal(UType.king), q = _royal(UType.queen);
    if (k == null || q == null || !royalLinked(q)) return;
    var spot = k.pos + const Offset(-34, 2);
    if (!freeAt(spot)) spot = k.pos + const Offset(34, 2);
    if (!freeAt(spot)) spot = k.pos + const Offset(0, 26);
    if (!freeAt(spot)) spot = k.pos;
    final far = (q.pos - spot).distance;
    q.pos = far > 120 ? spot : Offset.lerp(q.pos, spot, min(1.0, dt * 6))!;
    q.moving = k.moving || far > 3;
    q.walk = k.walk;
    q.act = k.act;
    q.aim = k.aim;
    q.flip = k.flip;
    q.wait = k.wait;
    q.target = q.pos;
  }

  Agent? agentAt(Offset p) {
    Agent? best;
    var bd = 28.0;
    for (final a in agents) {
      if (a.boarded) continue;
      final d = (a.pos - const Offset(0, 18) - p).distance;
      if (d < bd) {
        bd = d;
        best = a;
      }
    }
    return best;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _toastEntry?.remove();
    saveNow();
    Ambience.stop();
    timer?.cancel();
    ticker.dispose();
    anim.dispose();
    tc.dispose();
    super.dispose();
  }

  DateTime _lastTickAt = DateTime.now();
  DateTime? _backgroundAt; // when the app left the screen

  // Phone left alone / screen off / another app on top: the whole game
  // stands still and goes quiet (fights, enemy raids, sounds, timers).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_backgroundAt != null) {
        final gap = DateTime.now().difference(_backgroundAt!);
        _backgroundAt = null;
        // the time away does not count: no raid comes "while we slept"
        nextRaid = nextRaid.add(gap);
        _lastTickAt = DateTime.now();
      }
      Sound.resume();
      if (mounted) Ambience.start();
    } else if (_backgroundAt == null) {
      _backgroundAt = DateTime.now();
      Sound.suspend();
      Ambience.stop();
      try {
        saveNow(); // the phone may close the app while it sleeps
      } catch (_) {}
    }
  }

  void tick() {
    if (menuOpen || Sound.suspended) {
      _lastTickAt = DateTime.now();
      return; // paused
    }
    final now = DateTime.now();
    final dt = now.difference(_lastTickAt);
    _lastTickAt = now;
    rulerLevel = townHallLevel;
    DailyQuests.ensureToday(hasLab: hasLab, townHallLevel: townHallLevel);
    // Building timers keep counting everywhere: in the village, while we
    // attack an enemy village and while an enemy attacks ours.
    // The enemy's next-attack timer stands still while we are away, so the
    // enemy never raids a village we are not in.
    if (away || shipBusy) nextRaid = nextRaid.add(dt);
    floaters.removeWhere((f) => now.difference(f.start).inSeconds >= 3);
    // a reward card closes by itself after a while
    if (!away && rewardQueue.isNotEmpty) {
      final shown = rewardQueue.first.shownAt ??= now;
      if (now.difference(shown).inSeconds >= 12) rewardQueue.removeAt(0);
    }
    for (final b in buildings) {
      if (b.upgradeEnd != null && now.isAfter(b.upgradeEnd!)) {
        b.level++;
        b.upgradeEnd = null;
        b.builders = 0;
        b.upgradedAt = now;
        if (!away) HapticFeedback.mediumImpact();
        if (wantsRewardCard(b.type, b.level)) {
          // a milestone: big celebration card instead of a small toast
          rewardQueue.add(LevelUpReward(b.type, b.level));
          if (!away) Sound.play(Sfx.levelUp);
          if (away) _missed.add('${b.info.name} is now Level ${b.level}');
        } else {
          toast(
            '${b.info.name} is now Level ${b.level}: '
            '${levelStyle(b.level, b.info.icon).feature}!',
          );
        }
      }
    }

    // everyone eats; food comes from the Food Farms
    final net = netFood;
    food = min(food + net, foodCap.toDouble());
    if (food <= 0) food = 0;
    autoFood(now, net);
    autoCollect(now);
    // soldiers leave one by one only when nothing can feed them any more:
    // no food, not enough coin for the smallest pack, nothing in the farms
    if (food <= 0 && net < 0 && !canAffordFood) {
      starveSecs++;
      if (starveSecs >= Tune.leaveEverySecs) {
        starveSecs = 0;
        loseUnit();
      }
    } else {
      starveSecs = 0;
    }
    raidTimer(now);
    syncAgents();
    trainTick();
    if (++_saveCountdown >= 5) {
      _saveCountdown = 0;
      saveNow(); // the game saves itself every 5 seconds
    }
    setState(() {});
  }

  // can we still get food from somewhere? (coin for a pack, or full farms)
  bool get canAffordFood {
    if (hasHelper('food')) return true; // the cart is on its way
    if (coin >= 50 && food < foodCap) return true;
    return buildings.any((b) => b.info.produces == 'food' && b.stored > 0);
  }

  // the unit that eats the most leaves first (the one we can afford least)
  void loseUnit() {
    UType? worst;
    for (final t in UType.values) {
      if (isRuler(t) || units[t]! <= 0) continue;
      if (worst == null || uinfos[t]!.eat > uinfos[worst]!.eat) worst = t;
    }
    if (worst == null) return;
    units[worst] = units[worst]! - 1;
    toast('A ${uinfos[worst]!.name} left the Army Hall because of hunger!');
  }

  // ------------------------------------------------------------ helpers

  Offset doorOf(Building b) {
    return Offset((b.x + b.info.cw / 2) * cell, (b.y + b.info.ch) * cell + 8);
  }

  Building? firstOf(BType t) {
    for (final b in buildings) {
      if (b.type == t) return b;
    }
    return null;
  }

  bool hasHelper(String kind) => helpers.any((h) => h.kind == kind);

  Agent _newBody(UType t, Offset at) {
    final a = Agent(t, 0);
    a.place(at.dx, at.dy);
    a.target = at;
    return a;
  }

  // Food is low: the man at the Food Hall walks to the Coin Hall, takes coin,
  // walks to the shop and buys food by himself, then walks home.
  void autoFood(DateTime now, double net) {
    if (defense != null || shipBusy || hasHelper('food')) return;
    if (net >= 0 || food >= foodCap) return;
    if (food > -net * Tune.lowFoodSecs) return; // enough for a while
    if (coin < 50) return; // nothing to pay with
    final home = firstOf(BType.foodHall) ?? firstOf(BType.townHall);
    final bank = firstOf(BType.coinHall) ?? firstOf(BType.townHall);
    if (home == null || bank == null) return;
    final shop = GamePainter.shopFoot + const Offset(0, 6);
    final start = doorOf(home);
    var held = 0; // coin on the cart, not spent yet
    // He rides a horse-drawn cart: Coin Hall (takes the coin), shop (pays,
    // loads the food), then home: the food is only stored when he arrives.
    late final Helper h;
    void deliver() {
      // the food goes into the Food Hall storage
      if (h.carried > 0) {
        final put = min(h.carried, max(0, (foodCap - food).floor()));
        h.carried = 0;
        if (put > 0) {
          setState(() {
            food += put;
            floaters.add(
              Floater(
                Offset((home.x + home.info.size / 2) * cell, home.y * cell + 4),
                foodIcon,
                put,
              ),
            );
          });
          Sound.play(Sfx.collect);
        }
      }
      // unspent coin goes back into the Coin Hall
      if (held > 0) {
        final back = held;
        held = 0;
        setState(() => coin = min(coin + back, max(coin, coinCap)));
      }
      h.cargo = '';
    }

    h = Helper(
      'food',
      _newBody(UType.spearman, start),
      [doorOf(bank), shop, start],
      (stop) {
        if (stop == 0) {
          // takes the coin out of the Coin Hall: the biggest pack we afford
          final price = coin >= 200 ? 200 : 50;
          if (coin >= price) {
            setState(() => coin -= price);
            held = price;
            h.cargo = 'coin'; // he leaves with coin ...
          }
          h.wait = 1.2; // loading the coin
        } else if (stop == 1) {
          if (held > 0 && food < foodCap) {
            // ... pays at the shop and loads the food
            h.carried = held == 200 ? 500 : 100;
            held = 0;
            h.cargo = 'food'; // ... and comes back with food
            Sound.play(Sfx.buy);
          } else {
            h.cargo = held > 0 ? 'coin' : ''; // nothing bought: coin goes back
          }
          h.wait = 1.5; // paying and loading the crates
        } else {
          deliver(); // home: the food is stored
        }
      },
    );
    h.cancel = deliver; // a raid starts: unload at once
    h.speed = 95; // a horse is quicker than a man
    helpers.add(h);
  }

  // A farm / mine that has been full for a minute (Tune.autoCollectSecs) gets emptied by a helper.
  void autoCollect(DateTime now) {
    for (final b in buildings) {
      if (b.info.produces == null || b.upgrading) {
        b.fullSince = null;
        continue;
      }
      if (b.stored >= b.capacity) {
        b.fullSince ??= now;
      } else {
        b.fullSince = null;
      }
    }
    if (defense != null || shipBusy || hasHelper('collect')) return;
    final home = firstOf(BType.townHall);
    if (home == null) return;
    Building? pick;
    // EMERGENCY: food is running low and there is not enough coin to buy a
    // pack, so the collector goes for the coin right now (no wait,
    // the mine does not have to be full). With no coin to fetch he tries
    // the food farms.
    final net = netFood;
    final emergency =
        net < 0 && food <= -net * Tune.lowFoodSecs && coin < Tune.minFoodPack;
    if (emergency) {
      for (final kind in const ['coin', 'food']) {
        var best = 0;
        for (final b in buildings) {
          if (b.info.produces != kind || b.upgrading) continue;
          if (b.stored > best && b.stored >= 10) {
            best = b.stored;
            pick = b;
          }
        }
        if (pick != null) break;
      }
    }
    if (pick != null && _sendCollector(pick, home)) return;
    // normal case: a farm / mine that has been full for Tune.autoCollectSecs
    for (final b in buildings) {
      final since = b.fullSince;
      if (since == null) continue;
      if (now.difference(since).inSeconds < Tune.autoCollectSecs) continue;
      if (_sendCollector(b, home)) return;
    }
  }

  // the collector walks from the matching hall to [b] with a cargo cart
  bool _sendCollector(Building b, Building home) {
    final isCoin = b.info.produces == 'coin';
    final space = isCoin ? coinCap - coin : (foodCap - food).floor();
    if (space <= 0) return false; // storage is full too: nothing to do
    // The collector lives in the Coin Hall / Food Hall (everything is
    // stored there): he walks to the farm / mine with an empty cart,
    // loads it, rolls it back to the hall and only there it is stored.
    final hall = firstOf(isCoin ? BType.coinHall : BType.foodHall) ?? home;
    final start = doorOf(hall);
    late final Helper h;
    void deliver() {
      if (h.carried <= 0) return;
      final room = isCoin ? coinCap - coin : (foodCap - food).floor();
      final put = min(h.carried, max(0, room));
      h.carried = 0;
      h.cargo = '';
      if (put <= 0) return;
      setState(() {
        if (isCoin) {
          coin += put;
        } else {
          food += put;
        }
        floaters.add(
          Floater(
            Offset((hall.x + hall.info.size / 2) * cell, hall.y * cell + 4),
            isCoin ? coinIcon : foodIcon,
            put,
          ),
        );
      });
      Sound.play(isCoin ? Sfx.coin : Sfx.collect);
    }

    h = Helper(
      'collect',
      _newBody(UType.swordsman, start),
      [doorOf(b), start],
      (stop) {
        if (stop == 0) {
          // load the cart at the farm / mine
          final amount = b.stored;
          final room = isCoin ? coinCap - coin : (foodCap - food).floor();
          final taken = min(amount, max(0, room));
          if (taken > 0) {
            b.lastCollect = DateTime.now().subtract(
              Duration(seconds: ((amount - taken) / b.rate).floor()),
            );
            h.carried = taken;
            h.cargo = isCoin ? 'coin' : 'food';
            b.fullSince = null;
          } else {
            b.fullSince = DateTime.now();
          }
          h.wait = 1.5; // loading the cart
        } else {
          deliver(); // back at the hall: the load goes into storage
          h.cargo = ''; // the cart is empty again
        }
      },
      target: b,
    );
    h.cancel = deliver;
    h.speed = 48; // a loaded cart is slow
    helpers.add(h);
    return true;
  }

  void stepHelpers(double dt) {
    for (final h in List<Helper>.of(helpers)) {
      final a = h.body;
      a.age += dt;
      if (h.wait > 0) {
        h.wait -= dt;
        a.moving = false;
        continue;
      }
      if (h.i >= h.stops.length) {
        helpers.remove(h);
        continue;
      }
      final to = h.stops[h.i] - a.pos;
      final dist = to.distance;
      final step = h.speed * dt;
      if (dist <= step) {
        a.pos = h.stops[h.i];
        a.moving = false;
        final idx = h.i++;
        h.onArrive(idx);
      } else {
        a.pos += to / dist * step;
        a.moving = true;
        a.walk += dt * h.speed * 0.25;
        if (to.dx.abs() > 0.5) a.flip = to.dx < 0;
      }
    }
  }

  // ----------------------------------------------------------------- grid

  Building? buildingAt(int cx, int cy, {Building? ignore}) {
    for (final b in buildings) {
      if (identical(b, ignore)) continue;
      if (cx >= b.x &&
          cx < b.x + b.info.cw &&
          cy >= b.y &&
          cy < b.y + b.info.ch) {
        return b;
      }
    }
    return null;
  }

  bool areaFree(int x, int y, int w, int h, {Building? ignore}) {
    if (x < 0 || y < 0 || x + w > gridSize || y + h > gridSize) return false;
    for (var i = 0; i < w; i++) {
      for (var j = 0; j < h; j++) {
        if (buildingAt(x + i, y + j, ignore: ignore) != null) return false;
      }
    }
    return true;
  }

  // true while we are away attacking an enemy village: no toasts, no
  // village sounds. What happened is shown when we come back.
  bool away = false;
  final List<String> _missed = [];

  void toast(String msg) {
    if (!mounted) return;
    if (away) {
      if (_missed.length < 6) _missed.add(msg);
      return;
    }
    final low = msg.toLowerCase();
    final bad =
        low.contains('not enough') ||
        low.contains("can't") ||
        low.contains('full') ||
        low.contains('already') ||
        low.contains('max level') ||
        low.contains('hunger') ||
        low.contains('only') ||
        low.contains('build an');
    final good = low.contains('is now level');
    if (bad) Sound.play(Sfx.error);
    if (good) Sound.play(Sfx.levelUp);
    final List<Color> colors = bad
        ? const [Color(0xFFFF7043), Color(0xFFD84315)]
        : good
        ? const [Color(0xFF66BB6A), Color(0xFF2E7D32)]
        : const [Color(0xFF546E7A), Color(0xFF263238)];
    final Widget lead = bad
        ? const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 26)
        : good
        ? const Icon(Icons.star_rounded, color: Color(0xFFFFE082), size: 28)
        : low.contains('coin')
        ? const GameIcon(coinIcon, size: 28)
        : low.contains('food')
        ? const GameIcon(foodIcon, size: 28)
        : const Icon(Icons.info_rounded, color: Colors.white, size: 26);
    // small pill at the top centre (under the HUD bar), never blocks taps
    _toastEntry?.remove();
    final token = ++_toastToken;
    final media = MediaQuery.of(context);
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        top: media.padding.top + 62,
        left: 0,
        right: 0,
        child: IgnorePointer(
          child: Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.85, end: 1),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              builder: (_, v, child) => Opacity(
                opacity: v.clamp(0.0, 1.0),
                child: Transform.scale(scale: v, child: child),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  constraints: BoxConstraints(
                    maxWidth: min(300.0, media.size.width * 0.7),
                  ),
                  padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: colors),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white54, width: 1.5),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x55000000),
                        blurRadius: 8,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: Colors.white24,
                          shape: BoxShape.circle,
                        ),
                        child: FittedBox(child: lead),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          msg,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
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
    );
    _toastEntry = entry;
    Overlay.of(context).insert(entry);
    Future.delayed(const Duration(milliseconds: 2000), () {
      if (token == _toastToken) {
        entry.remove();
        if (_toastEntry == entry) _toastEntry = null;
      }
    });
  }

  OverlayEntry? _toastEntry;
  int _toastToken = 0;

  // -------------------------------------------------------------- gestures

  void onTap(Offset p) {
    // a tap outside the detail card only closes the card
    if (detailB != null) {
      setState(() => detailB = null);
      return;
    }
    final cx = (p.dx / cell).floor();
    final cy = (p.dy / cell).floor();
    // any tap closes the action bubbles (tapping the same building again
    // just closes them; another building opens its own)
    final prevMenu = menuB;
    menuB = null;
    if (prevMenu != null) setState(() {});
    if (cx < 0 || cy < 0 || cx >= gridSize || cy >= gridSize) return;

    if (selected != null) {
      if (defense != null) {
        selected = null;
        setState(() {});
        attackBlock();
        return;
      }
      final info = infos[selected!]!;
      if (coin < info.coin || food < info.food) {
        toast('Not enough resources');
        return;
      }
      if (!areaFree(cx, cy, info.cw, info.ch)) {
        toast("Can't build here");
        return;
      }
      setState(() {
        coin -= info.coin;
        food -= info.food;
        buildings.add(Building(selected!, cx, cy));
        selected = null;
      });
      Sound.play(Sfx.build);
      return;
    }

    // during an enemy attack: tap empty ground to gather your army there
    final fight = defense;
    if (fight != null &&
        !fight.over &&
        agentAt(p) == null &&
        buildingAt(cx, cy) == null) {
      fight.setRally(p.dx, p.dy);
      Sound.play(Sfx.tap);
      HapticFeedback.selectionClick();
      setState(() {
        rangeA = null;
        rangeB = null;
      });
      return;
    }

    final unit = agentAt(p);
    if (unit != null) {
      HapticFeedback.selectionClick();
      Sound.play(
        unit.type == UType.dragon
            ? Sfx.roar
            : unit.type == UType.elephant
            ? Sfx.trumpet
            : Sfx.tap,
      );
      final u = uinfos[unit.type]!;
      setState(() {
        unit.act = 0;
        unit.wait = 0;
        rangeA = unit; // show how far it can fight
        rangeB = null;
      });
      toast('${u.name} - ${u.role}');
      return;
    }

    final b = buildingAt(cx, cy);
    // during an enemy attack no building can be tapped
    if (b != null && defense != null) {
      attackBlock();
      return;
    }
    if (b == null) {
      if (rangeA != null || rangeB != null) {
        setState(() {
          rangeA = null;
          rangeB = null;
        });
      }
      return;
    }

    // show the level tag above the building for a moment
    setState(() {
      tagged = b;
      taggedAt = DateTime.now();
      // cannons and archer towers also show how far they shoot
      rangeB = isDefense(b.type) ? b : null;
      rangeA = null;
    });

    Sound.play(Sfx.tap);

    // tap a mine / farm = collect, but ONLY while its coin / food bubble is
    // showing (the same test the bubble uses). Otherwise it opens the action
    // buttons like any other building.
    // (a 2x2 field of farms has ONE bubble: tapping it empties all four)
    final tapField = b.type == BType.foodFarm
        ? farmSquaresOf(buildings, dragging, defense)[b]
        : null;
    final tapGroup = tapField ?? [b];
    final bubbleShowing =
        b.info.produces != null &&
        tapGroup.any((m) => m.stored >= m.readyAmount) &&
        !helpers.any((h) => tapGroup.any((m) => identical(h.target, m))) &&
        defense == null;
    if (bubbleShowing) {
      var got = 0;
      for (final m in tapGroup) {
        got += collect(m);
      }
      HapticFeedback.lightImpact();
      if (got == 0) toast(collectMsg(b.info.produces!, got));
      return;
    }
    // icons next to the building instead of a big sheet
    // a 2x2 farm field is ONE thing: any of its four farms selects the field
    final target = farmFieldOf(b)?.first ?? b;
    setState(() {
      menuB = identical(prevMenu, target) ? null : target;
      detailB = null;
    });
  }

  void dragStart(Offset p) {
    if (selected != null) return;
    final cx = (p.dx / cell).floor();
    final cy = (p.dy / cell).floor();
    final b = buildingAt(cx, cy);
    if (b == null) return;
    if (defense != null) return; // no moving buildings during an attack
    HapticFeedback.selectionClick();
    Sound.play(Sfx.tap);
    setState(() {
      menuB = null;
      dragging = b;
      oldX = b.x;
      oldY = b.y;
      grabDx = cx - b.x;
      grabDy = cy - b.y;
      dragValid = true;
    });
  }

  void dragMove(Offset p) {
    final b = dragging;
    if (b == null) return;
    final cx = (p.dx / cell).floor();
    final cy = (p.dy / cell).floor();
    setState(() {
      b.x = (cx - grabDx).clamp(0, gridSize - b.info.cw).toInt();
      b.y = (cy - grabDy).clamp(0, gridSize - b.info.ch).toInt();
      dragValid = areaFree(b.x, b.y, b.info.cw, b.info.ch, ignore: b);
    });
  }

  void dragEnd() {
    final b = dragging;
    if (b == null) return;
    final ok = dragValid;
    setState(() {
      if (!ok) {
        b.x = oldX;
        b.y = oldY;
      }
      dragging = null;
    });
    if (ok) Sound.play(Sfx.build, volume: 0.6);
    if (!ok) toast("Can't place here");
  }

  // --------------------------------------------------------------- actions

  // While an enemy is attacking, you can't collect, buy or upgrade.
  // Returns true (and tells the player) when an action must be blocked.
  bool attackBlock() {
    if (defense == null) return false;
    toast('Enemy is attacking - fight first!');
    Sound.play(Sfx.error);
    return true;
  }

  // collects what is stored in one building, returns the amount
  // only takes what fits in storage, the rest stays in the building
  int collect(Building b) {
    if (defense != null) return 0;
    final amount = b.stored;
    if (amount <= 0) return 0;
    final isCoin = b.info.produces == 'coin';
    final space = isCoin ? coinCap - coin : (foodCap - food).floor();
    final taken = min(amount, max(0, space));
    if (taken <= 0) return 0;
    setState(() {
      if (isCoin) {
        coin += taken;
      } else {
        food += taken;
      }
      // collect animation: icons burst out and "+N" floats up
      final s = b.info.size;
      floaters.add(
        Floater(
          Offset((b.x + s / 2) * cell, b.y * cell + 4),
          isCoin ? coinIcon : foodIcon,
          taken,
        ),
      );
      Sound.play(isCoin ? Sfx.coin : Sfx.collect);
      final left = amount - taken;
      b.lastCollect = DateTime.now().subtract(
        Duration(seconds: (left / b.rate).floor()),
      );
    });
    return taken;
  }

  String collectMsg(String res, int got) {
    if (got > 0) return '+$got $res';
    final name = res == 'coin' ? 'Coin' : 'Food';
    return '$name storage full - build or upgrade a $name Hall';
  }

  void collectAll() {
    if (attackBlock()) return;
    var c = 0, f = 0;
    for (final b in buildings) {
      if (b.info.produces == null) continue;
      final a = collect(b);
      if (b.info.produces == 'coin') c += a;
      if (b.info.produces == 'food') f += a;
    }
    HapticFeedback.lightImpact();
    if (c == 0 && f == 0) {
      toast('Storage full - build or upgrade a Coin Hall / Food Hall');
    }
  }

  // "+37 [coin icon]  +20 [food icon]": what demolishing gives back
  Widget refundChips(Building b, {double size = 20}) {
    final parts = <Widget>[];
    void add(GIcon icon, int amount) {
      if (parts.isNotEmpty) parts.add(const SizedBox(width: 10));
      parts
        ..add(GameIcon(icon, size: size))
        ..add(const SizedBox(width: 3))
        ..add(
          Text('+$amount', style: const TextStyle(fontWeight: FontWeight.bold)),
        );
    }

    if (b.refundCoin > 0) add(coinIcon, b.refundCoin);
    if (b.refundFood > 0) add(foodIcon, b.refundFood);
    if (parts.isEmpty) add(coinIcon, 0);
    return Row(mainAxisSize: MainAxisSize.min, children: parts);
  }

  // Demolish a building and get part of the money back.
  Future<void> demolish(Building b) async {
    if (attackBlock()) return;
    if (b.type == BType.townHall) return toast('The Town Hall cannot go');
    if (b.upgrading) return toast('Wait until the upgrade is finished');
    final back = b.refundCoin, backFood = b.refundFood;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
        titlePadding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
        contentPadding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
        actionsPadding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
        backgroundColor: const Color(0xF2F4F7EC),
        titleTextStyle: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: Colors.black87,
        ),
        contentTextStyle: const TextStyle(fontSize: 13, color: Colors.black87),
        title: Row(
          children: [
            const GameIcon(GIcon.hammer, size: 32),
            const SizedBox(width: 10),
            Expanded(child: Text('Demolish ${b.info.name}?')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You get back ${(Tune.refundShare * 100).round()}% '
              'of what it cost:',
            ),
            const SizedBox(height: 10),
            refundChips(b, size: 28),
            const SizedBox(height: 10),
            const Text(
              'This cannot be undone.',
              style: TextStyle(color: Colors.black54),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Demolish'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || !buildings.contains(b)) return;
    if (attackBlock()) return;
    // first take what is stored inside (farm / mine)
    if (b.info.produces != null) collect(b);
    // helpers heading there: the load goes into storage, then they go home
    for (final h in helpers.where((h) => h.target == b).toList()) {
      h.cancel?.call();
      helpers.remove(h);
    }
    setState(() {
      buildings.remove(b);
      if (identical(tagged, b)) tagged = null;
      if (identical(rangeB, b)) rangeB = null;
      coin = min(coin + back, max(coin, coinCap));
      food = min(food + backFood, max(food, foodCap.toDouble()));
      floaters.add(
        Floater(
          Offset((b.x + b.info.cw / 2) * cell, b.y * cell + 4),
          coinIcon,
          back,
        ),
      );
      syncAgents();
    });
    Sound.play(Sfx.sell);
    saveNow();
  }

  void upgrade(Building b) {
    if (attackBlock()) return;
    if (b.upgrading) return toast('Already upgrading');
    if (b.level >= maxLevel) return toast('Max level');
    if (coin < b.upgradeCost) return toast('Not enough coin');
    setState(() {
      coin -= b.upgradeCost;
      b.builders = 0;
      b.upgradeEnd = DateTime.now().add(b.upgradeTime);
    });
    DailyQuests.record(QuestKind.upgrade);
    Sound.play(Sfx.build);
  }

  // The 2x2 square of Food Farms that [b] belongs to (null = it stands alone).
  // Four farms in a square are drawn as one big field.
  List<Building>? farmFieldOf(Building b) {
    if (b.type != BType.foodFarm) return null;
    for (final dx in const [0, -1]) {
      for (final dy in const [0, -1]) {
        final sq = <Building>[];
        for (final ox in const [0, 1]) {
          for (final oy in const [0, 1]) {
            final m = buildingAt(b.x + dx + ox, b.y + dy + oy);
            if (m != null && m.type == BType.foodFarm) sq.add(m);
          }
        }
        if (sq.length == 4) return sq;
      }
    }
    return null;
  }

  // the farms of a field that can be upgraded right now
  List<Building> upgradableIn(List<Building> field) =>
      field.where((m) => !m.upgrading && m.level < maxLevel).toList();

  // upgrade every farm of the field together (one payment, one go)
  void upgradeField(List<Building> field) {
    if (attackBlock()) return;
    final todo = upgradableIn(field);
    if (todo.isEmpty) return toast('Already upgrading');
    final cost = todo.fold<int>(0, (a, m) => a + m.upgradeCost);
    if (coin < cost) return toast('Not enough coin');
    setState(() {
      coin -= cost;
      final now = DateTime.now();
      for (final m in todo) {
        m.builders = 0;
        m.upgradeEnd = now.add(m.upgradeTime);
      }
    });
    DailyQuests.record(QuestKind.upgrade);
    Sound.play(Sfx.build);
  }

  // Cancel running upgrades. The builders already worked for part of the time,
  // so you pay for that part and only the price of the time LEFT comes back.
  Future<void> cancelUpgrade(List<Building> list) async {
    if (attackBlock()) return;
    final todo = list
        .where((m) => m.upgrading && buildings.contains(m))
        .toList();
    if (todo.isEmpty) return;
    final isField = todo.length > 1;
    final preview = todo.fold<int>(0, (a, m) => a + m.cancelRefund);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        backgroundColor: const Color(0xF2F4F7EC),
        titleTextStyle: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: Colors.black87,
        ),
        contentTextStyle: const TextStyle(fontSize: 13, color: Colors.black87),
        title: Text(
          'Cancel upgrade of ${isField ? 'the farms' : todo.first.info.name}?',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The builders are paid for the time they already worked. '
              'You get back the price of the time that is left:',
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const GameIcon(coinIcon, size: 28),
                const SizedBox(width: 6),
                Text(
                  '+$preview',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              'The progress is lost.',
              style: TextStyle(color: Colors.black54),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep upgrading'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.deepPurple.shade600,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel upgrade'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || attackBlock()) return;
    // time passed while the dialog was open: work it out again now
    final still = todo
        .where((m) => m.upgrading && buildings.contains(m))
        .toList();
    if (still.isEmpty) return;
    final back = still.fold<int>(0, (a, m) => a + m.cancelRefund);
    setState(() {
      for (final m in still) {
        m.upgradeEnd = null;
        m.builders = 0;
      }
      coin = min(coin + back, max(coin, coinCap));
      if (back > 0) {
        final m = still.first;
        floaters.add(
          Floater(
            Offset(
              (m.x + (isField ? 2 : m.info.cw) / 2) * cell,
              m.y * cell + 4,
            ),
            coinIcon,
            back,
          ),
        );
      }
    });
    Sound.play(Sfx.sell);
    saveNow();
  }

  // hire one more builder for a running upgrade: the time left shrinks
  // because the speed goes 1.0 -> 1.1 -> 1.2 ... -> 2.0
  void hireBuilder(Building b) {
    if (attackBlock()) return;
    if (!b.upgrading) return toast('Nothing is being upgraded');
    if (b.builders >= Building.maxBuilders) {
      return toast('Max 3 builders');
    }
    if (coin < b.hireCost) return toast('Not enough coin');
    setState(() {
      final oldSpeed = b.buildSpeed;
      final left = b.upgradeEnd!.difference(DateTime.now());
      coin -= b.hireCost;
      b.builders++;
      final newLeftMs = (left.inMilliseconds * oldSpeed / b.buildSpeed).round();
      b.upgradeEnd = DateTime.now().add(Duration(milliseconds: newLeftMs));
    });
    Sound.play(Sfx.build);
  }

  // ------------------------------------------------------------ Laboratory

  Building? get lab => firstOf(BType.laboratory);
  bool get hasLab => lab != null;

  // Soldiers train by themselves. When there is enough food and coin, ALL
  // soldiers of a type walk to the training yard next to the Laboratory and
  // train there together (rifleman fire, swords slash ...). While they train
  // they eat more food and pay coin for their weapons. Soldiers that are done
  // eat normally again and cost no more coin.

  // a better Laboratory trains faster (+20% for every level)
  double get labSpeed => 1 + 0.2 * ((lab?.level ?? 1) - 1);

  List<Agent> traineesOf(UType t) => [
    for (final a in agents)
      if (a.type == t && a.training) a,
  ];

  void _releaseTrainee(Agent a) {
    a.training = false;
    a.trainAt = null;
    a.trainPct = -1;
    a.act = -1;
    a.wait = 0.5;
  }

  void stepTrainee(Agent a, double dt) {
    final goal = a.trainAt!;
    final to = goal - a.pos;
    final dist = to.distance;
    if (dist > 3) {
      final step = a.speed * 1.4 * dt;
      a.act = -1;
      a.pos = dist <= step ? goal : a.pos + to / dist * step;
      a.moving = true;
      a.walk += dt * a.speed * 0.25;
      if (to.dx.abs() > 0.5) a.flip = to.dx < 0;
      return;
    }
    a.moving = false;
    a.flip = false; // faces the training target
    if (a.act < 0) a.act = (a.age * 0.37) % 1; // not all in the same moment
    a.act += dt / a.actLen;
    if (a.act >= 1) a.act = 0; // keep on shooting / slashing
  }

  bool _freeToTrain(Agent a) =>
      !a.training &&
      !a.boarded &&
      a.boardStep < 0 &&
      !(defense?.inFight(a) ?? false);

  void trainTick() {
    UnitTraining.normalize(units);
    final l = lab;
    if (l == null) UnitTraining.jobs.clear(); // no Laboratory: nobody trains
    // soldiers that must not train (any more) go back to normal
    for (final t in UType.values) {
      if (isRuler(t)) continue;
      final want = UnitTraining.jobs[t]?.n ?? 0;
      final list = traineesOf(t);
      for (var i = want; i < list.length; i++) {
        _releaseTrainee(list[i]);
      }
    }
    if (l == null) return;
    final calm = !away && !shipBusy && defense == null;
    final speed = labSpeed;

    // 1) enough food and coin? Then the whole group of a type goes to train
    if (calm) {
      var coinLeft = coin.toDouble();
      var foodLeft = food;
      for (final t in UType.values) {
        if (isRuler(t) || UnitTraining.jobs.containsKey(t)) continue;
        if (!UnitTraining.isAuto(t)) continue;
        final k = UnitTraining.nextToTrain(t);
        if (k < 0 || l.level < UnitTraining.labLevelNeeded[k]) continue;
        var n = UnitTraining.of(t)[k];
        final weapon = UnitTraining.weaponCost(t, k).toDouble();
        final eatOne =
            uinfos[t]!.eat *
            UnitTraining.extraEat *
            UnitTraining.trainSecs[k] /
            speed;
        if (weapon > 0) n = min(n, (coinLeft / weapon).floor());
        if (eatOne > 0) n = min(n, (foodLeft / eatOne).floor());
        if (n <= 0) continue;
        UnitTraining.jobs[t] = TrainJob(k, n);
        coinLeft -= weapon * n;
        foodLeft -= eatOne * n;
      }
    }

    // 2) the group walks to its zone in the yard, one place for each soldier
    for (final t in UnitTraining.jobs.keys.toList()) {
      final j = UnitTraining.jobs[t]!;
      var list = traineesOf(t);
      if (calm && list.length < j.n) {
        for (final a in agents) {
          if (list.length >= j.n) break;
          if (a.type == t && _freeToTrain(a)) {
            a.training = true;
            a.act = -1;
            list.add(a);
          }
        }
      }
      for (var i = 0; i < list.length; i++) {
        final spot = freeSpot(trainSlot(l, t, i));
        if (list[i].trainAt != spot) list[i].trainAt = spot;
      }

      // 3) they train when all of them stand at their places
      if (list.length < j.n) continue;
      var ready = true;
      for (final a in list) {
        final spot = a.trainAt;
        if (a.boarded ||
            a.boardStep >= 0 ||
            (defense?.inFight(a) ?? false) ||
            spot == null ||
            (a.pos - spot).distance > 6) {
          ready = false;
          break;
        }
      }
      if (!ready || food <= 0) continue;
      final need = UnitTraining.trainSecs[j.from];
      final rate = UnitTraining.weaponCost(t, j.from) * j.n / need * speed;
      j.debt += rate;
      final pay = j.debt.floor();
      if (pay > 0) {
        if (coin < pay) {
          j.debt -= rate; // no coin for the weapons: wait
          continue;
        }
        coin -= pay;
        j.debt -= pay;
      }
      j.secs += speed;
      if (j.secs >= need) {
        final c = UnitTraining.of(t);
        c[j.from] -= j.n;
        c[j.from + 1] += j.n;
        UnitTraining.jobs.remove(t);
        for (final a in list) {
          _releaseTrainee(a);
        }
        DailyQuests.record(QuestKind.train);
        if (!away) {
          Sound.play(Sfx.levelUp, volume: 0.9);
          toast(
            '${j.n} ${uinfos[t]!.name}${j.n > 1 ? 's' : ''} finished '
            'training: ${UnitTraining.tierNames[j.from + 1]}!',
          );
        }
        saveNow();
      }
    }
  }

  // ------------------------------------------------ daily reward and quests

  void giveReward(int c, int f) {
    coin = min(coin + c, max(coin, coinCap));
    food = min(food + f, max(food, foodCap.toDouble()));
  }

  void claimDaily() {
    final day = DailyQuests.claimDaily();
    if (day == 0) return;
    setState(() {
      giveReward(
        DailyQuests.dailyCoin(day, townHallLevel),
        DailyQuests.dailyFood(day, townHallLevel),
      );
    });
    Sound.play(Sfx.levelUp);
    HapticFeedback.mediumImpact();
    saveNow();
  }

  void claimQuest(Quest q) {
    if (!q.claimable) return;
    setState(() {
      q.claimed = true;
      giveReward(q.coin, q.food);
    });
    Sound.play(Sfx.buy);
    saveNow();
  }

  void showQuests() {
    if (!mounted) return;
    DailyQuests.ensureToday(hasLab: hasLab, townHallLevel: townHallLevel);
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final th = townHallLevel;
          final canDaily = DailyQuests.canClaimDaily;
          final done = DailyQuests.cycleDone;
          final next = DailyQuests.nextStreakDay;

          Widget dayTile(int day) {
            final got = day <= done;
            final isNext = canDaily && day == next;
            return Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(vertical: 5),
                decoration: BoxDecoration(
                  color: got
                      ? const Color(0xFFC8E6C9)
                      : isNext
                      ? const Color(0xFFFFE082)
                      : Colors.white70,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isNext ? const Color(0xFFFF8F00) : Colors.black12,
                    width: isNext ? 2 : 1,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Day $day',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    got
                        ? const Icon(
                            Icons.check_circle_rounded,
                            size: 18,
                            color: Color(0xFF2E7D32),
                          )
                        : const GameIcon(coinIcon, size: 18),
                    Text(
                      '${DailyQuests.dailyCoin(day, th)}',
                      style: const TextStyle(fontSize: 10),
                    ),
                  ],
                ),
              ),
            );
          }

          Widget questRow(Quest q) {
            final frac = q.target == 0
                ? 1.0
                : (q.progress / q.target).clamp(0.0, 1.0).toDouble();
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          q.title,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 3),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: frac,
                            minHeight: 7,
                            backgroundColor: Colors.black12,
                            color: q.done
                                ? const Color(0xFF43A047)
                                : const Color(0xFF1E88E5),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${q.progress}/${q.target}   '
                          'Reward: ${q.coin} coin'
                          '${q.food > 0 ? ' + ${q.food} food' : ''}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  q.claimed
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: Color(0xFF2E7D32),
                        )
                      : FilledButton(
                          onPressed: q.claimable
                              ? () {
                                  claimQuest(q);
                                  setD(() {});
                                }
                              : null,
                          child: const Text('Claim'),
                        ),
                ],
              ),
            );
          }

          return AlertDialog(
            scrollable: true,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 32,
              vertical: 8,
            ),
            titlePadding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
            contentPadding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
            actionsPadding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
            backgroundColor: const Color(0xF2F4F7EC),
            titleTextStyle: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Colors.black87,
            ),
            contentTextStyle: const TextStyle(
              fontSize: 13,
              color: Colors.black87,
            ),
            title: const Text('Daily rewards and quests'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    canDaily
                        ? 'Your gift for today is ready!'
                        : 'Gift taken. Come back tomorrow to keep your '
                              'streak (${DailyQuests.streak} '
                              '${DailyQuests.streak == 1 ? 'day' : 'days'}).',
                  ),
                  const SizedBox(height: 8),
                  Row(children: [for (var d = 1; d <= 7; d++) dayTile(d)]),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: canDaily
                          ? () {
                              claimDaily();
                              setD(() {});
                            }
                          : null,
                      child: Text(
                        canDaily
                            ? 'Claim day $next: +${DailyQuests.dailyCoin(next, th)} coin, '
                                  '+${DailyQuests.dailyFood(next, th)} food'
                            : 'Come back tomorrow',
                      ),
                    ),
                  ),
                  const Divider(height: 22),
                  const Text(
                    'Today\'s quests',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  for (final q in DailyQuests.quests) questRow(q),
                  const SizedBox(height: 6),
                  const Text(
                    'New quests every day.',
                    style: TextStyle(fontSize: 11, color: Colors.black54),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  // why a unit can't be bought right now (null = can buy)
  String? unitBlock(UType t) {
    final u = uinfos[t]!;
    if (totalCap == 0) return 'Build an Army Hall first';
    if (totalUnits >= totalCap) return 'Army halls are full';
    final need = hallLevelNeeded(t);
    if (need > bestHallLevel) return 'Needs an Army Hall at Level $need';
    if (u.limit > 0 && units[t]! >= u.limit) return 'Only ${u.limit} allowed';
    if (coin < u.cost) return 'Not enough coin';
    return null;
  }

  void buyUnit(UType t) {
    if (attackBlock()) return;
    if (unitBlock(t) != null) return;
    setState(() {
      coin -= uinfos[t]!.cost;
      units[t] = units[t]! + 1;
      UnitTraining.normalize(units); // a new soldier is Level 1
      syncAgents();
    });
    DailyQuests.record(QuestKind.recruit);
    Sound.play(
      t == UType.dragon
          ? Sfx.roar
          : t == UType.elephant
          ? Sfx.trumpet
          : Sfx.buy,
    );
  }

  /// Buys the next ship upgrade: one more cannon on the deck.
  void buyShipUpgrade() {
    if (attackBlock()) return;
    if (ShipUpgrade.isMax || coin < ShipUpgrade.nextCost) return;
    setState(() {
      coin -= ShipUpgrade.nextCost;
      ShipUpgrade.level++;
    });
    saveNow();
    Sound.play(Sfx.buy);
    Sound.play(Sfx.levelUp, volume: 0.9);
    // a cannon salute for the new gun
    Future.delayed(const Duration(milliseconds: 450), () {
      if (mounted) Sound.play(Sfx.cannon, volume: 0.6);
    });
    HapticFeedback.mediumImpact();
  }

  void buyFood(int amount, int price) {
    if (attackBlock()) return;
    if (coin < price || food >= foodCap) return;
    setState(() {
      coin -= price;
      food = min(food + amount, foodCap.toDouble());
    });
    Sound.play(Sfx.buy);
  }

  // sell food for coin (you get less than the buying price)
  void sellFood(int amount, int price) {
    if (attackBlock()) return;
    if (food < amount || coin >= coinCap) return;
    setState(() {
      food -= amount;
      coin = min(coin + price, coinCap);
    });
    Sound.play(Sfx.sell);
  }

  // ------------------------------------------------------------------ raids

  // the ship on the river: tap it and it sails off to find enemy villages
  DateTime? shipStart; // when the ship last started moving
  bool shipOut = false; // true = sailing away, false = coming back
  bool shipBusy = false;
  static const int shipMs = 1500;

  Future<void> sailToRaid() async {
    if (shipBusy) return;
    if (attackBlock()) return; // no raiding while we are being attacked
    shipBusy = true;
    Sound.play(Sfx.tap);
    HapticFeedback.mediumImpact();
    // 1) the army runs to the ship and climbs aboard first
    setState(() {
      for (final a in agents) {
        a.returning = false;
        a.boarded = false;
        a.boardStep = 0;
      }
    });
    final t0 = DateTime.now();
    while (mounted &&
        agents.any((a) => !a.boarded && a.boardStep >= 0) &&
        DateTime.now().difference(t0).inMilliseconds < 9000) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
    if (!mounted) return;
    // 2) everybody is on board: now the ship sails
    setState(() {
      for (final a in agents) {
        a.boarded = true;
        a.boardStep = -1;
      }
      shipStart = DateTime.now();
      shipOut = true;
    });
    await Future.delayed(const Duration(milliseconds: shipMs));
    if (!mounted) return;
    if (defense == null) await openRaid();
    if (!mounted) return;
    // 3) back to the harbour, the army steps off and walks home
    setState(() {
      shipStart = DateTime.now();
      shipOut = false;
    });
    await Future.delayed(const Duration(milliseconds: shipMs));
    if (!mounted) return;
    setState(() {
      for (final a in agents) {
        a.boarded = false;
        a.returning = true;
        a.boardStep = 0;
        a.pos = Offset(GamePainter.dockPos.dx, 228);
        a.target = a.pos;
      }
    });
    shipBusy = false;
  }

  // taps on the shop stall / ship (they stand outside the village grid)
  void onLandmarkTap(Offset p) {
    if (selected != null || dragging != null) return;
    if (defense != null) {
      final onLandmark =
          GamePainter.shopRect.contains(p) ||
          GamePainter.hutRect.contains(p) ||
          GamePainter.tradeRect.contains(p) ||
          GamePainter.shipRect.contains(p);
      if (onLandmark) attackBlock(); // shop and ship are closed
      return;
    }
    if (GamePainter.shopRect.contains(p) || GamePainter.hutRect.contains(p)) {
      Sound.play(Sfx.tap);
      showShop();
    } else if (GamePainter.tradeRect.contains(p)) {
      Sound.play(Sfx.tap);
      showShop(tab: 1); // the owner's boat brings and buys food
    } else if (!ShipUpgrade.isMax &&
        coin >= ShipUpgrade.nextCost &&
        GamePainter.upgradeTagRect.contains(p)) {
      Sound.play(Sfx.tap);
      showShop(tab: 3); // the ship can be upgraded now
    } else if (GamePainter.shipRect.contains(p) && !shipBusy) {
      sailToRaid();
    }
  }

  Future<void> openRaid() async {
    if (attackBlock()) return; // no raiding while we are being attacked
    away = true;
    Ambience.muted = true; // no dog / rooster / bird sounds while we fight
    try {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RaidMapScreen(
            units: units,
            stars: raidStars,
            coinSpace: () => max(0, coinCap - coin),
            foodSpace: () => max(0, (foodCap - food).floor()),
            onResult: applyRaid,
          ),
        ),
      );
    } finally {
      away = false;
      Ambience.muted = false;
    }
    // tell the player what happened in the village while we were away
    if (mounted && _missed.isNotEmpty) {
      final list = _missed.toSet().toList();
      _missed.clear();
      toast('While you were away: ${list.take(3).join(' | ')}');
    }
  }

  // the King died in a real raid: everything is lost, start again
  void resetVillage() {
    SaveGame.recordBest(raidFrontier(raidStars)); // the record stays
    setState(() {
      coin = 500;
      food = 300;
      starveSecs = 0;
      units
        ..clear()
        ..addAll({
          UType.swordsman: 1,
          UType.spearman: 1,
          UType.archer: 1,
          UType.rifleman: 0,
          UType.artillery: 0,
          UType.cavalry: 0,
          UType.elephant: 0,
          UType.dragon: 0,
          UType.king: Profile.isQueen ? 0 : 1,
          UType.queen: Profile.isQueen ? 1 : 0,
        });
      buildings
        ..clear()
        ..addAll([
          Building(BType.townHall, 9, 9),
          Building(BType.armyHall, 6, 9),
          Building(BType.coinMine, 12, 9),
          Building(BType.foodFarm, 12, 11),
          Building(BType.coinHall, 9, 12),
          Building(BType.foodHall, 6, 12),
        ]);
      agents.clear();
      defense = null;
      raidsFaced = 0;
      ShipUpgrade.level = 0; // hardcore: the ship is lost too
      UnitTraining.reset(); // ... and so is all the training
      floaters.clear();
      raidStars.clear();
      raidFails.clear();
      tagged = null;
      taggedAt = null;
      selected = null;
      dragging = null;
      syncAgents();
    });
    scheduleRaid();
    saveNow();
  }

  void kingFell() {
    if (Profile.hardcore) {
      resetVillage(); // Hard: everything is lost
      Sound.play(Sfx.error);
      Navigator.of(context).popUntil((route) => route.isFirst);
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
          titlePadding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
          contentPadding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          actionsPadding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          backgroundColor: const Color(0xF2F4F7EC),
          titleTextStyle: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: Colors.black87,
          ),
          contentTextStyle: const TextStyle(
            fontSize: 13,
            color: Colors.black87,
          ),
          title: Text('${Profile.title} ${Profile.name} has fallen!'),
          content: const Text(
            'Your village is lost. You lose everything and start the game '
            'again from the beginning. Your best village is still saved.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Start again'),
            ),
          ],
        ),
      );
      return;
    }
    // Easy / Normal: the village survives. You lose the army and half of the
    // treasure, and the sea takes you back to the last treasure village
    // (every 10th). The buildings stay, so you can build a new army and try
    // again with the same strong base.
    SaveGame.recordBest(raidFrontier(raidStars));
    final was = raidFrontier(raidStars);
    final back = (was ~/ 10) * 10; // villages you keep
    setState(() {
      coin = coin ~/ 2;
      food = max(300.0, food / 2);
      starveSecs = 0;
      units
        ..clear()
        ..addAll({
          UType.swordsman: 1,
          UType.spearman: 1,
          UType.archer: 1,
          UType.rifleman: 0,
          UType.artillery: 0,
          UType.cavalry: 0,
          UType.elephant: 0,
          UType.dragon: 0,
          UType.king: Profile.isQueen ? 0 : 1,
          UType.queen: Profile.isQueen ? 1 : 0,
        });
      raidStars.removeWhere((i, _) => i >= back);
      raidFails.clear();
      agents.clear();
      defense = null;
      tagged = null;
      taggedAt = null;
      selected = null;
      dragging = null;
      syncAgents();
    });
    scheduleRaid();
    saveNow();
    Sound.play(Sfx.error);
    Navigator.of(context).popUntil((route) => route.isFirst);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
        titlePadding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
        contentPadding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
        actionsPadding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
        backgroundColor: const Color(0xF2F4F7EC),
        titleTextStyle: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: Colors.black87,
        ),
        contentTextStyle: const TextStyle(fontSize: 13, color: Colors.black87),
        title: Text('${Profile.title} ${Profile.name} has fallen!'),
        content: Text(
          'You lost your army and half of your treasure. Your buildings are '
          'safe.\n\n'
          '${back == was ? 'You stay at village ${back + 1}.' : 'The sea took you back to village ${back + 1} (your last treasure checkpoint). Your best village (${max(SaveGame.best, was)}) is saved.'}\n\n'
          'Build a new army and sail again!',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Rebuild'),
          ),
        ],
      ),
    );
  }

  // called when a battle ends: take the loot, remove the dead
  void applyRaid(BattleResult r) {
    if (!r.practice && r.kingDied) {
      kingFell();
      return;
    }
    setState(() {
      if (!r.practice) {
        r.lost.forEach((t, n) {
          units[t] = max(0, units[t]! - n);
        });
      }
      coin = min(coin + r.coin, max(coin, coinCap));
      food = min(food + r.food, max(food, foodCap.toDouble()));
      final old = raidStars[r.village] ?? 0;
      // bonus loot the first time you win a village (every 10th = treasure)
      final mul = winBonus(r.village, old, r.stars);
      if (mul > 0) {
        final v = villageAt(r.village);
        coin = min(coin + (v.coin * mul).round(), max(coin, coinCap));
        food = min(
          food + (v.food * mul).round(),
          max(food, foodCap.toDouble()),
        );
      }
      if (r.stars > old) raidStars[r.village] = r.stars;
      if (!r.practice && r.stars >= winStars) {
        DailyQuests.record(QuestKind.winRaids);
      }
      // lost? the defenders are a little weaker next time (no wall for ever)
      if (r.stars >= winStars) {
        raidFails.remove(r.village);
      } else {
        raidFails[r.village] = (raidFails[r.village] ?? 0) + 1;
      }
      syncAgents();
    });
    saveNow();
  }

  // ----------------------------------------------------- enemy attacks

  void scheduleRaid() {
    final base = nextRaidDelay(rng) * Profile.raidDelayMul;
    final grace = raidsFaced == 0 ? 240 : 0; // extra time before the 1st raid
    nextRaid = DateTime.now().add(Duration(seconds: (base + grace).round()));
    raidWarned = false;
  }

  // called every second: warn the player, then start the attack
  void raidTimer(DateTime now) {
    if (defense != null || !mounted || shipBusy || away) return;
    // wait while a sheet, dialog or raid screen covers the village
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final left = nextRaid.difference(now).inSeconds;
    if (!raidWarned) {
      if (left <= raidWarnSeconds) {
        raidWarned = true;
        if (left < 10) nextRaid = now.add(const Duration(seconds: 10));
        Sound.play(Sfx.horn, volume: 0.5);
        toast(
          'Scouts see an enemy army! It arrives in ${max(left, 10)} '
          'seconds - get ready',
        );
      }
    } else if (!now.isBefore(nextRaid)) {
      startRaid();
    }
  }

  void startRaid() {
    if (defense != null) return;
    final wave = makeWave(
      rng,
      power: villagePower(units, buildings) * Profile.raidPowerMul,
      number: raidsFaced,
    );
    raidsFaced++;
    for (final h in helpers) {
      h.cancel?.call(); // the load goes into storage before they run home
    }
    helpers.clear(); // the helpers run home when the enemy comes
    selected = null;
    tc.value = fitMatrix(); // show the whole village
    HapticFeedback.heavyImpact();
    Sound.prewarm();
    Sound.play(Sfx.battleStart);
    setState(() {
      defense = DefenseSim(
        agents: agents,
        buildings: buildings,
        units: units,
        coin: coin,
        food: food.floor(),
        wave: wave,
        seed: rng.nextInt(1 << 30),
      );
    });
  }

  void playDefenseFx(DefenseSim d) {
    for (final f in d.fx) {
      switch (f) {
        case Fx.hit:
          Sound.play(Sound.meleeSfx(), volume: 0.8);
          break;
        case Fx.arrow:
          Sound.play(Sfx.arrow, volume: 0.8);
          break;
        case Fx.rifle:
          Sound.play(Sfx.rifle, volume: 0.7);
          break;
        case Fx.cannon:
          Sound.play(Sfx.cannon, volume: 0.7);
          break;
        case Fx.roar:
          Sound.play(Sfx.roar, volume: 0.8);
          break;
        case Fx.boom:
          Sound.play(Sfx.crumble, volume: 1.0);
          break;
        case Fx.loot:
          Sound.play(Sfx.coin, volume: 1.0);
          break;
        case Fx.drop:
          Sound.play(Sfx.deploy, volume: 0.8);
          break;
        case Fx.die:
          Sound.play(Sfx.hurt, volume: 0.9);
          break;
      }
    }
    d.fx.clear();
  }

  // the fight is over: apply stolen / won resources, rebuild, show the result
  void endDefense() {
    final d = defense;
    if (d == null) return;
    final r = d.result();
    defense = null;
    // smashed buildings are gone for good (the Town Hall is always rebuilt)
    final gone = <Building>[
      for (final st in d.states.values)
        if (st.wrecked && st.b.type != BType.townHall) st.b,
    ];
    lastLostBuildings = gone.length;
    setState(() {
      for (final b in gone) {
        buildings.remove(b);
      }
      coin = max(0, coin - r.coinStolen);
      food = max(0.0, food - r.foodStolen);
      coin = min(coin + r.coinReward, max(coin, coinCap));
      food = min(food + r.foodReward, max(food, foodCap.toDouble()));
      syncAgents();
    });
    if (r.outcome != DefenseOutcome.defeat) {
      DailyQuests.record(QuestKind.defend);
    }
    scheduleRaid();
    Sound.stopAll(); // cancel late battle sounds
    Sound.play(r.outcome == DefenseOutcome.defeat ? Sfx.error : Sfx.levelUp);
    showDefenseResult(r);
  }

  void showDefenseResult(DefenseResult r) {
    if (!mounted) return;
    final win = r.outcome == DefenseOutcome.victory;
    final title = win
        ? 'Victory!'
        : r.outcome == DefenseOutcome.repelled
        ? 'The enemy gave up'
        : 'Your village was raided!';
    final fallen = r.lost.entries
        .map((e) => '${e.value} ${uinfos[e.key]!.name}')
        .join(', ');
    Widget line(String text) =>
        Padding(padding: const EdgeInsets.only(top: 6), child: Text(text));
    Widget res(GIcon icon, String text, Color c) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          GameIcon(icon, size: 22),
          const SizedBox(width: 8),
          Text(
            text,
            style: TextStyle(fontWeight: FontWeight.bold, color: c),
          ),
        ],
      ),
    );
    final green = Colors.green.shade800;
    final red = Colors.red.shade800;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
        titlePadding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
        contentPadding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
        actionsPadding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
        backgroundColor: const Color(0xF2F4F7EC),
        titleTextStyle: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: Colors.black87,
        ),
        contentTextStyle: const TextStyle(fontSize: 13, color: Colors.black87),
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${r.wave.name}: ${r.killed} of ${r.wave.count} '
              'enemies defeated.',
            ),
            if (r.lost.isNotEmpty) line('Fallen soldiers: $fallen'),
            if (r.kingWounded)
              line('Your ${Profile.title} was beaten, but is safe.'),
            if (lastLostBuildings > 0)
              line(
                '$lastLostBuildings building${lastLostBuildings == 1 ? '' : 's'} '
                'destroyed and lost for good! Build more Cannons and '
                'Archer Towers to protect your village.',
              ),
            if (r.coinReward > 0) res(coinIcon, '+${r.coinReward}', green),
            if (r.foodReward > 0) res(foodIcon, '+${r.foodReward}', green),
            if (r.coinStolen > 0) res(coinIcon, '-${r.coinStolen} stolen', red),
            if (r.foodStolen > 0) res(foodIcon, '-${r.foodStolen} stolen', red),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  // small rounded "pill" used inside the top banners
  Widget bannerPill(IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.black26,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: Colors.white, size: 16),
        const SizedBox(width: 5),
        Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 13,
          ),
        ),
      ],
    ),
  );

  // [label] null = round icon-only button (used when the screen is narrow)
  Widget bannerButton(IconData icon, String? label, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: label == null
              ? const EdgeInsets.all(6)
              : const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: const Color(0xFFB71C1C), size: 18),
              if (label != null) ...[
                const SizedBox(width: 4),
                Text(
                  label,
                  style: const TextStyle(
                    color: Color(0xFFB71C1C),
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      );

  Widget defenseBanner(DefenseSim d) {
    final title = d.over
        ? 'The battle is over'
        : !d.started
        ? 'Enemies arrive in ${d.prep.ceil()}s!'
        : d.wave.name;
    final frac = d.started && !d.over
        ? (d.timeLeft / defenseTimeLimit).clamp(0.0, 1.0).toDouble()
        : 1.0;
    const who = 'the royals';
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE53935), Color(0xFF8E0000)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white24, width: 1.2),
        boxShadow: const [
          BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 560; // room for the button text
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(
                      color: Colors.white24,
                      shape: BoxShape.circle,
                    ),
                    child: const GameIcon(GIcon.shieldAlert, size: 24),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                            height: 1.15,
                          ),
                        ),
                        Text(
                          d.over
                              ? 'Collecting the results...'
                              : d.hasRally
                              ? 'Your army is holding the flag'
                              : 'Tap the ground to gather your army',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (d.started && !d.over) ...[
                    bannerPill(Icons.dangerous_rounded, '${d.enemiesLeft}'),
                    const SizedBox(width: 4),
                    bannerPill(Icons.timer_rounded, '${d.timeLeft.ceil()}s'),
                  ],
                  if (!d.over) ...[
                    const SizedBox(width: 8),
                    if (d.hasRally) ...[
                      bannerButton(
                        Icons.flash_on_rounded,
                        wide ? 'Charge!' : null,
                        () => setState(d.clearRally),
                      ),
                      const SizedBox(width: 6),
                    ],
                    bannerButton(
                      d.kingHides
                          ? Icons.shield_moon_rounded
                          : Icons.health_and_safety_rounded,
                      wide
                          ? (d.kingHides ? 'Let $who fight' : 'Hide $who')
                          : null,
                      () => setState(() => d.kingHides = !d.kingHides),
                    ),
                  ],
                ],
              ),
              if (d.started && !d.over) ...[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: frac,
                    minHeight: 4,
                    backgroundColor: Colors.black26,
                    valueColor: const AlwaysStoppedAnimation(Color(0xFFFFCA28)),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  void showDefenseSheet() {
    final cannons = buildings.where((b) => b.type == BType.cannon).length;
    final towers = buildings.where((b) => b.type == BType.archerTower).length;
    showGlassPanel(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.shield_rounded, size: 34),
                  const SizedBox(width: 10),
                  Text(
                    'Village defense',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'An enemy army attacks your village every 5 to 10 minutes. '
                'Scouts warn you 30 seconds before. Your soldiers, Cannons '
                'and Archer Towers fight by themselves.',
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const GameIcon(GIcon.soldier, size: 28),
                      Text('  $totalUnits soldiers'),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const GameIcon(GIcon.cannon, size: 28),
                      Text('  $cannons cannons'),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const GameIcon(GIcon.archerTower, size: 28),
                      Text('  $towers archer towers'),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'Tips: tap the ground during an attack to gather your army '
                'at a flag (near your towers), then tap Charge! to let them '
                'hunt again. Cannons cannot hit dragons, archer towers can. '
                'Smashed buildings are rebuilt after the fight, but the '
                'enemy steals coin and food from them.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                icon: const Icon(Icons.flash_on),
                onPressed: defense != null
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        startRaid();
                      },
                label: const Text('Call a test attack now'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ----------------------------------------------------------------- sheets

  // ------------------------------------------- glass look, bubbles, panels

  /// Frosted glass: the village (and the ship) stay visible behind it.
  Widget glass({required Widget child, double radius = 18}) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xB8F4F7EC),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: Colors.white60, width: 1.2),
        ),
        child: child,
      ),
    ),
  );

  /// A slim glass panel on the right edge instead of a full-width sheet.
  Future<T?> showGlassPanel<T>({
    required BuildContext context,
    bool isScrollControlled = false,
    required WidgetBuilder builder,
    bool topCenter = false, // small panel at the top centre (under the bar)
    double maxWidth = 380,
    double? height, // fixed height (small panels)
    double topGap = 64, // space above a top-centre panel
  }) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.transparent, // keep the village visible
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (ctx, _, __) {
        final w = topCenter
            ? min(maxWidth, MediaQuery.of(ctx).size.width * 0.8)
            : min(maxWidth, MediaQuery.of(ctx).size.width * 0.52);
        return SafeArea(
          child: Align(
            alignment: topCenter ? Alignment.topCenter : Alignment.centerRight,
            child: Padding(
              padding: topCenter
                  ? EdgeInsets.fromLTRB(8, topGap, 8, 4) // below the top bar
                  : const EdgeInsets.fromLTRB(0, 8, 8, 8),
              child: SizedBox(
                width: w,
                height: height,
                child: glass(
                  child: Material(
                    type: MaterialType.transparency,
                    child: builder(ctx),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOut);
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(
              begin: topCenter ? const Offset(0, -0.12) : const Offset(0.12, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  static const _bubbleShadow = [Shadow(color: Colors.black87, blurRadius: 4)];

  /// One round action button: a coloured glossy ring, a white disc with the
  /// icon, and a short label. Pops in, and shrinks a little when pressed.
  Widget bubble({
    required Widget icon,
    required String label,
    required VoidCallback onTap,
    int? cost,
    String? costText, // shown instead of [cost] (e.g. '+120')
    bool enabled = true,
    bool dim = false,
    List<Color>? ring, // coloured gradient ring (upgrade = green, ...)
  }) {
    const t = TextStyle(
      color: Colors.white,
      fontSize: 10,
      fontWeight: FontWeight.w800,
      shadows: _bubbleShadow,
    );
    final rc = ring ?? const [Color(0xFF90A4AE), Color(0xFF37474F)];
    return SizedBox(
      width: 54,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.5, end: 1.0),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutBack,
        builder: (context, v, child) => Transform.scale(scale: v, child: child),
        child: Opacity(
          opacity: (!enabled || dim) ? 0.55 : 1,
          child: _PressScale(
            onTap: enabled
                ? () {
                    Sound.play(Sfx.tap);
                    onTap();
                  }
                : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 46,
                  height: 50,
                  child: Stack(
                    children: [
                      // dark bottom lip = the 3D thickness
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 46,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(13),
                            color: Color.lerp(rc.last, Colors.black, .45),
                            boxShadow: [
                              BoxShadow(
                                color: rc.last.withOpacity(.65),
                                blurRadius: 8,
                                spreadRadius: 0,
                              ),
                              const BoxShadow(
                                color: Colors.black54,
                                blurRadius: 6,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // coloured face
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: 46,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(13),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color.lerp(rc.first, Colors.white, .25)!,
                                rc.first,
                                rc.last,
                              ],
                              stops: const [0, .45, 1],
                            ),
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(11),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                // glossy shine across the top half
                                Positioned(
                                  top: 0,
                                  left: 0,
                                  right: 0,
                                  height: 18,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.white.withOpacity(.55),
                                          Colors.white.withOpacity(.05),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(top: 5, child: icon),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                Text(label, style: t),
                if (cost != null || costText != null) ...[
                  const SizedBox(height: 2),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xAA000000),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const GameIcon(coinIcon, size: 12),
                        const SizedBox(width: 2),
                        Text(
                          costText ?? '$cost',
                          style: t.copyWith(fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Round action icons floating right next to the tapped building.
  Widget buildingMenu(Building b, EdgeInsets inset, double hudTop) {
    final isHall = b.type == BType.armyHall;
    final field = farmFieldOf(b);
    final todo = field == null ? <Building>[] : upgradableIn(field);
    final fieldCost = todo.fold<int>(0, (a, m) => a + m.upgradeCost);
    final maxed = b.level >= maxLevel;
    final upCost = field != null ? fieldCost : b.upgradeCost;
    // upgrades running right now (the whole field counts as one thing)
    final running = field != null
        ? field.where((m) => m.upgrading).toList()
        : (b.upgrading ? [b] : <Building>[]);
    final items = <Widget>[
      bubble(
        icon: const Icon(Icons.info_rounded, color: Colors.white, size: 28),
        label: 'Details',
        onTap: () {
          final sx = MatrixUtils.transformPoint(
            tc.value,
            Offset((b.x + (field != null ? 2 : b.info.cw) / 2) * cell, 0),
          ).dx;
          setState(() {
            menuB = null;
            detailB = b;
            detailRight = sx < viewW * 0.5; // card on the other side
          });
        },
      ),
      if (isHall)
        bubble(
          ring: const [Color(0xFFFFB74D), Color(0xFFE65100)],
          icon: const ArmyAction(size: 36),
          label: 'Army',
          onTap: () {
            setState(() => menuB = null);
            showShop(tab: 2);
          },
        ),
      if (b.type == BType.laboratory)
        bubble(
          ring: const [Color(0xFF9FA8DA), Color(0xFF283593)],
          icon: const GameIcon(GIcon.laboratory, size: 34),
          label: 'Train',
          onTap: () {
            setState(() => menuB = null);
            showShop(tab: 4);
          },
        ),
      if (field != null || !b.upgrading)
        bubble(
          ring: const [Color(0xFF8BE04E), Color(0xFF1B8E2D)],
          icon: const HammerAction(destroy: false, size: 36),
          label: field != null ? 'Field' : (maxed ? 'Max' : 'Upgrade'),
          cost: (field != null ? todo.isEmpty : maxed) ? null : upCost,
          enabled: field != null ? todo.isNotEmpty : !maxed,
          dim: coin < upCost,
          onTap: () {
            setState(() => menuB = null);
            if (field != null) {
              upgradeField(field);
            } else {
              upgrade(b);
            }
          },
        ),
      if (running.isNotEmpty)
        bubble(
          ring: const [Color(0xFFBA68C8), Color(0xFF6A1B9A)],
          icon: const Icon(
            Icons.close_rounded,
            color: Colors.white,
            size: 34,
            shadows: [Shadow(color: Colors.black54, blurRadius: 3)],
          ),
          label: 'Cancel',
          costText: '+${running.fold<int>(0, (a, m) => a + m.cancelRefund)}',
          onTap: () {
            setState(() => menuB = null);
            cancelUpgrade(running);
          },
        ),
      if (b.type != BType.townHall)
        bubble(
          ring: const [Color(0xFFFF6B5E), Color(0xFFC21807)],
          icon: const HammerAction(destroy: true, size: 36),
          label: 'Demolish',
          enabled: !b.upgrading,
          onTap: () {
            setState(() => menuB = null);
            demolish(b);
          },
        ),
    ];
    return Positioned.fill(
      child: AnimatedBuilder(
        animation: tc,
        builder: (context, _) {
          final s = field != null ? 2 : b.info.cw; // a farm field is 2x2 cells
          final sh = field != null ? 2 : b.info.ch;
          final topP = MatrixUtils.transformPoint(
            tc.value,
            Offset((b.x + s / 2) * cell, b.y * cell),
          );
          final botP = MatrixUtils.transformPoint(
            tc.value,
            Offset((b.x + s / 2) * cell, (b.y + sh) * cell),
          );
          final tl = MatrixUtils.transformPoint(
            tc.value,
            Offset(b.x * cell, b.y * cell),
          );
          final br = MatrixUtils.transformPoint(
            tc.value,
            Offset((b.x + s) * cell, (b.y + sh) * cell),
          );
          final w = items.length * 54.0;
          const h = 82.0;
          var top = topP.dy - h - 4; // above the building...
          if (top < hudTop + 2) top = botP.dy + 4; // ...or below it
          top = top
              .clamp(hudTop + 2, max(hudTop + 2, viewH - inset.bottom - h - 2))
              .toDouble();
          final left = (topP.dx - w / 2)
              .clamp(
                inset.left + 6,
                max(inset.left + 6, viewW - inset.right - w - 6),
              )
              .toDouble();
          return Stack(
            children: [
              // simple amber outline, like a selected army card
              Positioned(
                left: tl.dx,
                top: tl.dy,
                width: br.dx - tl.dx,
                height: br.dy - tl.dy,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white12,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.amber, width: 2),
                    ),
                  ),
                ),
              ),
              // the buttons sit in a row at the bottom centre of the screen,
              // small, spaced apart, with no background behind them
              Positioned(
                left: inset.left,
                right: inset.right,
                bottom: inset.bottom + 4,
                child: Center(
                  child: Transform.scale(
                    scale: 0.8,
                    alignment: Alignment.bottomCenter,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final it in items)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 9),
                            child: it,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// A glossy pill button (green = upgrade, red = demolish, ...).
  /// [onPressed] null = greyed out.
  Widget fancyButton({
    required Widget icon,
    required Widget label,
    required List<Color> colors,
    VoidCallback? onPressed,
  }) {
    final on = onPressed != null;
    const shadow = [Shadow(color: Color(0x88000000), blurRadius: 3)];
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: on ? 1 : 0.45,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
          ),
          border: Border.all(color: const Color(0xCCFFFFFF), width: 1.5),
          boxShadow: on
              ? const [
                  BoxShadow(
                    color: Color(0x55000000),
                    blurRadius: 5,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: on
                ? () {
                    Sound.play(Sfx.tap);
                    onPressed();
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 16, 6),
              child: IconTheme(
                data: const IconThemeData(color: Colors.white, size: 20),
                child: DefaultTextStyle.merge(
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    shadows: shadow,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const RadialGradient(
                            center: Alignment(0, -.5),
                            radius: 1,
                            colors: [Colors.white, Color(0xFFDDE6EC)],
                          ),
                          border: Border.all(
                            color: const Color(0x66000000),
                            width: 1,
                          ),
                        ),
                        child: icon,
                      ),
                      const SizedBox(width: 8),
                      Flexible(child: label),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const _greenBtn = [
    Color(0xFF9CCC65),
    Color(0xFF43A047),
    Color(0xFF2E7D32),
  ];
  static const _blueBtn = [
    Color(0xFF64B5F6),
    Color(0xFF1E88E5),
    Color(0xFF0D47A1),
  ];
  static const _redBtn = [
    Color(0xFFEF5350),
    Color(0xFFD32F2F),
    Color(0xFF8E0000),
  ];

  /// Everything about one building, shown in a glass card.
  Widget buildingDetail(Building b, {bool compact = false}) {
    final ctx = context;
    void closeDetail() => setState(() => detailB = null);
    final isHall = b.type == BType.armyHall;
    final produces = b.info.produces;
    return SingleChildScrollView(
      padding: compact
          ? const EdgeInsets.fromLTRB(10, 6, 4, 8)
          : const EdgeInsets.fromLTRB(14, 10, 8, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GameIcon(b.info.icon, size: compact ? 30 : 48, level: b.level),
              SizedBox(width: compact ? 8 : 12),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${b.info.name} - Level ${b.level}',
                      style: compact
                          ? Theme.of(ctx).textTheme.titleSmall
                          : Theme.of(ctx).textTheme.titleMedium,
                    ),
                    Row(
                      children: [
                        for (
                          var i = 0;
                          i < levelStyle(b.level, b.info.icon).stars;
                          i++
                        )
                          Icon(
                            Icons.star,
                            size: 16,
                            color: levelStyle(b.level, b.info.icon).color,
                          ),
                        if (b.level > 1) const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '${levelStyle(b.level, b.info.icon).name} - '
                            '${levelStyle(b.level, b.info.icon).feature}'
                            '${b.level >= maxLevel ? ' (max)' : ''}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded),
                onPressed: closeDetail,
              ),
            ],
          ),
          SizedBox(height: compact ? 6 : 12),
          if (produces != null)
            Row(
              children: [
                GameIcon(produces == 'coin' ? coinIcon : foodIcon, size: 20),
                const SizedBox(width: 6),
                Text('Stored: ${b.stored} / ${b.capacity}'),
              ],
            ),
          if (isHall) ...[
            Text('Housing: ${housedIn(b)} / ${b.hallCap} units'),
            const SizedBox(height: 6),
            armyChips(size: compact ? 22 : 30),
          ],
          if (b.type == BType.coinHall)
            Text('Holds +${b.storageCap} coin  |  Coin: $coin / $coinCap'),
          if (b.type == BType.foodHall)
            Text(
              'Holds +${b.storageCap} food  |  Food: ${food.floor()} / $foodCap',
            ),
          if (b.upgrading) ...[
            Text(
              'Upgrading... '
              '${fmtDur(b.upgradeEnd!.difference(DateTime.now()).inSeconds)} left'
              '  |  Builders: ${b.builders + 1}  '
              '(speed x${b.buildSpeed.toStringAsFixed(1)})',
            ),
            const SizedBox(height: 6),
            // long upgrade? hire more builders to make it faster
            if (b.upgradeEnd!.difference(DateTime.now()).inSeconds > 15)
              OutlinedButton.icon(
                icon: const GameIcon(coinIcon, size: 20),
                onPressed:
                    b.builders >= Building.maxBuilders || coin < b.hireCost
                    ? null
                    : () {
                        hireBuilder(b);
                        setState(() {});
                      },
                label: Text(
                  b.builders >= Building.maxBuilders
                      ? 'Max 3 builders (x2.0)'
                      : 'Hire builder (${b.hireCost}) '
                            '-> x${Building.speedFor(b.builders + 1).toStringAsFixed(1)}',
                ),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.close_rounded),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.deepPurple.shade700,
              ),
              onPressed: () {
                closeDetail();
                cancelUpgrade([b]);
              },
              label: Text('Cancel upgrade (+${b.cancelRefund} coin back)'),
            ),
          ],
          const SizedBox(height: 8),
          if (!compact) ...[
            buildingStats(b),
            const SizedBox(height: 8),
            perkPanel(b),
            if (b.level < maxLevel) upgradePreview(b),
          ],
          SizedBox(height: compact ? 6 : 16),
          Wrap(
            spacing: compact ? 6 : 12,
            runSpacing: compact ? 4 : 8,
            children: [
              if (produces != null)
                FilledButton.icon(
                  icon: const Icon(Icons.download),
                  onPressed: b.stored > 0
                      ? () {
                          final got = collect(b);
                          closeDetail();
                          if (got == 0) toast(collectMsg(produces, got));
                        }
                      : null,
                  label: Text('Collect ${b.stored}'),
                ),
              if (isHall)
                fancyButton(
                  colors: _blueBtn,
                  icon: const ArmyAction(size: 26),
                  onPressed: () {
                    closeDetail();
                    showShop(tab: 2); // open the Army tab
                  },
                  label: const Text('Buy army'),
                ),
              // a farm in a 2x2 field is upgraded with its whole
              // field (the field shows the weakest farm anyway)
              if (farmFieldOf(b) == null)
                fancyButton(
                  colors: _greenBtn,
                  icon: const HammerAction(destroy: false, size: 26),
                  onPressed: b.level >= maxLevel
                      ? null
                      : () {
                          upgrade(b);
                          closeDetail();
                        },
                  label: Text(
                    b.level >= maxLevel
                        ? 'Max level'
                        : 'Upgrade (${b.upgradeCost} coin)',
                  ),
                ),
              if (b.type != BType.townHall)
                fancyButton(
                  colors: _redBtn,
                  icon: const HammerAction(destroy: true, size: 26),
                  onPressed: b.upgrading
                      ? null
                      : () {
                          closeDetail();
                          demolish(b);
                        },
                  label: b.upgrading
                      ? const Text('Demolish (after upgrade)')
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Demolish'),
                            const SizedBox(width: 10),
                            refundChips(b),
                          ],
                        ),
                ),
              // four farms in a square: upgrade the whole field
              if (farmFieldOf(b) != null)
                Builder(
                  builder: (_) {
                    final todo = upgradableIn(farmFieldOf(b)!);
                    final cost = todo.fold<int>(0, (a, m) => a + m.upgradeCost);
                    return fancyButton(
                      colors: _greenBtn,
                      icon: const HammerAction(destroy: false, size: 26),
                      onPressed: todo.isEmpty
                          ? null
                          : () {
                              upgradeField(farmFieldOf(b)!);
                              closeDetail();
                            },
                      label: Text(
                        todo.isEmpty
                            ? 'Whole field busy / max'
                            : 'Upgrade whole field (${todo.length} farms, $cost coin)',
                      ),
                    );
                  },
                ),
            ],
          ),
          if (!compact) ...[
            const SizedBox(height: 12),
            const Text(
              'Tip: long-press and drag a building to move it.',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ],
      ),
    );
  }

  // every unit type with how many you own
  Widget armyChips({double size = 30}) => Wrap(
    spacing: 12,
    runSpacing: 4,
    children: [
      for (final t in UType.values)
        if (Profile.owns(t))
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GameIcon(uinfos[t]!.icon, size: size),
              const SizedBox(width: 3),
              Text(
                '${units[t]}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
    ],
  );

  // blood (hit points) of any building; cannons and archer towers also show
  // damage, attack speed and range. After the arrow: the value after upgrading.
  Widget buildingStats(Building b) {
    final up = b.level < maxLevel;
    double hpAt(int lv) => bhp(b.type, lv) * defenseBuildingHpMul;
    Widget row(
      IconData icon,
      Color color,
      String label,
      String now, [
      String? next,
    ]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          SizedBox(width: 70, child: Text(label)),
          Text(now, style: const TextStyle(fontWeight: FontWeight.bold)),
          if (next != null) ...[
            const SizedBox(width: 6),
            const Icon(Icons.arrow_forward, size: 14, color: Colors.black38),
            const SizedBox(width: 6),
            Text(
              next,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFF2E7D32),
              ),
            ),
          ],
        ],
      ),
    );

    final rows = <Widget>[
      row(
        Icons.favorite,
        const Color(0xFFE53935),
        'Blood (HP)',
        '${hpAt(b.level).round()}',
        up ? '${hpAt(b.level + 1).round()}' : null,
      ),
    ];
    if (isDefense(b.type)) {
      rows.addAll([
        row(
          Icons.bolt,
          const Color(0xFFFB8C00),
          'Damage',
          '${(defDmg(b.type, b.level) * defDmgMul(b.type, b.level)).round()}',
          up
              ? '${(defDmg(b.type, b.level + 1) * defDmgMul(b.type, b.level + 1)).round()}'
              : null,
        ),
        row(
          Icons.speed,
          const Color(0xFF1E88E5),
          'Speed',
          'every ${defCd(b.type).toStringAsFixed(1)}s',
        ),
        row(
          Icons.radar,
          const Color(0xFF43A047),
          'Range',
          '${(homeDefRange(b.type) / cell).toStringAsFixed(1)} tiles',
        ),
      ]);
    }
    if (b.type == BType.townHall) {
      // your King / Queen levels up together with the Town Hall
      String hp(int lv) =>
          '${(ustats[Profile.ruler]!.hp * rulerHpMul(lv)).round()}';
      String hit(int lv) =>
          '${(ustats[Profile.ruler]!.dmg * rulerDmgMul(lv)).round()}';
      rows.addAll([
        row(
          Icons.workspace_premium,
          const Color(0xFFFFA000),
          'Royal Lv',
          '${b.level}',
          up ? '${b.level + 1}' : null,
        ),
        row(
          Icons.shield,
          const Color(0xFF5E35B1),
          'Royal HP',
          hp(b.level),
          up ? hp(b.level + 1) : null,
        ),
        row(
          Icons.gavel,
          const Color(0xFFE64A19),
          'Royal hit',
          hit(b.level),
          up ? hit(b.level + 1) : null,
        ),
      ]);
    }
    if (b.type == BType.laboratory) {
      // a better Laboratory trains faster; Level 3 soldiers need Lab Level 3
      double sp(int lv) => 1 + 0.2 * (lv - 1);
      String mult(int lv) => 'x${sp(lv).toStringAsFixed(1)}';
      String secs(int step, int lv) =>
          fmtDur((UnitTraining.trainSecs[step] / sp(lv)).round());
      bool open(int lv) => lv >= UnitTraining.labLevelNeeded[1];
      String gate(int lv) => open(lv) ? 'open' : 'locked';
      rows.addAll([
        row(
          Icons.speed,
          const Color(0xFF1E88E5),
          'Training',
          mult(b.level),
          up ? mult(b.level + 1) : null,
        ),
        row(
          Icons.timer,
          const Color(0xFF8E24AA),
          'Lv 1 to 2',
          secs(0, b.level),
          up ? secs(0, b.level + 1) : null,
        ),
        row(
          Icons.timer_outlined,
          const Color(0xFF8E24AA),
          'Lv 2 to 3',
          secs(1, b.level),
          up ? secs(1, b.level + 1) : null,
        ),
        row(
          Icons.military_tech,
          const Color(0xFFFFA000),
          'Level 3',
          gate(b.level),
          (up && open(b.level) != open(b.level + 1)) ? gate(b.level + 1) : null,
        ),
      ]);
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0x0F000000),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(children: rows),
    );
  }

  // the big "LEVEL UP" card: the building in its new look, the new perk and
  // a hint of what comes next
  Widget levelUpCard(LevelUpReward r) {
    final info = infos[r.type]!;
    final st = levelStyle(r.level, info.icon);
    final perk = perkAt(r.type, r.level);
    final next = nextPerk(r.type, r.level);
    void close() => setState(() {
      if (rewardQueue.isNotEmpty) rewardQueue.removeAt(0);
    });

    Widget card() => Material(
      type: MaterialType.transparency,
      child: Container(
        width: 300,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFF8E1), Color(0xFFFFE082)],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFF3E2723), width: 4),
          boxShadow: [
            BoxShadow(
              color: st.color.withAlpha(180),
              blurRadius: 28,
              spreadRadius: 4,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'LEVEL UP!',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w900,
                letterSpacing: 2,
                color: Color(0xFF3E2723),
              ),
            ),
            const SizedBox(height: 6),
            GameIcon(info.icon, size: 130, level: r.level),
            const SizedBox(height: 4),
            Text(
              '${info.name} - Level ${r.level}',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Color(0xFF3E2723),
              ),
            ),
            if (st.stars > 0)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < st.stars; i++)
                    const Icon(
                      Icons.star_rounded,
                      size: 20,
                      color: Color(0xFFFFA000),
                    ),
                ],
              ),
            Text(
              '${st.name} - ${st.feature}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF5D4037)),
            ),
            if (perk != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF2E7D32),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    const Text(
                      'NEW!',
                      style: TextStyle(
                        color: Color(0xFFFFE082),
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2,
                      ),
                    ),
                    Text(
                      perk.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      perk.desc,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              next != null
                  ? 'Next: Lv ${next.level} ${next.title}'
                  : 'All milestones unlocked!',
              style: const TextStyle(fontSize: 12, color: Color(0xFF6D4C41)),
            ),
            const SizedBox(height: 10),
            FilledButton(onPressed: close, child: const Text('Awesome!')),
          ],
        ),
      ),
    );

    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: close,
        child: Container(
          color: const Color(0xAA000000),
          child: TweenAnimationBuilder<double>(
            key: ObjectKey(r),
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 3000),
            builder: (context, v, _) {
              final pop = Curves.easeOutBack.transform(
                (v / 0.15).clamp(0.0, 1.0),
              );
              return Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(painter: _ConfettiPainter(v)),
                    ),
                  ),
                  Transform.scale(
                    scale: 0.5 + 0.5 * pop,
                    // short screens (phone on its side): shrink the card to fit
                    child: Opacity(
                      opacity: pop.clamp(0.0, 1.0),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: FittedBox(fit: BoxFit.scaleDown, child: card()),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  // the milestone perks of a building: earned ones are ticked, the next one
  // is the reason to keep upgrading
  Widget perkPanel(Building b) {
    final list = perks[b.type] ?? const <Perk>[];
    if (list.isEmpty) return const SizedBox.shrink();
    final nxt = nextPerk(b.type, b.level);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0x1AFFC107),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Milestones',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          for (final p in list)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                children: [
                  Icon(
                    p.level <= b.level
                        ? Icons.check_circle
                        : Icons.lock_outline,
                    size: 16,
                    color: p.level <= b.level
                        ? const Color(0xFF2E7D32)
                        : Colors.black38,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Lv ${p.level}  ${p.title}: ${p.desc}',
                      style: TextStyle(
                        fontWeight: identical(p, nxt)
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: p.level <= b.level || identical(p, nxt)
                            ? null
                            : Colors.black45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // before / after look of the building you are about to upgrade
  Widget upgradePreview(Building b) {
    final now = levelStyle(b.level, b.info.icon);
    final next = levelStyle(b.level + 1, b.info.icon);
    Widget side(int lv, LevelStyle st, String label, bool highlight) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 124,
          height: 132,
          child: Center(child: GameIcon(b.info.icon, size: 104, level: lv)),
        ),
        Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 12,
            color: highlight ? Colors.black87 : Colors.black54,
          ),
        ),
        Text(
          st.feature,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            color: highlight ? Colors.green.shade800 : Colors.black45,
          ),
        ),
      ],
    );
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: BoxDecoration(
        color: const Color(0x0F000000),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: next.color.withAlpha(150), width: 2),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          Expanded(child: side(b.level, now, 'Now - Lv ${b.level}', false)),
          Icon(Icons.arrow_forward_rounded, color: next.color, size: 30),
          Expanded(
            child: side(b.level + 1, next, 'Next - Lv ${b.level + 1}', true),
          ),
        ],
      ),
    );
  }

  // the army sheet: every unit type marching and attacking
  void showArmy() {
    if (attackBlock()) return;
    showGlassPanel(
      context: context,
      isScrollControlled: true,
      topCenter: true,
      maxWidth: 330,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Your army', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                '$totalUnits / $totalCap housed. '
                'Tap a soldier on the map to give an order.',
                style: const TextStyle(color: Colors.black54, fontSize: 11.5),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in UType.values)
                    if (Profile.owns(t))
                      Opacity(
                        opacity: units[t]! > 0 ? 1 : 0.35,
                        child: Container(
                          width: 70,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          decoration: BoxDecoration(
                            color: uinfos[t]!.color.withAlpha(30),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Column(
                            children: [
                              AnimatedUnit(uinfos[t]!.icon, size: 46),
                              Text(
                                uinfos[t]!.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                ),
                              ),
                              Text(
                                isRuler(t)
                                    ? 'Lv $townHallLevel'
                                    : 'x ${units[t]}',
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                icon: const GameIcon(GIcon.shop, size: 20),
                label: const Text('Buy army'),
                onPressed: () {
                  Navigator.pop(ctx);
                  showShop(tab: 2); // open the Army tab
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------- menu, profile, help

  Widget raidCountdown() {
    final left = max(0, nextRaid.difference(DateTime.now()).inSeconds);
    final mm = left ~/ 60, ss = (left % 60).toString().padLeft(2, '0');
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFA726), Color(0xFFEF6C00)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white30, width: 1.5),
        boxShadow: const [
          BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      child: Row(
        children: [
          const Icon(Icons.campaign_rounded, color: Colors.white, size: 28),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Enemy army is coming - get ready!',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 14,
              ),
            ),
          ),
          bannerPill(Icons.timer_rounded, '$mm:$ss'),
        ],
      ),
    );
  }

  // the game stands still while a menu or help is open
  Future<T?> paused<T>(Future<T?> Function() open) async {
    setState(() => menuOpen = true);
    final r = await open();
    if (mounted) setState(() => menuOpen = false);
    return r;
  }

  void showMenu() {
    if (attackBlock()) return; // no settings during a fight
    paused<void>(
      () => showGlassPanel<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheet) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AnimatedUnit(
                        Profile.isQueen ? GIcon.queen : GIcon.king,
                        size: 56,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${Profile.title} ${Profile.name}',
                              style: Theme.of(ctx).textTheme.titleLarge,
                            ),
                            const Text(
                              'Game paused',
                              style: TextStyle(color: Colors.black54),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: GameIcon(
                      Sound.enabled ? GIcon.soundOn : GIcon.soundOff,
                      size: 30,
                    ),
                    title: const Text('Sound'),
                    value: Sound.enabled,
                    onChanged: (v) {
                      setState(() => Sound.enabled = v);
                      setSheet(() {});
                      if (v) Sound.play(Sfx.levelUp); // test chime
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.volume_up_rounded, size: 30),
                    title: const Text('Test the sound'),
                    subtitle: Text(
                      'Status: ${Sound.status()}  -  tap to hear a bird',
                    ),
                    onTap: () {
                      Sound.wake();
                      Sound.play(Sfx.songbird, volume: 1.0);
                      Sound.play(Sfx.levelUp, volume: 1.0);
                      setSheet(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.nights_stay_rounded, size: 30),
                    title: const Text('Day / night test'),
                    subtitle: const Text('3 min day, then 3 min night'),
                    value: Ambience.testCycle,
                    onChanged: (v) {
                      setState(() => Ambience.setTestCycle(v));
                      setSheet(() {});
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.badge_rounded, size: 30),
                    title: const Text('Change name / switch ruler'),
                    onTap: () {
                      Navigator.pop(ctx);
                      showProfileDialog();
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.help_outline_rounded, size: 30),
                    title: const Text('How to play'),
                    onTap: () {
                      Navigator.pop(ctx);
                      showGuide();
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.restart_alt_rounded,
                      size: 30,
                      color: Colors.red,
                    ),
                    title: const Text('Restart game'),
                    onTap: () {
                      Navigator.pop(ctx);
                      confirmRestart();
                    },
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Resume game'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void confirmRestart() {
    paused<void>(
      () => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
          titlePadding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
          contentPadding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          actionsPadding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          backgroundColor: const Color(0xF2F4F7EC),
          titleTextStyle: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: Colors.black87,
          ),
          contentTextStyle: const TextStyle(
            fontSize: 13,
            color: Colors.black87,
          ),
          title: const Text('Restart the game?'),
          content: const Text(
            'Your village, army and coins will be lost and you start again '
            'from the beginning.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                resetVillage();
              },
              child: const Text('Restart'),
            ),
          ],
        ),
      ),
    );
  }

  void showProfileDialog() {
    final ctl = TextEditingController(text: Profile.name);
    var queen = Profile.isQueen;
    paused<void>(
      () => showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            scrollable: true,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 32,
              vertical: 8,
            ),
            titlePadding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
            contentPadding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
            actionsPadding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
            backgroundColor: const Color(0xF2F4F7EC),
            titleTextStyle: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Colors.black87,
            ),
            contentTextStyle: const TextStyle(
              fontSize: 13,
              color: Colors.black87,
            ),
            title: const Text('Your account'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ctl,
                  maxLength: 14,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Your name',
                    prefixIcon: Icon(Icons.person_rounded),
                  ),
                  onChanged: (_) => setD(() {}),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final q in const [false, true])
                      GestureDetector(
                        onTap: () => setD(() => queen = q),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: queen == q
                                ? const Color(0xFFFFF8E1)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: queen == q
                                  ? const Color(0xFFFFA000)
                                  : Colors.black12,
                              width: queen == q ? 3 : 1.5,
                            ),
                          ),
                          child: Column(
                            children: [
                              AnimatedUnit(
                                q ? GIcon.queen : GIcon.king,
                                size: 70,
                              ),
                              Text(
                                q ? 'Queen' : 'King',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: ctl.text.trim().isEmpty
                    ? null
                    : () {
                        Profile.name = ctl.text.trim();
                        Profile.isQueen = queen;
                        applyProfile();
                        units[UType.king] = queen ? 0 : 1;
                        units[UType.queen] = queen ? 1 : 0;
                        syncAgents();
                        Navigator.pop(ctx);
                        setState(() {});
                        toast('Welcome, ${Profile.title} ${Profile.name}!');
                      },
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void showGuide() {
    Widget step(Widget icon, String title, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 40, child: Center(child: icon)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(text, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
    paused<void>(
      () => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
          titlePadding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
          contentPadding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          actionsPadding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          backgroundColor: const Color(0xF2F4F7EC),
          titleTextStyle: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: Colors.black87,
          ),
          contentTextStyle: const TextStyle(
            fontSize: 13,
            color: Colors.black87,
          ),
          title: Text('Welcome, ${Profile.title} ${Profile.name}!'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                step(
                  badge(infos[BType.coinMine]!.icon, coinColor, size: 36),
                  '1. Collect',
                  'Tap the Coin Mine and Food Farm to collect coins and food.',
                ),
                step(
                  badge(foodIcon, foodColor, size: 36),
                  '2. Feed your army',
                  'Soldiers eat food (more if they have no Army Hall bed). The Food '
                      'Hall man buys food for you when it runs low. If food AND '
                      'coin run out, soldiers leave one by one.',
                ),
                step(
                  badge(infos[BType.armyHall]!.icon, coinColor, size: 36),
                  '3. Build an army',
                  'Tap the shop stall by the river: build Army Halls and buy '
                      'soldiers in the Army tab.',
                ),
                step(
                  const Icon(
                    Icons.campaign_rounded,
                    color: Colors.deepOrange,
                    size: 32,
                  ),
                  '4. The horn',
                  'Scouts warn you 30 seconds before an enemy attack. Your '
                      'army protects your ${Profile.title}. Tap the ground to '
                      'set a rally flag.',
                ),
                step(
                  GameIcon(
                    Profile.isQueen ? GIcon.queen : GIcon.king,
                    size: 36,
                  ),
                  '5. Protect your ${Profile.title}',
                  'If your ${Profile.title} falls in a real battle you lose '
                      'everything. Buildings smashed by enemies are lost for '
                      'good - build Cannons and Archer Towers.',
                ),
                step(
                  const GameIcon(GIcon.swordsman, size: 36),
                  '6. Raid villages',
                  'Tap the ship on the river: it sails off to find enemy '
                      'villages to raid for loot. Try Practice mode first.',
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("Let's play!"),
            ),
          ],
        ),
      ),
    );
  }

  void showShop({int tab = 0}) {
    if (attackBlock()) return;
    // as tall as the screen allows below the top bar
    final shopH = max(220.0, MediaQuery.of(context).size.height - 50);
    showGlassPanel(
      context: context,
      isScrollControlled: true,
      topCenter: true, // small panel that drops from the top centre
      maxWidth: MediaQuery.of(context).size.width * 0.5, // half the screen
      topGap: 46,
      height: shopH,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final net = netFood;

          Widget heading(String text) => Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 2),
            child: Text(
              text,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          );

          // ---- tab 1: buildings
          final buildingTiles = <Widget>[
            for (final t in BType.values)
              if (t != BType.townHall)
                Builder(
                  builder: (_) {
                    final i = infos[t]!;
                    final haveLab = t == BType.laboratory && hasLab;
                    final ok = coin >= i.coin && food >= i.food && !haveLab;
                    final costIcon = i.coin > 0 ? coinIcon : foodIcon;
                    final costNum = i.coin > 0 ? i.coin : i.food;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: badge(i.icon, i.color, size: 36),
                      title: Text(i.name),
                      subtitle: Text(
                        haveLab
                            ? 'You already have a Laboratory'
                            : t == BType.laboratory
                            ? 'A training area (6x6) with a weapon store. Only one allowed.'
                            : 'Then tap the map to place it',
                      ),
                      trailing: FilledButton.icon(
                        icon: GameIcon(costIcon, size: 20),
                        onPressed: ok
                            ? () {
                                if (attackBlock()) return;
                                Navigator.pop(ctx);
                                setState(() => selected = t);
                              }
                            : null,
                        label: Text('$costNum'),
                      ),
                    );
                  },
                ),
          ];

          // ---- tab 2: buy / sell food
          final foodTiles = <Widget>[
            heading('Buy food'),
            for (final pack in const [
              [100, 50],
              [500, 200],
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: badge(foodIcon, foodColor, size: 36),
                title: Text('Food +${pack[0]}'),
                subtitle: food >= foodCap
                    ? const Text('Food storage full')
                    : null,
                trailing: FilledButton.icon(
                  icon: const GameIcon(coinIcon, size: 20),
                  onPressed: coin >= pack[1] && food < foodCap
                      ? () {
                          buyFood(pack[0], pack[1]);
                          setSheet(() {});
                        }
                      : null,
                  label: Text('${pack[1]}'),
                ),
              ),
            const Divider(height: 24),
            heading('Sell food'),
            for (final pack in const [
              [100, 30],
              [500, 140],
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: badge(foodIcon, foodColor, size: 36),
                title: Text('Sell ${pack[0]} food'),
                subtitle: coin >= coinCap
                    ? const Text('Coin storage full')
                    : (food < pack[0] ? const Text('Not enough food') : null),
                trailing: FilledButton.icon(
                  icon: const GameIcon(coinIcon, size: 20),
                  onPressed: food >= pack[0] && coin < coinCap
                      ? () {
                          sellFood(pack[0], pack[1]);
                          setSheet(() {});
                        }
                      : null,
                  label: Text('+${pack[1]}'),
                ),
              ),
          ];

          // ---- tab 3: army
          final armyTiles = <Widget>[
            for (final t in UType.values)
              if (!isRuler(t)) // the King and the Queen can't be bought
                Builder(
                  builder: (_) {
                    final u = uinfos[t]!;
                    final block = unitBlock(t);
                    final eats = u.make > 0
                        ? 'eats ${perMin(u.eat)}, grows ${perMin(u.make)} food/min'
                        : 'eats ${perMin(u.eat)} food/min';
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: AnimatedUnit(u.icon, size: 40),
                      title: Text(
                        '${u.name}  (owned ${units[t]})'
                        '${UnitTraining.tierOf(t) > 0 ? '  ${'★' * UnitTraining.tierOf(t)}' : ''}',
                      ),
                      isThreeLine: block == null,
                      subtitle: Text(block ?? '${u.role}\n$eats'),
                      trailing: FilledButton.icon(
                        icon: const GameIcon(coinIcon, size: 20),
                        onPressed: block == null
                            ? () {
                                buyUnit(t);
                                setSheet(() {});
                              }
                            : null,
                        label: Text('${u.cost}'),
                      ),
                    );
                  },
                ),
          ];

          // ---- tab 4: the ship (every upgrade = one more cannon on the deck)
          final shipTiles = <Widget>[
            heading('Your ship'),
            SizedBox(
              height: 118,
              child: Row(
                children: [
                  for (final lv in [
                    ShipUpgrade.level,
                    if (!ShipUpgrade.isMax) ShipUpgrade.level + 1,
                  ])
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _ShipPreviewPainter(lv),
                            ),
                          ),
                          Text(
                            lv == ShipUpgrade.level ? 'Now' : 'Next upgrade',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const GameIcon(GIcon.cannon, size: 40),
              title: Text(
                '${ShipUpgrade.name}  (level ${ShipUpgrade.level} / '
                '${ShipUpgrade.maxLevel})',
              ),
              subtitle: Text(
                ShipUpgrade.level == 0
                    ? 'No cannons yet: it only carries your soldiers. '
                          'Upgrade it to put cannons on the deck.'
                    : '${ShipUpgrade.cannons} cannon'
                          '${ShipUpgrade.cannons == 1 ? '' : 's'} fire at '
                          'the enemy in every raid.',
              ),
            ),
            const Divider(height: 24),
            if (ShipUpgrade.isMax)
              const ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Fully upgraded'),
                subtitle: Text('Your ship carries all its cannons.'),
              )
            else
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const GameIcon(GIcon.cannon, size: 36),
                title: Text('Upgrade: ${ShipUpgrade.nextName}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('+1 cannon on the deck'),
                    const SizedBox(height: 4),
                    if (coin >= ShipUpgrade.nextCost)
                      const Text(
                        'Ready: you have enough coins!',
                        style: TextStyle(
                          color: Color(0xFF2E7D32),
                          fontWeight: FontWeight.bold,
                        ),
                      )
                    else ...[
                      LinearProgressIndicator(
                        value: (coin / ShipUpgrade.nextCost).clamp(0.0, 1.0),
                        minHeight: 6,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$coin / ${ShipUpgrade.nextCost}  -  '
                        '${ShipUpgrade.nextCost - coin} more coins',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ],
                ),
                trailing: FilledButton.icon(
                  icon: const GameIcon(coinIcon, size: 20),
                  onPressed: coin >= ShipUpgrade.nextCost
                      ? () {
                          buyShipUpgrade();
                          setSheet(() {});
                        }
                      : null,
                  label: Text('${ShipUpgrade.nextCost}'),
                ),
              ),
          ];

          // ---- tab 5: the Laboratory (three training levels per unit)
          final labTiles = <Widget>[
            if (!hasLab)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: badge(
                  infos[BType.laboratory]!.icon,
                  infos[BType.laboratory]!.color,
                  size: 36,
                ),
                title: const Text('No Laboratory yet'),
                subtitle: Text(
                  'Build a Laboratory (${infos[BType.laboratory]!.coin} coin, '
                  'tab Buildings). There your soldiers can be trained: new '
                  'recruits, trained soldiers, then advanced training.',
                ),
              )
            else ...[
              heading('Laboratory  Level ${lab!.level}'),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'New soldiers are Level 1. When you have enough food and '
                  'coin, all soldiers of a type walk to the training yard next '
                  'to the Laboratory and train there together. While training '
                  'they eat ${(UnitTraining.extraEat + 1).round()}x food and '
                  'you pay coin for their weapons. When the training is done '
                  'they eat normally and cost no more coin. Level 3 needs a '
                  'Laboratory at Level ${UnitTraining.labLevelNeeded[1]}. A '
                  'higher Laboratory trains faster.',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              for (final t in UType.values)
                if (!isRuler(t) && (units[t] ?? 0) > 0)
                  Builder(
                    builder: (_) {
                      final u = uinfos[t]!;
                      final c = UnitTraining.of(t);
                      final n = c[0] + c[1] + c[2];
                      final job = UnitTraining.jobs[t];
                      final k = UnitTraining.nextToTrain(t);
                      final String status;
                      if (job != null) {
                        final pct =
                            (job.secs / UnitTraining.trainSecs[job.from] * 100)
                                .clamp(0, 100)
                                .round();
                        status =
                            '${job.n} training to '
                            '${UnitTraining.tierNames[job.from + 1]}  $pct%\n'
                            'Weapons: '
                            '${UnitTraining.weaponCost(t, job.from) * job.n} '
                            'coin in total';
                      } else if (k < 0) {
                        status = 'All soldiers are fully trained';
                      } else if (lab!.level < UnitTraining.labLevelNeeded[k]) {
                        status =
                            'Needs a Laboratory at Level '
                            '${UnitTraining.labLevelNeeded[k]}';
                      } else if (!UnitTraining.isAuto(t)) {
                        status = 'Training is switched off';
                      } else {
                        status = 'Waiting for enough food and coin';
                      }
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        leading: AnimatedUnit(u.icon, size: 40),
                        title: Text('${u.name}  x$n'),
                        isThreeLine: true,
                        subtitle: Text(
                          'Level 1: ${c[0]}   Level 2: ${c[1]}   '
                          'Level 3: ${c[2]}\n$status',
                        ),
                        trailing: Switch(
                          value: UnitTraining.isAuto(t),
                          onChanged: (v) {
                            UnitTraining.auto[t] = v;
                            setSheet(() {});
                          },
                        ),
                      );
                    },
                  ),
              if (!UType.values.any((t) => !isRuler(t) && (units[t] ?? 0) > 0))
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Buy soldiers first: they come here to train.'),
                ),
            ],
          ];

          // short screens (phone on its side): header in ONE row, tabs with the
          // icon beside the text, and the sheet uses almost the full height
          final screen = MediaQuery.of(ctx).size;
          const compact = true; // the shop is always the small panel
          Tab shopTab(GIcon g, String label) => compact
              ? Tab(
                  height: 36,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GameIcon(g, size: 16),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                )
              : Tab(icon: GameIcon(g, size: 26), text: label);
          final stats = <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                badge(coinIcon, coinColor, size: 20),
                const SizedBox(width: 4),
                Text('$coin'),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                badge(foodIcon, foodColor, size: 20),
                const SizedBox(width: 4),
                Text('${food.floor()}'),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const GameIcon(GIcon.soldier, size: 20),
                const SizedBox(width: 4),
                Text('$totalUnits / $totalCap'),
              ],
            ),
            Text(
              'Food ${net >= 0 ? 'gain' : 'use'}: '
              '${perMin(net.abs())} per minute',
            ),
          ];

          Widget tabList(List<Widget> tiles) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            children: tiles,
          );

          return SafeArea(
            child: SizedBox(
              height: double.infinity,
              child: DefaultTabController(
                initialIndex: tab,
                length: 5,
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, compact ? 8 : 16, 20, 0),
                      child: compact
                          ? Row(
                              children: [
                                const GameIcon(GIcon.shop, size: 28),
                                const SizedBox(width: 8),
                                Text(
                                  'Shop',
                                  style: Theme.of(ctx).textTheme.titleMedium,
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Wrap(
                                    spacing: 14,
                                    runSpacing: 2,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: stats,
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const GameIcon(GIcon.shop, size: 34),
                                    const SizedBox(width: 10),
                                    Text(
                                      'Shop',
                                      style: Theme.of(ctx).textTheme.titleLarge,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 16,
                                  runSpacing: 4,
                                  children: stats.sublist(0, 3),
                                ),
                                const SizedBox(height: 4),
                                stats[3],
                              ],
                            ),
                    ),
                    SizedBox(height: compact ? 0 : 4),
                    TabBar(
                      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                      tabs: [
                        shopTab(GIcon.townHall, 'Buildings'),
                        shopTab(foodIcon, 'Food'),
                        shopTab(GIcon.soldier, 'Army'),
                        shopTab(GIcon.cannon, 'Ship'),
                        shopTab(GIcon.laboratory, 'Lab'),
                      ],
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          tabList(buildingTiles),
                          tabList(foodTiles),
                          tabList(armyTiles),
                          tabList(shipTiles),
                          tabList(labTiles),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------------- UI

  Widget hudButton(String tip, Widget icon, VoidCallback onTap) => Tooltip(
    message: tip,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: Color(0xB31B2327),
          shape: BoxShape.circle,
        ),
        child: icon,
      ),
    ),
  );

  Widget chip(
    GIcon icon,
    Color color,
    String text, {
    Color textColor = Colors.white,
    Widget? extra,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(3, 3, 10, 3),
      decoration: BoxDecoration(
        color: const Color(0xB31B2327),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          badge(icon, color, size: 24),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              color: textColor,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
          if (extra != null) ...[const SizedBox(width: 4), extra],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final starving = food <= 0;
    final lowFood = food < 50;
    final net = netFood;
    // system bars (Android nav bar sits on the side in landscape): keep every
    // floating button / banner clear of them
    // the body below sits inside a SafeArea, so no extra inset is needed
    const inset = EdgeInsets.zero;
    final hudTop = inset.top + 56; // the village starts below the floating HUD
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // light status-bar icons (clock, battery, wifi) on the dark bar area
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFF1B2327),
        body: SafeArea(
          child: Stack(
            children: [
              LayoutBuilder(
                builder: (context, box) {
                  final sizeChanged =
                      (viewW - box.maxWidth).abs() > 1 ||
                      (viewH - box.maxHeight).abs() > 1;
                  viewW = box.maxWidth;
                  viewH = box.maxHeight;
                  fitInL = inset.left;
                  fitInR = inset.right;
                  fitInT = hudTop;
                  fitInB = inset.bottom;
                  // "fit" = the whole village with a little scenery around it
                  // a bit more room at the top and bottom, so the village is not
                  // squeezed against the bars
                  // the painted scenery is (grid + 2 * backdropPad) wide: zooming
                  // out further than this would show the black background
                  final coverZoom =
                      max(viewW, viewH) / (gridPx + 2 * backdropPad);
                  fitScale = max(
                    coverZoom,
                    min(
                      (viewW - fitInL - fitInR) / (fitPadL + gridPx + fitPadX),
                      (viewH - fitInT - fitInB) / (gridPx + 2 * fitPadY),
                    ),
                  );
                  // you can zoom out even more to see the scenery all around
                  // zoom out only as far as the whole village (no further)
                  final minZoom = fitScale;
                  // The scrollable area is exactly what the "whole village"
                  // view shows. So when fully zoomed out nothing can be moved
                  // (the screen is full), and when zoomed in you can only
                  // look around inside the village area.
                  final fm = fitMatrix();
                  final fdx = fm.storage[12];
                  final fdy = fm.storage[13];
                  final bndL = max(0.0, fdx / fitScale);
                  final bndT = max(0.0, fdy / fitScale);
                  final bndR = max(0.0, (viewW - fdx) / fitScale - gridPx);
                  final bndB = max(0.0, (viewH - fdy) / fitScale - gridPx);
                  if (!viewReady) {
                    viewReady = true;
                    tc.value =
                        fitMatrix(); // start zoomed out: whole village visible
                    // fit once more after the first real layout (the phone's
                    // bars / rotation can change the size a moment later)
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) tc.value = fitMatrix();
                    });
                  } else if (sizeChanged) {
                    // the screen changed size (rotation, bars): fit again
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) tc.value = fitMatrix();
                    });
                  }
                  // the outer detector catches taps on the shop and the ship,
                  // which stand outside the village grid
                  return GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTapUp: (d) {
                      // a tap outside the detail card closes it
                      if (detailB != null) {
                        setState(() => detailB = null);
                        return;
                      }
                      onLandmarkTap(tc.toScene(d.localPosition));
                    },
                    child: InteractiveViewer(
                      transformationController: tc,
                      constrained: false,
                      minScale:
                          minZoom, // zoom out: village + scenery all around
                      maxScale: 2.5,
                      // zoomed (almost) all the way out = go back to the exact
                      // "whole village" view, centred, like at the start
                      onInteractionEnd: (_) {
                        if (tc.value.getMaxScaleOnAxis() <= fitScale * 1.04) {
                          tc.value = fitMatrix();
                        }
                      },
                      panEnabled: dragging == null,
                      scaleEnabled: dragging == null,
                      // exactly the painted scenery: no black beyond it
                      boundaryMargin: EdgeInsets.fromLTRB(
                        bndL,
                        bndT,
                        bndR,
                        bndB,
                      ),
                      child: GestureDetector(
                        onTapUp: (d) => onTap(d.localPosition),
                        onLongPressStart: (d) => dragStart(d.localPosition),
                        onLongPressMoveUpdate: (d) => dragMove(d.localPosition),
                        onLongPressEnd: (_) => dragEnd(),
                        onLongPressCancel: dragEnd,
                        child: CustomPaint(
                          size: const Size(gridPx, gridPx),
                          painter: GamePainter(
                            buildings,
                            dragging,
                            dragValid,
                            anim,
                            floaters,
                            agents,
                            tagged,
                            taggedAt,
                            helpers: helpers,
                            defense: defense,
                            shipStart: shipStart,
                            shipOut: shipOut,
                            shipUpgradeReady:
                                !ShipUpgrade.isMax &&
                                coin >= ShipUpgrade.nextCost,
                            rangeB: rangeB,
                            rangeA: rangeA,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              // floating HUD (safe area): the whole village shows behind it
              Positioned(
                top: inset.top + 6,
                left: inset.left + 8,
                right: inset.right + 8,
                child: Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          children: [
                            GestureDetector(
                              onTap: showMenu,
                              child: chip(
                                Profile.isQueen ? GIcon.queen : GIcon.king,
                                const Color(0xFFFFA000),
                                Profile.name,
                                textColor: const Color(0xFFFFE082),
                              ),
                            ),
                            const SizedBox(width: 8),
                            chip(
                              coinIcon,
                              coinColor,
                              '$coin',
                              textColor: coin >= coinCap
                                  ? Colors.amber
                                  : Colors.white,
                              extra: Text(
                                '/$coinCap',
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            chip(
                              foodIcon,
                              foodColor,
                              '${food.floor()}',
                              textColor: lowFood
                                  ? Colors.redAccent
                                  : (food >= foodCap
                                        ? Colors.amber
                                        : Colors.white),
                              extra: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '/$foodCap',
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 11,
                                    ),
                                  ),
                                  Text(
                                    '${net >= 0 ? '+' : '-'}${perMin(net.abs())}/m',
                                    style: TextStyle(
                                      color: net >= 0
                                          ? Colors.lightGreenAccent
                                          : Colors.redAccent,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: showArmy,
                              child: chip(
                                GIcon.soldier,
                                Colors.blueGrey,
                                '$totalUnits/$totalCap',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    hudButton(
                      'Daily rewards and quests',
                      Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          const Icon(
                            Icons.card_giftcard_rounded,
                            size: 24,
                            color: Colors.white,
                          ),
                          if (DailyQuests.attention)
                            Positioned(
                              right: -5,
                              top: -5,
                              child: Container(
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE53935),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      showQuests,
                    ),
                    const SizedBox(width: 6),
                    hudButton(
                      'Village defense',
                      GameIcon(
                        defense != null ? GIcon.shieldAlert : GIcon.shield,
                        size: 32,
                      ),
                      showDefenseSheet,
                    ),
                    const SizedBox(width: 6),
                    hudButton(
                      'Menu',
                      Icon(
                        Icons.menu_rounded,
                        size: 26,
                        color: defense != null ? Colors.white38 : Colors.white,
                      ),
                      showMenu,
                    ),
                  ],
                ),
              ),
              if (menuB != null && buildings.contains(menuB))
                buildingMenu(menuB!, inset, hudTop),
              if (detailB != null &&
                  buildings.contains(detailB) &&
                  detailB!.type == BType.armyHall)
                // the army card: small, floating at the top centre
                Positioned(
                  top: hudTop,
                  left: inset.left,
                  right: inset.right,
                  child: Center(
                    child: SizedBox(
                      width: min(250.0, viewW - inset.left - inset.right - 16),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: max(
                            100.0,
                            viewH - hudTop - 8 - inset.bottom,
                          ),
                        ),
                        child: glass(
                          radius: 14,
                          child: Material(
                            type: MaterialType.transparency,
                            child: buildingDetail(detailB!, compact: true),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else if (detailB != null && buildings.contains(detailB))
                Positioned(
                  top: hudTop,
                  right: detailRight ? 8 + inset.right : null,
                  left: detailRight ? null : 8 + inset.left,
                  width: min(310.0, (viewW - inset.left - inset.right) * 0.5),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: max(120.0, viewH - hudTop - 8 - inset.bottom),
                    ),
                    child: glass(
                      child: Material(
                        type: MaterialType.transparency,
                        child: buildingDetail(detailB!),
                      ),
                    ),
                  ),
                ),
              if (defense == null && raidWarned)
                Positioned(
                  top: hudTop + (starving ? 36 : 0),
                  left: inset.left,
                  right: inset.right,
                  child: raidCountdown(),
                ),
              if (starving)
                Positioned(
                  top: hudTop,
                  left: inset.left,
                  right: inset.right,
                  child: Container(
                    color: Colors.red,
                    padding: const EdgeInsets.all(8),
                    child: const Text(
                      'Starving! Buy food or your units will leave.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              if (Sound.needsTap)
                Positioned(
                  left: 12 + inset.left,
                  bottom: 12 + inset.bottom,
                  child: GestureDetector(
                    onTap: Sound.wake,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: const [
                          GameIcon(GIcon.soundOff, size: 22),
                          SizedBox(width: 8),
                          Text(
                            'Tap anywhere to turn on sound',
                            style: TextStyle(color: Colors.white, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (defense != null)
                Positioned(
                  top: hudTop + (starving ? 36 : 0),
                  left: inset.left,
                  right: inset.right,
                  child: defenseBanner(defense!),
                ),
              if (selected != null)
                Positioned(
                  bottom: 8 + inset.bottom,
                  left: inset.left,
                  right: inset.right,
                  child: Center(
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // the building itself, so the player sees what is placed
                            GameIcon(infos[selected!]!.icon, size: 40),
                            const SizedBox(width: 10),
                            Text(
                              'Tap the map to place ${infos[selected!]!.name}',
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () => setState(() => selected = null),
                              child: const Text('Cancel'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (selected == null && anyReady && defense == null)
                Positioned(
                  right: 12 + inset.right,
                  bottom: 12 + inset.bottom,
                  child: GestureDetector(
                    onTap: collectAll,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 7, 16, 7),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFFFFE082), Color(0xFFFFA000)],
                        ),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: const Color(0xFF3E2723),
                          width: 2,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x55000000),
                            blurRadius: 6,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: const [
                          GameIcon(GIcon.coin, size: 24),
                          SizedBox(width: 6),
                          Text(
                            'Collect all',
                            style: TextStyle(
                              color: Color(0xFF3E2723),
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (levelReward != null) levelUpCard(levelReward!),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------- level-up rewards

/// A building reached a new level that deserves a celebration: a new perk
/// or a new look (every second level starts a new tier of the art).
bool wantsRewardCard(BType t, int level) =>
    perkAt(t, level) != null || (level >= 3 && level.isOdd) || level == 12;

class LevelUpReward {
  LevelUpReward(this.type, this.level);
  final BType type;
  final int level;
  DateTime? shownAt; // set when the card first appears
}

// falling confetti behind the reward card (t = 0..1, then they have left)
class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;

  static const _cols = [
    Color(0xFFFFCA28),
    Color(0xFFEF5350),
    Color(0xFF42A5F5),
    Color(0xFF66BB6A),
    Color(0xFFAB47BC),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = Random(7);
    for (var i = 0; i < 70; i++) {
      final x0 = rnd.nextDouble();
      final delay = rnd.nextDouble() * 0.4;
      final sway = 4 + rnd.nextDouble() * 10;
      final u = (t - delay) / (1 - delay);
      if (u <= 0 || u >= 1) continue;
      final x = x0 * size.width + sin(u * 7 + i) * sway;
      final y = -20 + u * (size.height + 40);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(u * 9 + i);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: 7, height: 11),
        Paint()..color = _cols[i % _cols.length],
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}

// ------------------------------------------------------------------ painter

// small helper records for the night lighting
class _Light {
  const _Light(this.c, this.rx, this.ry, this.power);
  final Offset c;
  final double rx, ry, power;
}

class _Lamp {
  const _Lamp(this.c, this.size, this.flick, {this.water});
  final Offset c;
  final double size, flick;
  final double? water; // y of the water below: draws a golden reflection
}

// Finds 2x2 squares of farms (member -> [topLeft, topRight, bottomLeft,
// bottomRight]). A farm is in at most one square. Shared by the screen (taps)
// and the painter (drawing), so both always agree on what one field is.
Map<Building, List<Building>> farmSquaresOf(
  List<Building> all,
  Building? dragging,
  DefenseSim? fight,
) {
  final farms = [
    for (final f in all)
      if (f.type == BType.foodFarm &&
          !identical(f, dragging) &&
          !(fight?.stateOf(f)?.wrecked ?? false))
        f,
  ]..sort((p, q) => p.y != q.y ? p.y.compareTo(q.y) : p.x.compareTo(q.x));
  Building? at(int x, int y) {
    for (final f in farms) {
      if (f.x == x && f.y == y) return f;
    }
    return null;
  }

  final out = <Building, List<Building>>{};
  for (final b in farms) {
    if (out.containsKey(b)) continue;
    final r = at(b.x + 1, b.y);
    final d = at(b.x, b.y + 1);
    final rd = at(b.x + 1, b.y + 1);
    if (r == null || d == null || rd == null) continue;
    if (out.containsKey(r) || out.containsKey(d) || out.containsKey(rd)) {
      continue;
    }
    final sq = [b, r, d, rd];
    for (final m in sq) {
      out[m] = sq;
    }
  }
  return out;
}

// one lamp: a lamp post standing on [foot] (height [h]) or, with [hang], a
// lantern hanging at [foot] ([h] = lantern height)
class _Spot {
  const _Spot(
    this.foot,
    this.h, {
    this.on = true,
    this.hang = false,
    this.wall = false,
    this.torch = false,
    this.water,
    this.alpha = 1,
    this.owner,
    this.sortY,
  });
  final Offset foot;
  final double h, alpha;
  final bool on, hang, wall, torch; // wall = small lantern on a building
  final double? water;
  // a mine / farm lantern: painted by the building art itself, just under
  // its miner / farmer (so the worker is never hidden behind it)
  final Building? owner;
  // a lantern painted in the sorted scene at this height (people in front
  // of it are drawn over it), instead of on top of everything
  final double? sortY;
}

class _ShipPose {
  const _ShipPose(this.c, this.sz, this.fade);
  final Offset c;
  final double sz, fade;
}

// a door or window of a building, in the building's 0..100 art coordinates
class _Opening {
  const _Opening(
    this.r, {
    this.door = false,
    this.arch = false,
    this.cross = false,
  });
  final Rect r;
  final bool door, arch, cross; // cross = planks drawn over a barn-type door
}

// where each building has its doors and windows (read from the building art)
const Map<BType, List<_Opening>> _openings = {
  BType.townHall: [
    _Opening(Rect.fromLTRB(41, 60, 59, 90), door: true, arch: true),
    _Opening(Rect.fromLTRB(15, 58, 23, 70)),
    _Opening(Rect.fromLTRB(77, 58, 85, 70)),
    _Opening(Rect.fromLTRB(46, 30, 54, 42), arch: true),
  ],
  BType.coinMine: [
    _Opening(Rect.fromLTRB(32, 50, 68, 90), door: true, arch: true),
  ],
  BType.foodFarm: [
    _Opening(Rect.fromLTRB(21, 54, 49, 80), door: true, cross: true),
    _Opening(Rect.fromLTRB(29, 28, 41, 38)),
  ],
  BType.armyHall: [
    _Opening(Rect.fromLTRB(17, 35, 23, 47), arch: true),
    _Opening(Rect.fromLTRB(47, 35, 53, 47), arch: true),
    _Opening(Rect.fromLTRB(77, 35, 83, 47), arch: true),
  ],
  BType.coinHall: [
    _Opening(Rect.fromLTRB(28, 50, 36, 83), door: true),
    _Opening(Rect.fromLTRB(46, 50, 54, 83), door: true),
    _Opening(Rect.fromLTRB(64, 50, 72, 83), door: true),
  ],
  BType.foodHall: [
    _Opening(Rect.fromLTRB(34, 60, 66, 92), door: true, cross: true),
    _Opening(Rect.fromLTRB(16, 62, 26, 74)),
    _Opening(Rect.fromLTRB(74, 62, 84, 74)),
  ],
  BType.cannon: [],
  BType.archerTower: [
    _Opening(Rect.fromLTRB(47, 60, 53, 74)),
    _Opening(Rect.fromLTRB(42, 76, 58, 93), door: true, arch: true),
  ],
};

// where the small wall lanterns hang on each building (art coordinates)
const Map<BType, List<Offset>> _wallLamps = {
  BType.townHall: [Offset(34, 67), Offset(66, 67)],
  BType.coinMine: [Offset(23, 62), Offset(77, 62)],
  BType.foodFarm: [Offset(14, 62), Offset(56, 62)],
  BType.armyHall: [Offset(18, 70), Offset(82, 70)],
  BType.coinHall: [Offset(23, 62), Offset(77, 62)],
  BType.foodHall: [Offset(28, 70), Offset(72, 70)],
  BType.cannon: [],
  BType.archerTower: [],
};

// the tiny torch stuck in the ground next to the cannon / archer tower
const Map<BType, Offset> _torches = {
  BType.cannon: Offset(11, 90),
  BType.archerTower: Offset(20, 92),
};

// how an upgraded building is scaled in its art (same as game_icons.dart)
List<double> _levelXf(int level) {
  if (level <= 2) return [0.95, 88];
  if (level == 3) return [0.9, 86];
  if (level == 4) return [0.86, 86];
  if (level <= 6) return [0.8, 84];
  if (level <= 8) return [0.76, 84];
  if (level <= 10) return [0.72, 84];
  return [0.7, 78];
}

class _OpenRect {
  const _OpenRect(this.r, this.o, this.flick, [this.worker]);
  final Rect r;
  final _Opening o;
  final double flick;
  final Building? worker; // mine / farm: its miner / farmer walks in front
}

// a fan of light below a door or window
class _Fan {
  const _Fan(this.src, this.len, this.spread, this.power);
  final Rect src;
  final double len, spread, power;
  Rect box() => Rect.fromLTRB(
    src.center.dx - src.width * spread,
    src.bottom,
    src.center.dx + src.width * spread,
    src.bottom + len,
  );
  Path path() => Path()
    ..moveTo(src.left + src.width * 0.08, src.bottom)
    ..lineTo(src.right - src.width * 0.08, src.bottom)
    ..lineTo(src.center.dx + src.width * spread, src.bottom + len)
    ..lineTo(src.center.dx - src.width * spread, src.bottom + len)
    ..close();
}

class GamePainter extends CustomPainter {
  GamePainter(
    this.buildings,
    this.dragging,
    this.dragValid,
    this.anim,
    this.floaters,
    this.agents,
    this.tagged,
    this.taggedAt, {
    this.helpers = const [],
    this.defense,
    this.shipStart,
    this.shipOut = false,
    this.shipUpgradeReady = false,
    this.rangeB,
    this.rangeA,
  }) : super(repaint: anim); // repaint every animation frame
  final List<Building> buildings;
  final Building? dragging;
  final bool dragValid;
  final AnimationController anim;
  final List<Floater> floaters;
  final List<Agent> agents;
  final List<Helper> helpers;
  final Building? tagged;
  final DateTime? taggedAt;
  final DefenseSim? defense; // enemy attack in progress, or null
  final DateTime? shipStart; // when the ship last started moving
  final bool shipOut; // true = sailing away, false = coming back
  final bool shipUpgradeReady; // enough coins for the next ship upgrade
  final Building? rangeB; // tapped cannon / archer tower: draw its range
  final Agent? rangeA; // tapped soldier / king: draw its range

  // ---- the shop stall and the raid ship, next to the river
  static const Offset shopFoot = Offset(-78, 480);
  static const double shopSize = 92;
  static const Offset hutFoot = Offset(-168, 480); // the owner's little booth
  static const double hutSize = 62;
  static const Offset tradeDock = Offset(-236, 415); // owner's trading boat
  static const double tradeSize = 58;
  static Rect get tradeRect => Rect.fromCenter(
    center: tradeDock,
    width: tradeSize,
    height: tradeSize * 100 / 120,
  ).inflate(14);
  static Rect get hutRect => Rect.fromLTWH(
    hutFoot.dx - hutSize / 2,
    hutFoot.dy - hutSize,
    hutSize,
    hutSize + 4,
  ).inflate(6);
  static const Offset dockPos = Offset(-208, 215);
  static const double shipSize = 84;
  static Rect get shopRect => Rect.fromLTWH(
    shopFoot.dx - shopSize / 2,
    shopFoot.dy - shopSize,
    shopSize,
    shopSize + 6,
  ).inflate(8);
  // the green "UPGRADE" tag above the ship (tap it: opens the Ship tab)
  static Rect get upgradeTagRect => Rect.fromCenter(
    center: dockPos + Offset(0, -shipSize * 100 / 120 / 2 - 38),
    width: 120,
    height: 30,
  );
  static Rect get shipRect => Rect.fromCenter(
    center: dockPos,
    width: shipSize,
    height: shipSize * 100 / 120,
  ).inflate(16);

  // 0 = moored at the pier, 1 = far away
  double get _shipAway {
    final s = shipStart;
    if (s == null) return 0;
    final p =
        (DateTime.now().difference(s).inMilliseconds / _GameScreenState.shipMs)
            .clamp(0.0, 1.0)
            .toDouble();
    return Curves.easeInOut.transform(shipOut ? p : 1 - p);
  }

  // seconds; the loop is 20s long and all animations repeat evenly inside it
  double get time => anim.value * 20;

  @override
  void paint(Canvas canvas, Size size) {
    // scenery outside the village (forest, mountains, river, lake)
    VillageBackdrop.paint(canvas, time);

    // the lawn: a very faint grid always, clearer while you place a building
    Lawn.paint(canvas, gridAlpha: dragging != null ? 0.30 : 0.07);

    _landmarks(canvas);
    _trainYard(canvas); // flat ground: drawn under everything

    // buildings and people are drawn back-to-front so units can walk
    // in front of (and behind) the buildings
    final fight = defense;
    if (fight != null && fight.byShip) paintEnemyShip(canvas, fight, time);
    if (fight != null) {
      for (final s in fight.states.values) {
        if (s.wrecked)
          paintRubble(canvas, s, time); // smashed during the attack
      }
    }
    final items = <_Item>[];
    final squares = _farmSquares(fight);
    for (final b in buildings) {
      if (!identical(b, dragging)) {
        final st = fight?.stateOf(b);
        if (st != null && st.wrecked) continue;
        final sq = squares[b];
        if (sq != null) {
          // 4 farms in a square = one big farm house (drawn once); each
          // farm still keeps its own bubble, upgrade timer and damage
          if (identical(sq[0], b)) {
            // the field is flat ground (drawn first); its house and farmers
            // are sorted by height together with the people walking around,
            // so soldiers can stand in front of them and never get hidden
            const fs = 2 * cell - 2;
            final top = b.y * cell + 1.0;
            for (var part = 0; part < 4; part++) {
              final y = part == 0
                  ? top - 1
                  : top + farmFieldPartY[part] / 200 * fs;
              items.add(_Item(y, () => _bigFarm(canvas, sq, part)));
            }
          }
          items.add(
            _Item((sq[0].y + 2) * cell + 0.2, () {
              _building(canvas, b, art: false);
              if (st != null) paintBuildingDamage(canvas, st);
            }),
          );
          continue;
        }
        items.add(
          _Item(
            (b.y + (b.type == BType.laboratory ? 1 : b.info.size)) * cell,
            () {
              _building(canvas, b);
              if (st != null) paintBuildingDamage(canvas, st);
            },
          ),
        );
      }
    }
    // farms side by side or one above the other are joined by a strip of
    // soil, so they read as one big farm
    for (final b in buildings) {
      if (b.type != BType.foodFarm || identical(b, dragging)) continue;
      if (squares.containsKey(b)) continue;
      if (fight?.stateOf(b)?.wrecked ?? false) continue;
      for (final o in buildings) {
        if (o.type != BType.foodFarm || identical(o, dragging)) continue;
        if (squares.containsKey(o)) continue;
        if (fight?.stateOf(o)?.wrecked ?? false) continue;
        if (o.y == b.y && o.x == b.x + 1) {
          items.add(
            _Item((b.y + 1) * cell + 0.5, () => _fieldBridge(canvas, b)),
          );
        } else if (o.x == b.x && o.y == b.y + 1) {
          items.add(
            _Item((b.y + 1) * cell + 0.5, () => _fieldBridgeDown(canvas, b)),
          );
        }
      }
    }
    for (final a in agents) {
      if (fight?.fighterOf(a)?.inside ?? false) continue; // King is indoors
      if (a.boarded) continue; // on the ship
      items.add(_Item(a.pos.dy, () => _agent(canvas, a)));
    }
    for (final h in helpers) {
      final a = h.body;
      items.add(
        _Item(a.pos.dy, () {
          if (h.rides) {
            _wagon(canvas, h);
          } else {
            _agent(canvas, a);
            if (h.pushesCart) _cart(canvas, h);
          }
        }),
      );
    }
    if (fight != null) {
      // attackers, and your fallen soldiers fading away
      for (final f in fight.fighters) {
        if (f.enemy || !f.alive) {
          items.add(
            _Item(
              f.y + (f.flying ? 300 : 0),
              () => paintDFighter(canvas, f, time),
            ),
          );
        }
      }
    }
    // lamp posts and torches stand in the scene: they are sorted with the
    // buildings and people, so a farmer / miner walking in front of one is
    // drawn over it
    final nightNow = Ambience.nightLevel;
    for (final sp in _lampSpots()) {
      if (_standing(sp)) {
        items.add(
          _Item(sp.foot.dy, () => _lampPosts(canvas, nightNow, only: [sp])),
        );
      } else if (sp.sortY != null) {
        // wall lanterns of the shop, the hut and the big farm house
        items.add(
          _Item(sp.sortY!, () => _lampPosts(canvas, nightNow, only: [sp])),
        );
      }
    }
    final yardLab = _yardLab();
    if (yardLab != null) {
      items.add(
        _Item((yardLab.y + 1) * cell - 0.5, () => _labHouse(canvas, yardLab)),
      );
    }
    items.sort((p, q) => p.y.compareTo(q.y));
    for (final i in items) {
      i.draw();
    }
    if (fight != null) {
      for (final f in fight.fighters) {
        if (!f.enemy) paintFriendBar(canvas, f);
      }
      paintDefenseFx(canvas, fight, time);
    }

    // the dragged building goes on top, with a green/red footprint
    final d = dragging;
    if (d != null) {
      canvas.drawRect(
        Rect.fromLTWH(
          d.x * cell,
          d.y * cell,
          d.info.cw * cell,
          d.info.ch * cell,
        ),
        Paint()
          ..color = dragValid
              ? const Color(0x8000C853)
              : const Color(0x80FF1744),
      );
      _building(canvas, d);
    }

    // night: dark-blue tint with warm pools of light cut out of it
    final night = Ambience.nightLevel;
    _lampPosts(canvas, night); // the lamps themselves (also seen by day)
    if (night > 0.01) _nightLayer(canvas, night);

    // birds, butterflies, leaves, cloud shadows (and fireflies at night)
    VillageBackdrop.paintSky(canvas, time);

    _rangeRing(canvas);
    _levelTag(canvas);
    _floaterLayer(canvas);
  }

  // the circle inside which the tapped cannon / tower / soldier can hit
  void _rangeRing(Canvas canvas) {
    Offset? c;
    var r = 0.0;
    final b = rangeB, a = rangeA;
    if (b != null && buildings.contains(b) && isDefense(b.type)) {
      if (defense?.stateOf(b)?.wrecked ?? false) return;
      final s = b.info.size;
      c = Offset((b.x + s / 2) * cell, (b.y + s / 2) * cell);
      r = homeDefRange(b.type);
    } else if (a != null && agents.contains(a) && !a.boarded) {
      c = a.pos;
      r = ustats[a.type]?.range ?? 0;
    }
    if (c == null || r <= 0) return;

    // soft fill + dashed edge that slowly turns
    canvas.drawCircle(c, r, Paint()..color = const Color(0x2242A5F5));
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xDDFFFFFF);
    final dashes = max(14, (r / 5).round());
    final step = 2 * pi / dashes;
    final spin = time * 0.25;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        spin + i * step,
        step * 0.55,
        false,
        edge,
      );
    }
    canvas.drawCircle(c, 3, Paint()..color = const Color(0xDDFFFFFF));
    _outlined(
      canvas,
      '${(r / cell).toStringAsFixed(1)} tiles',
      Offset(c.dx, c.dy - r - 9),
      11,
      Colors.white,
      1.0,
    );
  }

  // Finds 2x2 squares of farms (member -> [topLeft, topRight, bottomLeft,
  // bottomRight]). A farm is in at most one square.
  Map<Building, List<Building>> _farmSquares(DefenseSim? fight) =>
      farmSquaresOf(buildings, dragging, fight);

  // a 2x2 square of farms = one big field with a small house on it and
  // four farmers working together
  void _bigFarm(Canvas canvas, List<Building> sq, int part) {
    final tl = sq[0];
    final center = Offset((tl.x + 1) * cell, (tl.y + 1) * cell);
    paintFarmField(
      canvas,
      center,
      2 * cell - 2,
      t: time + _groupPhase(tl),
      level: sq.map((e) => e.level).reduce(min), // grows with the weakest
      workers: 1 - (defense?.hide ?? 0),
      part: part,
    );
  }

  // soil strip between a farm and the farm below it
  void _fieldBridgeDown(Canvas canvas, Building b) {
    const k = (cell - 2) / 100;
    final cx = (b.x + 0.5) * cell;
    final cy = (b.y + 0.5) * cell;
    final r = Rect.fromLTRB(
      cx - 19 + 3 * k + 1,
      cy + 16,
      cx - 19 + 97 * k - 1,
      cy + 25.5,
    );
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF6D4C41), Color(0xFF8D6E63)],
        ).createShader(r),
    );
    final sprout = Paint()
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF66BB6A);
    for (final x in [r.left + 6, r.center.dx, r.right - 6]) {
      canvas.drawLine(
        Offset(x, r.bottom - 1),
        Offset(x - 2, r.top + 2),
        sprout,
      );
      canvas.drawLine(
        Offset(x, r.bottom - 1),
        Offset(x + 2, r.top + 3),
        sprout,
      );
    }
  }

  // soil strip between a farm and the farm on its right
  void _fieldBridge(Canvas canvas, Building b) {
    const k = (cell - 2) / 100; // icon units -> pixels
    final cx = (b.x + 0.5) * cell;
    final top = (b.y + 0.5) * cell - (cell - 2) / 2;
    final r = Rect.fromLTRB(
      cx + 15,
      top + 78 * k,
      cx + cell - 15,
      top + 97 * k,
    );
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF8D6E63), Color(0xFF5D4037)],
        ).createShader(r),
    );
    final furrow = Paint()
      ..strokeWidth = 0.7
      ..color = const Color(0x55000000);
    for (final y in const [85.0, 91.0]) {
      canvas.drawLine(
        Offset(r.left, top + y * k),
        Offset(r.right, top + y * k),
        furrow,
      );
    }
  }

  // Mines and farms that touch each other share one animation phase, so
  // their workers walk and work together instead of looking different.
  double _groupPhase(Building b) {
    bool touching(Building p, Building q) {
      final ps = p.info.size, qs = q.info.size;
      final xGap = max(p.x - (q.x + qs), q.x - (p.x + ps));
      final yGap = max(p.y - (q.y + qs), q.y - (p.y + ps));
      return (xGap == 0 && yGap < 0) || (yGap == 0 && xGap < 0);
    }

    final group = <Building>{b};
    final todo = [b];
    while (todo.isNotEmpty) {
      final p = todo.removeLast();
      for (final q in buildings) {
        if (q.type == b.type && !group.contains(q) && touching(p, q)) {
          group.add(q);
          todo.add(q);
        }
      }
    }
    var best = double.infinity;
    for (final g in group) {
      best = min(best, (g.x * 7 + g.y * 3) * 0.15);
    }
    return best;
  }

  // shop stall (with its seller) and the raid ship at the river bank
  void _landmarks(Canvas canvas) {
    final closed = defense != null; // both are closed during an enemy attack

    // -- cobbled road: village -> pier, with a branch down to the shop
    final road = Path()
      ..moveTo(-12, 259)
      ..cubicTo(-50, 249, -100, 267, -146, 257);
    final branch = Path()
      ..moveTo(-82, 262)
      ..cubicTo(-96, 330, -70, 400, shopFoot.dx, shopFoot.dy - 6);
    for (final pth in [road, branch]) {
      // soft shadow edge + sandy base
      canvas.drawPath(
        pth,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 29
          ..color = const Color(0x333E2723),
      );
      canvas.drawPath(
        pth,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 24
          ..color = const Color(0xFFD9C49A),
      );
    }
    const stoneColors = [
      Color(0xFFCDB88C),
      Color(0xFFE2D2AD),
      Color(0xFFBFA878),
    ];
    final stoneEdge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = const Color(0x66795548);
    for (final pth in [road, branch]) {
      for (final m in pth.computeMetrics()) {
        for (var d = 5.0; d < m.length - 3; d += 9) {
          final tg = m.getTangentForOffset(d);
          if (tg == null) continue;
          final ang = atan2(tg.vector.dy, tg.vector.dx);
          final n = Offset(-tg.vector.dy, tg.vector.dx);
          for (var lane = -1; lane <= 1; lane++) {
            final k = (d * 13 + lane * 7).floor();
            final pos = tg.position + n * (lane * 7.5 + ((k % 3) - 1) * 0.8);
            canvas.save();
            canvas.translate(pos.dx, pos.dy);
            canvas.rotate(ang + ((k % 5) - 2) * 0.05);
            final rect = Rect.fromCenter(
              center: Offset.zero,
              width: 8.5 + (k % 3),
              height: 6.2,
            );
            canvas.drawOval(rect, Paint()..color = stoneColors[k.abs() % 3]);
            canvas.drawOval(rect, stoneEdge);
            canvas.restore();
          }
          // little grass tufts along both edges
          if ((d ~/ 9) % 3 == 0) {
            for (final side in const [-1.0, 1.0]) {
              final g = tg.position + n * (side * 14.5);
              final tuft = Paint()
                ..strokeWidth = 1.4
                ..strokeCap = StrokeCap.round
                ..color = const Color(0xFF558B2F);
              canvas.drawLine(g, g + const Offset(-1.6, -4), tuft);
              canvas.drawLine(g, g + const Offset(1.6, -4.5), tuft);
            }
          }
        }
      }
    }

    // -- shop: dirt patch, crates, the stall
    final f = shopFoot;
    canvas.drawOval(
      Rect.fromCenter(
        center: f + const Offset(-36, -2),
        width: 220,
        height: 26,
      ),
      Paint()..color = const Color(0x558D6E63),
    );
    for (final r in const [
      Rect.fromLTWH(-28, 460, 19, 19),
      Rect.fromLTWH(-24, 443, 15, 15),
    ]) {
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(2));
      canvas.drawRRect(rr, Paint()..color = const Color(0xFFBCAAA4));
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = const Color(0xFF5D4037),
      );
      canvas.drawLine(
        Offset(r.left + 2, r.center.dy),
        Offset(r.right - 2, r.center.dy),
        Paint()
          ..strokeWidth = 1.2
          ..color = const Color(0xFF5D4037),
      );
    }
    paintOwnerBooth(canvas, hutFoot, hutSize, time);
    paintMarketStall(canvas, f, shopSize, time, closed: closed);
    _tag(
      canvas,
      closed ? 'CLOSED' : 'SHOP',
      f + Offset(0, -shopSize - 10 + sin(time * pi) * 2),
      closed: closed,
    );

    // -- pier next to the ship (stays when the ship is away)
    final pierY = dockPos.dy + shipSize * 100 / 120 / 2 + 2;
    final bankX = VillageBackdrop.riverX(pierY) + 74;
    _pier(canvas, Rect.fromLTRB(dockPos.dx - 52, pierY, bankX, pierY + 10));

    // -- the owner's small trading boat, moored below his booth
    final tPierY = tradeDock.dy + tradeSize * 100 / 120 / 2 + 2;
    _pier(
      canvas,
      Rect.fromLTRB(
        tradeDock.dx - 34,
        tPierY,
        VillageBackdrop.riverX(tPierY) + 74,
        tPierY + 8,
      ),
    );
    paintTradeBoat(canvas, tradeDock, tradeSize, time);
    _tag(
      canvas,
      'TRADE',
      tradeDock +
          Offset(0, -tradeSize * 100 / 120 / 2 - 12 + sin(time * pi + 1) * 2),
    );

    // -- ship: bobs at the pier; sails up the river and shrinks into the
    //    distance when you send it raiding
    final a = _shipAway;
    if (a < 0.995) {
      final y = dockPos.dy - a * 540;
      final x =
          VillageBackdrop.riverX(y) +
          (dockPos.dx - VillageBackdrop.riverX(dockPos.dy)) * (1 - a);
      final scale = 1 - 0.55 * a;
      final fade = a < 0.6 ? 1.0 : (1 - (a - 0.6) / 0.4).clamp(0.0, 1.0);
      final sailing = min(1.0, a * 8);
      if (fade < 1) {
        canvas.saveLayer(
          Rect.fromCenter(center: Offset(x, y), width: 200, height: 200),
          Paint()..color = Color.fromARGB((255 * fade).round(), 255, 255, 255),
        );
      }
      paintSailingShip(
        canvas,
        Offset(x, y),
        shipSize * scale,
        time,
        sailing: sailing,
        cannons: ShipUpgrade.cannons,
      );
      if (fade < 1) canvas.restore();
      if (a < 0.04) {
        _tag(
          canvas,
          closed ? 'CLOSED' : 'RAID',
          dockPos +
              Offset(0, -shipSize * 100 / 120 / 2 - 12 + sin(time * pi) * 2),
          alpha: 1 - a * 25,
          closed: closed,
        );
        if (shipUpgradeReady && !closed) _upgradeTag(canvas, time);
      }
    }
  }

  void _pier(Canvas canvas, Rect pier) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(pier, const Radius.circular(2)),
      Paint()..color = const Color(0xFFB08968),
    );
    for (var x = pier.left + 8; x < pier.right; x += 10) {
      canvas.drawLine(
        Offset(x, pier.top + 1),
        Offset(x, pier.bottom - 1),
        Paint()
          ..strokeWidth = 1.2
          ..color = const Color(0x665D4037),
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(pier, const Radius.circular(2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFF5D4037),
    );
    for (final x in [pier.left + 2, pier.right - 4]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - 2, pier.top - 5, 6, pier.height + 10),
          const Radius.circular(2),
        ),
        Paint()..color = const Color(0xFF6D4C41),
      );
    }
  }

  // small white name tag floating above the shop and the ship
  /// A green pulsing "UPGRADE" tag over the ship: you have enough coins.
  void _upgradeTag(Canvas canvas, double time) {
    final pulse = 1 + sin(time * pi * 2) * 0.05;
    final label = TextPainter(
      text: const TextSpan(
        text: '\u25B2 UPGRADE',
        style: TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.6,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final c = upgradeTagRect.center;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(pulse);
    final r = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset.zero,
        width: label.width + 20,
        height: label.height + 8,
      ),
      const Radius.circular(12),
    );
    canvas.drawRRect(
      r.shift(const Offset(0, 2)),
      Paint()..color = const Color(0x55000000),
    );
    canvas.drawRRect(r, Paint()..color = const Color(0xFF2E9E4F));
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
    label.paint(canvas, Offset(-label.width / 2, -label.height / 2));
    canvas.restore();
  }

  void _tag(
    Canvas canvas,
    String text,
    Offset center, {
    double alpha = 1,
    bool closed = false,
  }) {
    final label = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: (closed ? const Color(0xFFB71C1C) : const Color(0xFF3E2723))
              .withAlpha((255 * alpha).round()),
          fontSize: 13,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.8,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final r = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: center,
        width: label.width + 20,
        height: label.height + 8,
      ),
      const Radius.circular(12),
    );
    canvas.drawRRect(
      r.shift(const Offset(0, 2)),
      Paint()..color = Color.fromARGB((70 * alpha).round(), 0, 0, 0),
    );
    canvas.drawRRect(
      r,
      Paint()..color = Colors.white.withAlpha((235 * alpha).round()),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = (closed ? const Color(0xFFE53935) : const Color(0xFFFFB300))
            .withAlpha((255 * alpha).round()),
    );
    label.paint(canvas, center - Offset(label.width / 2, label.height / 2));
  }

  // a door / window of the farmhouse of a 2x2 farm field, in world coordinates
  // (given in the art coordinates of a single farm's barn)
  Rect _fieldOpeningRect(List<Building> sq, Rect a) {
    final lvl = sq.map((m) => m.level).reduce(min);
    final k = (2 * cell - 2) / 200;
    final ox = sq[0].x * cell + 1.0;
    final oy = sq[0].y * cell + 1.0;
    Offset pt(double px, double py) {
      var x = px + 15, y = py; // the barn sits 15 to the right in its box
      if (lvl > 1) {
        final xf = _levelXf(lvl);
        x = 50 + (x - 50) * xf[0];
        y = xf[1] + (y - xf[1]) * xf[0];
      }
      return Offset(
        ox + (100 + (x - 50) * 1.35) * k,
        oy + (110 + (y - 80) * 1.35) * k,
      );
    }

    final p1 = pt(a.left, a.top), p2 = pt(a.right, a.bottom);
    return Rect.fromLTRB(p1.dx, p1.dy, p2.dx, p2.dy);
  }

  // a door / window of a building in world coordinates
  Rect _openingRect(Building b, Rect a) {
    final s = b.info.size;
    final size = s * cell - 2;
    final k = size / 100;
    final ox = b.x * cell + s * cell / 2 - size / 2;
    final oy = b.y * cell + s * cell / 2 - size / 2;
    var sc = 1.0, ay = 0.0;
    if (b.level > 1) {
      final xf = _levelXf(b.level);
      sc = xf[0];
      ay = xf[1];
    }
    double mx(double x) => b.level > 1 ? 50 + (x - 50) * sc : x;
    double my(double y) => b.level > 1 ? ay + (y - ay) * sc : y;
    return Rect.fromLTRB(
      ox + mx(a.left) * k,
      oy + my(a.top) * k,
      ox + mx(a.right) * k,
      oy + my(a.bottom) * k,
    );
  }

  // ------------------------------------------------------------ lamps

  // where the raid ship is right now (null = sailed out of sight)
  _ShipPose? _shipPose() {
    final a = _shipAway;
    if (a >= 0.995) return null;
    final y = dockPos.dy - a * 540;
    final x =
        VillageBackdrop.riverX(y) +
        (dockPos.dx - VillageBackdrop.riverX(dockPos.dy)) * (1 - a);
    final fade = a < 0.6 ? 1.0 : (1 - (a - 0.6) / 0.4).clamp(0.0, 1.0);
    return _ShipPose(Offset(x, y), shipSize * (1 - 0.55 * a), fade);
  }

  // the mine and the farm have a miner / farmer walking in front of them
  bool _hasWorker(Building b) =>
      b.type == BType.coinMine || b.type == BType.foodFarm;

  // the wall lanterns of one mine / farm (painted by its art, see [_building])
  List<_Spot> _ownWallSpots(Building b) {
    if (!_hasWorker(b) || identical(b, dragging)) return const [];
    if (defense?.stateOf(b)?.wrecked ?? false) return const [];
    final on = !b.upgrading;
    final big = b.info.size >= 2;
    return [
      for (final p in _wallLamps[b.type] ?? const <Offset>[])
        _Spot(
          _openingRect(b, Rect.fromLTWH(p.dx, p.dy, 0, 0)).center,
          big ? 6.0 : 4.5,
          on: on,
          wall: true,
          owner: b,
        ),
    ];
  }

  // every lamp of the village
  List<_Spot> _lampSpots() {
    final out = <_Spot>[];
    final squares = _farmSquares(defense); // 4 farms in a square = one field
    for (final b in buildings) {
      if (identical(b, dragging)) continue;
      if (defense?.stateOf(b)?.wrecked ?? false) continue; // smashed: no lamps
      final on = !b.upgrading; // dark while it is a building site
      final big = b.info.size >= 2;
      final tp = _torches[b.type];
      if (tp != null) {
        final c = _openingRect(b, Rect.fromLTWH(tp.dx, tp.dy, 0, 0)).center;
        out.add(_Spot(c, 9, on: on, torch: true));
      }
      // a farm that is part of a 2x2 field gets no lamps of its own: the
      // whole field has just one pair (added below), like a single farm
      if (squares.containsKey(b)) continue;
      for (final p in _wallLamps[b.type] ?? const <Offset>[]) {
        final c = _openingRect(b, Rect.fromLTWH(p.dx, p.dy, 0, 0)).center;
        out.add(
          _Spot(
            c,
            big ? 6.0 : 4.5,
            on: on,
            wall: true,
            owner: _hasWorker(b) ? b : null,
          ),
        );
      }
    }
    // big farm field: only 2 lanterns, on the sides of its farmhouse
    for (final e in squares.entries) {
      final sq = e.value;
      if (!identical(sq[0], e.key)) continue;
      final lvl = sq.map((m) => m.level).reduce(min);
      final fs = 2 * cell - 2;
      final k = fs / 200;
      final ox = sq[0].x * cell + 1.0;
      final oy = sq[0].y * cell + 1.0;
      final on = sq.any((m) => !m.upgrading);
      for (final p in _wallLamps[BType.foodFarm]!) {
        // the same spot as on a single farm, carried into the field art:
        // barn offset (+15), level scaling, then the farmhouse scale (1.35)
        var x = p.dx + 15, y = p.dy;
        if (lvl > 1) {
          final xf = _levelXf(lvl);
          x = 50 + (x - 50) * xf[0];
          y = xf[1] + (y - xf[1]) * xf[0];
        }
        final fx = 100 + (x - 50) * 1.35;
        final fy = 110 + (y - 80) * 1.35;
        out.add(
          _Spot(
            Offset(ox + fx * k, oy + fy * k),
            6.0,
            on: on,
            wall: true,
            // right after the farmhouse: the farmers below it stay in front
            sortY: oy + farmFieldPartY[2] / 200 * fs + 0.01,
          ),
        );
      }
    }
    // shop stall and the owner's booth: small lanterns hung on them
    out.add(
      _Spot(
        shopFoot + Offset(-shopSize * 0.4, -shopSize * 0.42),
        5.5,
        wall: true,
        sortY: -1e9, // the shop is flat ground: people always stand in front
      ),
    );
    out.add(
      _Spot(
        shopFoot + Offset(shopSize * 0.4, -shopSize * 0.42),
        5.5,
        wall: true,
        sortY: -1e9,
      ),
    );
    out.add(
      _Spot(
        hutFoot + Offset(hutSize * 0.3, -hutSize * 0.42),
        4.5,
        wall: true,
        sortY: -1e9,
      ),
    );
    // piers: a small lamp post at the end of each
    final pierY = dockPos.dy + shipSize * 100 / 120 / 2 + 2;
    out.add(_Spot(Offset(dockPos.dx - 48, pierY + 4), 20));
    final tPierY = tradeDock.dy + tradeSize * 100 / 120 / 2 + 2;
    out.add(_Spot(Offset(tradeDock.dx - 30, tPierY + 3), 18));
    // trading boat lantern
    final tw = tradeDock.dy + tradeSize * 100 / 120 / 2 - 3;
    out.add(
      _Spot(
        tradeDock + Offset(tradeSize * 0.22, -tradeSize * 0.2),
        tradeSize * 0.1,
        hang: true,
        water: tw,
      ),
    );
    // raid ship: stern, bow and mast lanterns (positions in the ship art)
    final sp = _shipPose();
    if (sp != null) {
      final k = sp.sz / 120;
      final bob = sin(time * pi) * 2.2;
      final ox = sp.c.dx - sp.sz / 2;
      final oy = sp.c.dy - sp.sz * 100 / 120 / 2;
      final water = oy + 86 * k;
      // small lanterns in the right places: on the stern castle post, under the
      // crow's nest on the mast, and on the bow rail
      for (final l in const [
        Offset(9.5, 47),
        Offset(69, 24),
        Offset(107.5, 57),
      ]) {
        out.add(
          _Spot(
            Offset(ox + l.dx * k, oy + (l.dy + bob) * k),
            sp.sz * 0.055,
            hang: true,
            water: water,
            alpha: sp.fade,
          ),
        );
      }
    }
    return out;
  }

  // a lantern: iron frame, glass that glows warm at night, a little flame
  void _lantern(Canvas canvas, Offset c, double k, double night, double flick) {
    final iron = Paint()..color = const Color(0xFF2B2F36);
    final glass = Rect.fromCenter(center: c, width: 8 * k, height: 9 * k);
    final gr = RRect.fromRectAndRadius(glass, Radius.circular(1.6 * k));
    final dayTop = const Color(0xFFDCE8EF);
    final dayBot = const Color(0xFF9DB5C4);
    final nTop = Color.fromRGBO(255, 252, 215, 1);
    final nBot = Color.fromRGBO(255, 184, 64, 1);
    canvas.drawRRect(
      gr,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(dayTop, nTop, night)!,
            Color.lerp(dayBot, nBot, night)!,
          ],
        ).createShader(glass),
    );
    if (night > 0.02) {
      // the flame
      final fl = (night * flick).clamp(0.0, 1.0);
      final fp = Path()
        ..moveTo(c.dx, c.dy - 3.4 * k)
        ..quadraticBezierTo(
          c.dx + 2.2 * k,
          c.dy - 0.2 * k,
          c.dx,
          c.dy + 2.4 * k,
        )
        ..quadraticBezierTo(
          c.dx - 2.2 * k,
          c.dy - 0.2 * k,
          c.dx,
          c.dy - 3.4 * k,
        );
      canvas.drawPath(
        fp,
        Paint()..color = Color.fromRGBO(255, 150, 40, 0.9 * fl),
      );
      canvas.drawCircle(
        c + Offset(0, 0.6 * k),
        1.1 * k,
        Paint()..color = Color.fromRGBO(255, 255, 235, fl),
      );
    }
    // iron frame
    final frame = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1 * k
      ..color = const Color(0xFF2B2F36);
    canvas.drawRRect(gr, frame);
    canvas.drawLine(
      Offset(c.dx - 1.5 * k, glass.top),
      Offset(c.dx - 1.5 * k, glass.bottom),
      frame..strokeWidth = 0.7 * k,
    );
    canvas.drawLine(
      Offset(c.dx + 1.5 * k, glass.top),
      Offset(c.dx + 1.5 * k, glass.bottom),
      frame,
    );
    // base plate, roof and ring
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(glass.left - 0.8 * k, glass.bottom, 9.6 * k, 1.5 * k),
        Radius.circular(0.6 * k),
      ),
      iron,
    );
    final roof = Path()
      ..moveTo(glass.left - 1.6 * k, glass.top)
      ..lineTo(glass.right + 1.6 * k, glass.top)
      ..lineTo(c.dx + 2.2 * k, glass.top - 3.2 * k)
      ..lineTo(c.dx - 2.2 * k, glass.top - 3.2 * k)
      ..close();
    canvas.drawPath(roof, iron);
    canvas.drawCircle(Offset(c.dx, glass.top - 4.3 * k), 1.1 * k, iron);
    // tiny shine on the roof
    canvas.drawLine(
      Offset(c.dx - 1.6 * k, glass.top - 0.9 * k),
      Offset(c.dx - 0.6 * k, glass.top - 2.6 * k),
      Paint()
        ..strokeWidth = 0.6 * k
        ..color = const Color(0x66FFFFFF),
    );
  }

  // draws all lamp posts / hanging lanterns (day and night)
  // free-standing lamp posts and torches (hanging / wall lanterns are not)
  bool _standing(_Spot s) => s.torch || (!s.wall && !s.hang);

  // [only]: draw just these (the standing ones, sorted with the people);
  // without it, everything that is NOT standing is drawn
  void _lampPosts(Canvas canvas, double night, {Iterable<_Spot>? only}) {
    final t = time;
    for (final sp
        in only ??
            _lampSpots().where(
              (s) => !_standing(s) && s.sortY == null && s.owner == null,
            )) {
      final flick = 0.9 + 0.1 * sin(t * 6.3 + sp.foot.dx * 0.37);
      final n = sp.on ? night : 0.0;
      if (sp.alpha < 0.99) {
        canvas.saveLayer(
          Rect.fromCircle(center: sp.foot, radius: 80),
          Paint()
            ..color = Color.fromARGB((255 * sp.alpha).round(), 255, 255, 255),
        );
      }
      if (sp.torch) {
        // a very small torch: wooden stick, iron cup, flickering flame
        final k = sp.h / 9;
        final f = sp.foot;
        final top = f - Offset(0, 7 * k);
        canvas.drawOval(
          Rect.fromCenter(center: f, width: 4 * k, height: 1.4 * k),
          Paint()..color = const Color(0x44000000),
        );
        canvas.drawLine(
          f,
          top,
          Paint()
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 1.5 * k
            ..color = const Color(0xFF6D4C41),
        );
        canvas.drawLine(
          f - Offset(0.4 * k, 0),
          top + Offset(-0.4 * k, 0.6 * k),
          Paint()
            ..strokeWidth = 0.4 * k
            ..color = const Color(0x55FFFFFF),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: top, width: 3.4 * k, height: 1.6 * k),
            Radius.circular(0.6 * k),
          ),
          Paint()..color = const Color(0xFF37474F),
        );
        if (sp.on) {
          // the flame burns day and night, a bit brighter in the dark
          final w = 0.85 + 0.15 * sin(t * 11 + sp.foot.dx);
          final sway = sin(t * 7 + sp.foot.dy) * 0.5 * k;
          final base = top - Offset(0, 0.6 * k);
          final h = (3.8 + 0.8 * w) * k;
          final flame = Path()
            ..moveTo(base.dx + sway, base.dy - h)
            ..quadraticBezierTo(
              base.dx + 1.9 * k,
              base.dy - h * 0.35,
              base.dx,
              base.dy,
            )
            ..quadraticBezierTo(
              base.dx - 1.9 * k,
              base.dy - h * 0.35,
              base.dx + sway,
              base.dy - h,
            );
          canvas.drawPath(flame, Paint()..color = const Color(0xFFFF8F1F));
          canvas.drawPath(
            Path()
              ..moveTo(base.dx + sway * 0.6, base.dy - h * 0.7)
              ..quadraticBezierTo(
                base.dx + 1 * k,
                base.dy - h * 0.3,
                base.dx,
                base.dy,
              )
              ..quadraticBezierTo(
                base.dx - 1 * k,
                base.dy - h * 0.3,
                base.dx + sway * 0.6,
                base.dy - h * 0.7,
              ),
            Paint()..color = const Color(0xFFFFE066),
          );
        }
      } else if (sp.wall) {
        final k = sp.h / 9;
        final c = sp.foot;
        // iron mounting bar screwed onto the wall, lantern hangs from it
        final bar = Rect.fromCenter(
          center: c - Offset(0, 10.6 * k),
          width: 8 * k,
          height: 1.7 * k,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(bar, Radius.circular(0.7 * k)),
          Paint()..color = const Color(0xFF2B2F36),
        );
        for (final dx in [-3.0, 3.0]) {
          canvas.drawCircle(
            bar.center + Offset(dx * k, 0),
            0.5 * k,
            Paint()..color = const Color(0xFF9AA3AD),
          );
        }
        canvas.drawLine(
          bar.center + Offset(0, 0.8 * k),
          c - Offset(0, 8.8 * k),
          Paint()
            ..strokeWidth = 0.8 * k
            ..color = const Color(0xFF2B2F36),
        );
        _lantern(canvas, c, k, n, flick);
      } else if (sp.hang) {
        final k = sp.h / 9;
        canvas.drawLine(
          sp.foot - Offset(0, 4.6 * k),
          sp.foot - Offset(0, 8 * k),
          Paint()
            ..strokeWidth = 0.7 * k
            ..color = const Color(0xFF2B2F36),
        );
        _lantern(canvas, sp.foot, k, n, flick);
      } else {
        final k = sp.h / 32;
        final f = sp.foot;
        // shadow and stone base
        canvas.drawOval(
          Rect.fromCenter(
            center: f + Offset(1.5 * k, 0),
            width: 11 * k,
            height: 3.4 * k,
          ),
          Paint()..color = const Color(0x44000000),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(f.dx - 3.6 * k, f.dy - 3.4 * k, 7.2 * k, 3.4 * k),
            Radius.circular(1 * k),
          ),
          Paint()..color = const Color(0xFF6D625B),
        );
        // iron pole, a little wider at the bottom
        final top = f.dy - 19 * k;
        final pole = Path()
          ..moveTo(f.dx - 1.5 * k, f.dy - 3 * k)
          ..lineTo(f.dx - 0.9 * k, top)
          ..lineTo(f.dx + 0.9 * k, top)
          ..lineTo(f.dx + 1.5 * k, f.dy - 3 * k)
          ..close();
        canvas.drawPath(pole, Paint()..color = const Color(0xFF2B2F36));
        canvas.drawLine(
          Offset(f.dx - 0.4 * k, f.dy - 4 * k),
          Offset(f.dx - 0.3 * k, top + 1 * k),
          Paint()
            ..strokeWidth = 0.6 * k
            ..color = const Color(0x55FFFFFF),
        );
        // collar rings
        for (final y in [f.dy - 7 * k, top + 2 * k]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset(f.dx, y),
                width: 4.2 * k,
                height: 1.3 * k,
              ),
              Radius.circular(0.6 * k),
            ),
            Paint()..color = const Color(0xFF3B4049),
          );
        }
        // little curled brackets holding the lantern
        final br = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9 * k
          ..color = const Color(0xFF2B2F36);
        canvas.drawPath(
          Path()
            ..moveTo(f.dx, top + 3 * k)
            ..quadraticBezierTo(
              f.dx - 4.5 * k,
              top + 3 * k,
              f.dx - 4 * k,
              top - 0.5 * k,
            ),
          br,
        );
        canvas.drawPath(
          Path()
            ..moveTo(f.dx, top + 3 * k)
            ..quadraticBezierTo(
              f.dx + 4.5 * k,
              top + 3 * k,
              f.dx + 4 * k,
              top - 0.5 * k,
            ),
          br,
        );
        _lantern(canvas, Offset(f.dx, top - 4.9 * k), k, n, flick);
      }
      if (sp.alpha < 0.99) canvas.restore();
    }
  }

  // ---- night: the dark tint has soft holes where the lamps and windows
  //      shine, so lit places keep their real colours and get a warm glow
  void _nightLayer(Canvas canvas, double night) {
    final t = time;
    const area = Rect.fromLTRB(-1800, -1800, 2600, 2600);
    final lights = <_Light>[]; // soft pools of light
    final lamps = <_Lamp>[]; // glow around every lit lantern

    for (final sp in _lampSpots()) {
      if (!sp.on) continue;
      final f = 0.9 + 0.1 * sin(t * 6.3 + sp.foot.dx * 0.37);
      final al = sp.alpha;
      if (sp.torch) {
        final k = sp.h / 9;
        final fc = sp.foot - Offset(0, 8.2 * k); // the flame
        lights.add(_Light(fc, k * 30, k * 24, 0.9 * f));
        lamps.add(_Lamp(fc, k * 0.5, f));
      } else if (sp.wall) {
        final k = sp.h / 9;
        lights.add(_Light(sp.foot, k * 28, k * 22, 0.85 * f));
        lamps.add(_Lamp(sp.foot, k * 0.85, f));
      } else if (sp.hang) {
        final k = sp.h / 9;
        lights.add(_Light(sp.foot, k * 11, k * 8, 0.95 * f * al));
        lamps.add(_Lamp(sp.foot, k * 0.9, f * al, water: sp.water));
      } else {
        final k = sp.h / 32;
        final lc = sp.foot + Offset(0, -24 * k);
        lights.add(_Light(lc, k * 62, k * 50, 0.85 * f)); // the light itself
        lights.add(_Light(sp.foot, k * 62, k * 22, 0.75 * f)); // ground pool
        lamps.add(_Lamp(lc, k * 0.95, f));
      }
    }

    // the Laboratory: four torches, a wide pool of light over the yard, extra
    // light in the zones where soldiers train, and the window and door of the
    // house (these are painted by _trainYard / _labHouse, so they are not in
    // _lampSpots)
    final yl = _yardLab();
    if (yl != null &&
        !identical(yl, dragging) &&
        !(defense?.stateOf(yl)?.wrecked ?? false)) {
      final ar = labAreaRect(yl);
      lights.add(
        _Light(
          ar.center + const Offset(0, 6),
          ar.width * 0.78,
          ar.height * 0.8,
          0.8,
        ),
      );
      final corners = [
        ar.topLeft + const Offset(1.5, 1.5),
        ar.topRight + const Offset(-1.5, 1.5),
        ar.bottomLeft + const Offset(1.5, -1.5),
        ar.bottomRight + const Offset(-1.5, -1.5),
      ];
      for (var k = 0; k < corners.length; k++) {
        final f = 0.9 + 0.1 * sin(t * 6.3 + k * 1.9);
        final fc = corners[k] + const Offset(0, -12); // the flame
        lights.add(_Light(fc, 50, 40, 0.95 * f));
        lamps.add(_Lamp(fc, 0.75, f));
      }
      final types = [
        for (final u in UType.values)
          if (!isRuler(u)) u,
      ];
      for (var i = 0; i < types.length; i++) {
        if (UnitTraining.jobs[types[i]] == null) continue; // busy zones only
        lights.add(_Light(labYardCell(yl, i).center, 36, 28, 0.7));
      }
      if (!yl.upgrading) {
        final hr = labHouseRect(yl);
        final win = Offset(hr.left + 11.5, hr.top + 26);
        lights.add(_Light(win, 26, 22, 0.9));
        lamps.add(_Lamp(win, 0.55, 0.9 + 0.1 * sin(t * 5.1)));
        lights.add(_Light(Offset(hr.left + 20, hr.top + 35), 24, 13, 0.85));
      }
    }

    // your people carry a little light, so the army stays easy to see in the
    // dark (the enemy does not: only its red ring shows)
    for (final a in agents) {
      if (a.boarded) continue;
      if (defense?.fighterOf(a)?.inside ?? false) continue; // King is indoors
      lights.add(_Light(a.pos + const Offset(0, -8), 26, 21, 0.5));
    }

    // doors and windows: light pours out of them
    final ops = <_OpenRect>[]; // openings in world coordinates
    final fans = <_Fan>[]; // light falling on the ground / walls
    final farmSquares = _farmSquares(defense);
    for (final b in buildings) {
      if (b.upgrading || identical(b, dragging)) continue;
      if (defense?.stateOf(b)?.wrecked ?? false) continue; // smashed: no light
      final sq = farmSquares[b];
      // farms in a 2x2 field have no door/window light of their own: only
      // the one farmhouse of the field shines (handled for the top-left farm)
      if (sq != null && !identical(sq[0], b)) continue;
      if (sq != null && sq.every((m) => m.upgrading)) continue;
      final list = _openings[b.type] ?? const <_Opening>[];
      for (var i = 0; i < list.length; i++) {
        final o = list[i];
        final w = sq != null
            ? _fieldOpeningRect(sq, o.r)
            : _openingRect(b, o.r);
        final fk = 0.86 + 0.14 * sin(t * 5.1 + i * 2.3 + b.x * 1.3 + b.y);
        ops.add(_OpenRect(w, o, fk, sq == null && _hasWorker(b) ? b : null));
        final big = max(w.width, w.height);
        // light bleeding out of the opening
        lights.add(
          _Light(w.center, big * (o.door ? 1.9 : 1.7), big * 1.6, 0.8 * fk),
        );
        // beam on the ground (door) or down the wall (window)
        final len = o.door
            ? max(w.height * 0.9, 20.0)
            : max(w.height * 1.3, 12.0);
        final spread = o.door ? 2.5 : 1.9;
        fans.add(_Fan(w, len, spread, (o.door ? 0.62 : 0.34) * fk));
        if (o.door) {
          lights.add(
            _Light(
              Offset(w.center.dx, w.bottom + len * 0.5),
              w.width * 1.7 + 8,
              len * 0.75,
              0.85 * fk,
            ),
          );
        }
      }
    }

    // 1) tint, with holes cut where the lights are
    canvas.saveLayer(area, Paint());
    canvas.drawRect(
      area,
      Paint()..color = Color.fromRGBO(10, 18, 64, 0.52 * night),
    );
    for (final l in lights) {
      final p = (l.power * night).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(l.c.dx, l.c.dy);
      canvas.scale(1, l.ry / l.rx);
      canvas.drawCircle(
        Offset.zero,
        l.rx,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..shader = RadialGradient(
            colors: [
              Color.fromRGBO(0, 0, 0, p),
              Color.fromRGBO(0, 0, 0, p * 0.5),
              const Color(0x00000000),
            ],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: l.rx)),
      );
      canvas.restore();
    }
    for (final f in fans) {
      canvas.drawPath(
        f.path(),
        Paint()
          ..blendMode = BlendMode.dstOut
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.fromRGBO(0, 0, 0, (f.power * night).clamp(0.0, 1.0)),
              const Color(0x00000000),
            ],
          ).createShader(f.box()),
      );
    }
    canvas.restore();

    // 2) a gentle orange tint inside the lit areas
    for (final l in lights) {
      final p = (l.power * night).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(l.c.dx, l.c.dy);
      canvas.scale(1, l.ry / l.rx);
      canvas.drawCircle(
        Offset.zero,
        l.rx,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [
              Color.fromRGBO(255, 165, 60, 0.20 * p),
              Color.fromRGBO(255, 120, 30, 0.07 * p),
              const Color(0x00FF7820),
            ],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: l.rx)),
      );
      canvas.restore();
    }

    // 3) golden beams of light from the doors and windows
    for (final f in fans) {
      final p = (f.power * night).clamp(0.0, 1.0);
      canvas.drawPath(
        f.path(),
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.fromRGBO(255, 190, 80, 0.55 * p),
              Color.fromRGBO(255, 150, 40, 0.16 * p),
              const Color(0x00FF9628),
            ],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(f.box()),
      );
    }

    // 4) the lit doors and windows themselves
    for (final o in ops) {
      final al = (night * o.flick).clamp(0.0, 1.0);
      final r = o.r;
      final shape = o.o.arch
          ? RRect.fromRectAndCorners(
              r,
              topLeft: Radius.circular(r.width / 2),
              topRight: Radius.circular(r.width / 2),
              bottomLeft: const Radius.circular(0.8),
              bottomRight: const Radius.circular(0.8),
            )
          : RRect.fromRectAndRadius(r, Radius.circular(o.o.door ? 1.0 : 1.6));
      // soft bloom just outside the frame
      canvas.drawRRect(
        shape.inflate(2.2),
        Paint()
          ..blendMode = BlendMode.plus
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5)
          ..color = Color.fromRGBO(255, 170, 60, 0.45 * al),
      );
      // warm glass: bright in the middle, deeper gold at the edges
      canvas.drawRRect(
        shape,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0, 0.2),
            radius: 0.95,
            colors: [
              Color.fromRGBO(255, 250, 215, al),
              Color.fromRGBO(255, 205, 100, al),
              Color.fromRGBO(240, 140, 40, al),
            ],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(r),
      );
      final frame = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = o.o.door ? 1.2 : 0.9
        ..color = Color.fromRGBO(70, 40, 18, 0.8 * al);
      canvas.drawRRect(shape, frame);
      if (o.o.cross) {
        canvas.drawLine(r.topLeft, r.bottomRight, frame..strokeWidth = 1.6);
        canvas.drawLine(r.topRight, r.bottomLeft, frame);
      } else if (!o.o.door || r.width > 14) {
        // window bars
        frame.strokeWidth = 0.8;
        canvas.drawLine(
          Offset(r.center.dx, r.top),
          Offset(r.center.dx, r.bottom),
          frame,
        );
        if (!o.o.door) {
          canvas.drawLine(
            Offset(r.left, r.center.dy),
            Offset(r.right, r.center.dy),
            frame,
          );
        }
      }
      // the lit door is drawn over everything, so the miner / farmer is put
      // back on top of it (only inside the door): he never walks "behind" it
      final wb = o.worker;
      if (wb != null && o.o.door && al > 0.05) {
        canvas.save();
        canvas.clipRRect(shape.inflate(3));
        _workerOnly(canvas, wb);
        canvas.restore();
      }
      // sill
      if (!o.o.door) {
        canvas.drawLine(
          Offset(r.left - 1.2, r.bottom + 0.8),
          Offset(r.right + 1.2, r.bottom + 0.8),
          Paint()
            ..strokeWidth = 1.4
            ..color = Color.fromRGBO(90, 60, 35, 0.8 * al),
        );
      }
    }

    // 5) shining halo around each lamp, and golden streaks on the water
    for (final l in lamps) {
      final al = (night * l.flick).clamp(0.0, 1.0);
      final k = l.size;
      final w = l.water;
      if (w != null) {
        for (var i = 1; i <= 5; i++) {
          final wob = sin(t * 3 + i * 1.3 + l.c.dx) * 2.5;
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(l.c.dx + wob, w + 3 + i * 5.5),
              width: (9 - i) * 2.2,
              height: 2.4,
            ),
            Paint()
              ..color = Color.fromRGBO(255, 205, 100, 0.34 * al * (1 - i / 6)),
          );
        }
      }
      canvas.drawCircle(
        l.c,
        15 * k,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [
              Color.fromRGBO(255, 200, 90, 0.6 * al),
              Color.fromRGBO(255, 160, 50, 0.18 * al),
              const Color(0x00FFA030),
            ],
            stops: const [0.0, 0.4, 1.0],
          ).createShader(Rect.fromCircle(center: l.c, radius: 15 * k)),
      );
    }
  }

  // just the miner / farmer of [b], exactly as _building draws him
  void _workerOnly(Canvas canvas, Building b) {
    final s = b.info.size;
    final r = Rect.fromLTWH(
      b.x * cell + 3,
      b.y * cell + 3,
      s * cell - 6,
      s * cell - 6,
    );
    paintWorkerOnly(
      canvas,
      b.info.icon,
      r.center,
      s * cell - 2,
      t: time + (b.info.produces != null ? _groupPhase(b) : 0.0),
      level: b.level,
      workers: 1 - (defense?.hide ?? 0),
    );
  }

  void _building(Canvas canvas, Building b, {bool art = true}) {
    // the Laboratory HOUSE is one cell (the rest of its area is the yard)
    final s = b.type == BType.laboratory ? 1 : b.info.size;
    final r = Rect.fromLTWH(
      b.x * cell + 3,
      b.y * cell + 3,
      s * cell - 6,
      s * cell - 6,
    );
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(10));

    // the Laboratory has no big house: its area is drawn by _trainYard and
    // the little house by _labHouse
    if (art && b.type != BType.laboratory) {
      // the wall lanterns of a mine / farm are painted by the art itself,
      // under the miner / farmer, so he never walks "behind" a lantern
      final wall = _ownWallSpots(b);
      // soft ground shadow + the building art
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(r.center.dx, r.bottom - 1),
          width: r.width * 0.95,
          height: r.height * 0.2,
        ),
        Paint()..color = const Color(0x44000000),
      );
      paintGameIcon(
        canvas,
        b.info.icon,
        r.center,
        s * cell - 2,
        t:
            time +
            (b.info.produces != null
                ? _groupPhase(b)
                : (b.x * 7 + b.y * 3) * 0.15),
        level: b.level,
        workers: 1 - (defense?.hide ?? 0), // they hide while enemies attack
        // cannons and archers look at the enemy during a fight
        aim: (defense?.stateOf(b)?.facing ?? false)
            ? defense!.stateOf(b)!.face
            : null,
        // cannons / archers only shoot in a real fight, never at nothing
        shotAge: defense?.stateOf(b)?.shotAge ?? 99.0,
        shootAct: defense?.stateOf(b)?.act ?? -1.0,
        underWorkers: wall.isEmpty
            ? null
            : () => _lampPosts(canvas, Ambience.nightLevel, only: wall),
      );
    }

    // upgrading overlay
    if (b.upgrading) {
      canvas.drawRRect(rr, Paint()..color = Colors.black54);
      // while enemies attack: no countdown number, just a hammer
      final underAttack = defense != null;
      paintGameIcon(
        canvas,
        underAttack ? GIcon.hammer : GIcon.hourglass,
        r.center - Offset(0, s == 2 ? 8 : 5),
        s == 2 ? 30 : 20,
      );
      if (!underAttack) {
        final secs = max(0, b.upgradeEnd!.difference(DateTime.now()).inSeconds);
        _tag(canvas, fmtDur(secs), Offset(r.center.dx, r.top - 8));
      }
      // builders at work: one more shows up for every builder you hire
      final n = b.builders + 1;
      final bs = s == 2 ? 38.0 : 27.0;
      final gap = s == 2 ? 26.0 : 15.0;
      // when enemies attack they drop the hammer and run away
      final flee = defense?.hide ?? 0;
      for (var i = 0; i < n; i++) {
        final away = i.isEven ? -1.0 : 1.0;
        paintBuilder(
          canvas,
          Offset(
            r.center.dx + (i - (n - 1) / 2) * gap + away * flee * cell * 1.6,
            r.bottom + 4,
          ),
          bs,
          time,
          phase: i * 0.31,
          flip: flee > 0.01 ? away < 0 : i.isOdd,
          flee: flee,
        );
      }
    }

    // level-up burst right after an upgrade finishes
    final up = b.upgradedAt;
    if (up != null) {
      final age = DateTime.now().difference(up).inMilliseconds / 1000.0;
      if (age >= 0 && age < 1.6) _levelUpBurst(canvas, b, r, age);
    }

    // ready-to-collect bubble with the resource icon (hidden while enemies
    // are attacking)
    // A 2x2 field of farms is ONE farm: it gets a single bubble (on its
    // top-right corner, away from the door) that shows when any of its four
    // farms has something to collect.
    final produces = b.info.produces;
    final field = produces == 'food' ? _farmSquares(defense)[b] : null;
    final group = field ?? [b];
    final bubbleHere = field == null || identical(field[1], b);
    final handled = helpers.any(
      (h) => group.any((m) => identical(h.target, m)),
    ); // collector on the way
    if (produces != null &&
        bubbleHere &&
        !handled &&
        group.any((m) => m.stored >= m.readyAmount) &&
        defense == null) {
      final c = Offset(r.right - 2, r.top + 2);
      final col = produces == 'coin' ? coinColor : foodColor;
      canvas.drawCircle(c, 10, Paint()..color = Colors.white);
      canvas.drawCircle(
        c,
        10,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = col,
      );
      paintGameIcon(canvas, produces == 'coin' ? coinIcon : foodIcon, c, 15);
    }
  }

  void _levelUpBurst(Canvas canvas, Building b, Rect r, double age) {
    final u = age / 1.6;
    final a = 1 - u;
    final col = levelStyle(b.level, b.info.icon).color;
    final c = r.center;
    // a beam of light rises from the building, with sparks floating up
    final beam = Rect.fromLTRB(
      c.dx - r.width * 0.3,
      r.top - r.height * 1.8,
      c.dx + r.width * 0.3,
      r.bottom,
    );
    canvas.drawRect(
      beam,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.white.withAlpha((160 * a).round()), col.withAlpha(0)],
        ).createShader(beam),
    );
    for (var i = 0; i < 10; i++) {
      final px = c.dx + (i - 4.5) * r.width * 0.09;
      final py = r.bottom - u * r.height * (1.1 + (i % 3) * 0.5) - (i * 7 % 13);
      canvas.drawCircle(
        Offset(px, py),
        2.6 * a + 0.5,
        Paint()..color = Colors.white.withAlpha((235 * a).round()),
      );
    }
    canvas.drawCircle(
      c,
      r.width * (0.3 + u * 0.9),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5 * a + 1
        ..color = col.withAlpha((230 * a).round()),
    );
    canvas.drawCircle(
      c,
      r.width * (0.2 + u * 0.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * a + 0.5
        ..color = Colors.white.withAlpha((200 * a).round()),
    );
    for (var i = 0; i < 10; i++) {
      final ang = i * pi / 5 + u * 1.2;
      final d = r.width * (0.3 + u * 0.8);
      canvas.drawCircle(
        c + Offset(cos(ang), sin(ang)) * d,
        3.2 * a + 0.6,
        Paint()..color = Colors.amber.withAlpha((255 * a).round()),
      );
    }
    final pos = Offset(c.dx, r.top - 6 - 22 * u);
    canvas.saveLayer(
      Rect.fromCenter(center: pos, width: 160, height: 40),
      Paint()..color = Color.fromRGBO(255, 255, 255, a),
    );
    _outlined(canvas, 'LEVEL ${b.level}', pos, 15, const Color(0xFFFFE082), a);
    canvas.restore();
  }

  // one little person: soldier, archer, cannon crew, knight or king
  // coins or food crates piled on a cart; [top] is the middle of the load
  void _paintCargo(Canvas canvas, Offset top, String cargo) {
    if (cargo == 'coin') {
      for (var i = 0; i < 6; i++) {
        final o = Offset(-7.0 + (i % 3) * 7, i < 3 ? 0 : -4.5);
        canvas.drawCircle(top + o, 3.6, Paint()..color = coinColor);
        canvas.drawCircle(
          top + o,
          3.6,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.9
            ..color = const Color(0xFFB8860B),
        );
      }
    } else if (cargo == 'food') {
      for (var i = 0; i < 3; i++) {
        final o = Offset(-8.0 + i * 7.5, -1.0 - (i == 1 ? 3 : 0));
        final r = RRect.fromRectAndRadius(
          Rect.fromCenter(center: top + o, width: 7, height: 7),
          const Radius.circular(1.5),
        );
        canvas.drawRRect(r, Paint()..color = foodColor);
        canvas.drawRRect(
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.9
            ..color = const Color(0xFF8D3B1E),
        );
      }
    }
  }

  // the Food Hall man rides a horse-drawn cart to the shop
  void _wagon(Canvas canvas, Helper h) {
    final a = h.body;
    final dir = a.flip ? -1.0 : 1.0;
    final gait = a.walk * 1.6;
    final c = a.pos; // middle of the cart, on the ground
    Offset p(double x, double y) => Offset(c.dx + dir * x, c.dy + y);
    const wood = Color(0xFF8D6E63), dark = Color(0xFF4E342E);
    const coat = Color(0xFF9C6B43), coatDark = Color(0xFF6D4326);
    const mane = Color(0xFF3E2723);
    Paint fill(Color col) => Paint()..color = col;
    Paint line(Color col, double w) => Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;

    // shadow under horse and cart
    canvas.drawOval(
      Rect.fromCenter(center: p(20, 1), width: 80, height: 8),
      fill(const Color(0x44000000)),
    );
    // horse legs (diagonal pairs swing together)
    for (var k = 0; k < 4; k++) {
      final x = const [27.0, 33.0, 41.0, 47.0][k];
      final phase = (k == 0 || k == 3) ? 0.0 : pi;
      final double swing = a.moving ? sin(gait + phase) * 4.5 : 0;
      final double lift = a.moving ? max(0.0, sin(gait + phase)) * 2 : 0;
      canvas.drawLine(
        p(x, -11),
        p(x + swing, -lift),
        line(k < 2 ? coatDark : coat, 2.4),
      );
      canvas.drawCircle(p(x + swing, -lift), 1.5, fill(mane)); // hoof
    }
    // tail
    final double sway = a.moving ? sin(gait * 2) * 2 : 0;
    canvas.drawPath(
      Path()
        ..moveTo(p(24, -19).dx, p(24, -19).dy)
        ..quadraticBezierTo(
          p(18 + sway, -18).dx,
          p(18 + sway, -18).dy,
          p(19 + sway, -7).dx,
          p(19 + sway, -7).dy,
        ),
      line(mane, 2.6),
    );
    // body, neck, head
    canvas.drawOval(
      Rect.fromCenter(center: p(37, -17), width: 27, height: 13),
      fill(coat),
    );
    Path poly(List<Offset> pts) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final q in pts.skip(1)) {
        path.lineTo(q.dx, q.dy);
      }
      return path..close();
    }

    canvas.drawPath(
      poly([p(45, -22), p(50, -32), p(55, -30), p(52, -19)]),
      fill(coat),
    );
    canvas.drawPath(
      poly([p(50, -33), p(60, -29), p(61, -25.5), p(55, -24), p(50, -28)]),
      fill(coat),
    );
    canvas.drawPath(
      poly([p(51.5, -33), p(52.5, -37), p(55, -32)]),
      fill(coatDark),
    ); // ear
    canvas.drawCircle(p(57, -28.5), 0.9, fill(Colors.black)); // eye
    canvas.drawLine(p(50, -33), p(45, -22), line(mane, 2.6)); // mane
    // harness: collar and the shafts to the cart
    canvas.drawLine(p(47, -23), p(51, -27), line(const Color(0xFFB71C1C), 2));
    canvas.drawLine(p(30, -15), p(11, -12), line(dark, 1.8));
    canvas.drawLine(p(30, -12), p(11, -9), line(dark, 1.8));
    // the driver sits at the back of the cart
    paintUnit(
      canvas,
      uinfos[a.type]!.icon,
      p(-6, -13),
      24,
      pose: UnitPose(walk: 0, moving: false, act: -1, t: time),
      flip: a.flip,
    );
    // the cart box
    final box = RRect.fromRectAndRadius(
      Rect.fromPoints(p(-14, -19), p(14, -8)),
      const Radius.circular(2),
    );
    canvas.drawRRect(box, fill(wood));
    canvas.drawRRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = dark,
    );
    canvas.drawLine(p(-14, -13.5), p(14, -13.5), line(dark, 0.8));
    // the goods on the cart (coin on the way there, food on the way back)
    _paintCargo(canvas, p(5, -19), h.cargo);
    // two wheels, turning while the cart rolls
    for (final wx in const [-9.0, 9.0]) {
      final w = p(wx, -6);
      canvas.drawCircle(w, 6, fill(dark));
      canvas.drawCircle(w, 2.4, fill(const Color(0xFFBCAAA4)));
      for (var k = 0; k < 3; k++) {
        final t = a.walk * 1.6 * dir + k * pi / 3;
        canvas.drawLine(
          w + Offset(cos(t), sin(t)) * 5.4,
          w - Offset(cos(t), sin(t)) * 5.4,
          line(const Color(0xFFBCAAA4), 0.9),
        );
      }
    }
  }

  // the cargo cart the collector pushes in front of him
  void _cart(Canvas canvas, Helper h) {
    final a = h.body;
    final dir = a.flip ? -1.0 : 1.0;
    final bob = a.moving ? sin(a.walk * 2.0) * 0.8 : 0.0;
    final c = a.pos + Offset(dir * 21, 1 + bob);
    const wood = Color(0xFF8D6E63), dark = Color(0xFF4E342E);
    // shadow
    canvas.drawOval(
      Rect.fromCenter(center: c + const Offset(0, 1), width: 28, height: 6),
      Paint()..color = const Color(0x44000000),
    );
    // handles from the box to the pusher's hands
    final hand = a.pos + Offset(dir * 4, -11);
    final back = c + Offset(-dir * 11, -9);
    final handle = Paint()
      ..color = dark
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(back, hand, handle);
    canvas.drawLine(
      back + const Offset(0, 3),
      hand + const Offset(0, 2),
      handle,
    );
    // the load first, so the box edge covers its bottom
    final top = c + const Offset(0, -14);
    _paintCargo(canvas, top, h.cargo);
    // the box
    final box = RRect.fromRectAndRadius(
      Rect.fromLTRB(c.dx - 12, c.dy - 14, c.dx + 12, c.dy - 5),
      const Radius.circular(2),
    );
    canvas.drawRRect(box, Paint()..color = wood);
    canvas.drawRRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = dark,
    );
    canvas.drawLine(
      Offset(c.dx - 12, c.dy - 9.5),
      Offset(c.dx + 12, c.dy - 9.5),
      Paint()
        ..color = dark
        ..strokeWidth = 0.8,
    );
    // wheel (it turns while the cart rolls)
    final w = c + const Offset(0, -3);
    canvas.drawCircle(w, 4.6, Paint()..color = dark);
    canvas.drawCircle(w, 2.0, Paint()..color = const Color(0xFFBCAAA4));
    final ang = a.walk * 2.0 * dir;
    for (var k = 0; k < 2; k++) {
      final t = ang + k * pi / 2;
      canvas.drawLine(
        w + Offset(cos(t), sin(t)) * 4.2,
        w - Offset(cos(t), sin(t)) * 4.2,
        Paint()
          ..color = const Color(0xFFBCAAA4)
          ..strokeWidth = 0.8,
      );
    }
  }

  Building? _yardLab() {
    for (final b in buildings) {
      if (b.type == BType.laboratory) return b;
    }
    return null;
  }

  // The ground of the Laboratory area, 4 x 3 cells (it moves as one piece):
  // the house stands in the top-left cell and the other 11 cells are the
  // training yard. Eight of them are zones, one for each type of soldier, with
  // a pennant in the colour of the soldier, a target and a green progress bar
  // while that type trains. The last three cells have a well, a weapon rack
  // and a banner. A wooden fence with four torches goes round the whole area.
  void _trainYard(Canvas canvas) {
    final lab = _yardLab();
    if (lab == null) return;
    final area = labAreaRect(lab);
    final rr = RRect.fromRectAndRadius(area, const Radius.circular(10));
    final night = Ambience.nightLevel;

    // soft shadow + a light stone rim so the area stands out from the lawn
    canvas.drawRRect(
      rr.shift(const Offset(0, 4)),
      Paint()..color = const Color(0x33000000),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(area.inflate(4), const Radius.circular(13)),
      Paint()..color = const Color(0xFFB9AE8F),
    );
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRect(area, Paint()..color = const Color(0xFFC9BE9F)); // paving

    // the house cell: neat stone slabs
    final slab = Paint()
      ..color = const Color(0x22000000)
      ..strokeWidth = 1;
    final hr = labHouseRect(lab);
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(
        Offset(hr.left, hr.top + i * 10),
        Offset(hr.right, hr.top + i * 10),
        slab,
      );
      canvas.drawLine(
        Offset(hr.left + i * 10 - (i.isOdd ? 4 : 0), hr.top),
        Offset(hr.left + i * 10 - (i.isOdd ? 4 : 0), hr.bottom),
        slab,
      );
    }

    final types = [
      for (final u in UType.values)
        if (!isRuler(u)) u,
    ];
    for (var i = 0; i < labYardCells; i++) {
      final z = labYardCell(lab, i);
      final col = labYard[i][0], row = labYard[i][1];
      // sand in a soft chessboard, with a few grains
      canvas.drawRect(
        z,
        Paint()
          ..color = (col + row).isEven
              ? const Color(0xFFDCC48E)
              : const Color(0xFFD2B979),
      );
      final rnd = Random(lab.x * 13 + lab.y * 7 + i * 31);
      final grain = Paint()..color = const Color(0x16000000);
      for (var g = 0; g < 6; g++) {
        canvas.drawCircle(
          Offset(
            z.left + 3 + rnd.nextDouble() * (cell - 6),
            z.top + 3 + rnd.nextDouble() * (cell - 6),
          ),
          0.9,
          grain,
        );
      }
      if (i < types.length) {
        _trainZone(canvas, z, types[i]);
      } else if (i == types.length) {
        _yardWell(canvas, z);
      } else if (i == types.length + 1) {
        _yardRack(canvas, z);
      } else {
        _yardBanner(canvas, z);
      }
    }
    // thin lines between the cells
    final grid = Paint()
      ..color = const Color(0x14000000)
      ..strokeWidth = 1;
    for (var c = 1; c < labW; c++) {
      canvas.drawLine(
        Offset(area.left + c * cell, area.top + (c == 1 ? cell : 0)),
        Offset(area.left + c * cell, area.bottom),
        grid,
      );
    }
    for (var r = 1; r < labH; r++) {
      canvas.drawLine(
        Offset(area.left + cell, area.top + r * cell),
        Offset(area.right, area.top + r * cell),
        grid,
      );
    }
    canvas.restore();

    canvas.drawRRect(
      rr,
      Paint()
        ..color = const Color(0x66000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    // fence: a rail and a post every half cell, all the way round
    final rail = Paint()
      ..color = const Color(0xFF8D6E63)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(area.deflate(1.5), const Radius.circular(9)),
      rail,
    );
    final post = Paint()..color = const Color(0xFF5D4037);
    final cap = Paint()..color = const Color(0xFFBCAAA4);
    void pole(double x, double y) {
      canvas.drawCircle(Offset(x, y), 3, post);
      canvas.drawCircle(Offset(x - 0.6, y - 0.8), 1.4, cap);
    }

    for (var k = 1; k < labW * 2; k++) {
      pole(area.left + k * cell / 2, area.top + 1.5);
      pole(area.left + k * cell / 2, area.bottom - 1.5);
    }
    for (var k = 1; k < labH * 2; k++) {
      pole(area.left + 1.5, area.top + k * cell / 2);
      pole(area.right - 1.5, area.top + k * cell / 2);
    }
    // a torch on every corner
    final corners = [
      area.topLeft + const Offset(1.5, 1.5),
      area.topRight + const Offset(-1.5, 1.5),
      area.bottomLeft + const Offset(1.5, -1.5),
      area.bottomRight + const Offset(-1.5, -1.5),
    ];
    for (var k = 0; k < corners.length; k++) {
      final p = corners[k];
      final fl = 0.5 + 0.5 * sin(time * 9 + k * 1.7);
      canvas.drawLine(
        p,
        p + const Offset(0, -9),
        Paint()
          ..color = const Color(0xFF4E342E)
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(
        p + const Offset(0, -10),
        7 + 10 * night + fl,
        Paint()..color = Color.fromRGBO(255, 183, 77, 0.10 + 0.22 * night),
      );
      final flame = Path()
        ..moveTo(p.dx - 2.6, p.dy - 9)
        ..quadraticBezierTo(p.dx - 3, p.dy - 14 - fl, p.dx, p.dy - 17 - fl * 2)
        ..quadraticBezierTo(p.dx + 3, p.dy - 14 - fl, p.dx + 2.6, p.dy - 9)
        ..close();
      canvas.drawPath(flame, Paint()..color = const Color(0xFFFF9800));
      canvas.drawCircle(
        p + Offset(0, -11.5 - fl * 0.5),
        1.6,
        Paint()..color = const Color(0xFFFFF59D),
      );
    }
  }

  // One training zone (one cell): pennant, target and progress bar.
  void _trainZone(Canvas canvas, Rect z, UType t) {
    final info = uinfos[t]!;
    final j = UnitTraining.jobs[t];
    // a tint in the soldier's colour, stronger while they train
    canvas.drawRect(
      z.deflate(1),
      Paint()..color = info.color.withAlpha(j != null ? 46 : 20),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(z.deflate(2.5), const Radius.circular(4)),
      Paint()
        ..color = info.color.withAlpha(j != null ? 150 : 70)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    // pennant on a pole (top-left)
    final px = z.left + 6, py = z.top + 10;
    canvas.drawLine(
      Offset(px, py),
      Offset(px, py + 13),
      Paint()
        ..color = const Color(0xFF5D4037)
        ..strokeWidth = 1.6,
    );
    final wave = sin(time * 4 + z.left) * 1.2;
    canvas.drawPath(
      Path()
        ..moveTo(px, py)
        ..lineTo(px + 8, py + 2.5 + wave)
        ..lineTo(px, py + 5.5)
        ..close(),
      Paint()..color = info.color,
    );
    // the target they train on (they face it)
    final tx = z.right - 8, ty = z.top + 20;
    canvas.drawLine(
      Offset(tx, ty),
      Offset(tx, ty + 12),
      Paint()
        ..color = const Color(0xFF6D4C41)
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(Offset(tx, ty), 6.5, Paint()..color = Colors.white);
    canvas.drawCircle(
      Offset(tx, ty),
      4.8,
      Paint()..color = const Color(0xFFD32F2F),
    );
    canvas.drawCircle(Offset(tx, ty), 3, Paint()..color = Colors.white);
    canvas.drawCircle(
      Offset(tx, ty),
      1.5,
      Paint()..color = const Color(0xFFD32F2F),
    );
    // progress bar
    if (j != null) {
      final p = (j.secs / UnitTraining.trainSecs[j.from])
          .clamp(0.0, 1.0)
          .toDouble();
      final bar = Rect.fromLTWH(z.left + 4, z.top + 3.5, z.width - 8, 4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(bar, const Radius.circular(2)),
        Paint()..color = const Color(0xAA000000),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(bar.left, bar.top, bar.width * p, bar.height),
          const Radius.circular(2),
        ),
        Paint()..color = const Color(0xFF66BB6A),
      );
    }
  }

  // Decoration cell 1: a stone well with rippling water.
  void _yardWell(Canvas canvas, Rect z) {
    final c = z.center + const Offset(0, 1);
    canvas.drawOval(
      Rect.fromCenter(center: c + const Offset(0, 9), width: 28, height: 7),
      Paint()..color = const Color(0x33000000),
    );
    canvas.drawCircle(c, 13, Paint()..color = const Color(0xFF9E9E9E));
    canvas.drawCircle(
      c,
      13,
      Paint()
        ..color = const Color(0x55000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    canvas.drawCircle(c, 9.5, Paint()..color = const Color(0xFF4FC3F7));
    final rip = (time * 0.8) % 1;
    canvas.drawCircle(
      c,
      2 + rip * 7,
      Paint()
        ..color = Color.fromRGBO(255, 255, 255, 0.55 * (1 - rip))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    // stones round the rim
    final st = Paint()..color = const Color(0xFFBDBDBD);
    for (var k = 0; k < 8; k++) {
      final a = k * pi / 4;
      canvas.drawCircle(c + Offset(cos(a), sin(a)) * 11.5, 2.2, st);
    }
  }

  // Decoration cell 2: a rack with spears, a sword and a shield.
  void _yardRack(Canvas canvas, Rect z) {
    final wood = Paint()
      ..color = const Color(0xFF6D4C41)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    final steel = Paint()
      ..color = const Color(0xFFCFD8DC)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final b = z.center + const Offset(0, 8);
    canvas.drawOval(
      Rect.fromCenter(center: b + const Offset(0, 2), width: 32, height: 6),
      Paint()..color = const Color(0x33000000),
    );
    for (var k = -1; k <= 1; k++) {
      final top = b + Offset(k * 7.0 + k * 2, -24);
      canvas.drawLine(b + Offset(k * 7.0, 0), top, wood);
      canvas.drawLine(top, top + Offset(k * 0.6, -4), steel);
    }
    canvas.drawLine(b + const Offset(-14, -9), b + const Offset(14, -9), wood);
    canvas.drawLine(b + const Offset(-14, 0), b + const Offset(14, 0), wood);
    canvas.drawCircle(
      b + const Offset(0, -12),
      4.6,
      Paint()..color = const Color(0xFF1565C0),
    );
    canvas.drawCircle(
      b + const Offset(0, -12),
      4.6,
      Paint()
        ..color = const Color(0xFFCFD8DC)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  // Decoration cell 3: the banner of the Laboratory waving on a pole.
  void _yardBanner(Canvas canvas, Rect z) {
    final b = z.center + const Offset(-4, 10);
    canvas.drawOval(
      Rect.fromCenter(center: b + const Offset(2, 1), width: 22, height: 6),
      Paint()..color = const Color(0x33000000),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: b + const Offset(0, -1), width: 12, height: 5),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFF9E9E9E),
    );
    canvas.drawLine(
      b + const Offset(0, -2),
      b + const Offset(0, -34),
      Paint()
        ..color = const Color(0xFF5D4037)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    final w1 = sin(time * 3.2) * 2.5, w2 = sin(time * 3.2 + 1.3) * 2.5;
    final flag = Path()
      ..moveTo(b.dx, b.dy - 33)
      ..quadraticBezierTo(b.dx + 9, b.dy - 33 + w1, b.dx + 17, b.dy - 31 + w2)
      ..lineTo(b.dx + 13, b.dy - 25 + w2)
      ..lineTo(b.dx + 17, b.dy - 19 + w2)
      ..quadraticBezierTo(b.dx + 9, b.dy - 21 + w1, b.dx, b.dy - 20)
      ..close();
    canvas.drawPath(flag, Paint()..color = const Color(0xFF5C6BC0));
    canvas.drawCircle(
      Offset(b.dx + 7, b.dy - 26 + w1 * 0.5),
      2.6,
      Paint()..color = const Color(0xFFFFD54F),
    );
    canvas.drawCircle(
      b + const Offset(0, -35),
      2,
      Paint()..color = const Color(0xFFFFD54F),
    );
  }

  // The Laboratory house, in the top-left cell of the area: a little stone
  // hall with an indigo roof, a smoking chimney and a bubbling flask.
  void _labHouse(Canvas canvas, Building lab) {
    final h = labHouseRect(lab);
    final x = h.left, y = h.top;
    final night = Ambience.nightLevel;
    canvas.drawOval(
      Rect.fromLTWH(x + 3, y + 33, 34, 7),
      Paint()..color = const Color(0x44000000),
    );
    // chimney (behind the roof) and its smoke
    canvas.drawRect(
      Rect.fromLTWH(x + 27, y + 1, 6, 13),
      Paint()..color = const Color(0xFF8D4E3C),
    );
    canvas.drawRect(
      Rect.fromLTWH(x + 26, y, 8, 3),
      Paint()..color = const Color(0xFF6D3A2C),
    );
    for (var k = 0; k < 3; k++) {
      final ph = (time * 0.55 + k / 3) % 1;
      canvas.drawCircle(
        Offset(x + 30 + sin(ph * 7 + k * 2) * 3, y - 2 - ph * 18),
        2 + ph * 4.5,
        Paint()..color = Color.fromRGBO(240, 240, 240, 0.55 * (1 - ph)),
      );
    }
    // walls
    final wall = RRect.fromRectAndRadius(
      Rect.fromLTWH(x + 5, y + 16, 30, 20),
      const Radius.circular(2),
    );
    canvas.drawRRect(wall, Paint()..color = const Color(0xFFE8DCC0));
    canvas.drawRRect(
      wall,
      Paint()
        ..color = const Color(0x55000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    final brick = Paint()
      ..color = const Color(0x14000000)
      ..strokeWidth = 1;
    for (var k = 1; k < 4; k++) {
      canvas.drawLine(
        Offset(x + 5, y + 16 + k * 5),
        Offset(x + 35, y + 16 + k * 5),
        brick,
      );
    }
    // roof
    final roof = Path()
      ..moveTo(x + 1, y + 19)
      ..lineTo(x + 20, y + 3)
      ..lineTo(x + 39, y + 19)
      ..close();
    canvas.drawPath(roof, Paint()..color = const Color(0xFF5C6BC0));
    canvas.drawPath(
      Path()
        ..moveTo(x + 20, y + 3)
        ..lineTo(x + 39, y + 19)
        ..lineTo(x + 20, y + 19)
        ..close(),
      Paint()..color = const Color(0x22000000),
    );
    canvas.drawPath(
      roof,
      Paint()
        ..color = const Color(0xFF283593)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round,
    );
    // round window, lit green at night
    final win = Offset(x + 11.5, y + 26);
    if (night > 0.05) {
      canvas.drawCircle(
        win,
        8 + 4 * night,
        Paint()..color = Color.fromRGBO(128, 255, 190, 0.28 * night),
      );
    }
    canvas.drawCircle(win, 3.8, Paint()..color = const Color(0xFF80CBC4));
    canvas.drawCircle(
      win,
      3.8,
      Paint()
        ..color = const Color(0xFF5D4037)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    // arched door
    canvas.drawPath(
      Path()
        ..moveTo(x + 16, y + 36)
        ..lineTo(x + 16, y + 29)
        ..arcToPoint(Offset(x + 24, y + 29), radius: const Radius.circular(4))
        ..lineTo(x + 24, y + 36)
        ..close(),
      Paint()..color = const Color(0xFF4E342E),
    );
    canvas.drawCircle(
      Offset(x + 22.4, y + 32.6),
      0.9,
      Paint()..color = const Color(0xFFFFD54F),
    );
    // a bubbling flask beside the door
    final fx = x + 30, fy = y + 33;
    canvas.drawCircle(
      Offset(fx, fy - 2),
      3.8,
      Paint()..color = const Color(0xFF66BB6A),
    );
    canvas.drawRect(
      Rect.fromLTWH(fx - 1.2, fy - 8, 2.4, 4),
      Paint()..color = const Color(0xFFB2DFDB),
    );
    for (var k = 0; k < 2; k++) {
      final ph = (time * 0.9 + k * 0.5) % 1;
      canvas.drawCircle(
        Offset(fx + (k == 0 ? -1.2 : 1.4), fy - 8 - ph * 8),
        1 + ph * 1.2,
        Paint()..color = Color.fromRGBO(165, 255, 190, 0.8 * (1 - ph)),
      );
    }
  }

  void _agent(Canvas canvas, Agent a) {
    final info = uinfos[a.type]!;
    final size = a.type == UType.dragon
        ? 54.0
        : a.type == UType.elephant
        ? 52.0
        : (a.big ? 40.0 : (isRuler(a.type) ? 34.0 : 30.0));
    final pop = a.age < 0.45 ? Curves.easeOutBack.transform(a.age / 0.45) : 1.0;
    final ringW =
        (a.type == UType.dragon || a.type == UType.elephant
            ? 34.0
            : (a.big ? 28.0 : 19.0)) *
        pop;
    final foot = a.pos + const Offset(0, 1);
    // team-colored ring + shadow so troops are easy to spot at any zoom
    // at night the ground is already dark, so the shadow gets much fainter
    final shadowA = 0.33 * (1 - 0.6 * Ambience.nightLevel);
    canvas.drawOval(
      Rect.fromCenter(center: foot, width: ringW, height: 7 * pop),
      Paint()..color = Color.fromRGBO(0, 0, 0, shadowA),
    );
    canvas.drawOval(
      Rect.fromCenter(center: foot, width: ringW + 4, height: 8 * pop),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = info.color.withAlpha(210),
    );
    paintUnit(
      canvas,
      info.icon,
      a.pos,
      size * pop,
      pose: UnitPose(
        walk: a.walk,
        moving: a.moving,
        act: a.act,
        t: time,
        fight: defense?.inFight(a) ?? false,
        aim: (defense?.inFight(a) ?? false) ? a.aim : null,
      ),
      flip: a.flip,
    );
    if (isRuler(a.type)) {
      final df = defense?.fighterOf(a);
      nameTag(
        canvas,
        Profile.name,
        a.pos + Offset(0, -size * pop - 8),
        a.type == UType.queen
            ? const Color(0xFFF06292)
            : const Color(0xFFFFA000),
        hp: (df != null && df.alive) ? df.hp / df.maxHp : null,
        level: rulerLevel,
      );
    }
  }

  // "Lv 5" tag that pops up above a building for a moment after you tap it
  void _levelTag(Canvas canvas) {
    final b = tagged;
    final at = taggedAt;
    if (b == null || at == null || !buildings.contains(b)) return;
    final age = DateTime.now().difference(at).inMilliseconds / 1000.0;
    if (age > 2.5) return;
    final alpha = age < 2.0 ? 1.0 : 1 - (age - 2.0) / 0.5;
    final pop = age < 0.15 ? 0.6 + 0.4 * (age / 0.15) : 1.0;
    final st = levelStyle(b.level, b.info.icon);
    final cx = (b.x + b.info.cw / 2) * cell;
    final cy = max(14.0, b.y * cell - 6);
    canvas.save();
    canvas.translate(cx, cy);
    canvas.scale(pop);
    final rr = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 58, height: 22),
      const Radius.circular(11),
    );
    canvas.drawRRect(
      rr,
      Paint()..color = Color.fromRGBO(38, 50, 56, 0.92 * alpha),
    );
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = st.color.withAlpha((255 * alpha).round()),
    );
    _text(canvas, 'Lv ${b.level}', Offset.zero, 12, alpha: alpha);
    canvas.restore();
  }

  // collect animation: little icons burst out, "+N" floats up and fades
  void _floaterLayer(Canvas canvas) {
    final now = DateTime.now();
    for (final f in floaters) {
      final age = now.difference(f.start).inMilliseconds / 1000.0;
      if (age < 0 || age > 1.6) continue;
      final u = age / 1.6;
      final alpha = u < 0.6 ? 1.0 : 1 - (u - 0.6) / 0.4;
      final eo = 1 - (1 - u) * (1 - u);

      for (var i = 0; i < 6; i++) {
        final ang = -pi / 2 + (i - 2.5) * 0.5;
        final d = 34 * eo;
        final p = f.pos + Offset(cos(ang) * d, sin(ang) * d + 30 * u * u);
        final sz = 14 * (1 - u * 0.4);
        canvas.saveLayer(
          Rect.fromCircle(center: p, radius: 12),
          Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
        );
        paintGameIcon(canvas, f.icon, p, sz);
        canvas.restore();
      }

      final label = '+${f.amount}';
      final fill = f.icon == coinIcon
          ? const Color(0xFFFFE082)
          : const Color(0xFFFFAB91);
      final w = _textWidth(label, 17);
      final total = 20 + 4 + w;
      final up = f.pos + Offset(0, -16 - 38 * eo);
      final pop = 0.6 + 0.4 * min(1.0, u * 8);
      canvas.save();
      canvas.translate(up.dx, up.dy);
      canvas.scale(pop);
      canvas.saveLayer(
        Rect.fromCenter(center: Offset.zero, width: total + 20, height: 40),
        Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
      );
      paintGameIcon(canvas, f.icon, Offset(-total / 2 + 10, 0), 20);
      _outlined(
        canvas,
        label,
        Offset(-total / 2 + 24 + w / 2, 0),
        17,
        fill,
        alpha,
      );
      canvas.restore();
      canvas.restore();
    }
  }

  double _textWidth(String text, double fs) => (TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(fontSize: fs, fontWeight: FontWeight.w900),
    ),
    textDirection: TextDirection.ltr,
  )..layout()).width;

  void _outlined(
    Canvas canvas,
    String text,
    Offset center,
    double fs,
    Color fill,
    double alpha,
  ) {
    TextPainter make({Paint? fg, Color? color}) => TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fs,
          fontWeight: FontWeight.w900,
          foreground: fg,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final stroke = make(
      fg: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF3E2723),
    );
    final body = make(color: fill);
    final o = center - Offset(body.width / 2, body.height / 2);
    stroke.paint(canvas, o);
    body.paint(canvas, o);
  }

  void _text(
    Canvas canvas,
    String text,
    Offset center,
    double fontSize, {
    double alpha = 1,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.white.withAlpha((255 * alpha).round()),
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant GamePainter old) => true;
}

class _Item {
  _Item(this.y, this.draw);
  final double y;
  final VoidCallback draw;
}

/// A still picture of the ship with [cannons] cannons (the Ship tab of the shop).
class _ShipPreviewPainter extends CustomPainter {
  _ShipPreviewPainter(this.cannons);
  final int cannons;

  @override
  void paint(Canvas canvas, Size size) {
    final w = min(size.width, size.height * 1.2) * 0.95;
    paintSailingShip(
      canvas,
      Offset(size.width / 2, size.height / 2),
      w,
      0.3,
      cannons: cannons,
    );
  }

  @override
  bool shouldRepaint(_ShipPreviewPainter old) => old.cannons != cannons;
}
