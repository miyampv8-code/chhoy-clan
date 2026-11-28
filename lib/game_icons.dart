import 'dart:math';

import 'package:flutter/material.dart';

import 'battle_sim.dart'
    show shipCannonSlots, shipDeckY, shipGunElev, shipGunScale;

// Cartoon game icons drawn with Canvas (no image files, no packages).
// Every icon is drawn on a 100 x 100 canvas and scaled to any size.

enum GIcon {
  coin,
  food,
  townHall,
  coinMine,
  foodFarm,
  armyHall,
  coinHall,
  foodHall,
  cannon,
  archerTower,
  laboratory,
  soldier,
  king,
  hourglass,
  hammer, // building site while enemies attack
  shop,
  swordsman,
  spearman,
  archer,
  rifleman,
  artillery,
  cavalry,
  elephant,
  dragon,
  shield, // village defense
  shieldAlert, // defense while an enemy attacks
  soundOn,
  soundOff,
  queen,
}

/// Use like a normal widget: GameIcon(GIcon.coin, size: 24)
class GameIcon extends StatelessWidget {
  const GameIcon(this.icon, {super.key, this.size = 24, this.level = 1});
  final GIcon icon;
  final double size;
  final int level; // buildings look different at every level

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: _IconPainter(icon, level)),
  );
}

class _IconPainter extends CustomPainter {
  _IconPainter(this.icon, this.level);
  final GIcon icon;
  final int level;

  @override
  void paint(Canvas canvas, Size size) => paintGameIcon(
    canvas,
    icon,
    size.center(Offset.zero),
    size.width,
    level: level,
  );

  @override
  bool shouldRepaint(covariant _IconPainter old) =>
      old.icon != icon || old.level != level;
}

/// Draws an icon centered at [center] on any canvas (used by the map painter).
/// [t] is time in seconds; it drives the flag, miner and farmer animations.
/// Paints ONLY the miner / farmer of a [GIcon.coinMine] / [GIcon.foodFarm]
/// (same place, size and pose as in [paintGameIcon]). The map uses it at
/// night to put the worker back on top of the lit door, which is drawn in a
/// separate light layer over the whole village.
void paintWorkerOnly(
  Canvas canvas,
  GIcon icon,
  Offset center,
  double size, {
  double t = 0,
  int level = 1,
  double workers = 1,
}) {
  if (icon != GIcon.coinMine && icon != GIcon.foodFarm) return;
  canvas.save();
  canvas.translate(center.dx - size / 2, center.dy - size / 2);
  canvas.scale(size / 100);
  if (level > 1) {
    if (level >= 11) canvas.translate(0, sin(t * pi) * 2.5);
    final xf = _baseXf(level);
    canvas.translate(50, xf[1]);
    canvas.scale(xf[0]);
    canvas.translate(-50, -xf[1]);
  }
  if (icon == GIcon.coinMine) {
    _fadeWorker(canvas, workers, () => _miner(canvas, t));
  } else {
    _fadeWorker(canvas, workers, () => _fieldFarmer(canvas, t));
  }
  canvas.restore();
}

void paintGameIcon(
  Canvas canvas,
  GIcon icon,
  Offset center,
  double size, {
  double t = 0,
  int level = 1,
  double workers = 1, // 1 = miner / farmer visible, 0 = hiding (during fights)
  double? aim, // cannon / archer tower: direction of the enemy (radians)
  double? shotAge, // cannon: seconds since it fired (null = old idle timer)
  double?
  shootAct, // archer tower: draw / release 0..1, -1 = idle (null = old timer)
  // mine / farm: painted (in the caller's own coordinates) right BEFORE the
  // miner / farmer, so things like wall lanterns end up behind the worker
  VoidCallback? underWorkers,
}) {
  final Matrix4? base = underWorkers == null
      ? null
      : Matrix4.fromFloat64List(canvas.getTransform());
  final VoidCallback? beforeWorkers = underWorkers == null
      ? null
      : () => _paintInBase(canvas, base!, underWorkers);
  canvas.save();
  canvas.translate(center.dx - size / 2, center.dy - size / 2);
  canvas.scale(size / 100);
  // upgraded buildings are rebuilt: new structures grow around the building
  // (cannons and archer towers have their own upgrades, drawn by themselves)
  final arch =
      _isBuilding(icon) &&
      level > 1 &&
      icon != GIcon.cannon &&
      icon != GIcon.archerTower;
  if (arch && level >= 11) canvas.translate(0, sin(t * pi) * 2.5);
  if (arch)
    _levelBack(
      canvas,
      level,
      t,
      gun: icon == GIcon.cannon || icon == GIcon.archerTower,
      icon: icon,
    );
  if (arch) {
    final xf = _baseXf(level);
    canvas.save();
    canvas.translate(50, xf[1]);
    canvas.scale(xf[0]);
    canvas.translate(-50, -xf[1]);
  }
  switch (icon) {
    case GIcon.coin:
      _coin(canvas);
      break;
    case GIcon.food:
      _food(canvas);
      break;
    case GIcon.townHall:
      _townHall(canvas, t, level);
      break;
    case GIcon.coinMine:
      _coinMine(canvas, t, level, workers, beforeWorkers);
      break;
    case GIcon.foodFarm:
      _foodFarm(canvas, t, level, workers, beforeWorkers);
      break;
    case GIcon.armyHall:
      _armyHall(canvas, t, level);
      break;
    case GIcon.coinHall:
      _coinHall(canvas, t, level);
      break;
    case GIcon.foodHall:
      _foodHall(canvas, t, level);
      break;
    case GIcon.laboratory:
      _laboratory(canvas, t, level);
      break;
    case GIcon.cannon:
      _cannon(canvas, t, level, aim, shotAge);
      break;
    case GIcon.archerTower:
      _archerTower(canvas, t, level, aim, shootAct);
      break;
    case GIcon.soldier:
      _soldier(canvas);
      break;
    case GIcon.king:
      _king(canvas);
      break;
    case GIcon.hourglass:
      _hourglass(canvas);
      break;
    case GIcon.hammer:
      _hammer(canvas);
      break;
    case GIcon.shop:
      _shop(canvas);
      break;
    case GIcon.shield:
      _shield(canvas, false);
      break;
    case GIcon.shieldAlert:
      _shield(canvas, true);
      break;
    case GIcon.soundOn:
      _speaker(canvas, true);
      break;
    case GIcon.soundOff:
      _speaker(canvas, false);
      break;
    case GIcon.swordsman:
    case GIcon.spearman:
    case GIcon.archer:
    case GIcon.rifleman:
    case GIcon.artillery:
    case GIcon.cavalry:
    case GIcon.elephant:
    case GIcon.dragon:
      _unitSprite(canvas, icon, UnitPose(t: t));
      break;
    case GIcon.queen:
      _queen(canvas);
      break;
  }
  if (arch) canvas.restore();
  if (arch)
    _levelFront(
      canvas,
      level,
      t,
      gun: icon == GIcon.cannon || icon == GIcon.archerTower,
      icon: icon,
    );
  canvas.restore();
}

// ------------------------------------------------------------------ helpers

const Color _ink = Color(0xFF3E2723);

Paint _fill(Color c) => Paint()..color = c;

Paint _line(double w, [Color c = _ink]) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = w
  ..strokeJoin = StrokeJoin.round
  ..strokeCap = StrokeCap.round
  ..color = c;

Paint _grad(Rect r, Color top, Color bottom) => Paint()
  ..shader = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [top, bottom],
  ).createShader(r);

void _path(Canvas c, Path p, Paint fill, {double w = 3}) {
  c.drawPath(p, fill);
  c.drawPath(p, _line(w));
}

void _rect(
  Canvas c,
  double l,
  double t,
  double r,
  double b,
  Color top,
  Color bottom, {
  double rad = 3,
  double ow = 3,
}) {
  final rect = Rect.fromLTRB(l, t, r, b);
  final rr = RRect.fromRectAndRadius(rect, Radius.circular(rad));
  c.drawRRect(rr, _grad(rect, top, bottom));
  c.drawRRect(rr, _line(ow));
}

void _circle(
  Canvas c,
  double x,
  double y,
  double r,
  Color top,
  Color bottom, {
  double ow = 3,
}) {
  final rect = Rect.fromCircle(center: Offset(x, y), radius: r);
  c.drawCircle(Offset(x, y), r, _grad(rect, top, bottom));
  c.drawCircle(Offset(x, y), r, _line(ow));
}

Path _poly(List<double> pts) {
  final p = Path()..moveTo(pts[0], pts[1]);
  for (var i = 2; i < pts.length; i += 2) {
    p.lineTo(pts[i], pts[i + 1]);
  }
  p.close();
  return p;
}

/// A flag that waves: the cloth starts at (x, y) and the wave grows toward the tip.
void _flag(
  Canvas c,
  double x,
  double y,
  double fw,
  double fh,
  Color color,
  double t, {
  double amp = 2.5,
}) {
  const n = 8;
  final top = <Offset>[];
  final bottom = <Offset>[];
  for (var i = 0; i <= n; i++) {
    final f = i / n;
    final dy = sin(t * 2 * pi * 1.5 - f * 5) * amp * f;
    top.add(Offset(x + fw * f, y + dy));
    bottom.add(Offset(x + fw * f, y + fh * (1 - 0.3 * f) + dy));
  }
  final p = Path()..moveTo(top[0].dx, top[0].dy);
  for (final o in top.skip(1)) {
    p.lineTo(o.dx, o.dy);
  }
  for (final o in bottom.reversed) {
    p.lineTo(o.dx, o.dy);
  }
  p.close();
  _path(c, p, _fill(color), w: 2.2);
}

// ------------------------------------------------------------ level looks
// Every upgrade REBUILDS the place - new structures, not new paint:
//   L1  plain building            L2  dirt yard + wooden palisade
//   L3  stone curtain walls       L4  + round stone towers
//   L5  steel fortress wall       L6  + steel towers with spiked roofs
//   L7  golden temple (columns)   L8  + golden dome
//   L9  royal palace (wings)      L10 + gem spires and guard statues
//   L11 floating crystal island   L12 + crystal obelisk, rings, shards

int _tier(int level) => level <= 2 ? 0 : min(5, (level - 1) ~/ 2);

const _tierNames = ['Village', 'Stone', 'Steel', 'Golden', 'Royal', 'Crystal'];
const _tierColors = [
  Color(0xFFA1887F),
  Color(0xFFB0BEC5),
  Color(0xFF90CAF9),
  Color(0xFFFFCA28),
  Color(0xFFBA68C8),
  Color(0xFF4DD0E1),
];
const _roofTop = [
  Color(0xFFEF5350),
  Color(0xFFFF7043),
  Color(0xFF64B5F6),
  Color(0xFFFFE082),
  Color(0xFFCE93D8),
  Color(0xFFB2EBF2),
];
const _roofBot = [
  Color(0xFFC62828),
  Color(0xFFBF360C),
  Color(0xFF1565C0),
  Color(0xFFFFA000),
  Color(0xFF6A1B9A),
  Color(0xFF00ACC1),
];
const _metalTop = [
  Color(0xFF78909C),
  Color(0xFF90A4AE),
  Color(0xFFCFD8DC),
  Color(0xFFFFE082),
  Color(0xFFB39DDB),
  Color(0xFFE0F7FA),
];
const _metalBot = [
  Color(0xFF37474F),
  Color(0xFF455A64),
  Color(0xFF78909C),
  Color(0xFFFFA000),
  Color(0xFF4527A0),
  Color(0xFF26C6DA),
];
const _wallTop = [
  Color(0xFFB0BEC5),
  Color(0xFFCFD8DC),
  Color(0xFFBBDEFB),
  Color(0xFFFFF3E0),
  Color(0xFFE1BEE7),
  Color(0xFFE0F7FA),
];
const _wallBot = [
  Color(0xFF607D8B),
  Color(0xFF78909C),
  Color(0xFF5C8DBF),
  Color(0xFFFFCC80),
  Color(0xFF9575CD),
  Color(0xFF80DEEA),
];
const _trimColor = [
  Color(0xFF3E2723),
  Color(0xFFCFD8DC),
  Color(0xFFECEFF1),
  Color(0xFFFFCA28),
  Color(0xFFFFD54F),
  Color(0xFFE0F7FA),
];

class LevelStyle {
  const LevelStyle(this.name, this.color, this.stars, this.feature);
  final String name;
  final Color color;
  final int stars;
  final String feature; // what the building looks like at this level
}

const _features = [
  'Simple building',
  'Wooden palisade',
  'Stone walls',
  'Stone towers',
  'Steel fortress wall',
  'Steel spiked towers',
  'Golden temple',
  'Golden dome',
  'Royal palace',
  'Palace spires and statues',
  'Floating crystal island',
  'Crystal obelisk',
];

const _cannonFeatures = [
  'Iron cannon',
  'Iron bands and wooden carriage',
  'Stone gun pit',
  'Steel wheel armour',
  'Steel gun deck',
  'Twin barrels and gun shield',
  'Golden pedestal',
  'Golden cannon with banners',
  'Royal triple cannon',
  'Gem-studded triple cannon',
  'Floating crystal cannon',
  'Crystal battery with orbiting gems',
];

const _towerFeatures = [
  'Stone lookout',
  'Wooden roof on posts',
  'Two floors and a roof',
  'Battlement with flags',
  'Steel bands and cone roof',
  'Three floors, two archers',
  'Golden pyramid roof',
  'Golden onion dome',
  'Royal spire, three archers',
  'Gem spire and flags',
  'Floating crystal tower',
  'Crystal tower with energy orb',
];

const Map<GIcon, List<String>> _sigFeatures = {
  GIcon.coinMine: [
    'Simple mine',
    'Timber frame',
    'Ore cart on rails',
    'Lantern post',
    'Winch tower',
    'Pile of coins',
    'Golden crystals',
    'Gems in the rock',
    'Purple crystal vein',
    'Gold bars',
    'Floating crystal island',
    'Crystal obelisk',
  ],
  GIcon.foodFarm: [
    'Simple farm',
    'Wooden fence',
    'Hay bales',
    'Sunflowers',
    'Windmill',
    'Beehive',
    'Apple tree',
    'Flower beds',
    'Pumpkins',
    'Golden harvest',
    'Floating crystal island',
    'Crystal obelisk',
  ],
  GIcon.armyHall: [
    'Simple hall',
    'Weapon rack',
    'Training dummy and tents',
    'Archery target',
    'War banners',
    'War drum',
    'Crossed swords',
    'Golden shields',
    'Gem standard',
    'Gem-topped banners',
    'Floating crystal island',
    'Crystal obelisk',
  ],
  GIcon.coinHall: [
    'Simple hall',
    'Treasure chest',
    'Coin pile',
    'Second chest',
    'Lamp posts',
    'Coin stacks',
    'Golden coin statue',
    'Gem display',
    'Rare gems',
    'Floating golden coin',
    'Floating crystal island',
    'Crystal obelisk',
  ],
  GIcon.foodHall: [
    'Simple hall',
    'Barrel',
    'Grain sack',
    'Crate of apples',
    'Lamp post',
    'Fresh bread',
    'Hanging herbs',
    'Golden wheat',
    'Grain silo',
    'Silo pennant',
    'Floating crystal island',
    'Crystal obelisk',
  ],
  GIcon.townHall: [
    'Simple hall',
    'Banners and red carpet',
    'Hedge gardens',
    'Topiary trees',
    'Royal guards',
    'Lamp posts',
    'Golden hedge trim',
    'Golden crown',
    'Guard statues',
    'Gem crown',
    'Floating crystal island',
    'Crystal obelisk',
  ],
};

LevelStyle levelStyle(int level, [GIcon? icon]) {
  final tier = _tier(level);
  final stars = level <= 1 ? 0 : (tier == 0 ? level - 1 : level - tier * 2);
  final list = icon == GIcon.cannon
      ? _cannonFeatures
      : icon == GIcon.archerTower
      ? _towerFeatures
      : (_sigFeatures[icon] ?? _features);
  final f = list[(level - 1).clamp(0, 11).toInt()];
  return LevelStyle(_tierNames[tier], _tierColors[tier], stars, f);
}

// a roof whose material follows the building level (gold edge line from L3)
void _roof(
  Canvas c,
  int level,
  List<double> pts,
  Rect r,
  Color baseTop,
  Color baseBot,
) {
  final tier = _tier(level);
  final p = _poly(pts);
  _path(
    c,
    p,
    _grad(
      r,
      tier == 0 ? baseTop : _roofTop[tier],
      tier == 0 ? baseBot : _roofBot[tier],
    ),
  );
  if (level >= 3) c.drawPath(p, _line(1.6, _trimColor[tier]));
}

void _gem(Canvas c, double x, double y, double r, Color color) {
  final p = _poly([x, y - r, x + r, y, x, y + r, x - r, y]);
  _path(
    c,
    p,
    _grad(
      Rect.fromLTRB(x - r, y - r, x + r, y + r),
      Color.lerp(color, const Color(0xFFFFFFFF), 0.65)!,
      color,
    ),
    w: 1.6,
  );
  c.drawLine(
    Offset(x - r * 0.4, y - r * 0.2),
    Offset(x, y - r * 0.6),
    _line(1.2, const Color(0xCCFFFFFF)),
  );
}

// ------------------------------------------------------------ architecture

bool _isBuilding(GIcon i) =>
    i == GIcon.townHall ||
    i == GIcon.coinMine ||
    i == GIcon.foodFarm ||
    i == GIcon.armyHall ||
    i == GIcon.coinHall ||
    i == GIcon.foodHall ||
    i == GIcon.laboratory ||
    i == GIcon.cannon ||
    i == GIcon.archerTower;

/// [scale, anchorY]: the original building shrinks so the new structures fit.
List<double> _baseXf(int level) {
  if (level <= 2) return [0.95, 88];
  if (level == 3) return [0.9, 86];
  if (level == 4) return [0.86, 86];
  if (level <= 6) return [0.8, 84];
  if (level <= 8) return [0.76, 84];
  if (level <= 10) return [0.72, 84];
  return [0.7, 78];
}

Color _lt(Color c, double a) => Color.lerp(c, const Color(0xFFFFFFFF), a)!;

// the ground the building stands on changes with every tier
void _ground(Canvas c, int level) {
  final tier = _tier(level);
  const top = [
    Color(0xFFA1887F),
    Color(0xFFB0BEC5),
    Color(0xFF78909C),
    Color(0xFFFFE082),
    Color(0xFFD1C4E9),
  ];
  const bot = [
    Color(0xFF6D4C41),
    Color(0xFF78909C),
    Color(0xFF37474F),
    Color(0xFFFFA000),
    Color(0xFF7E57C2),
  ];
  final plate = Rect.fromLTRB(0, 78, 100, 102);
  c.drawOval(plate, _grad(plate, top[tier], bot[tier]));
  c.drawOval(plate, _line(2.5));
  if (tier == 1) {
    for (var i = 0; i < 9; i++) {
      final r = Rect.fromCenter(
        center: Offset(14 + i * 9.0, 88 + (i % 2) * 7.0),
        width: 8,
        height: 4.5,
      );
      c.drawOval(r, _line(1.1, const Color(0x66263238)));
    }
  } else if (tier == 2) {
    for (var i = 0; i < 12; i++) {
      final a = pi * 2 * i / 12;
      c.drawCircle(
        Offset(50 + 43 * cos(a), 90 + 9 * sin(a)),
        1.8,
        _fill(_trimColor[2]),
      );
    }
  } else if (tier >= 3) {
    c.drawOval(
      Rect.fromLTRB(8, 82, 92, 98),
      _line(1.8, tier == 3 ? const Color(0xFFFF8F00) : const Color(0xFFFFD54F)),
    );
    if (tier == 4) {
      c.drawOval(
        Rect.fromLTRB(18, 85, 82, 96),
        _line(1.4, const Color(0xFFFFD54F)),
      );
    }
  }
}

// level 11+: the whole building floats on a rock island
void _island(Canvas c) {
  final rock = Path()
    ..moveTo(6, 80)
    ..lineTo(14, 94)
    ..lineTo(28, 102)
    ..lineTo(38, 114)
    ..lineTo(50, 122)
    ..lineTo(62, 112)
    ..lineTo(74, 102)
    ..lineTo(88, 92)
    ..lineTo(94, 80)
    ..close();
  _path(
    c,
    rock,
    _grad(
      const Rect.fromLTRB(6, 80, 94, 122),
      const Color(0xFF90A4AE),
      const Color(0xFF37474F),
    ),
  );
  final f = _line(1.4, const Color(0x66FFFFFF));
  c.drawLine(const Offset(28, 88), const Offset(38, 114), f);
  c.drawLine(const Offset(50, 90), const Offset(50, 120), f);
  c.drawLine(const Offset(72, 88), const Offset(62, 112), f);
  const plate = Rect.fromLTRB(2, 66, 98, 94);
  c.drawOval(
    plate,
    _grad(plate, const Color(0xFFE0F7FA), const Color(0xFF26C6DA)),
  );
  c.drawOval(plate, _line(2.5));
  c.drawOval(
    const Rect.fromLTRB(12, 72, 88, 90),
    _line(1.6, const Color(0xAAFFFFFF)),
  );
}

void _crystal(
  Canvas c,
  double x,
  double base,
  double w,
  double h, {
  Color col = const Color(0xFF26C6DA),
}) {
  final p = _poly([
    x - w / 2, base, x - w / 2, base - h * 0.72, x, base - h,
    x + w / 2, base - h * 0.72, x + w / 2, base, //
  ]);
  _path(
    c,
    p,
    _grad(
      Rect.fromLTRB(x - w / 2, base - h, x + w / 2, base),
      _lt(col, 0.8),
      col,
    ),
    w: 2,
  );
  c.drawLine(
    Offset(x, base - h),
    Offset(x, base),
    _line(1.1, const Color(0x66FFFFFF)),
  );
  c.drawLine(
    Offset(x - w * 0.22, base - h * 0.68),
    Offset(x - w * 0.22, base - h * 0.2),
    _line(1.6, const Color(0xAAFFFFFF)),
  );
}

void _stake(Canvas c, double x, double base, double h) {
  final p = _poly([
    x - 4,
    base,
    x - 4,
    base - h + 7,
    x,
    base - h,
    x + 4,
    base - h + 7,
    x + 4,
    base,
  ]);
  _path(
    c,
    p,
    _grad(
      Rect.fromLTRB(x - 4, base - h, x + 4, base),
      const Color(0xFFBCAAA4),
      const Color(0xFF6D4C41),
    ),
    w: 1.8,
  );
}

// a piece of wall with brick lines and battlements
void _wallSeg(Canvas c, double l, double r, double top, double base, int tier) {
  final n = max(1, ((r - l) / 9).floor());
  final step = (r - l) / n;
  for (var i = 0; i < n; i++) {
    final x = l + i * step + (step - 5.5) / 2;
    _rect(
      c,
      x,
      top - 5,
      x + 5.5,
      top + 2,
      _wallTop[tier],
      _wallBot[tier],
      rad: 1,
      ow: 1.6,
    );
  }
  _rect(c, l, top, r, base, _wallTop[tier], _wallBot[tier], rad: 1.5, ow: 2);
  final bl = _line(1, const Color(0x55263238));
  for (var y = top + 6; y < base - 2; y += 6) {
    c.drawLine(Offset(l + 1.5, y), Offset(r - 1.5, y), bl);
  }
  if (tier == 2) {
    for (var x = l + 5; x < r - 2; x += 9) {
      c.drawCircle(Offset(x, top + 5), 1.6, _fill(_trimColor[2]));
    }
  }
}

void _tower(
  Canvas c,
  double cx,
  double base,
  double w,
  double h,
  int tier, {
  bool spiked = false,
}) {
  _rect(
    c,
    cx - w / 2,
    base - h,
    cx + w / 2,
    base,
    _wallTop[tier],
    _wallBot[tier],
    rad: 2,
    ow: 2,
  );
  final bl = _line(1, const Color(0x55263238));
  for (var y = base - h + 8; y < base - 2; y += 7) {
    c.drawLine(Offset(cx - w / 2 + 1.5, y), Offset(cx + w / 2 - 1.5, y), bl);
  }
  c.drawLine(
    Offset(cx, base - h * 0.72),
    Offset(cx, base - h * 0.46),
    _line(2.4),
  );
  final rr = w / 2 + 3;
  final top = base - h;
  final roof = _poly([
    cx - rr,
    top + 3,
    cx,
    top - w * (spiked ? 1.25 : 0.95),
    cx + rr,
    top + 3,
  ]);
  _path(
    c,
    roof,
    _grad(
      Rect.fromLTRB(cx - rr, top - w, cx + rr, top + 3),
      _roofTop[tier],
      _roofBot[tier],
    ),
    w: 2,
  );
  if (spiked) {
    c.drawLine(
      Offset(cx, top - w * 1.25),
      Offset(cx, top - w * 1.25 - 6),
      _line(2, _trimColor[tier]),
    );
  }
}

void _pillar(Canvas c, double x, double top, double base, int tier) {
  _rect(
    c,
    x - 3.2,
    top,
    x + 3.2,
    base,
    _wallTop[tier],
    _wallBot[tier],
    rad: 1.5,
    ow: 1.8,
  );
  c.drawLine(
    Offset(x, top + 4),
    Offset(x, base - 4),
    _line(0.9, const Color(0x44263238)),
  );
  _rect(
    c,
    x - 5.2,
    top - 3,
    x + 5.2,
    top + 3,
    _metalTop[tier],
    _metalBot[tier],
    rad: 1.5,
    ow: 1.6,
  );
  _rect(
    c,
    x - 5.2,
    base - 3,
    x + 5.2,
    base + 2,
    _metalTop[tier],
    _metalBot[tier],
    rad: 1.5,
    ow: 1.6,
  );
}

void _steps(Canvas c, int tier) {
  _rect(c, 24, 92, 76, 99, _wallTop[tier], _wallBot[tier], rad: 2, ow: 2);
  _rect(c, 32, 87, 68, 93, _wallTop[tier], _wallBot[tier], rad: 2, ow: 2);
}

void _statue(Canvas c, double x, double base) {
  _rect(
    c,
    x - 6,
    base - 8,
    x + 6,
    base,
    _wallTop[4],
    _wallBot[4],
    rad: 1.5,
    ow: 1.6,
  );
  final body = _poly([
    x - 5,
    base - 8,
    x - 3,
    base - 23,
    x + 3,
    base - 23,
    x + 5,
    base - 8,
  ]);
  _path(
    c,
    body,
    _grad(
      Rect.fromLTRB(x - 5, base - 23, x + 5, base - 8),
      _metalTop[3],
      _metalBot[3],
    ),
    w: 1.6,
  );
  _circle(c, x, base - 27, 4.2, _metalTop[3], _metalBot[3], ow: 1.6);
  c.drawLine(
    Offset(x + 6.5, base - 8),
    Offset(x + 6.5, base - 36),
    _line(1.8, _metalBot[3]),
  );
  _gem(c, x + 6.5, base - 38, 2.8, const Color(0xFFEF5350));
}

void _dome(Canvas c, double cx, double base, double w, double h) {
  final p = Path()
    ..moveTo(cx - w / 2, base)
    ..cubicTo(
      cx - w / 2,
      base - h * 1.1,
      cx + w / 2,
      base - h * 1.1,
      cx + w / 2,
      base,
    )
    ..close();
  _path(
    c,
    p,
    _grad(
      Rect.fromLTRB(cx - w / 2, base - h, cx + w / 2, base),
      const Color(0xFFFFF59D),
      const Color(0xFFFF8F00),
    ),
  );
  final rib = _line(1.2, const Color(0x88BF360C));
  c.drawLine(Offset(cx, base - h * 0.82), Offset(cx, base), rib);
  c.drawLine(
    Offset(cx - w * 0.22, base - h * 0.7),
    Offset(cx - w * 0.3, base),
    rib,
  );
  c.drawLine(
    Offset(cx + w * 0.22, base - h * 0.7),
    Offset(cx + w * 0.3, base),
    rib,
  );
  c.drawLine(
    Offset(cx, base - h * 0.8),
    Offset(cx, base - h - 8),
    _line(2, _ink),
  );
  c.drawCircle(Offset(cx, base - h - 9), 2.8, _fill(const Color(0xFFFFCA28)));
  c.drawCircle(Offset(cx, base - h - 9), 2.8, _line(1.2));
}

// drawn behind the (smaller) building
void _levelBack(
  Canvas c,
  int level,
  double t, {
  bool gun = false,
  GIcon? icon,
}) {
  final tier = _tier(level);
  final col = _tierColors[tier];

  if (level >= 11) {
    final pulse = 0.65 + 0.35 * sin(t * pi);
    const center = Offset(50, 56);
    c.drawCircle(
      center,
      70,
      Paint()
        ..shader = RadialGradient(
          colors: [col.withAlpha((90 * pulse).round()), col.withAlpha(0)],
        ).createShader(Rect.fromCircle(center: center, radius: 70)),
    );
    if (level >= 12) {
      c.save();
      c.translate(50, 50);
      c.rotate(t * 2 * pi * 0.05);
      final ray = _fill(col.withAlpha(44));
      for (var i = 0; i < 8; i++) {
        c.rotate(pi / 4);
        c.drawPath(
          Path()
            ..moveTo(0, 0)
            ..lineTo(-8, -84)
            ..lineTo(8, -84)
            ..close(),
          ray,
        );
      }
      c.restore();
    }
    _island(c);
    _crystal(c, 13, 76, 15, 46);
    _crystal(c, 87, 76, 16, 54);
    _crystal(c, 29, 72, 11, 30, col: const Color(0xFF80DEEA));
    _crystal(c, 71, 72, 11, 34, col: const Color(0xFF80DEEA));
    if (level >= 12) {
      final bob = sin(t * pi) * 3;
      _crystal(c, 50, 50 + bob, 24, 56, col: const Color(0xFF00E5FF));
      c.drawOval(
        Rect.fromCenter(center: Offset(50, 24 + bob), width: 58, height: 11),
        _line(2.6, const Color(0xFFE0F7FA)),
      );
    }
    return;
  }

  if (icon != null && _hasSig(icon)) {
    _sigBack(c, icon, level, t);
    return;
  }
  _ground(c, level);

  if (tier == 1 && level >= 4) {
    _tower(c, 12, 86, 18, 54, 1);
    _tower(c, 88, 86, 18, 54, 1);
  }
  if (tier == 2) {
    _wallSeg(c, 6, 94, 38, 84, 2);
    if (level >= 6) {
      _tower(c, 10, 86, 20, 62, 2, spiked: true);
      _tower(c, 90, 86, 20, 62, 2, spiked: true);
    }
  }
  if (gun && tier >= 3) {
    // cannon: a low armoured gun bunker with banners (not a palace)
    final trim = _trimColor[tier];
    _rect(
      c,
      4,
      58,
      96,
      88,
      const Color(0xFF78909C),
      const Color(0xFF37474F),
      rad: 6,
      ow: 2.2,
    );
    _rect(c, 4, 58, 96, 66, trim, _metalBot[tier], rad: 3, ow: 1.8);
    for (var i = 0; i < 6; i++) {
      c.drawCircle(
        Offset(14 + i * 14.0, 76),
        2,
        _fill(const Color(0xFF263238)),
      );
    }
    for (final x in [8.0, 92.0]) {
      c.drawLine(Offset(x, 58), Offset(x, 30), _line(2.5));
      _flag(c, x, 30, 14, 9, trim, t + x * 0.01, amp: 1.6);
    }
    return;
  }
  if (tier == 3) {
    _rect(c, 8, 40, 92, 84, _wallTop[3], _wallBot[3], rad: 2, ow: 2);
    final ped = _poly([2, 44, 50, 12, 98, 44]);
    _path(
      c,
      ped,
      _grad(
        const Rect.fromLTRB(2, 12, 98, 44),
        const Color(0xFFFFF59D),
        const Color(0xFFFFA000),
      ),
    );
    c.drawPath(
      _poly([14, 41, 50, 17, 86, 41]),
      _line(1.6, const Color(0xFFBF360C)),
    );
    _circle(
      c,
      50,
      33,
      5,
      const Color(0xFFFFFFFF),
      const Color(0xFFFFCA28),
      ow: 1.6,
    );
    if (level >= 8) {
      _rect(c, 34, 8, 66, 20, _wallTop[3], _wallBot[3], rad: 2, ow: 2);
      _dome(c, 50, 10, 36, 20);
    }
  }
  if (tier == 4) {
    // palace wings with arched windows + a tall central tower
    for (final x in [2.0, 66.0]) {
      _rect(c, x, 44, x + 32, 86, _wallTop[4], _wallBot[4], rad: 2, ow: 2);
      final roof = _poly([x - 2, 46, x + 16, 22, x + 34, 46]);
      _path(
        c,
        roof,
        _grad(Rect.fromLTRB(x - 2, 22, x + 34, 46), _roofTop[4], _roofBot[4]),
      );
      for (final wx in [x + 9.0, x + 23.0]) {
        _rect(
          c,
          wx - 3,
          54,
          wx + 3,
          68,
          const Color(0xFFFFF59D),
          const Color(0xFFFFB300),
          rad: 3,
          ow: 1.4,
        );
      }
      if (level >= 10) {
        c.drawLine(Offset(x + 16, 22), Offset(x + 16, 10), _line(2));
        _gem(c, x + 16, 6, 4.5, const Color(0xFFFFD54F));
      }
    }
    _rect(c, 40, 14, 60, 56, _wallTop[4], _wallBot[4], rad: 2, ow: 2);
    final spire = _poly([36, 18, 50, -10, 64, 18]);
    _path(
      c,
      spire,
      _grad(const Rect.fromLTRB(36, -10, 64, 18), _roofTop[4], _roofBot[4]),
    );
    c.drawCircle(const Offset(50, -11), 3, _fill(const Color(0xFFFFCA28)));
    _rect(
      c,
      46,
      24,
      54,
      38,
      const Color(0xFFFFF59D),
      const Color(0xFFFFB300),
      rad: 4,
      ow: 1.4,
    );
  }
}

// drawn in front of the building
void _levelFront(
  Canvas c,
  int level,
  double t, {
  bool gun = false,
  GIcon? icon,
}) {
  final tier = _tier(level);
  if (level >= 11) {
    _crystal(c, 8, 88, 11, 24);
    _crystal(c, 93, 86, 12, 30);
    _crystal(c, 24, 94, 8, 14, col: const Color(0xFF80DEEA));
    _crystal(c, 78, 95, 8, 16, col: const Color(0xFF80DEEA));
    if (level >= 12) {
      for (var i = 0; i < 3; i++) {
        final a = t * 2 * pi * 0.1 + i * 2 * pi / 3;
        _gem(
          c,
          50 + cos(a) * 50,
          40 + sin(a) * 22,
          4.5,
          const Color(0xFF00E5FF),
        );
      }
    }
    return;
  }
  if (icon != null && _hasSig(icon)) {
    _sigFront(c, icon, level, t);
    return;
  }
  if (level == 2) {
    for (final x in [7.0, 15.0, 23.0]) {
      _stake(c, x, 97, 20 + (x % 3) * 2);
    }
    for (final x in [77.0, 85.0, 93.0]) {
      _stake(c, x, 97, 20 + (x % 3) * 2);
    }
  }
  if (tier == 1) {
    _wallSeg(c, 2, 28, 76, 97, 1);
    _wallSeg(c, 72, 98, 76, 97, 1);
    if (level >= 4) {
      _rect(c, 28, 74, 34, 97, _wallTop[1], _wallBot[1], rad: 1.5, ow: 1.8);
      _rect(c, 66, 74, 72, 97, _wallTop[1], _wallBot[1], rad: 1.5, ow: 1.8);
    }
  }
  if (tier == 2) {
    if (level >= 6) {
      _wallSeg(c, 16, 32, 78, 97, 2);
      _wallSeg(c, 68, 84, 78, 97, 2);
      _tower(c, 7, 98, 13, 34, 2, spiked: true);
      _tower(c, 93, 98, 13, 34, 2, spiked: true);
    } else {
      _wallSeg(c, 2, 30, 76, 97, 2);
      _wallSeg(c, 70, 98, 76, 97, 2);
    }
  }
  if (gun && tier >= 3) {
    for (var i = 0; i < 4; i++) {
      for (final x in [4.0 + i * 8.0, 68.0 + i * 8.0]) {
        _rect(
          c,
          x,
          90,
          x + 9,
          98,
          const Color(0xFFD7CCC8),
          const Color(0xFF8D6E63),
          rad: 3,
          ow: 1.4,
        );
      }
    }
    return;
  }
  if (tier == 3) {
    for (final x in [6.0, 17.0, 83.0, 94.0]) {
      _pillar(c, x, 34, 94, 3);
    }
  }
  if (tier == 4) {
    _steps(c, 4);
    if (level >= 10) {
      _statue(c, 12, 98);
      _statue(c, 88, 98);
    }
  }
}

// -------------------------------------------------------------------- icons

// A heraldic shield: golden rim, blue face and a gold cross.
// The alert version is red with a white exclamation mark.
void _shield(Canvas c, bool alert) {
  final outer = Path()
    ..moveTo(18, 14)
    ..lineTo(82, 14)
    ..lineTo(82, 52)
    ..cubicTo(82, 74, 64, 87, 50, 94)
    ..cubicTo(36, 87, 18, 74, 18, 52)
    ..close();
  const box = Rect.fromLTRB(18, 14, 82, 94);
  c.drawPath(outer.shift(const Offset(0, 3)), _fill(const Color(0x33000000)));
  _path(
    c,
    outer,
    _grad(box, const Color(0xFFFFF176), const Color(0xFFFF8F00)),
    w: 4,
  );
  c.save();
  c.translate(50, 54);
  c.scale(0.8);
  c.translate(-50, -54);
  c.drawPath(
    outer,
    _grad(
      box,
      alert ? const Color(0xFFFF8A80) : const Color(0xFF64B5F6),
      alert ? const Color(0xFFC62828) : const Color(0xFF1565C0),
    ),
  );
  c.drawPath(outer, _line(3.5));
  c.restore();
  if (alert) {
    _rect(
      c,
      45,
      30,
      55,
      58,
      Colors.white,
      const Color(0xFFFFEBEE),
      rad: 4,
      ow: 2.5,
    );
    _circle(c, 50, 70, 6, Colors.white, const Color(0xFFFFEBEE), ow: 2.5);
  } else {
    _rect(
      c,
      45,
      28,
      55,
      76,
      const Color(0xFFFFF59D),
      const Color(0xFFFFB300),
      rad: 3,
      ow: 2.5,
    );
    _rect(
      c,
      33,
      40,
      67,
      50,
      const Color(0xFFFFF59D),
      const Color(0xFFFFB300),
      rad: 3,
      ow: 2.5,
    );
  }
  // shine
  c.drawArc(
    Rect.fromLTRB(26, 22, 74, 70),
    3.5,
    1.0,
    false,
    _line(3.5, const Color(0x88FFFFFF)),
  );
}

// A speaker with sound waves (on) or a red cross (off).
void _speaker(Canvas c, bool on) {
  final body = Path()
    ..moveTo(12, 38)
    ..lineTo(30, 38)
    ..lineTo(54, 18)
    ..lineTo(54, 82)
    ..lineTo(30, 62)
    ..lineTo(12, 62)
    ..close();
  _path(
    c,
    body,
    _grad(
      const Rect.fromLTRB(12, 18, 54, 82),
      on ? const Color(0xFFFFF59D) : const Color(0xFFECEFF1),
      on ? const Color(0xFFFFA000) : const Color(0xFF78909C),
    ),
    w: 4,
  );
  c.drawLine(
    const Offset(20, 43),
    const Offset(30, 43),
    _line(3, const Color(0x88FFFFFF)),
  );
  if (on) {
    for (final r in [18.0, 34.0]) {
      final rect = Rect.fromCircle(center: const Offset(54, 50), radius: r);
      c.drawArc(rect, -0.75, 1.5, false, _line(10));
      c.drawArc(rect, -0.75, 1.5, false, _line(5.5, const Color(0xFF81D4FA)));
    }
  } else {
    for (final l in [
      [const Offset(66, 36), const Offset(90, 64)],
      [const Offset(90, 36), const Offset(66, 64)],
    ]) {
      c.drawLine(l[0], l[1], _line(10));
      c.drawLine(l[0], l[1], _line(5.5, const Color(0xFFE53935)));
    }
  }
}

void _coin(Canvas c) {
  _circle(c, 50, 50, 44, const Color(0xFFFFE082), const Color(0xFFFFA000));
  c.drawCircle(const Offset(50, 50), 33, _line(4, const Color(0xFFE65100)));
  _path(
    c,
    _poly([50, 28, 58, 44, 74, 50, 58, 56, 50, 72, 42, 56, 26, 50, 42, 44]),
    _grad(
      const Rect.fromLTRB(26, 28, 74, 72),
      const Color(0xFFFFF8E1),
      const Color(0xFFFFCA28),
    ),
    w: 2.5,
  );
  c.drawArc(
    Rect.fromCircle(center: const Offset(50, 50), radius: 38),
    -2.6,
    0.9,
    false,
    _line(4, const Color(0x99FFFFFF)),
  );
}

void _food(Canvas c) {
  final body = Path()
    ..moveTo(50, 32)
    ..cubicTo(28, 18, 6, 38, 12, 62)
    ..cubicTo(18, 88, 40, 96, 50, 86)
    ..cubicTo(60, 96, 82, 88, 88, 62)
    ..cubicTo(94, 38, 72, 18, 50, 32)
    ..close();
  _path(
    c,
    body,
    _grad(
      const Rect.fromLTRB(8, 22, 92, 94),
      const Color(0xFFFF8A80),
      const Color(0xFFC62828),
    ),
  );
  // stem
  _rect(
    c,
    46,
    10,
    54,
    34,
    const Color(0xFF8D6E63),
    const Color(0xFF5D4037),
    rad: 3,
  );
  // leaf
  final leaf = Path()
    ..moveTo(54, 26)
    ..cubicTo(60, 8, 80, 8, 88, 14)
    ..cubicTo(84, 30, 66, 36, 54, 26)
    ..close();
  _path(
    c,
    leaf,
    _grad(
      const Rect.fromLTRB(54, 8, 88, 36),
      const Color(0xFFAED581),
      const Color(0xFF2E7D32),
    ),
    w: 2.5,
  );
  // shine
  c.drawOval(
    const Rect.fromLTRB(22, 42, 36, 60),
    _fill(const Color(0x77FFFFFF)),
  );
}

void _townHall(Canvas c, double t, int level) {
  const stoneTop = Color(0xFFCFD8DC);
  const stoneBottom = Color(0xFF90A4AE);
  const roofTop = Color(0xFFEF5350);
  const roofBottom = Color(0xFFC62828);

  // side towers
  _rect(c, 8, 46, 30, 90, stoneTop, stoneBottom);
  _rect(c, 70, 46, 92, 90, stoneTop, stoneBottom);
  _roof(
    c,
    level,
    [4, 48, 19, 26, 34, 48],
    const Rect.fromLTRB(4, 26, 34, 48),
    roofTop,
    roofBottom,
  );
  _roof(
    c,
    level,
    [66, 48, 81, 26, 96, 48],
    const Rect.fromLTRB(66, 26, 96, 48),
    roofTop,
    roofBottom,
  );

  // keep
  _rect(c, 28, 44, 72, 90, const Color(0xFFECEFF1), const Color(0xFFB0BEC5));
  _roof(
    c,
    level,
    [22, 46, 50, 14, 78, 46],
    const Rect.fromLTRB(22, 14, 78, 46),
    roofTop,
    roofBottom,
  );

  // waving flags: big gold one on the keep, small blue ones on the towers
  c.drawLine(const Offset(50, 14), const Offset(50, 0), _line(3));
  _flag(c, 50, 1, 20, 11, const Color(0xFFFFCA28), t);
  c.drawLine(const Offset(19, 26), const Offset(19, 12), _line(2.5));
  _flag(c, 19, 12, 12, 7, const Color(0xFF42A5F5), t + 0.3, amp: 1.6);
  c.drawLine(const Offset(81, 26), const Offset(81, 12), _line(2.5));
  _flag(c, 81, 12, 12, 7, const Color(0xFF42A5F5), t + 0.6, amp: 1.6);

  // door + windows
  final door = Path()
    ..moveTo(41, 90)
    ..lineTo(41, 70)
    ..quadraticBezierTo(41, 60, 50, 60)
    ..quadraticBezierTo(59, 60, 59, 70)
    ..lineTo(59, 90)
    ..close();
  _path(c, door, _fill(const Color(0xFF5D4037)));
  _rect(
    c,
    15,
    58,
    23,
    70,
    level >= 5 ? const Color(0xFFFFF59D) : const Color(0xFF455A64),
    level >= 5 ? const Color(0xFFFFB300) : const Color(0xFF263238),
    rad: 2,
  );
  _rect(
    c,
    77,
    58,
    85,
    70,
    level >= 5 ? const Color(0xFFFFF59D) : const Color(0xFF455A64),
    level >= 5 ? const Color(0xFFFFB300) : const Color(0xFF263238),
    rad: 2,
  );
}

// Runs [draw] with the canvas matrix it had when the icon started (undoing
// the icon's own translate / scale), then goes back to the icon's matrix.
void _paintInBase(Canvas c, Matrix4 base, VoidCallback draw) {
  final inv = Matrix4.inverted(Matrix4.fromFloat64List(c.getTransform()));
  c.save();
  c.transform((inv..multiply(base)).storage);
  draw();
  c.restore();
}

void _coinMine(
  Canvas c,
  double t,
  int level, [
  double workers = 1,
  VoidCallback? beforeWorkers,
]) {
  // rock
  _path(
    c,
    _poly([6, 90, 18, 48, 36, 26, 62, 22, 82, 42, 94, 90]),
    _grad(
      const Rect.fromLTRB(6, 22, 94, 90),
      const Color(0xFFB0BEC5),
      const Color(0xFF607D8B),
    ),
  );
  // cave
  final cave = Path()
    ..moveTo(30, 90)
    ..lineTo(30, 62)
    ..quadraticBezierTo(30, 44, 50, 44)
    ..quadraticBezierTo(70, 44, 70, 62)
    ..lineTo(70, 90)
    ..close();
  _path(c, cave, _fill(const Color(0xFF3E2723)));
  // flickering light inside the cave
  final flick = 0.5 + 0.5 * sin(t * 2 * pi * 2.0);
  c.drawCircle(
    const Offset(50, 78),
    13,
    _fill(Color.fromRGBO(255, 183, 77, 0.12 + 0.16 * flick)),
  );
  // wooden frame
  final wood = _line(
    6,
    level < 3 ? const Color(0xFF8D6E63) : _metalTop[_tier(level)],
  );
  c.drawLine(const Offset(30, 90), const Offset(30, 58), wood);
  c.drawLine(const Offset(70, 90), const Offset(70, 58), wood);
  c.drawLine(const Offset(26, 56), const Offset(74, 56), wood);
  // nuggets in the rock
  _circle(c, 82, 58, 4.5, const Color(0xFFFFE082), const Color(0xFFFFA000));
  _circle(c, 44, 34, 4, const Color(0xFFFFE082), const Color(0xFFFFA000));
  // coin pile
  _circle(c, 63, 87, 9, const Color(0xFFFFE082), const Color(0xFFFFA000));
  _circle(c, 79, 86, 8, const Color(0xFFFFE082), const Color(0xFFFFA000));
  _circle(c, 71, 77, 8, const Color(0xFFFFF176), const Color(0xFFFFB300));
  // richer mine on higher levels: more coins, then gems in the rock
  if (level >= 4) {
    _circle(c, 54, 89, 6.5, const Color(0xFFFFE082), const Color(0xFFFFA000));
    _circle(c, 88, 90, 6, const Color(0xFFFFE082), const Color(0xFFFFA000));
  }
  if (level >= 6) _gem(c, 68, 36, 5, const Color(0xFF26C6DA));
  if (level >= 8) {
    _circle(c, 62, 70, 7, const Color(0xFFFFF176), const Color(0xFFFFB300));
  }
  if (level >= 9) _gem(c, 76, 50, 5, const Color(0xFFE040FB));
  // twinkle on the pile
  final tw = max(0.0, sin(t * 2 * pi * 0.5));
  if (tw > 0.05) {
    final sp = _line(2, const Color(0xFFFFFFFF));
    final r = 3 + 5 * tw;
    c.drawLine(Offset(74, 71 - r), Offset(74, 71 + r), sp);
    c.drawLine(Offset(74 - r, 71), Offset(74 + r, 71), sp);
  }
  beforeWorkers?.call();
  _fadeWorker(c, workers, () => _miner(c, t));
}

// ---------------------------------------------------------------- walkers
// Draws a worker, faded by [w] (0 = hidden, 1 = fully visible).
void _fadeWorker(Canvas c, double w, void Function() draw) {
  if (w <= 0.01) return;
  if (w >= 0.99) {
    draw();
    return;
  }
  c.saveLayer(
    const Rect.fromLTWH(-20, -20, 140, 140),
    Paint()..color = Color.fromRGBO(255, 255, 255, w),
  );
  draw();
  c.restore();
}

class _Patrol {
  const _Patrol(this.dist, this.flip, this.working, this.walking, this.workT);
  final double dist; // how far from home (0..range)
  final bool flip; // true while walking back home
  final bool working; // swinging the tool at the far end
  final bool walking;
  final double workT; // seconds since work started
}

// 10 s loop: walk out (3s), work (2s), walk back (3s), rest (2s).
// 10 divides the 20 s animation loop, so there is no jump when it restarts.
_Patrol _patrol(double t, double range) {
  final s = t % 10;
  if (s < 3) return _Patrol(range * s / 3, false, false, true, 0);
  if (s < 5) return _Patrol(range, false, true, false, s - 3);
  if (s < 8) return _Patrol(range * (1 - (s - 5) / 3), true, false, true, 0);
  return const _Patrol(0, false, false, false, 0);
}

void _leg(
  Canvas c,
  double hipX,
  double hipY,
  double dx,
  double lift,
  double len,
) {
  final hip = Offset(hipX, hipY);
  final foot = Offset(hipX + dx, hipY + len - lift);
  c.drawLine(hip, foot, _line(5));
  c.drawLine(hip, foot, _line(3, const Color(0xFF6D4C41)));
}

void _sparkle(Canvas c, double x, double y, double tw, {double size = 6}) {
  if (tw <= 0.05) return;
  final r = 2 + size * tw;
  final sp = _line(2, const Color(0xFFFFFFFF));
  c.drawLine(Offset(x, y - r), Offset(x, y + r), sp);
  c.drawLine(Offset(x - r, y), Offset(x + r, y), sp);
}

void _smoke(
  Canvas c,
  double x,
  double y,
  double t,
  double period, {
  int puffs = 3,
  double rise = 18,
}) {
  for (var i = 0; i < puffs; i++) {
    final f = ((t / period) + i / puffs) % 1.0;
    final cx = x + sin(f * 6 + i * 2) * 3 + f * 4;
    final cy = y - f * rise;
    c.drawCircle(
      Offset(cx, cy),
      2 + f * 4.5,
      _fill(Color.fromRGBO(236, 239, 241, 0.7 * (1 - f))),
    );
  }
}

// A little miner who walks to the cave wall, swings his pickaxe, and walks back.
void _miner(Canvas c, double t) {
  final p = _patrol(t, 26);
  final ph = t * 2 * pi * 2.5; // walking rhythm
  final k = p.working
      ? 0.5 -
            0.5 *
                cos(p.workT * 2 * pi * 1.0) // 0 = pick raised, 1 = hit
      : 0.08;
  final step = p.walking ? sin(ph) : 0.0;
  final bob = p.working ? k * 1.5 : (p.walking ? -cos(ph).abs() * 1.3 : 0.0);
  const skin = Color(0xFFFFCCBC);
  const cx = 19.5;

  c.save();
  if (p.flip) {
    c.translate(cx + p.dist, 0);
    c.scale(-1, 1);
    c.translate(-cx, 0);
  } else {
    c.translate(p.dist, 0);
  }

  // legs (they swing while walking) + body
  final liftA = p.walking ? max(0.0, cos(ph)) * 2.5 : 0.0;
  final liftB = p.walking ? max(0.0, -cos(ph)) * 2.5 : 0.0;
  _leg(c, 16.5, 85, step * 4, liftA, 8);
  _leg(c, 22.5, 85, -step * 4, liftB, 8);
  _rect(
    c,
    12,
    70 + bob,
    27,
    86,
    const Color(0xFF42A5F5),
    const Color(0xFF1565C0),
    rad: 4,
    ow: 2,
  );

  // arm + pickaxe
  const sx = 24.0;
  final sy = 75.0 + bob;
  final a = -2.3 + 2.6 * k;
  c.save();
  c.translate(sx, sy);
  c.rotate(a);
  c.drawLine(Offset.zero, const Offset(20, 0), _line(4.2));
  c.drawLine(
    Offset.zero,
    const Offset(20, 0),
    _line(2.2, const Color(0xFF8D6E63)),
  );
  c.drawLine(const Offset(20, -7), const Offset(20, 7), _line(5.5));
  c.drawLine(
    const Offset(20, -7),
    const Offset(20, 7),
    _line(3.2, const Color(0xFFCFD8DC)),
  );
  c.restore();

  // head + helmet with lamp
  _circle(c, 19, 63 + bob, 7, skin, const Color(0xFFFFAB91), ow: 2);
  final helmet = Path()
    ..moveTo(11, 62 + bob)
    ..cubicTo(11, 49 + bob, 27, 49 + bob, 27, 62 + bob)
    ..close();
  _path(c, helmet, _fill(const Color(0xFFFFCA28)), w: 2);
  c.drawCircle(Offset(24.5, 56 + bob), 2.4, _fill(const Color(0xFFFFFFFF)));

  // sparks when the pick hits
  if (p.working && k > 0.8) {
    final f = (k - 0.8) / 0.2;
    final sp = _line(2, Color.fromRGBO(255, 235, 59, f));
    for (var i = 0; i < 5; i++) {
      final ang = -1.2 + i * 0.6;
      final r1 = 3 + 2 * f;
      final r2 = 6 + 6 * f;
      c.drawLine(
        Offset(45 + cos(ang) * r1, 79 + sin(ang) * r1),
        Offset(45 + cos(ang) * r2, 79 + sin(ang) * r2),
        sp,
      );
    }
  }
  c.restore();
}

void _foodFarm(
  Canvas c,
  double t,
  int level, [
  double workers = 1,
  VoidCallback? beforeWorkers,
]) {
  // soil field
  _rect(
    c,
    3,
    78,
    97,
    97,
    const Color(0xFF8D6E63),
    const Color(0xFF5D4037),
    rad: 6,
  );
  final furrow = _line(1.5, const Color(0x55000000));
  c.drawLine(const Offset(10, 85), const Offset(90, 85), furrow);
  c.drawLine(const Offset(10, 91), const Offset(90, 91), furrow);

  _farmBarn(c, level);

  // crops swaying in the wind
  for (final px in [12.0, 28.0, 44.0, 60.0]) {
    final sw = sin(t * 2 * pi * 0.5 + px * 0.3) * 2.5;
    final dark = _line(3.2, const Color(0xFF2E7D32));
    final light = _line(1.6, const Color(0xFF81C784));
    for (final dir in [-1.0, 1.0]) {
      final tip = Offset(px + dir * 5 + sw, 85);
      c.drawLine(Offset(px, 94), tip, dark);
      c.drawLine(Offset(px, 94), tip, light);
      if (level >= 3) {
        const fruit = [
          Color(0xFFE53935),
          Color(0xFFE53935),
          Color(0xFFE53935),
          Color(0xFFFFD54F),
          Color(0xFFCE93D8),
          Color(0xFF80DEEA),
        ];
        c.drawCircle(tip, 2.8, _fill(fruit[_tier(level)]));
      }
    }
  }

  beforeWorkers?.call();
  _fadeWorker(c, workers, () => _fieldFarmer(c, t));
}

// The red barn with its crossed door (shared by the single farm and the
// big field).
void _farmBarn(Canvas c, int level) {
  // barn
  _rect(c, 8, 40, 62, 80, const Color(0xFFEF5350), const Color(0xFFB71C1C));
  _roof(
    c,
    level,
    [3, 46, 35, 14, 67, 46],
    const Rect.fromLTRB(3, 14, 67, 46),
    const Color(0xFF8D6E63),
    const Color(0xFF5D4037),
  );
  _rect(
    c,
    29,
    28,
    41,
    38,
    const Color(0xFFFFE082),
    const Color(0xFFFFA000),
    rad: 2,
    ow: 2.5,
  );
  _rect(c, 21, 54, 49, 80, const Color(0xFFD32F2F), const Color(0xFF8E0000));
  final x = _line(3, const Color(0xFFFFF3E0));
  c.drawLine(const Offset(21, 54), const Offset(49, 80), x);
  c.drawLine(const Offset(49, 54), const Offset(21, 80), x);
}

// A little farmer who walks along the field, hoes it, and walks back.
void _fieldFarmer(Canvas c, double t, [double range = 34]) {
  final p = _patrol(t, range);
  final ph = t * 2 * pi * 2.5;
  final k = p.working
      ? 0.5 -
            0.5 *
                cos(p.workT * 2 * pi * 1.0) // 0 = hoe raised, 1 = hit
      : 0.08;
  final step = p.walking ? sin(ph) : 0.0;
  final bob = p.working ? k * 1.5 : (p.walking ? -cos(ph).abs() * 1.3 : 0.0);
  const skin = Color(0xFFFFCCBC);
  const cx = 83.0;

  c.save();
  // he starts on the right and faces left; returning he faces right
  if (p.flip) {
    c.translate(cx - p.dist, 0);
    c.scale(-1, 1);
    c.translate(-cx, 0);
  } else {
    c.translate(-p.dist, 0);
  }

  // legs (swing while walking) + overalls
  final liftA = p.walking ? max(0.0, cos(ph)) * 2.5 : 0.0;
  final liftB = p.walking ? max(0.0, -cos(ph)) * 2.5 : 0.0;
  _leg(c, 80, 78, step * 4, liftA, 12);
  _leg(c, 86, 78, -step * 4, liftB, 12);
  _rect(
    c,
    76,
    58 + bob,
    90,
    79,
    const Color(0xFF66BB6A),
    const Color(0xFF2E7D32),
    rad: 4,
    ow: 2,
  );

  // arm + hoe (points left, toward the field)
  final sx = 79.0;
  final sy = 66.0 + bob;
  final a = -1.3 + 2.2 * k;
  final dir = Offset(-cos(a), sin(a));
  final tip = Offset(sx + dir.dx * 22, sy + dir.dy * 22);
  final perp = Offset(dir.dy, -dir.dx);
  c.drawLine(Offset(sx, sy), tip, _line(4.2));
  c.drawLine(Offset(sx, sy), tip, _line(2.2, const Color(0xFF8D6E63)));
  c.drawLine(tip - perp * 5, tip + perp * 5, _line(5.5));
  c.drawLine(
    tip - perp * 5,
    tip + perp * 5,
    _line(3.2, const Color(0xFFCFD8DC)),
  );

  // head + straw hat
  _circle(c, 83, 51 + bob, 7, skin, const Color(0xFFFFAB91), ow: 2);
  final crown = Path()
    ..moveTo(76, 48 + bob)
    ..cubicTo(76, 34 + bob, 90, 34 + bob, 90, 48 + bob)
    ..close();
  _path(c, crown, _fill(const Color(0xFFFFE082)), w: 2);
  final brim = Rect.fromLTRB(71, 44 + bob, 95, 52 + bob);
  c.drawOval(
    brim,
    _grad(brim, const Color(0xFFFFF176), const Color(0xFFFFB300)),
  );
  c.drawOval(brim, _line(2));

  // dust when the hoe hits the soil
  if (p.working && k > 0.8) {
    final f = (k - 0.8) / 0.2;
    final dust = _fill(Color.fromRGBO(141, 110, 99, 0.8 * (1 - f * 0.4)));
    for (var i = 0; i < 3; i++) {
      c.drawCircle(
        Offset(tip.dx - 2 + i * 4, tip.dy - 2 - f * 5 - i * 1.5),
        2 + f * 1.5,
        dust,
      );
    }
  }
  c.restore();
}

/// A 2x2 square of farms drawn as ONE field: crop rows over the whole area,
/// a farmhouse in the middle and four farmers who work together.
/// [size] is the width/height of the whole square.
///
/// [part] lets the map painter depth-sort the pieces against the people
/// walking around: -1 = everything, 0 = flat ground (soil + crops),
/// 1 = the two farmers beside the house, 2 = the house, 3 = the two farmers
/// below it. See [farmFieldPartY] for where each piece "stands".
void paintFarmField(
  Canvas canvas,
  Offset center,
  double size, {
  double t = 0,
  int level = 1,
  double workers = 1,
  int part = -1,
}) {
  canvas.save();
  canvas.translate(center.dx - size / 2, center.dy - size / 2);
  canvas.scale(size / 200);
  _farmField(canvas, t, level, workers, part);
  canvas.restore();
}

/// The height (0..200 inside the field box) at which each [part] stands.
const List<double> farmFieldPartY = [0, 98, 110, 172];

// drawn in a 200 x 200 box
void _farmField(Canvas c, double t, int level, double workers, int part) {
  bool want(int p) => part < 0 || part == p;

  if (want(0)) {
    // the soil
    _rect(
      c,
      4,
      6,
      196,
      196,
      const Color(0xFF8D6E63),
      const Color(0xFF5D4037),
      rad: 10,
    );

    // crop rows
    const rows = [36.0, 64.0, 92.0, 132.0, 160.0, 188.0];
    final furrow = _line(1.5, const Color(0x55000000));
    final dark = _line(3.2, const Color(0xFF2E7D32));
    final light = _line(1.6, const Color(0xFF81C784));
    const fruit = [
      Color(0xFFE53935),
      Color(0xFFE53935),
      Color(0xFFE53935),
      Color(0xFFFFD54F),
      Color(0xFFCE93D8),
      Color(0xFF80DEEA),
    ];
    for (final ry in rows) {
      c.drawLine(Offset(12, ry + 3), Offset(188, ry + 3), furrow);
      for (var i = 0; i < 8; i++) {
        final px = 18.0 + i * 23;
        // the farmhouse hides the middle of the field
        if (px > 52 && px < 148 && ry > 20 && ry < 118) continue;
        final sw = sin(t * 2 * pi * 0.5 + px * 0.3 + ry * 0.1) * 2.5;
        for (final dir in [-1.0, 1.0]) {
          final tip = Offset(px + dir * 5 + sw, ry - 2);
          c.drawLine(Offset(px, ry + 7), tip, dark);
          c.drawLine(Offset(px, ry + 7), tip, light);
          if (level >= 3) c.drawCircle(tip, 2.8, _fill(fruit[_tier(level)]));
        }
      }
    }
  }

  // four farmers, all on the same beat: two beside the house, two below it.
  // The left ones work towards the left edge, the right ones to the right.
  const s = 0.85;
  void farmer(double x, double footY, bool mirror) {
    if (workers <= 0.01) return;
    c.save();
    c.translate(x, footY);
    c.scale(mirror ? -s : s, s);
    c.translate(-83, -90);
    _fadeWorker(c, workers, () => _fieldFarmer(c, t, 24));
    c.restore();
  }

  if (want(1)) {
    farmer(46, 98, false);
    farmer(154, 98, true);
  }

  if (want(2)) {
    // the farmhouse in the middle of the field (a good deal bigger than the
    // barn of a single farm, because it looks after four of them)
    const hs = 1.35;
    c.drawOval(
      Rect.fromCenter(center: const Offset(100, 112), width: 104, height: 12),
      _fill(const Color(0x44000000)),
    );
    c.save();
    c.translate(100, 110);
    c.scale(hs);
    c.translate(-50, -80); // house base (50, 80) -> field (100, 110)
    final arch = level > 1;
    if (arch && level >= 11) c.translate(0, sin(t * pi) * 2.5);
    if (arch) _levelBack(c, level, t, icon: GIcon.foodFarm);
    if (arch) {
      final xf = _baseXf(level);
      c.save();
      c.translate(50, xf[1]);
      c.scale(xf[0]);
      c.translate(-50, -xf[1]);
    }
    c.translate(15, 0); // the barn is drawn at the left of its 100 box
    _farmBarn(c, level);
    c.translate(-15, 0);
    if (arch) c.restore();
    if (arch) _levelFront(c, level, t, icon: GIcon.foodFarm);
    c.restore();
  }

  if (want(3)) {
    farmer(46, 172, false);
    farmer(154, 172, true);
  }
}

void _armyHall(Canvas c, double t, int level) {
  final tier = _tier(level);
  final top = _wallTop[tier];
  final bottom = _wallBot[tier];

  // battlements
  _rect(c, 12, 30, 28, 50, top, bottom);
  _rect(c, 42, 30, 58, 50, top, bottom);
  _rect(c, 72, 30, 88, 50, top, bottom);
  // walls
  _rect(c, 12, 44, 88, 92, top, bottom);

  // crossed swords
  final a1 = _line(9);
  final a2 = _line(5, const Color(0xFFECEFF1));
  c.drawLine(const Offset(24, 52), const Offset(76, 88), a1);
  c.drawLine(const Offset(76, 52), const Offset(24, 88), a1);
  c.drawLine(const Offset(24, 52), const Offset(76, 88), a2);
  c.drawLine(const Offset(76, 52), const Offset(24, 88), a2);

  // shield
  final shield = Path()
    ..moveTo(32, 50)
    ..lineTo(68, 50)
    ..lineTo(68, 68)
    ..quadraticBezierTo(68, 84, 50, 92)
    ..quadraticBezierTo(32, 84, 32, 68)
    ..close();
  _path(
    c,
    shield,
    _grad(
      const Rect.fromLTRB(32, 50, 68, 92),
      const Color(0xFFEF5350),
      const Color(0xFF8E0000),
    ),
  );
  final gold = _line(4, const Color(0xFFFFCA28));
  c.drawLine(const Offset(50, 55), const Offset(50, 84), gold);
  c.drawLine(const Offset(37, 66), const Offset(63, 66), gold);

  // waving banners (they sit on pointed roofs from level 6)
  final cones = level >= 6;
  if (cones) {
    const r0 = Color(0xFFEF5350);
    const r1 = Color(0xFFC62828);
    _roof(
      c,
      level,
      [10, 32, 20, 14, 30, 32],
      const Rect.fromLTRB(10, 14, 30, 32),
      r0,
      r1,
    );
    _roof(
      c,
      level,
      [40, 32, 50, 12, 60, 32],
      const Rect.fromLTRB(40, 12, 60, 32),
      r0,
      r1,
    );
    _roof(
      c,
      level,
      [70, 32, 80, 14, 90, 32],
      const Rect.fromLTRB(70, 14, 90, 32),
      r0,
      r1,
    );
  }
  final fc = _roofTop[tier];
  final sideBase = cones ? 14.0 : 30.0;
  final sideTop = sideBase - (cones ? 10 : 18);
  c.drawLine(Offset(20, sideBase), Offset(20, sideTop), _line(2.5));
  _flag(c, 20, sideTop, 15, 8, fc, t, amp: 1.8);
  c.drawLine(Offset(80, sideBase), Offset(80, sideTop), _line(2.5));
  _flag(c, 80, sideTop, 15, 8, fc, t + 0.4, amp: 1.8);
  final midBase = cones ? 12.0 : 30.0;
  final midTop = midBase - (cones ? 10 : 26);
  c.drawLine(Offset(50, midBase), Offset(50, midTop), _line(3));
  _flag(c, 50, midTop + 1, 20, 11, const Color(0xFFFFCA28), t + 0.2);

  // light glinting on the swords
  _sparkle(c, 27, 56, max(0.0, sin(t * pi)), size: 5);
  _sparkle(c, 73, 56, max(0.0, sin((t - 0.7) * pi)), size: 5);
  _sparkle(c, 26, 85, max(0.0, sin((t - 1.4) * pi)), size: 5);
}

void _coinHall(Canvas c, double t, int level) {
  // steps
  _rect(c, 8, 84, 92, 94, const Color(0xFFCFD8DC), const Color(0xFF90A4AE));
  // columns
  for (final x in [18.0, 36.0, 54.0, 72.0]) {
    _rect(
      c,
      x,
      44,
      x + 10,
      84,
      _tier(level) >= 3 ? const Color(0xFFFFF59D) : const Color(0xFFFFF8E1),
      _tier(level) >= 3 ? const Color(0xFFFFB300) : const Color(0xFFFFCC80),
    );
  }
  // beam + roof
  _rect(c, 10, 38, 90, 48, const Color(0xFFFFE0B2), const Color(0xFFFFB74D));
  _roof(
    c,
    level,
    [8, 40, 50, 8, 92, 40],
    const Rect.fromLTRB(8, 8, 92, 40),
    const Color(0xFFFFB74D),
    const Color(0xFFEF6C00),
  );
  // spinning coin in the roof
  final spin = max(0.15, cos(t * pi).abs());
  c.save();
  c.translate(50, 28);
  c.scale(spin, 1);
  c.translate(-50, -28);
  _circle(c, 50, 28, 8.5, const Color(0xFFFFE082), const Color(0xFFFFA000));
  c.drawCircle(const Offset(50, 28), 4.5, _line(2, const Color(0xFFE65100)));
  c.restore();

  // twinkles
  _sparkle(c, 66, 32, max(0.0, sin(t * pi)), size: 5);
  _sparkle(c, 34, 33, max(0.0, sin((t - 1.0) * pi)), size: 5);
}

// Laboratory: a stone hall with a smoking chimney and a bubbling flask. Here
// soldiers are trained to three levels (see UnitTraining in battle_sim.dart).
void _laboratory(Canvas c, double t, int level) {
  final tier = _tier(level);
  final top = _wallTop[tier];
  final bottom = _wallBot[tier];

  // chimney with smoke (the roof is drawn over its base)
  _rect(c, 68, 8, 80, 30, const Color(0xFF90A4AE), const Color(0xFF546E7A));
  _smoke(c, 74, 8, t, 4, puffs: 4, rise: 22);

  // walls
  _rect(c, 10, 46, 90, 92, top, bottom);
  // roof
  _roof(
    c,
    level,
    [4, 52, 20, 22, 80, 22, 96, 52],
    const Rect.fromLTRB(4, 22, 96, 52),
    const Color(0xFF5C6BC0),
    const Color(0xFF283593),
  );
  // door
  _rect(c, 40, 64, 60, 92, const Color(0xFF5D4037), const Color(0xFF3E2723));
  c.drawCircle(const Offset(56, 80), 1.6, _fill(const Color(0xFFFFCA28)));
  // round window with a glow
  _circle(
    c,
    24,
    66,
    7,
    const Color(0xFFE1F5FE),
    const Color(0xFF4FC3F7),
    ow: 2.4,
  );
  _circle(
    c,
    76,
    66,
    7,
    const Color(0xFFE1F5FE),
    const Color(0xFF4FC3F7),
    ow: 2.4,
  );

  // big flask on the roof ridge: round bottle, long neck, green potion
  final bob = sin(t * pi * 2) * 1.2;
  c.save();
  c.translate(0, bob);
  final neck = Path()
    ..moveTo(46, 14)
    ..lineTo(54, 14)
    ..lineTo(54, 24)
    ..lineTo(46, 24)
    ..close();
  _path(c, neck, _fill(const Color(0xCCE0F7FA)), w: 2);
  _circle(
    c,
    50,
    34,
    11,
    const Color(0xFFB9F6CA),
    const Color(0xFF00C853),
    ow: 2.4,
  );
  // the surface of the potion and the bubbles that rise out of it
  c.drawLine(
    const Offset(41, 32),
    const Offset(59, 32),
    _line(1.4, const Color(0x88FFFFFF)),
  );
  for (var i = 0; i < 3; i++) {
    final f = ((t * 1.5) + i / 3) % 1.0;
    c.drawCircle(
      Offset(47 + i * 3.0 + sin(f * 6 + i) * 1.5, 31 - f * 14),
      1.2 + (1 - f) * 1.4,
      _fill(Color.fromRGBO(255, 255, 255, 0.85 * (1 - f))),
    );
  }
  c.restore();
  _sparkle(c, 44, 28, max(0.0, sin((t - 0.3) * pi)), size: 3);
}

void _foodHall(Canvas c, double t, int level) {
  // chimney (the roof is drawn over its base)
  _rect(c, 66, 8, 77, 28, const Color(0xFF8D6E63), const Color(0xFF5D4037));
  _smoke(c, 71.5, 8, t, 4, puffs: 4, rise: 22);

  // wooden walls with planks
  _rect(c, 10, 46, 90, 92, const Color(0xFFA1887F), const Color(0xFF6D4C41));
  final plank = _line(1.8, const Color(0x55000000));
  for (final y in [58.0, 70.0, 82.0]) {
    c.drawLine(Offset(10, y), Offset(90, y), plank);
  }
  // roof
  _roof(
    c,
    level,
    [4, 54, 22, 22, 78, 22, 96, 54],
    const Rect.fromLTRB(4, 22, 96, 54),
    const Color(0xFFE64A19),
    const Color(0xFFBF360C),
  );
  // big door with cross
  _rect(c, 34, 60, 66, 92, const Color(0xFF5D4037), const Color(0xFF3E2723));
  final cross = _line(3, const Color(0xFFA1887F));
  c.drawLine(const Offset(34, 60), const Offset(66, 92), cross);
  c.drawLine(const Offset(66, 60), const Offset(34, 92), cross);
  // apple sign, bobbing gently
  final bob = sin(t * pi) * 1.5;
  c.save();
  c.translate(0, bob);
  final tr = _tier(level);
  _circle(
    c,
    50,
    40,
    9,
    tr >= 5
        ? const Color(0xFFB2EBF2)
        : (tr >= 3 ? const Color(0xFFFFF59D) : const Color(0xFFFF8A80)),
    tr >= 5
        ? const Color(0xFF00ACC1)
        : (tr >= 3 ? const Color(0xFFFFA000) : const Color(0xFFC62828)),
  );
  _path(
    c,
    _poly([50, 31, 59, 27, 55, 34]),
    _fill(const Color(0xFF66BB6A)),
    w: 2,
  );
  c.restore();
  _sparkle(c, 46, 36, max(0.0, sin((t - 0.5) * pi)), size: 3);
}

// The cannon fires every 4 seconds: recoil, muzzle flash, cannonball, smoke.
void _cannon(Canvas c, double t, int level, [double? aim, double? shotAge]) {
  final tier = min(_tier(level), 5);
  final metalTop = _metalTop[tier], metalBot = _metalBot[tier];
  final trim = level >= 3 ? _trimColor[tier] : const Color(0xFF90A4AE);
  final trimBot = level >= 3 ? _metalBot[tier] : const Color(0xFF455A64);
  // [shotAge] = real time since the last shot (a cannon that never fired
  // stays quiet); without it the old 4-second idle loop is used
  final s = shotAge ?? t % 4.0;
  final rec = s < 0.12 ? s / 0.12 : max(0.0, 1 - (s - 0.12) / 0.5);

  // how many barrels: 1 (L1-5), 2 (L6-8), 3 (L9-12)
  final barrels = level >= 9 ? 3 : (level >= 6 ? 2 : 1);
  final bh = barrels == 1 ? 24.0 : (barrels == 2 ? 17.0 : 12.0);
  final spacing = barrels == 1 ? 0.0 : (barrels == 2 ? 19.0 : 14.0);
  final offs = <double>[
    for (var i = 0; i < barrels; i++) (i - (barrels - 1) / 2) * spacing,
  ];

  // facing an enemy: mirror to the left if it is on the left, and raise or
  // lower the barrel to match how high / low the enemy is
  var tilt = -0.45; // normal barrel angle
  if (aim != null) {
    if (cos(aim) < 0) {
      c.save();
      c.translate(50, 0);
      c.scale(-1, 1);
      c.translate(-50, 0);
    }
    tilt = (atan2(sin(aim), cos(aim).abs()) * 0.6 - 0.2)
        .clamp(-0.8, 0.15)
        .toDouble();
  }

  // ---- what the gun stands on (every few levels it is a new emplacement)
  if (level >= 11) {
    final pulse = 0.65 + 0.35 * sin(t * pi);
    const center = Offset(50, 60);
    c.drawCircle(
      center,
      64,
      Paint()
        ..shader = RadialGradient(
          colors: [
            _tierColors[5].withAlpha((90 * pulse).round()),
            _tierColors[5].withAlpha(0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: 64)),
    );
    c.save();
    c.translate(0, -10 + sin(t * pi) * 2);
    _island(c);
    c.restore();
    _crystal(c, 10, 80, 12, 34);
    _crystal(c, 92, 80, 12, 30, col: const Color(0xFF80DEEA));
  } else if (level >= 9) {
    // royal gun terrace: purple stone with gold inlays and steps
    _rect(c, 4, 82, 96, 97, _wallTop[4], _wallBot[4], rad: 4, ow: 2.2);
    _rect(c, 12, 76, 88, 85, _wallTop[4], _wallBot[4], rad: 3, ow: 2);
    for (var i = 0; i < 5; i++) {
      _gem(c, 18 + i * 16.0, 91, 3.4, const Color(0xFFFFD54F));
    }
  } else if (level >= 7) {
    // golden pedestal with a step
    _rect(c, 6, 84, 94, 97, _trimColor[3], _metalBot[3], rad: 4, ow: 2.2);
    _rect(c, 14, 78, 86, 87, _metalTop[3], _metalBot[3], rad: 3, ow: 2);
    c.drawLine(
      const Offset(12, 91),
      const Offset(88, 91),
      _line(1.4, const Color(0xFFFFF8E1)),
    );
  } else if (level >= 5) {
    // steel gun deck with rivets and warning stripes
    _rect(c, 4, 84, 96, 97, _metalTop[2], _metalBot[2], rad: 3, ow: 2.2);
    for (var i = 0; i < 8; i++) {
      c.drawCircle(Offset(11 + i * 11.0, 90.5), 1.8, _fill(_metalBot[2]));
    }
    for (var i = 0; i < 6; i++) {
      c.drawLine(
        Offset(14 + i * 14.0, 97),
        Offset(22 + i * 14.0, 84),
        _line(2.4, const Color(0xCCFFB300)),
      );
    }
  } else if (level >= 3) {
    // a low stone gun pit made of big blocks
    _rect(c, 6, 82, 94, 97, _wallTop[1], _wallBot[1], rad: 3, ow: 2.2);
    final bl = _line(1.2, const Color(0x66263238));
    c.drawLine(const Offset(6, 90), const Offset(94, 90), bl);
    for (var i = 0; i < 6; i++) {
      c.drawLine(
        Offset(20 + i * 14.0 + (i.isEven ? 0 : 7), 82),
        Offset(20 + i * 14.0 + (i.isEven ? 0 : 7), 90),
        bl,
      );
      c.drawLine(
        Offset(13 + i * 14.0 + (i.isEven ? 7 : 0), 90),
        Offset(13 + i * 14.0 + (i.isEven ? 7 : 0), 97),
        bl,
      );
    }
  } else if (level == 2) {
    // a wooden gun carriage with a cross beam
    _rect(
      c,
      14,
      72,
      80,
      84,
      const Color(0xFFA1887F),
      const Color(0xFF5D4037),
      rad: 3,
      ow: 2,
    );
    c.drawLine(
      const Offset(18, 78),
      const Offset(76, 78),
      _line(1.4, const Color(0x66261813)),
    );
  }

  // ---- ammunition: more balls the higher the level
  if (level < 11) {
    _circle(c, 82, 86, 8, const Color(0xFF78909C), const Color(0xFF263238));
    _circle(c, 68, 91, 7, const Color(0xFF78909C), const Color(0xFF263238));
    if (level >= 2) {
      _circle(c, 75, 78, 7, const Color(0xFF78909C), const Color(0xFF263238));
    }
  }

  // ---- barrel group (tilted, kicks back when it fires)
  c.save();
  c.translate(50, 54);
  c.rotate(tilt);
  c.translate(-50, -54);
  c.translate(-8 * rec, 0);
  for (final oy in offs) {
    final top = 54 + oy - bh / 2, bot = 54 + oy + bh / 2;
    _rect(c, 12, top, 84, bot, metalTop, metalBot, rad: bh / 2.4);
    _rect(c, 76, top - 3, 90, bot + 3, trim, trimBot, rad: 4);
    _rect(c, 30, top - 2, 38, bot + 2, trim, trimBot, rad: 3);
    if (level >= 2) {
      for (final x in [48.0, 60.0]) {
        _rect(c, x, top - 1, x + 4, bot + 1, trim, trimBot, rad: 1.5, ow: 1.3);
      }
    }
    if (level >= 5) {
      for (var i = 0; i < 4; i++) {
        c.drawCircle(Offset(16 + i * 4.0, 54 + oy), 1.1, _fill(trimBot));
      }
    }
    if (level >= 10) {
      _gem(c, 69, 54 + oy, 3.6, const Color(0xFFE040FB));
    }
  }
  // crystal cannon: a glowing core at the muzzle while it waits
  if (level >= 11 && s > 0.5) {
    final g = 0.5 + 0.5 * sin(t * pi * 2);
    for (final oy in offs) {
      c.drawCircle(
        Offset(92, 54 + oy),
        5 + 2 * g,
        _fill(Color.fromRGBO(0, 229, 255, 0.35 + 0.3 * g)),
      );
    }
  }
  // muzzle flash (one per barrel)
  if (s < 0.3) {
    final f = s / 0.3;
    final r = (5 + 9 * sin(f * pi)) * (barrels == 1 ? 1.0 : 0.75);
    final crystal = level >= 11;
    for (final oy in offs) {
      c.drawCircle(
        Offset(94, 54 + oy),
        r,
        _fill(
          crystal
              ? Color.fromRGBO(0, 229, 255, 1 - f)
              : Color.fromRGBO(255, 152, 0, 1 - f),
        ),
      );
      c.drawCircle(
        Offset(94, 54 + oy),
        r * 0.55,
        _fill(
          crystal
              ? Color.fromRGBO(224, 247, 250, 1 - f)
              : Color.fromRGBO(255, 241, 118, 1 - f),
        ),
      );
    }
  }
  c.restore();

  // ---- wheel (rolls back a little with the recoil)
  final wheelCol = level >= 7
      ? const Color(0xFFFFE082)
      : (level >= 5 ? const Color(0xFFCFD8DC) : const Color(0xFFA1887F));
  final wheelBot = level >= 7
      ? const Color(0xFFFFA000)
      : (level >= 5 ? const Color(0xFF546E7A) : const Color(0xFF5D4037));
  _circle(c, 40, 76, 18, wheelCol, wheelBot);
  for (var i = 0; i < 4; i++) {
    final a = i * pi / 4 - rec * 0.6;
    final dx = cos(a) * 15;
    final dy = sin(a) * 15;
    c.drawLine(
      Offset(40 - dx, 76 - dy),
      Offset(40 + dx, 76 + dy),
      _line(2.5, _ink),
    );
  }
  _circle(c, 40, 76, 5, const Color(0xFFFFE082), const Color(0xFFFFA000));

  // ---- armour: a steel fender over the wheel (L4+) and a gun shield (L6+)
  if (level >= 4) {
    final fender = Path()
      ..moveTo(18, 78)
      ..quadraticBezierTo(40, 50, 62, 78);
    c.drawPath(fender, _line(6, _metalBot[tier]));
    c.drawPath(fender, _line(3.4, trim));
  }
  if (level >= 6 && level < 11) {
    final shield = Path()
      ..moveTo(60, 30)
      ..lineTo(68, 34)
      ..lineTo(68, 76)
      ..lineTo(60, 80)
      ..close();
    _path(
      c,
      shield,
      _grad(const Rect.fromLTRB(60, 30, 68, 80), trim, trimBot),
      w: 2,
    );
  }
  // level 12: gems orbit the whole battery
  if (level >= 12) {
    for (var i = 0; i < 3; i++) {
      final a = t * 2 * pi * 0.1 + i * 2 * pi / 3;
      _gem(c, 50 + cos(a) * 50, 44 + sin(a) * 26, 4.5, const Color(0xFF00E5FF));
    }
  }
  // banners on the corners (L8+)
  if (level >= 8) {
    for (final x in [10.0, 90.0]) {
      c.drawLine(Offset(x, 84), Offset(x, 52), _line(2.4));
      _flag(
        c,
        x,
        52,
        13,
        8,
        level >= 9 ? const Color(0xFF8E24AA) : const Color(0xFFE53935),
        t + x * 0.02,
        amp: 1.6,
      );
    }
  }

  // ---- cannonball and smoke leave along the barrel
  c.save();
  c.translate(50, 54);
  c.rotate(tilt + 0.45);
  c.translate(-50, -54);
  for (final oy in offs) {
    // cannonball flying out
    if (s > 0.08 && s < 0.5) {
      final f = (s - 0.08) / 0.42;
      c.drawCircle(
        Offset(88 + f * 18, 35 - f * 10 + f * f * 8 + oy * 0.7),
        barrels == 1 ? 4 : 3.2,
        _fill(
          level >= 11
              ? Color.fromRGBO(0, 229, 255, 1 - f * f)
              : Color.fromRGBO(38, 50, 56, 1 - f * f),
        ),
      );
    }
  }
  // smoke drifting up from the muzzle
  if (s > 0.05 && s < 2.2) {
    final f = (s - 0.05) / 2.15;
    for (var i = 0; i < 4; i++) {
      final g = (f - i * 0.06).clamp(0.0, 1.0).toDouble();
      c.drawCircle(
        Offset(86 + g * (8 + i * 3), 36 - g * (10 + i * 4)),
        3 + g * 7,
        _fill(Color.fromRGBO(207, 216, 220, 0.65 * (1 - g))),
      );
    }
  }
  c.restore();
  if (aim != null && cos(aim) < 0) c.restore();
}

// The archer tower: it grows taller and changes its whole look as it levels
// up, and it never looks like the cannon. The archer shoots every 4 seconds
// (the arrow is released 1.4s into the cycle).
//   L1  small stone lookout          L2  wooden roof on posts
//   L3  2 floors + roof              L4  crenellated battlement, 2 flags
//   L5  steel bands + steel cone     L6  3 floors, 2 archers
//   L7  golden pyramid roof          L8  golden onion dome
//   L9  royal spire, 3 archers       L10 gem spire + side flags
//   L11 floating crystal tower       L12 + floating energy orb
void _archerTower(
  Canvas c,
  double t,
  int level, [
  double? aim,
  double? shootAct,
]) {
  final tier = min(_tier(level), 5);
  final top = _wallTop[tier], bot = _wallBot[tier];
  const floors = [1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 2, 2];
  final n = floors[(level - 1).clamp(0, 11).toInt()];
  final shaftTop = 50.0 - (n - 1) * 14;
  final platY = shaftTop - 4;
  final roofed = level >= 2 && level != 4 && level < 11;
  const roofH = [46, 54, 54, 46, 68, 68, 60, 70, 76, 82, 56, 72];
  final topY = platY - roofH[(level - 1).clamp(0, 11).toInt()];
  final crown = level >= 11;
  final baseY = crown ? 80.0 : 93.0;
  final height = 93 - topY;
  final k = min(1.0, (baseY - 2) / height);

  if (crown) {
    final pulse = 0.65 + 0.35 * sin(t * pi);
    const center = Offset(50, 56);
    c.drawCircle(
      center,
      66,
      Paint()
        ..shader = RadialGradient(
          colors: [
            _tierColors[5].withAlpha((90 * pulse).round()),
            _tierColors[5].withAlpha(0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: 66)),
    );
    c.save();
    c.translate(0, sin(t * pi) * 2);
    _island(c);
    c.restore();
  }

  c.save();
  if (crown) c.translate(0, baseY - 93 + sin(t * pi) * 2);
  if (k < 1) {
    c.translate(50, 93);
    c.scale(k);
    c.translate(-50, -93);
  }

  c.drawOval(
    const Rect.fromLTRB(16, 84, 84, 99),
    _fill(const Color(0x33000000)),
  );

  // tower shaft: wider at the foot for the heavy towers
  final bw = tier >= 2 ? 6.0 : 0.0;
  final shaft = _poly([28 - bw, 93, 35, shaftTop, 65, shaftTop, 72 + bw, 93]);
  _path(
    c,
    shaft,
    _grad(Rect.fromLTRB(28 - bw, shaftTop, 72 + bw, 93), top, bot),
    w: 2.5,
  );
  double lx(double y) =>
      (28 - bw) + (35 - (28 - bw)) * (93 - y) / (93 - shaftTop);
  final bl = _line(1, const Color(0x55263238));
  for (var y = shaftTop + 10; y < 84; y += 10) {
    c.drawLine(Offset(lx(y) + 2, y), Offset(100 - lx(y) - 2, y), bl);
  }
  // steel / golden bands with rivets (L5+)
  if (level >= 5 && !crown) {
    for (var y = shaftTop + 10; y < 84; y += 20) {
      _rect(
        c,
        lx(y),
        y - 2,
        100 - lx(y),
        y + 2,
        _trimColor[tier],
        _metalBot[tier],
        rad: 1,
        ow: 1.4,
      );
      for (var i = 0; i < 4; i++) {
        c.drawCircle(
          Offset(lx(y) + 4 + i * ((100 - 2 * lx(y) - 8) / 3), y),
          0.9,
          _fill(_metalBot[tier]),
        );
      }
    }
  }
  // crystal facets
  if (crown) {
    final f = _line(1.3, const Color(0x99FFFFFF));
    c.drawLine(Offset(50, shaftTop), const Offset(50, 93), f);
    c.drawLine(
      Offset(lx(shaftTop + 14), shaftTop + 14),
      const Offset(50, 93),
      f,
    );
    c.drawLine(
      Offset(100 - lx(shaftTop + 14), shaftTop + 14),
      const Offset(50, 93),
      f,
    );
  }
  // arrow slits (royal towers get lit arched windows)
  for (var i = 0; i < n; i++) {
    final y1 = shaftTop + 10 + i * 14, y2 = y1 + 11;
    if (level >= 9) {
      _rect(
        c,
        45,
        y1,
        55,
        y2,
        const Color(0xFFFFF59D),
        const Color(0xFFFFB300),
        rad: 5,
        ow: 1.5,
      );
    } else {
      _rect(
        c,
        47,
        y1,
        53,
        y2,
        const Color(0xFF455A64),
        const Color(0xFF263238),
        rad: 2,
        ow: 1.6,
      );
    }
  }
  // door
  final door = Path()
    ..moveTo(42, 93)
    ..lineTo(42, 83)
    ..quadraticBezierTo(42, 76, 50, 76)
    ..quadraticBezierTo(58, 76, 58, 83)
    ..lineTo(58, 93)
    ..close();
  _path(
    c,
    door,
    _fill(level >= 7 ? const Color(0xFF8D5A2B) : const Color(0xFF5D4037)),
    w: 2,
  );
  if (level >= 7) {
    c.drawPath(door, _line(1.6, _trimColor[tier]));
  }

  // platform (wider with balconies from L6)
  final wide = level >= 6 ? 6.0 : 0.0;
  _rect(c, 24 - wide, platY, 76 + wide, platY + 8, top, bot, rad: 2, ow: 2.2);
  if (level >= 6) {
    for (var i = 0; i < 5; i++) {
      c.drawLine(
        Offset(20 + i * 15.0, platY + 8),
        Offset(24 + i * 13.0, platY + 14),
        _line(2.2, _metalBot[tier]),
      );
    }
  }

  // the archers
  void archer(double x, double sc, double tt) {
    final s = tt % 4.0;
    // [shootAct] = the real draw / release progress (-1 = not shooting)
    final act = shootAct ?? (s < 2.2 ? s / 2.2 : -1.0);
    c.save();
    c.translate(x, platY + 2);
    // the archer turns to face the enemy (mirrored when it is on the left)
    c.scale(aim != null && cos(aim) < 0 ? -sc : sc, sc);
    c.translate(-50, -93);
    _unitSprite(c, GIcon.archer, UnitPose(act: act, t: tt));
    c.restore();
  }

  if (level >= 9) {
    archer(31, 0.38, t + 1.1);
    archer(69, 0.38, t + 2.3);
    archer(50, 0.42, t);
  } else if (level >= 6) {
    archer(40, 0.4, t);
    archer(60, 0.4, t + 1.6);
  } else {
    archer(50, roofed ? 0.42 : 0.5, t);
  }

  // front parapet
  _rect(c, 24 - wide, platY - 2, 76 + wide, platY + 6, top, bot, rad: 2, ow: 2);
  for (final x in [24.0 - wide, 67.0 + wide]) {
    _rect(c, x, platY - 10, x + 9, platY, top, bot, rad: 1.5, ow: 2);
  }

  // crowns and roofs
  if (level == 1 || level == 4) {
    // open top with flags (two flags on the battlement at L4)
    final fx = level == 4 ? [26.0, 74.0] : [28.0];
    for (final x in fx) {
      c.drawLine(Offset(x, platY - 10), Offset(x, platY - 26), _line(2.2));
      _flag(
        c,
        x,
        platY - 26,
        13,
        8,
        const Color(0xFF43A047),
        t + x * 0.02,
        amp: 1.6,
      );
    }
    if (level == 4) {
      // a row of extra merlons on both sides of the archer's gap
      for (final x in [36.0, 59.0]) {
        _rect(c, x, platY - 5, x + 5, platY, top, bot, rad: 1, ow: 1.6);
      }
    }
  } else if (crown) {
    _crystal(c, 28, platY, 11, 34);
    _crystal(c, 72, platY, 11, 34);
    _crystal(c, 38, platY, 8, 22, col: const Color(0xFF80DEEA));
    _crystal(c, 62, platY, 8, 22, col: const Color(0xFF80DEEA));
    if (level >= 12) {
      final bob = sin(t * pi) * 3;
      _crystal(c, 50, platY - 26 + bob, 16, 34, col: const Color(0xFF00E5FF));
      c.drawOval(
        Rect.fromCenter(
          center: Offset(50, platY - 42 + bob),
          width: 44,
          height: 9,
        ),
        _line(2.4, const Color(0xFFE0F7FA)),
      );
    }
  } else {
    // roof posts, then the roof
    final post = tier >= 3 ? _trimColor[tier] : const Color(0xFF6D4C41);
    for (final x in [28.0 - wide * 0.5, 72.0 + wide * 0.5]) {
      c.drawLine(Offset(x, platY - 2), Offset(x, platY - 36), _line(3.2, post));
    }
    final rt = _roofTop[tier], rb = _roofBot[tier];
    final cx = 50.0;
    if (level <= 3) {
      // wooden shingle roof
      final roof = _poly([18, platY - 34, cx, platY - 54, 82, platY - 34]);
      _path(
        c,
        roof,
        _grad(Rect.fromLTRB(18, platY - 54, 82, platY - 34), rt, rb),
        w: 2.2,
      );
      for (var i = 1; i < 4; i++) {
        c.drawLine(
          Offset(cx, platY - 54),
          Offset(18 + i * 16.0, platY - 34),
          _line(1, const Color(0x66261813)),
        );
      }
    } else if (level <= 6) {
      // steel cone with a spike
      final roof = _poly([18, platY - 34, cx, platY - 62, 82, platY - 34]);
      _path(
        c,
        roof,
        _grad(Rect.fromLTRB(18, platY - 62, 82, platY - 34), rt, rb),
        w: 2.2,
      );
      c.drawLine(
        Offset(cx, platY - 62),
        Offset(cx, platY - 70),
        _line(2.4, _trimColor[tier]),
      );
      c.drawCircle(Offset(cx, platY - 71), 2.6, _fill(const Color(0xFFFFCA28)));
    } else if (level == 7) {
      // golden pyramid
      final roof = _poly([16, platY - 34, cx, platY - 60, 84, platY - 34]);
      _path(
        c,
        roof,
        _grad(Rect.fromLTRB(16, platY - 60, 84, platY - 34), rt, rb),
        w: 2.2,
      );
      c.drawPath(
        _poly([26, platY - 36, cx, platY - 56, 74, platY - 36]),
        _line(1.6, const Color(0xFFBF360C)),
      );
      c.drawCircle(Offset(cx, platY - 62), 3.2, _fill(const Color(0xFFFFFFFF)));
    } else if (level == 8) {
      // golden onion dome
      final dome = Path()
        ..moveTo(20, platY - 34)
        ..cubicTo(14, platY - 58, 42, platY - 50, cx, platY - 72)
        ..cubicTo(58, platY - 50, 86, platY - 58, 80, platY - 34)
        ..close();
      _path(
        c,
        dome,
        _grad(Rect.fromLTRB(14, platY - 72, 86, platY - 34), rt, rb),
        w: 2.2,
      );
      c.drawLine(
        Offset(cx, platY - 72),
        Offset(cx, platY - 80),
        _line(2.4, _trimColor[tier]),
      );
      c.drawCircle(Offset(cx, platY - 81), 2.8, _fill(const Color(0xFFE53935)));
    } else {
      // royal spire (L10 has a big gem and flags)
      final spire = _poly([22, platY - 34, cx, platY - 76, 78, platY - 34]);
      _path(
        c,
        spire,
        _grad(Rect.fromLTRB(22, platY - 76, 78, platY - 34), rt, rb),
        w: 2.2,
      );
      c.drawLine(
        Offset(cx, platY - 76),
        Offset(cx, platY - 84),
        _line(2.2, _trimColor[tier]),
      );
      _gem(c, cx, platY - 86, level >= 10 ? 5.5 : 3.6, const Color(0xFFFFD54F));
      if (level >= 10) {
        for (final x in [22.0, 78.0]) {
          c.drawLine(Offset(x, platY - 34), Offset(x, platY - 52), _line(2));
          _flag(
            c,
            x,
            platY - 52,
            11,
            7,
            const Color(0xFF8E24AA),
            t + x * 0.02,
            amp: 1.4,
          );
        }
      }
    }
  }
  c.restore();
}

void _soldier(Canvas c) {
  // red plume (behind the helmet)
  final plume = Path()
    ..moveTo(44, 40)
    ..cubicTo(36, 6, 68, 0, 78, 16)
    ..cubicTo(66, 14, 60, 26, 56, 40)
    ..close();
  _path(c, plume, _fill(const Color(0xFFE53935)));

  // face
  _rect(
    c,
    26,
    58,
    74,
    92,
    const Color(0xFFFFCCBC),
    const Color(0xFFFFAB91),
    rad: 12,
  );

  // dome
  final dome = Path()
    ..moveTo(16, 66)
    ..cubicTo(16, 22, 84, 22, 84, 66)
    ..close();
  _path(
    c,
    dome,
    _grad(
      const Rect.fromLTRB(16, 30, 84, 66),
      const Color(0xFFECEFF1),
      const Color(0xFF78909C),
    ),
  );
  // rim
  _rect(
    c,
    12,
    62,
    88,
    74,
    const Color(0xFFB0BEC5),
    const Color(0xFF546E7A),
    rad: 5,
  );
  // visor slit
  _rect(
    c,
    28,
    44,
    72,
    56,
    const Color(0xFF37474F),
    const Color(0xFF263238),
    rad: 4,
  );
  // nose guard
  _rect(
    c,
    46,
    44,
    54,
    82,
    const Color(0xFFCFD8DC),
    const Color(0xFF78909C),
    rad: 3,
  );
  // mouth
  c.drawLine(const Offset(40, 88), const Offset(60, 88), _line(2.5));
}

void _king(Canvas c) {
  final crown = _poly([14, 78, 12, 34, 32, 54, 50, 22, 68, 54, 88, 34, 86, 78]);
  _path(
    c,
    crown,
    _grad(
      const Rect.fromLTRB(12, 22, 88, 78),
      const Color(0xFFFFF176),
      const Color(0xFFFFA000),
    ),
  );
  // band
  _rect(
    c,
    10,
    72,
    90,
    92,
    const Color(0xFFFFCA28),
    const Color(0xFFF57F17),
    rad: 4,
  );
  // jewels
  _circle(c, 28, 82, 5, const Color(0xFFFF8A80), const Color(0xFFC62828));
  _circle(c, 50, 82, 5.5, const Color(0xFF82B1FF), const Color(0xFF1565C0));
  _circle(c, 72, 82, 5, const Color(0xFFA5D6A7), const Color(0xFF2E7D32));
  // pearls on the points
  _circle(c, 12, 32, 6, const Color(0xFFFFFFFF), const Color(0xFFFFE082));
  _circle(c, 50, 20, 6, const Color(0xFFFFFFFF), const Color(0xFFFFE082));
  _circle(c, 88, 32, 6, const Color(0xFFFFFFFF), const Color(0xFFFFE082));
}

// The Queen's crown: a taller tiara with a big pink jewel and pearls.
void _queen(Canvas c) {
  final crown = _poly([16, 78, 14, 40, 32, 58, 50, 14, 68, 58, 86, 40, 84, 78]);
  _path(
    c,
    crown,
    _grad(
      const Rect.fromLTRB(14, 14, 86, 78),
      const Color(0xFFFFF59D),
      const Color(0xFFFFB300),
    ),
  );
  _rect(
    c,
    10,
    72,
    90,
    92,
    const Color(0xFFFFCA28),
    const Color(0xFFF57F17),
    rad: 4,
  );
  _circle(c, 26, 82, 5, const Color(0xFFF8BBD0), const Color(0xFFC2185B));
  _circle(c, 50, 82, 6, const Color(0xFFF48FB1), const Color(0xFFAD1457));
  _circle(c, 74, 82, 5, const Color(0xFFF8BBD0), const Color(0xFFC2185B));
  _circle(c, 14, 38, 6, const Color(0xFFFFFFFF), const Color(0xFFFFE082));
  _circle(c, 50, 12, 7, const Color(0xFFFFFFFF), const Color(0xFFFFE082));
  _circle(c, 86, 38, 6, const Color(0xFFFFFFFF), const Color(0xFFFFE082));
  _circle(c, 50, 54, 7, const Color(0xFFFF80AB), const Color(0xFFC51162));
}

// A little market shop: striped awning, wooden counter, apple and coin.
void _shop(Canvas c) {
  _shopBack(c);
  _shopFront(c, 0, 0);
}

void _shopBack(Canvas c) {
  // ground shadow
  c.drawOval(
    const Rect.fromLTRB(8, 86, 92, 99),
    _fill(const Color(0x33000000)),
  );
  // back wall + roof beam
  _rect(
    c,
    14,
    36,
    86,
    90,
    const Color(0xFFFFE0B2),
    const Color(0xFFFFB74D),
    rad: 3,
  );
  // dark shop opening
  _rect(
    c,
    22,
    48,
    78,
    76,
    const Color(0xFF6D4C41),
    const Color(0xFF3E2723),
    rad: 3,
  );
  // shelf goods
  _rect(
    c,
    28,
    58,
    46,
    62,
    const Color(0xFFBCAAA4),
    const Color(0xFF795548),
    rad: 1.5,
    ow: 1.5,
  );
  _circle(
    c,
    33,
    54,
    4,
    const Color(0xFFEF5350),
    const Color(0xFFB71C1C),
    ow: 1.6,
  );
  _circle(
    c,
    42,
    54,
    4,
    const Color(0xFFAED581),
    const Color(0xFF558B2F),
    ow: 1.6,
  );
  _rect(
    c,
    56,
    52,
    70,
    62,
    const Color(0xFFFFCC80),
    const Color(0xFFEF6C00),
    rad: 2,
    ow: 1.6,
  );
}

// counter, goods and the striped awning; [wave] makes the awning flutter
void _shopFront(Canvas c, double t, double wave) {
  // counter
  _rect(
    c,
    16,
    72,
    84,
    86,
    const Color(0xFFA1887F),
    const Color(0xFF5D4037),
    rad: 3,
  );
  c.drawLine(
    const Offset(20, 78),
    const Offset(80, 78),
    _line(1.2, const Color(0x663E2723)),
  );
  // coin + apple on the counter
  _circle(
    c,
    62,
    69,
    7,
    const Color(0xFFFFF176),
    const Color(0xFFFFA000),
    ow: 2,
  );
  c.drawCircle(const Offset(62, 69), 3.2, _line(1.4, const Color(0xFFE65100)));
  _circle(
    c,
    36,
    68,
    6,
    const Color(0xFFFF8A80),
    const Color(0xFFC62828),
    ow: 2,
  );
  c.drawLine(const Offset(36, 62), const Offset(37, 58), _line(2));

  // striped awning with scalloped edge
  const n = 6;
  const x0 = 6.0;
  const w = 88.0 / n;
  for (var i = 0; i < n; i++) {
    final l = x0 + i * w;
    final col = i.isEven ? const Color(0xFFEF5350) : const Color(0xFFFFFFFF);
    final colB = i.isEven ? const Color(0xFFC62828) : const Color(0xFFCFD8DC);
    final dy = wave * sin(t * pi + i * 0.9);
    _path(
      c,
      _poly([l + 1.5, 12, l + w - 1.5, 12, l + w, 36 + dy, l, 36 + dy]),
      _grad(Rect.fromLTRB(l, 12, l + w, 36 + dy), col, colB),
      w: 2,
    );
    _circle(c, l + w / 2, 36 + dy, w / 2, col, colB, ow: 2);
  }
  // top beam
  _rect(
    c,
    4,
    6,
    96,
    16,
    const Color(0xFF8D6E63),
    const Color(0xFF4E342E),
    rad: 4,
  );
}

void _hammer(Canvas c) {
  // wooden handle, tilted
  c.save();
  c.translate(50, 50);
  c.rotate(-0.7);
  c.translate(-50, -50);
  _rect(
    c,
    44,
    30,
    56,
    92,
    const Color(0xFFA1887F),
    const Color(0xFF5D4037),
    rad: 4,
  );
  // iron head
  _rect(
    c,
    20,
    14,
    80,
    36,
    const Color(0xFF90A4AE),
    const Color(0xFF37474F),
    rad: 5,
  );
  _rect(
    c,
    24,
    18,
    76,
    24,
    const Color(0x55FFFFFF),
    const Color(0x00000000),
    rad: 3,
  );
  c.restore();
}

void _hourglass(Canvas c) {
  const glass = Color(0x88B3E5FC);
  _path(c, _poly([28, 14, 72, 14, 50, 50]), _fill(glass));
  _path(c, _poly([50, 50, 28, 86, 72, 86]), _fill(glass));
  // sand
  c.drawPath(_poly([36, 22, 64, 22, 50, 42]), _fill(const Color(0xFFFFCA28)));
  c.drawPath(_poly([34, 85, 66, 85, 50, 64]), _fill(const Color(0xFFFFCA28)));
  // frames
  _rect(
    c,
    20,
    6,
    80,
    16,
    const Color(0xFF8D6E63),
    const Color(0xFF5D4037),
    rad: 3,
  );
  _rect(
    c,
    20,
    84,
    80,
    94,
    const Color(0xFF8D6E63),
    const Color(0xFF5D4037),
    rad: 3,
  );
}

// ======================================================================
// UNITS: full-body little characters that walk around the village.
// Every sprite is drawn facing RIGHT on the 100 x 100 canvas (feet at y~93).
// ======================================================================

class UnitPose {
  const UnitPose({
    this.walk = 0,
    this.moving = false,
    this.act = -1,
    this.t = 0,
    this.fight = false,
    this.aim,
  });

  /// Angle (radians, in sprite space: facing right, positive = down) the
  /// bow / rifle / gun points at while shooting. null = at rest.
  final double? aim;
  final bool fight; // true = real fighting (swing the weapon), not village work
  final double walk; // gait phase in radians
  final bool moving; // true while walking / galloping
  final double act; // 0..1 progress of the attack / work action, -1 = none
  final double t; // global time in seconds (idle breathing, sway)
}

/// Draws a unit with its feet at [foot]. [size] is the height of the sprite box.
void paintUnit(
  Canvas canvas,
  GIcon icon,
  Offset foot,
  double size, {
  UnitPose pose = const UnitPose(),
  bool flip = false,
}) {
  canvas.save();
  canvas.translate(foot.dx - size / 2, foot.dy - size * 0.93);
  canvas.scale(size / 100);
  if (flip) {
    canvas.translate(50, 0);
    canvas.scale(-1, 1);
    canvas.translate(-50, 0);
  }
  _unitSprite(canvas, icon, pose);
  canvas.restore();
}

void _unitSprite(Canvas c, GIcon icon, UnitPose p) {
  switch (icon) {
    case GIcon.swordsman:
      _swordsman(c, p);
      break;
    case GIcon.spearman:
      _spearman(c, p);
      break;
    case GIcon.archer:
      _archer(c, p);
      break;
    case GIcon.rifleman:
      _rifleman(c, p);
      break;
    case GIcon.artillery:
      _artillery(c, p);
      break;
    case GIcon.cavalry:
      _cavalry(c, p);
      break;
    case GIcon.elephant:
      _elephant(c, p);
      break;
    case GIcon.dragon:
      _dragon(c, p);
      break;
    case GIcon.king:
      _mapKing(c, p);
      break;
    case GIcon.queen:
      _mapQueen(c, p);
      break;
    default:
      break;
  }
}

// --------------------------------------------------------- sprite helpers

const Color _skin = Color(0xFFFFCCBC);
const Color _skinDk = Color(0xFFFFAB91);
const Color _gold = Color(0xFFFFCA28);

double _bob(UnitPose p) =>
    p.moving ? -sin(p.walk * 2).abs() * 2.6 : sin(p.t * pi) * 0.8;

double _ease(Curve k, double v) => k.transform(v.clamp(0.0, 1.0).toDouble());

void _chibiLegs(Canvas c, double hipY, double step, bool moving, Color pants) {
  for (var i = 0; i < 2; i++) {
    final s = i == 0 ? step : -step;
    final hx = 44.0 + i * 12;
    final lift = moving ? max(0.0, s) * 7 : 0.0;
    final foot = Offset(hx + s * 10, hipY + 22 - lift);
    c.drawLine(Offset(hx, hipY), foot, _line(10));
    c.drawLine(Offset(hx, hipY), foot, _line(6.5, pants));
    final boot = Rect.fromCenter(
      center: foot + const Offset(2, 1),
      width: 13,
      height: 8,
    );
    c.drawOval(boot, _fill(const Color(0xFF4E342E)));
    c.drawOval(boot, _line(1.8));
  }
}

void _head(Canvas c, double cx, double cy, {double r = 15}) {
  _circle(c, cx, cy, r, _skin, _skinDk, ow: 2.6);
  c.drawCircle(Offset(cx + r * 0.2, cy + r * 0.2), r * 0.15, _fill(_ink));
  c.drawCircle(Offset(cx + r * 0.67, cy + r * 0.2), r * 0.15, _fill(_ink));
}

void _body(
  Canvas c,
  double l,
  double t,
  double r,
  double b,
  Color top,
  Color bot,
) => _rect(c, l, t, r, b, top, bot, rad: 6, ow: 2.6);

void _arm(Canvas c, Offset from, Offset to, Color sleeve) {
  c.drawLine(from, to, _line(9));
  c.drawLine(from, to, _line(6, sleeve));
  c.drawCircle(to, 3.8, _fill(_skin));
  c.drawCircle(to, 3.8, _line(1.5));
}

// swing angle over time: rest -> raise -> hit -> rest
double _slash(double u, double rest, double raise, double hit) {
  if (u < 0) return rest;
  if (u < 0.35) return rest + (raise - rest) * _ease(Curves.easeOut, u / 0.35);
  if (u < 0.6) {
    return raise + (hit - raise) * _ease(Curves.easeIn, (u - 0.35) / 0.25);
  }
  return hit + (rest - hit) * _ease(Curves.easeInOut, (u - 0.6) / 0.4);
}

void _blade(Canvas c, Offset hand, double a, double len) {
  final d = Offset(cos(a), sin(a));
  final n = Offset(-d.dy, d.dx);
  final tip = hand + d * len;
  c.drawLine(hand, tip, _line(8.5));
  c.drawLine(hand, tip, _line(5, const Color(0xFFECEFF1)));
  c.drawLine(hand + d * 6, tip - d * 2, _line(1.2, const Color(0xFF90A4AE)));
  final g = hand + d * 3;
  c.drawLine(g - n * 7, g + n * 7, _line(5.5));
  c.drawLine(g - n * 7, g + n * 7, _line(3, _gold));
  c.drawCircle(hand - d * 3, 3, _fill(_gold));
  c.drawCircle(hand - d * 3, 3, _line(1.2));
}

Path _helmPath(double cx, double cy, double r) => Path()
  ..moveTo(cx - r, cy)
  ..arcTo(Rect.fromCircle(center: Offset(cx, cy), radius: r), pi, pi, false)
  ..lineTo(cx + r, cy + 3)
  ..lineTo(cx - r, cy + 3)
  ..close();

void _arrowShape(Canvas c, Offset tail, double len) {
  final tip = tail + Offset(len, 0);
  c.drawLine(tail, tip, _line(3.8));
  c.drawLine(tail, tip, _line(1.8, const Color(0xFFD7CCC8)));
  _path(
    c,
    _poly([
      tip.dx - 1,
      tip.dy - 3.8,
      tip.dx + 6,
      tip.dy,
      tip.dx - 1,
      tip.dy + 3.8,
    ]),
    _fill(const Color(0xFFCFD8DC)),
    w: 1.2,
  );
  c.drawLine(
    tail,
    tail + const Offset(-3, -4),
    _line(1.8, const Color(0xFFE53935)),
  );
  c.drawLine(
    tail,
    tail + const Offset(-3, 4),
    _line(1.8, const Color(0xFFE53935)),
  );
}

// ------------------------------------------------------------- swordsman

void _swordsman(Canvas c, UnitPose p) {
  final step = p.moving ? sin(p.walk) : 0.0;
  c.save();
  c.translate(0, _bob(p));
  _chibiLegs(c, 66, step, p.moving, const Color(0xFF37474F));

  // red plume
  final sway = sin(p.walk * 2 + p.t * pi) * (p.moving ? 4.0 : 1.5);
  final plume = Path()
    ..moveTo(50, 14)
    ..cubicTo(38, 2 + sway, 24, 8 + sway, 18, 24 + sway)
    ..cubicTo(30, 20 + sway, 40, 26, 52, 22)
    ..close();
  _path(c, plume, _fill(const Color(0xFFE53935)), w: 2);

  _body(c, 36, 42, 64, 70, const Color(0xFF64B5F6), const Color(0xFF1565C0));
  c.drawLine(
    const Offset(36, 62),
    const Offset(64, 62),
    _line(3.5, const Color(0xFF5D4037)),
  );
  _head(c, 54, 32);
  _path(
    c,
    _helmPath(54, 30, 17.5),
    _grad(
      const Rect.fromLTRB(36, 12, 72, 33),
      const Color(0xFFECEFF1),
      const Color(0xFF78909C),
    ),
  );
  c.drawLine(const Offset(36.5, 31), const Offset(71.5, 31), _line(2, _gold));

  // round shield on the near arm
  final sy = 56 + (p.moving ? sin(p.walk * 2) * 1.5 : 0.0);
  _circle(
    c,
    40,
    sy,
    14,
    const Color(0xFFEF5350),
    const Color(0xFF8E0000),
    ow: 2.6,
  );
  c.drawCircle(Offset(40, sy), 9, _line(2, _gold));
  c.drawCircle(Offset(40, sy), 3.4, _fill(_gold));

  // sword arm
  final rest = -1.15 + (p.moving ? sin(p.walk * 2) * 0.1 : 0.0);
  final a = _slash(p.act, rest, -2.1, 0.95);
  const hand = Offset(70, 52);
  if (p.act > 0.38 && p.act < 0.68) {
    c.drawArc(
      Rect.fromCircle(center: hand, radius: 38),
      -2.1,
      a + 2.1,
      false,
      _line(5, const Color(0x99FFFFFF)),
    );
  }
  _arm(c, const Offset(62, 50), hand, const Color(0xFF1565C0));
  _blade(c, hand, a, 36);
  c.restore();
}

// ------------------------------------------------------------- spearman

void _spearman(Canvas c, UnitPose p) {
  final step = p.moving ? sin(p.walk) : 0.0;
  c.save();
  c.translate(0, _bob(p));
  _chibiLegs(c, 66, step, p.moving, const Color(0xFF4E342E));
  _body(c, 36, 42, 64, 70, const Color(0xFF4DB6AC), const Color(0xFF00695C));
  c.drawLine(
    const Offset(36, 62),
    const Offset(64, 62),
    _line(3.5, const Color(0xFF5D4037)),
  );
  // red scarf
  _rect(
    c,
    40,
    40,
    62,
    48,
    const Color(0xFFEF5350),
    const Color(0xFFB71C1C),
    rad: 3,
    ow: 1.8,
  );
  _head(c, 54, 32);
  // cone helmet with a tip
  _path(
    c,
    _poly([37, 30, 54, 5, 71, 30]),
    _grad(
      const Rect.fromLTRB(37, 5, 71, 30),
      const Color(0xFFECEFF1),
      const Color(0xFF78909C),
    ),
  );
  _rect(
    c,
    35,
    27,
    73,
    33,
    const Color(0xFFB0BEC5),
    const Color(0xFF546E7A),
    rad: 3,
    ow: 2,
  );
  c.drawCircle(const Offset(54, 5), 2.6, _fill(_gold));

  // spear: carried upright, lowered while walking, thrust when attacking
  var a = p.moving ? -1.1 : -1.3;
  var off = 0.0;
  if (p.act >= 0) {
    final u = p.act;
    if (u < 0.3) {
      final k = _ease(Curves.easeOut, u / 0.3);
      a = -1.3 + 1.0 * k;
      off = -8 * k;
    } else if (u < 0.5) {
      final k = _ease(Curves.easeIn, (u - 0.3) / 0.2);
      a = -0.3;
      off = -8 + 32 * k;
    } else {
      final k = _ease(Curves.easeInOut, (u - 0.5) / 0.5);
      a = -0.3 - 1.0 * k;
      off = 24 * (1 - k);
    }
  }
  final d = Offset(cos(a), sin(a));
  final n = Offset(-d.dy, d.dx);
  final h = const Offset(66, 54) + d * off;
  final butt = h - d * 30;
  final neck = h + d * 42;
  final tip = neck + d * 15;
  _arm(c, const Offset(62, 50), h, const Color(0xFF00695C));
  c.drawLine(butt, neck, _line(6.5));
  c.drawLine(butt, neck, _line(3.6, const Color(0xFF8D6E63)));
  final head = Path()
    ..moveTo(neck.dx + n.dx * 5, neck.dy + n.dy * 5)
    ..lineTo(tip.dx, tip.dy)
    ..lineTo(neck.dx - n.dx * 5, neck.dy - n.dy * 5)
    ..close();
  _path(
    c,
    head,
    _grad(
      Rect.fromPoints(neck, tip).inflate(5),
      const Color(0xFFFFFFFF),
      const Color(0xFF90A4AE),
    ),
    w: 1.8,
  );
  c.restore();
}

// --------------------------------------------------------------- archer

void _archer(Canvas c, UnitPose p) {
  final step = p.moving ? sin(p.walk) : 0.0;
  c.save();
  c.translate(0, _bob(p));

  // quiver on the back
  c.save();
  c.translate(34, 54);
  c.rotate(-0.35);
  for (var i = 0; i < 3; i++) {
    c.drawLine(
      Offset(-3.0 + i * 3, -16),
      Offset(-3.0 + i * 3, -25),
      _line(1.8, const Color(0xFFE53935)),
    );
  }
  _rect(
    c,
    -5,
    -16,
    5,
    14,
    const Color(0xFF8D6E63),
    const Color(0xFF4E342E),
    rad: 2,
    ow: 1.8,
  );
  c.restore();

  _chibiLegs(c, 66, step, p.moving, const Color(0xFF5D4037));
  _body(c, 36, 42, 64, 70, const Color(0xFF81C784), const Color(0xFF2E7D32));
  c.drawLine(
    const Offset(40, 44),
    const Offset(60, 68),
    _line(3.5, const Color(0xFF5D4037)),
  );
  _head(c, 54, 32);
  // green hood with a feather
  final hood = _helmPath(54, 30, 17.5)
    ..moveTo(38, 28)
    ..lineTo(26, 40)
    ..lineTo(40, 36)
    ..close();
  _path(
    c,
    hood,
    _grad(
      const Rect.fromLTRB(26, 12, 72, 40),
      const Color(0xFF66BB6A),
      const Color(0xFF1B5E20),
    ),
  );
  final feather = Path()
    ..moveTo(46, 15)
    ..quadraticBezierTo(34, 2, 24, 8)
    ..quadraticBezierTo(34, 14, 46, 19)
    ..close();
  _path(c, feather, _fill(const Color(0xFFFFFFFF)), w: 1.6);

  // bow (turns around the shoulder so it can point at any target)
  const bx = 74.0, by = 50.0;
  c.save();
  if (p.aim != null && p.act >= 0) {
    c.translate(62, 50);
    c.rotate(p.aim!);
    c.translate(-62, -50);
  }
  var pull = 0.0;
  var hasArrow = false;
  var fly = -1.0;
  final u = p.act;
  if (u >= 0) {
    if (u < 0.55) {
      pull = 16 * _ease(Curves.easeOut, u / 0.55);
      hasArrow = true;
    } else if (u < 0.65) {
      pull = 16;
      hasArrow = true;
    } else {
      fly = (u - 0.65) / 0.35;
      pull = sin(fly * 18) * 3 * (1 - fly); // string wobble after release
    }
  }
  final bow = Path()
    ..moveTo(bx - 2, by - 24)
    ..quadraticBezierTo(bx + 14, by, bx - 2, by + 24);
  c.drawPath(bow, _line(7));
  c.drawPath(bow, _line(4, const Color(0xFF8D6E63)));
  final nock = Offset(bx - 2 - pull, by);
  final string = _line(1.5, const Color(0xFFF5F5F5));
  c.drawLine(Offset(bx - 2, by - 24), nock, string);
  c.drawLine(nock, Offset(bx - 2, by + 24), string);
  _arm(
    c,
    const Offset(62, 50),
    const Offset(bx - 2, by + 1),
    const Color(0xFF2E7D32),
  );
  if (pull > 1) _arm(c, const Offset(56, 52), nock, const Color(0xFF2E7D32));
  if (hasArrow) _arrowShape(c, nock, 40);
  if (fly >= 0 && fly < 1 && p.aim == null) {
    _arrowShape(c, Offset(bx + 4 + fly * 90, by - fly * 6), 40);
  }
  c.restore(); // bow rotation
  c.restore();
}

// ---------------------------------------------------------------- rifleman

// A rifleman in a khaki coat with white cross belts and a red-banded cap.
// Carries the rifle at the ready; when he acts he aims, fires (muzzle flash,
// kick back, a puff of smoke) and lowers the gun again.
void _rifleman(Canvas c, UnitPose p) {
  final step = p.moving ? sin(p.walk) : 0.0;
  c.save();
  c.translate(0, _bob(p));

  // bed roll on the back
  _rect(
    c,
    28,
    46,
    40,
    64,
    const Color(0xFF8D6E63),
    const Color(0xFF4E342E),
    rad: 4,
    ow: 1.8,
  );

  _chibiLegs(c, 66, step, p.moving, const Color(0xFF455A64));
  _body(c, 36, 42, 64, 70, const Color(0xFFD7C28A), const Color(0xFF8D7B4A));
  // white cross belts and a belt buckle
  final belt = _line(3, const Color(0xFFF5F5F5));
  c.drawLine(const Offset(40, 44), const Offset(60, 68), belt);
  c.drawLine(const Offset(60, 44), const Offset(40, 68), belt);
  c.drawRect(
    const Rect.fromLTRB(46, 62, 54, 67),
    _fill(const Color(0xFFFFCA28)),
  );
  _head(c, 54, 32);

  // cap with a red band and a short peak
  final cap = _helmPath(54, 29, 16.5);
  _path(
    c,
    cap,
    _grad(
      const Rect.fromLTRB(36, 12, 72, 32),
      const Color(0xFF8D9E56),
      const Color(0xFF4E5B2A),
    ),
    w: 2.4,
  );
  _rect(
    c,
    37,
    25,
    71,
    30,
    const Color(0xFFEF5350),
    const Color(0xFFB71C1C),
    rad: 2,
    ow: 1.6,
  );
  _rect(
    c,
    60,
    28,
    80,
    32,
    const Color(0xFF5D4037),
    const Color(0xFF3E2723),
    rad: 2,
    ow: 1.6,
  );

  // ---- the rifle: rests pointing up, aims level, kicks when it fires
  final u = p.act;
  var aim = 0.0, kick = 0.0, flash = 0.0, smoke = -1.0;
  if (u >= 0) {
    if (u < 0.45) {
      aim = _ease(Curves.easeOut, u / 0.45);
    } else if (u < 0.75) {
      aim = 1;
    } else {
      aim = 1 - _ease(Curves.easeIn, (u - 0.75) / 0.25);
    }
    if (u >= 0.5 && u < 0.62) {
      final k = (u - 0.5) / 0.12;
      kick = 5 * (1 - k);
      flash = 1 - k;
    }
    if (u >= 0.5) smoke = ((u - 0.5) / 0.5).clamp(0.0, 1.0).toDouble();
  }
  final ang = -0.95 * (1 - aim) + (p.aim ?? 0.0) * aim;
  final px = 60.0 - kick, py = 52.0 + 2 * (1 - aim);
  Offset onGun(double lx, double ly) => Offset(
    px + lx * cos(ang) - ly * sin(ang),
    py + lx * sin(ang) + ly * cos(ang),
  );

  c.save();
  c.translate(px, py);
  c.rotate(ang);
  // stock
  final stock = Path()
    ..moveTo(-16, 3)
    ..lineTo(-4, -3)
    ..lineTo(8, -3)
    ..lineTo(8, 3)
    ..lineTo(-4, 5)
    ..close();
  _path(
    c,
    stock,
    _grad(
      const Rect.fromLTRB(-16, -3, 8, 5),
      const Color(0xFFA1887F),
      const Color(0xFF5D4037),
    ),
    w: 2,
  );
  // barrel
  c.drawLine(const Offset(6, -1), const Offset(44, -1), _line(6));
  c.drawLine(
    const Offset(6, -1),
    const Offset(44, -1),
    _line(3.4, const Color(0xFF78909C)),
  );
  c.drawLine(
    const Offset(10, -2.2),
    const Offset(42, -2.2),
    _line(1, const Color(0xFFCFD8DC)),
  );
  // front sight
  c.drawLine(const Offset(42, -2), const Offset(42, -5), _line(1.8));
  // muzzle flash
  if (flash > 0) {
    final r = 9 + 7 * flash;
    final star = Path();
    for (var i = 0; i < 12; i++) {
      final a = i * pi / 6;
      final rr = i.isEven ? r : r * 0.42;
      final pt = Offset(46 + cos(a) * rr, -1 + sin(a) * rr);
      if (i == 0) {
        star.moveTo(pt.dx, pt.dy);
      } else {
        star.lineTo(pt.dx, pt.dy);
      }
    }
    star.close();
    c.drawPath(star, _fill(const Color(0xFFFFB300)));
    c.drawCircle(const Offset(46, -1), r * 0.4, _fill(const Color(0xFFFFF59D)));
  }
  // smoke drifting away from the muzzle
  if (smoke >= 0 && smoke < 1) {
    for (var i = 0; i < 3; i++) {
      final k = (smoke * 1.2 - i * 0.12).clamp(0.0, 1.0).toDouble();
      if (k <= 0) continue;
      c.drawCircle(
        Offset(48 + k * (14 + i * 6), -3 - k * (8 + i * 3)),
        3 + k * 5,
        _fill(Color.fromRGBO(236, 239, 241, 0.7 * (1 - k))),
      );
    }
  }
  c.restore();

  // hands on the rifle
  _arm(c, const Offset(58, 50), onGun(-6, 1), const Color(0xFF8D7B4A));
  _arm(c, const Offset(62, 52), onGun(18, 0), const Color(0xFF8D7B4A));
  c.restore();
}

// ------------------------------------------------------------ elephant rider

// A war elephant with a red saddle blanket and a little rider holding a
// flag spear. Walks, and raises its trunk to trumpet when it acts.
void _elephant(Canvas c, UnitPose p) {
  final ph = p.walk;
  final moving = p.moving;
  final lift = p.act >= 0 ? sin(p.act * pi) : 0.0;
  final bob = moving ? -sin(ph * 2).abs() * 1.6 : sin(p.t * pi) * 0.7;
  const skinTop = Color(0xFFCFD8DC), skinBot = Color(0xFF78909C);
  const farTop = Color(0xFFB0BEC5), farBot = Color(0xFF607D8B);
  const trunkCol = Color(0xFF90A4AE);

  c.save();
  c.translate(0, bob);

  void leg(double x, double off, bool far) {
    final dx = moving ? sin(ph + off) * 6 * 0.3 : 0.0;
    final lf = moving ? max(0.0, cos(ph + off)) * 6 : 0.0;
    final top = far ? farTop : skinTop, bot = far ? farBot : skinBot;
    final r = Rect.fromLTRB(x - 7, 68, x + 7, 91 - lf);
    _path(
      c,
      _poly([x - 6, 68, x - 6 + dx, 86 - lf, x + 6 + dx, 86 - lf, x + 6, 68]),
      _grad(r, top, bot),
      w: 2.6,
    );
    _path(
      c,
      _poly([
        x - 6 + dx,
        86 - lf,
        x + 6 + dx,
        86 - lf,
        x + 7 + dx,
        91 - lf,
        x - 7 + dx,
        91 - lf,
      ]),
      _grad(r, top, bot),
      w: 2.6,
    );
    final nail = _line(2.2, const Color(0xFFFFF3C4));
    c.drawLine(Offset(x - 3 + dx, 91 - lf), Offset(x - 3 + dx, 89 - lf), nail);
    c.drawLine(Offset(x + 3 + dx, 91 - lf), Offset(x + 3 + dx, 89 - lf), nail);
  }

  // far legs, tail, body, near legs
  leg(32, pi, true);
  leg(62, 0, true);
  final tail = Path()
    ..moveTo(16, 54)
    ..quadraticBezierTo(8, 60, 10, 72);
  c.drawPath(tail, _line(4));
  final tuft = _line(2);
  c.drawLine(const Offset(10, 72), const Offset(7, 78), tuft);
  c.drawLine(const Offset(10, 72), const Offset(11, 79), tuft);
  c.drawLine(const Offset(10, 72), const Offset(15, 77), tuft);
  _rect(c, 14, 40, 78, 78, skinTop, skinBot, rad: 19, ow: 2.6);
  leg(22, 0, false);
  leg(52, pi, false);

  // saddle blanket
  final blanket = Path()
    ..moveTo(28, 41)
    ..quadraticBezierTo(46, 34, 64, 41)
    ..lineTo(66, 58)
    ..quadraticBezierTo(46, 64, 26, 58)
    ..close();
  _path(
    c,
    blanket,
    _grad(
      const Rect.fromLTRB(26, 34, 66, 64),
      const Color(0xFFEF5350),
      const Color(0xFFB71C1C),
    ),
    w: 2.6,
  );
  c.drawPath(
    Path()
      ..moveTo(27, 56)
      ..quadraticBezierTo(46, 62, 65, 56),
    _line(2.4, const Color(0xFFFFCA28)),
  );
  for (final x in [34.0, 46.0, 58.0]) {
    _circle(
      c,
      x,
      50,
      2.2,
      const Color(0xFFFFE082),
      const Color(0xFFFFA000),
      ow: 1.2,
    );
  }

  // head, ear
  _circle(c, 76, 50, 16, skinTop, skinBot, ow: 2.6);
  final ear = Rect.fromCenter(
    center: const Offset(66, 50),
    width: 22,
    height: 30,
  );
  c.drawOval(ear, _grad(ear, farTop, farBot));
  c.drawOval(ear, _line(2.6));
  c.drawOval(
    Rect.fromCenter(center: const Offset(66, 51), width: 12, height: 20),
    _fill(const Color(0xCCF8BBD0)),
  );

  // trunk (rises when it trumpets)
  final tip = Offset(93 + lift * 8, 84 - lift * 44);
  final trunk = Path()
    ..moveTo(84, 56)
    ..cubicTo(95, 58, 97 + lift * 3, 72 - lift * 26, tip.dx, tip.dy)
    ..quadraticBezierTo(tip.dx - 6, tip.dy + 4, tip.dx - 7, tip.dy - 4);
  c.drawPath(trunk, _line(13));
  c.drawPath(trunk, _line(9.4, trunkCol));
  // tusk
  _path(
    c,
    Path()
      ..moveTo(80, 62)
      ..quadraticBezierTo(93, 72, 100, 60)
      ..quadraticBezierTo(93, 69, 82, 58)
      ..close(),
    _grad(
      const Rect.fromLTRB(80, 58, 100, 70),
      const Color(0xFFFFF3C4),
      const Color(0xFFFFD54F),
    ),
    w: 2,
  );
  // eye
  c.drawCircle(const Offset(82, 47), 3, _fill(const Color(0xFFFFFFFF)));
  c.drawCircle(const Offset(83, 47.5), 1.7, _fill(_ink));
  c.drawCircle(const Offset(83.6, 46.6), 0.7, _fill(const Color(0xFFFFFFFF)));

  // rider
  c.save();
  c.translate(0, -2 * lift);
  c.drawLine(const Offset(52, 36), const Offset(74, 12), _line(3.2));
  _path(
    c,
    _poly([74, 12, 71, 4, 80, 10]),
    _fill(const Color(0xFFECEFF1)),
    w: 2,
  );
  _path(
    c,
    _poly([68, 8, 78, 10, 75, 15, 78, 20, 68, 18]),
    _fill(const Color(0xFFFFCA28)),
    w: 1.8,
  );
  _rect(
    c,
    38,
    26,
    54,
    43,
    const Color(0xFF42A5F5),
    const Color(0xFF1565C0),
    rad: 5,
    ow: 2.6,
  );
  _rect(
    c,
    38,
    35,
    54,
    38.5,
    const Color(0xFFFFCA28),
    const Color(0xFFFFB300),
    rad: 0,
    ow: 1.4,
  );
  c.drawLine(const Offset(50, 32), const Offset(56, 34), _line(7));
  c.drawLine(
    const Offset(50, 32),
    const Offset(56, 34),
    _line(4.5, const Color(0xFFFFCCBC)),
  );
  _circle(
    c,
    46,
    20,
    9,
    const Color(0xFFFFCCBC),
    const Color(0xFFFFAB91),
    ow: 2.6,
  );
  final turban = Path()
    ..moveTo(36, 19)
    ..quadraticBezierTo(46, 6, 56, 19)
    ..quadraticBezierTo(46, 14, 36, 19)
    ..close();
  _path(
    c,
    turban,
    _grad(
      const Rect.fromLTRB(36, 6, 56, 19),
      const Color(0xFFEF5350),
      const Color(0xFFB71C1C),
    ),
    w: 2.6,
  );
  c.drawPath(
    Path()
      ..moveTo(36, 19)
      ..quadraticBezierTo(46, 15, 56, 19),
    _line(2.4, const Color(0xFFFFCA28)),
  );
  _circle(
    c,
    46,
    9,
    2.6,
    const Color(0xFFFFE082),
    const Color(0xFFFFA000),
    ow: 1.4,
  );
  c.drawCircle(const Offset(50, 21), 1.4, _fill(_ink));
  c.drawCircle(const Offset(43, 21), 1.4, _fill(_ink));
  c.restore();

  c.restore();
}

// ------------------------------------------------------------------ dragon

// A cute green dragon: hovers, flaps its bat wings and breathes fire
// (act 0..1, fire between 0.2 and 0.9). Faces right.
void _dragon(Canvas c, UnitPose p) {
  final phase = p.moving ? p.walk * 1.6 : p.t * pi * 1.7;
  final f = sin(phase); // wing beat -1..1
  final hover = p.moving ? -3.0 + f * 2.5 : sin(p.t * pi * 0.9) * 2.5 - 3;
  final u = p.act;
  final fire = (u >= 0.2 && u < 0.9) ? sin((u - 0.2) / 0.7 * pi) : 0.0;
  const green = Color(0xFF43A047);

  void oval(
    double cx,
    double cy,
    double rx,
    double ry,
    Color top,
    Color bot, {
    double ow = 2.6,
  }) {
    final r = Rect.fromCenter(
      center: Offset(cx, cy),
      width: rx * 2,
      height: ry * 2,
    );
    c.drawOval(r, _grad(r, top, bot));
    if (ow > 0) c.drawOval(r, _line(ow));
  }

  // bat wing, drawn around its shoulder and rotated to flap
  void wing(double sx, double sy, double deg, Color top, Color bot) {
    c.save();
    c.translate(sx, sy);
    c.rotate(deg * pi / 180);
    final w = Path()
      ..moveTo(0, 0)
      ..lineTo(-28, -42)
      ..quadraticBezierTo(-36, -30, -48, -26)
      ..quadraticBezierTo(-38, -16, -42, -6)
      ..quadraticBezierTo(-34, -6, -24, 4)
      ..quadraticBezierTo(-12, 2, 0, 6)
      ..close();
    _path(c, w, _grad(const Rect.fromLTRB(-48, -42, 0, 6), top, bot), w: 2.6);
    final bones = _line(1.5, const Color(0x8C3E2723));
    c.drawLine(const Offset(-14, -22), const Offset(-48, -26), bones);
    c.drawLine(const Offset(-14, -22), const Offset(-42, -6), bones);
    c.drawLine(const Offset(-14, -22), const Offset(-24, 4), bones);
    c.drawPath(
      Path()
        ..moveTo(0, 0)
        ..lineTo(-14, -22)
        ..lineTo(-28, -42),
      _line(2.6),
    );
    c.restore();
  }

  c.save();
  c.translate(0, hover);

  // far wing (behind the body)
  wing(46, 50, -14 - f * 26, const Color(0xFFFF8A65), const Color(0xFFBF360C));

  // tail with a spade tip
  final sw = f * 3;
  final tail = Path()
    ..moveTo(30, 66)
    ..cubicTo(14, 72, 6, 62, 8, 54 + sw);
  c.drawPath(tail, _line(12));
  c.drawPath(tail, _line(8.5, green));
  _path(
    c,
    _poly([8, 52 + sw, 2, 44 + sw, 10, 46 + sw, 16, 40 + sw, 14, 52 + sw]),
    _fill(const Color(0xFFFF7043)),
    w: 2,
  );

  // feet
  for (final x in [36.0, 54.0]) {
    oval(x, 82, 8, 5, const Color(0xFFFFF9C4), const Color(0xFFFFD54F));
    final claw = _line(1.6);
    c.drawLine(Offset(x - 3, 84), Offset(x - 3, 87), claw);
    c.drawLine(Offset(x + 1, 85), Offset(x + 1, 88), claw);
    c.drawLine(Offset(x + 5, 84), Offset(x + 5, 87), claw);
  }

  // body + belly
  oval(46, 62, 24, 20, const Color(0xFF9CCC65), green);
  oval(50, 68, 15, 12, const Color(0xFFFFF9C4), const Color(0xFFFFD54F), ow: 0);
  final rib = _line(1.2, const Color(0x593E2723));
  for (var i = 0; i < 3; i++) {
    c.drawPath(
      Path()
        ..moveTo(41.0 + i * 8, 60)
        ..quadraticBezierTo(43.0 + i * 8, 68, 41.0 + i * 8, 76),
      rib,
    );
  }
  // back spikes
  for (final s in const [
    [30.0, 50.0],
    [38.0, 44.0],
    [47.0, 42.0],
  ]) {
    _path(
      c,
      _poly([s[0] - 4, s[1] + 3, s[0], s[1] - 8, s[0] + 4, s[1] + 2]),
      _fill(const Color(0xFFFF7043)),
      w: 2,
    );
  }
  // little arm
  final arm = Path()
    ..moveTo(56, 66)
    ..quadraticBezierTo(62, 72, 68, 69);
  c.drawPath(arm, _line(9));
  c.drawPath(arm, _line(5.5, const Color(0xFF7CB342)));

  // horns, head, snout
  _path(
    c,
    _poly([66, 28, 61, 14, 72, 22]),
    _fill(const Color(0xFFFFF3C4)),
    w: 2.2,
  );
  _path(
    c,
    _poly([76, 23, 76, 9, 85, 22]),
    _fill(const Color(0xFFFFF3C4)),
    w: 2.2,
  );
  oval(72, 42, 19, 19, const Color(0xFFAED581), const Color(0xFF558B2F));
  oval(88, 48, 13, 10, const Color(0xFFAED581), const Color(0xFF558B2F));
  final mo = fire > 0 ? 4.0 : 0.0;
  c.drawPath(
    Path()
      ..moveTo(80, 55 + mo)
      ..quadraticBezierTo(90, 58 + mo, 99, 52 + mo),
    _line(2.2),
  );
  c.drawCircle(const Offset(95, 44), 1.8, _fill(_ink));
  // eye
  oval(78, 38, 6, 7, const Color(0xFFFFFFFF), const Color(0xFFFFFFFF), ow: 1.8);
  oval(
    80,
    39,
    3.6,
    4.6,
    const Color(0xFFD50000),
    const Color(0xFFD50000),
    ow: 0,
  );
  oval(80, 39, 1.6, 3.4, _ink, _ink, ow: 0);
  c.drawCircle(const Offset(81.5, 36.5), 1.4, _fill(const Color(0xFFFFFFFF)));
  // blush
  oval(70, 50, 4, 2.6, const Color(0xB3FF8A80), const Color(0xB3FF8A80), ow: 0);

  // fire breath
  if (fire > 0) {
    for (var i = 0; i < 6; i++) {
      final x = 100 + i * 7.0 * fire;
      final r = (3 + i * 2.2) * (0.4 + 0.6 * fire);
      final a = (1 - i / 7) * fire;
      c.drawCircle(
        Offset(x, 51 + i * 0.5),
        r,
        _fill(Color.fromRGBO(255, 112, 67, a * 0.85)),
      );
      c.drawCircle(
        Offset(x - 1, 51 + i * 0.5),
        r * 0.55,
        _fill(Color.fromRGBO(255, 235, 59, a)),
      );
    }
  }

  // near wing (in front of the body)
  wing(52, 52, -22 + f * 26, const Color(0xFFFFAB91), const Color(0xFFE64A19));

  c.restore();
}

// ---------------------------------------------------------- artilleryman

void _artillery(Canvas c, UnitPose p) {
  final step = p.moving ? sin(p.walk) : 0.0;
  final u = p.act;
  var recoil = 0.0;
  if (u >= 0.3 && u < 0.6) recoil = (1 - (u - 0.3) / 0.3) * 9;

  c.save();
  c.translate(0, _bob(p) * 0.6);

  // the gunner (stands behind the gun)
  c.save();
  c.translate(-22, 0);
  _chibiLegs(c, 66, step, p.moving, const Color(0xFF263238));
  _body(c, 36, 42, 64, 70, const Color(0xFF5C6BC0), const Color(0xFF1A237E));
  c.drawLine(
    const Offset(40, 44),
    const Offset(60, 68),
    _line(3, const Color(0xFFECEFF1)),
  );
  c.drawLine(
    const Offset(60, 44),
    const Offset(40, 68),
    _line(3, const Color(0xFFECEFF1)),
  );
  _head(c, 54, 32);
  // tall shako hat with a white pom-pom
  _rect(
    c,
    40,
    8,
    68,
    25,
    const Color(0xFF455A64),
    const Color(0xFF212121),
    rad: 3,
    ow: 2.2,
  );
  _rect(
    c,
    38,
    23,
    72,
    28,
    const Color(0xFF212121),
    const Color(0xFF000000),
    rad: 2,
    ow: 1.6,
  );
  c.drawCircle(const Offset(54, 16), 3.6, _fill(_gold));
  c.drawCircle(const Offset(54, 6), 3.4, _fill(const Color(0xFFFFFFFF)));
  c.drawCircle(const Offset(54, 6), 3.4, _line(1.2));
  c.restore();

  // the gun
  final wheelAng = p.moving ? p.walk * 0.7 : 0.0;
  _rect(
    c,
    44,
    60,
    84,
    74,
    const Color(0xFF8D6E63),
    const Color(0xFF4E342E),
    rad: 3,
    ow: 2,
  );
  c.save();
  final gunAng = -0.12 + (p.aim != null && u >= 0 ? p.aim! : 0.0);
  c.translate(52 - recoil * cos(gunAng), 58 - recoil * sin(gunAng));
  c.rotate(gunAng);
  _rect(
    c,
    0,
    -8,
    44,
    8,
    const Color(0xFF78909C),
    const Color(0xFF263238),
    rad: 4,
    ow: 2.2,
  );
  _rect(
    c,
    9,
    -9,
    13,
    9,
    const Color(0xFFFFE082),
    const Color(0xFFFFA000),
    rad: 1,
    ow: 1.4,
  );
  _rect(
    c,
    31,
    -9,
    35,
    9,
    const Color(0xFFFFE082),
    const Color(0xFFFFA000),
    rad: 1,
    ow: 1.4,
  );
  _rect(
    c,
    42,
    -10,
    49,
    10,
    const Color(0xFF546E7A),
    const Color(0xFF263238),
    rad: 2,
    ow: 1.8,
  );
  _circle(
    c,
    -1,
    0,
    8,
    const Color(0xFF78909C),
    const Color(0xFF263238),
    ow: 2.2,
  );
  c.restore();
  c.save();
  c.translate(64, 80);
  c.rotate(wheelAng);
  _circle(
    c,
    0,
    0,
    13,
    const Color(0xFFBCAAA4),
    const Color(0xFF6D4C41),
    ow: 2.6,
  );
  for (var i = 0; i < 6; i++) {
    final a = i * pi / 3;
    c.drawLine(
      Offset.zero,
      Offset(cos(a) * 11, sin(a) * 11),
      _line(2, const Color(0xFF3E2723)),
    );
  }
  c.drawCircle(Offset.zero, 3.4, _fill(_gold));
  c.drawCircle(Offset.zero, 3.4, _line(1.2));
  c.restore();

  // the gunner's arm with a glowing match
  final touch = u >= 0 && u < 0.35;
  final hand = touch ? const Offset(52, 56) : const Offset(46, 58);
  _arm(c, const Offset(40, 50), hand, const Color(0xFF1A237E));
  final tipPos = touch ? const Offset(56, 50) : const Offset(52, 38);
  c.drawLine(hand, tipPos, _line(3.4, const Color(0xFF6D4C41)));
  final glow = 0.6 + 0.4 * sin(p.t * 14);
  c.drawCircle(tipPos, 3.4 + glow, _fill(const Color(0xFFFF9800)));
  c.drawCircle(tipPos, 1.8, _fill(const Color(0xFFFFEB3B)));

  // BOOM: flash, smoke and a flying cannon ball (all along the barrel)
  c.save();
  if (p.aim != null && u >= 0) {
    c.translate(52, 58);
    c.rotate(gunAng + 0.12);
    c.translate(-52, -58);
  }
  const muzzle = Offset(97, 52);
  if (u >= 0.3 && u < 0.45) {
    final k = (u - 0.3) / 0.15;
    c.drawCircle(
      muzzle,
      8 + k * 12,
      _fill(Color.fromRGBO(255, 152, 0, 0.8 * (1 - k))),
    );
    c.drawCircle(
      muzzle,
      5 + k * 7,
      _fill(Color.fromRGBO(255, 235, 59, 0.9 * (1 - k))),
    );
  }
  if (u >= 0.3) {
    final k = (u - 0.3) / 0.7;
    for (var i = 0; i < 4; i++) {
      c.drawCircle(
        Offset(
          muzzle.dx + k * (14 + i * 9),
          muzzle.dy - k * (8 + i * 5) + i * 2,
        ),
        4 + k * 9,
        _fill(Color.fromRGBO(236, 239, 241, 0.75 * (1 - k))),
      );
    }
    if (u < 0.95 && p.aim == null) {
      final b = Offset(
        muzzle.dx + k * 130,
        muzzle.dy - sin(k * pi) * 6 + k * k * 8,
      );
      c.drawCircle(b, 5.5, _fill(const Color(0xFF263238)));
      c.drawCircle(
        b - const Offset(1.5, 1.5),
        1.8,
        _fill(const Color(0xAAFFFFFF)),
      );
    }
  }
  c.restore(); // muzzle rotation
  c.restore();
}

// -------------------------------------------------------------- cavalry

void _cavalry(Canvas c, UnitPose p) {
  final ph = p.walk;
  final moving = p.moving;
  final bob = moving ? -sin(ph).abs() * 3.5 : sin(p.t * pi) * 0.8;
  final rear = p.act >= 0 ? -0.5 * sin(p.act * pi) : 0.0;
  const coat = Color(0xFFA1704A);
  const coatDk = Color(0xFF5D4037);
  final rearing = p.act >= 0;

  c.save();
  c.translate(0, bob);
  c.translate(26, 90);
  c.rotate(rear);
  c.translate(-26, -90);

  // tail
  final sw = sin(ph * 0.5 + p.t * pi) * (moving ? 7.0 : 3.0);
  final tail = Path()
    ..moveTo(22, 50)
    ..cubicTo(8, 46 + sw, 2, 62 + sw, 9, 76 + sw);
  c.drawPath(tail, _line(9));
  c.drawPath(tail, _line(6, const Color(0xFF3E2723)));

  void leg(double x, double off, bool front, Color col) {
    var dx = 0.0;
    var lift = 0.0;
    if (moving) {
      dx = sin(ph + off) * 13;
      lift = max(0.0, cos(ph + off)) * 10;
    } else if (front && off > 0.5) {
      lift = max(0.0, sin(p.t * pi)) * 6; // pawing the ground
    }
    var foot = Offset(x + dx, 90 - lift);
    if (rearing && front) foot = Offset(x + 12, 64 + off * 4);
    final knee = Offset(
      (x + foot.dx) / 2 + (front ? 4 : -4),
      (66 + foot.dy) / 2 + 3,
    );
    final hip = Offset(x, 64);
    c.drawLine(hip, knee, _line(9.5));
    c.drawLine(knee, foot, _line(8));
    c.drawLine(hip, knee, _line(6.5, col));
    c.drawLine(knee, foot, _line(5, col));
    c.drawCircle(foot, 4.2, _fill(const Color(0xFF212121)));
  }

  // far legs (darker), body, near legs
  leg(34, 0.4, false, coatDk);
  leg(70, 0.9, true, coatDk);
  final bodyR = Rect.fromLTRB(16, 40, 80, 74);
  c.drawOval(bodyR, _grad(bodyR, coat, coatDk));
  c.drawOval(bodyR, _line(2.8));
  leg(26, 0, false, coat);
  leg(64, 2.6, true, coat);

  // neck + head
  final neck = Path()
    ..moveTo(62, 56)
    ..cubicTo(66, 44, 70, 32, 74, 24)
    ..lineTo(80, 20)
    ..cubicTo(90, 24, 96, 34, 97, 42)
    ..lineTo(92, 46)
    ..cubicTo(86, 40, 80, 40, 78, 44)
    ..cubicTo(76, 52, 74, 60, 72, 64)
    ..close();
  _path(c, neck, _grad(const Rect.fromLTRB(60, 18, 98, 66), coat, coatDk));
  _path(c, _poly([75, 22, 77, 8, 83, 19]), _fill(coatDk), w: 1.8);
  c.drawCircle(const Offset(87, 29), 2.4, _fill(_ink));
  c.drawCircle(const Offset(95, 41), 1.4, _fill(_ink));
  for (var i = 0; i < 5; i++) {
    final pos = Offset(63.0 + i * 3.2, 55.0 - i * 7.5);
    final wob = sin(ph * 2 + i) * (moving ? 2.0 : 0.6);
    c.drawLine(
      pos,
      pos + Offset(-7, 3 + wob),
      _line(5, const Color(0xFF3E2723)),
    );
  }

  // saddle blanket
  _rect(
    c,
    36,
    40,
    58,
    54,
    const Color(0xFFEF5350),
    const Color(0xFFB71C1C),
    rad: 3,
    ow: 2,
  );
  c.drawLine(const Offset(38, 51), const Offset(56, 51), _line(2, _gold));

  // rider: plume, torso, head, helmet
  final psw = sin(ph * 2 + p.t * pi) * (moving ? 5.0 : 1.5);
  final plume = Path()
    ..moveTo(50, 2)
    ..cubicTo(40, -8 + psw, 26, -4 + psw, 20, 8 + psw)
    ..cubicTo(32, 6 + psw, 42, 12, 52, 10)
    ..close();
  _path(c, plume, _fill(const Color(0xFFE53935)), w: 2);
  _rect(
    c,
    52,
    46,
    60,
    60,
    const Color(0xFF455A64),
    const Color(0xFF263238),
    rad: 3,
    ow: 1.8,
  );
  _body(c, 42, 20, 62, 48, const Color(0xFFCFD8DC), const Color(0xFF546E7A));
  _rect(
    c,
    46,
    28,
    58,
    46,
    const Color(0xFF42A5F5),
    const Color(0xFF1565C0),
    rad: 3,
    ow: 1.6,
  );
  _head(c, 54, 12, r: 10.5);
  _path(
    c,
    _helmPath(54, 11, 12.5),
    _grad(
      const Rect.fromLTRB(41, -2, 67, 14),
      const Color(0xFFECEFF1),
      const Color(0xFF78909C),
    ),
  );

  // lance: lowered while galloping, upright at rest, raised when rearing
  final la = rearing ? -0.75 : (moving ? -0.18 : -1.25);
  final ld = Offset(cos(la), sin(la));
  final ln = Offset(-ld.dy, ld.dx);
  const lh = Offset(62, 40);
  final lbutt = lh - ld * 18;
  final lneck = lh + ld * 52;
  final ltip = lneck + ld * 14;
  _arm(c, const Offset(58, 32), lh, const Color(0xFF546E7A));
  c.drawLine(lbutt, lneck, _line(6));
  c.drawLine(lbutt, lneck, _line(3.4, const Color(0xFF8D6E63)));
  _path(
    c,
    Path()
      ..moveTo(lneck.dx + ln.dx * 4.5, lneck.dy + ln.dy * 4.5)
      ..lineTo(ltip.dx, ltip.dy)
      ..lineTo(lneck.dx - ln.dx * 4.5, lneck.dy - ln.dy * 4.5)
      ..close(),
    _fill(const Color(0xFFCFD8DC)),
    w: 1.6,
  );
  // small waving pennant under the lance head
  final base = lneck - ld * 4;
  final wav = sin(ph * 1.5 + p.t * 2 * pi) * 3;
  _path(
    c,
    Path()
      ..moveTo(base.dx, base.dy)
      ..lineTo(base.dx - ld.dx * 14 + wav, base.dy - ld.dy * 14 + 4)
      ..lineTo(base.dx - ld.dx * 2 + ln.dx * 7, base.dy - ld.dy * 2 + ln.dy * 7)
      ..close(),
    _fill(const Color(0xFFE53935)),
    w: 1.4,
  );
  c.restore();
}

// ------------------------------------------------------ king (on the map)

void _mapKing(Canvas c, UnitPose p) {
  final step = p.moving ? sin(p.walk) : 0.0;
  c.save();
  c.translate(0, _bob(p));
  // lean into the blow when fighting
  if (p.fight && p.act >= 0) {
    c.translate(sin(p.act.clamp(0.0, 1.0) * pi) * 5, 0);
  }
  final sw = sin(p.walk * 1.2 + p.t * pi) * (p.moving ? 6.0 : 2.0);

  // flowing red cape
  final cape = Path()
    ..moveTo(44, 42)
    ..lineTo(58, 42)
    ..cubicTo(52, 60, 46 + sw, 78, 28 + sw, 88)
    ..cubicTo(26, 78, 32, 56, 44, 42)
    ..close();
  _path(
    c,
    cape,
    _grad(
      const Rect.fromLTRB(26, 42, 58, 88),
      const Color(0xFFEF5350),
      const Color(0xFF8E0000),
    ),
  );

  _chibiLegs(c, 70, step, p.moving, const Color(0xFFF5F5F5));
  // royal robe with gold hem
  _body(c, 34, 42, 66, 78, const Color(0xFF9575CD), const Color(0xFF4527A0));
  _rect(
    c,
    34,
    72,
    66,
    80,
    const Color(0xFFFFE082),
    const Color(0xFFFFA000),
    rad: 3,
    ow: 1.8,
  );
  // ermine collar
  const collar = Rect.fromLTRB(36, 38, 68, 52);
  c.drawOval(collar, _fill(const Color(0xFFFFFFFF)));
  c.drawOval(collar, _line(2));
  for (var i = 0; i < 4; i++) {
    c.drawCircle(Offset(42.0 + i * 7, 46), 1.4, _fill(_ink));
  }
  _head(c, 54, 31);
  // white beard
  final beard = Path()
    ..moveTo(44, 36)
    ..cubicTo(46, 56, 64, 56, 66, 36)
    ..cubicTo(60, 42, 50, 42, 44, 36)
    ..close();
  _path(
    c,
    beard,
    _grad(
      const Rect.fromLTRB(44, 36, 66, 54),
      const Color(0xFFFFFFFF),
      const Color(0xFFCFD8DC),
    ),
    w: 2,
  );
  // crown
  _path(
    c,
    _poly([40, 20, 38, 4, 46, 12, 54, 1, 62, 12, 70, 4, 68, 20]),
    _grad(
      const Rect.fromLTRB(38, 1, 70, 20),
      const Color(0xFFFFF176),
      const Color(0xFFFFA000),
    ),
    w: 2,
  );
  c.drawCircle(const Offset(54, 15), 2.6, _fill(const Color(0xFFE53935)));
  c.drawCircle(const Offset(46, 15), 2, _fill(const Color(0xFF42A5F5)));
  c.drawCircle(const Offset(62, 15), 2, _fill(const Color(0xFF66BB6A)));

  // Titan Warhammer. Both royals use _royalSwing, so the King and the Queen
  // raise, strike and recover at exactly the same moments.
  final swing = _royalSwing(p);
  const hand = Offset(70, 56);
  _arm(c, const Offset(62, 50), hand, const Color(0xFF4527A0));
  _titanHammer(c, hand, swing, p);
  c.restore();
}

// The Queen (same moves and timing as the King, but she wields the glaive).
void _mapQueen(Canvas c, UnitPose p) {
  final step = p.moving ? sin(p.walk) : 0.0;
  c.save();
  c.translate(0, _bob(p));
  // lean into the blow when fighting
  if (p.fight && p.act >= 0) {
    c.translate(sin(p.act.clamp(0.0, 1.0) * pi) * 5, 0);
  }
  final sw = sin(p.walk * 1.2 + p.t * pi) * (p.moving ? 6.0 : 2.0);

  // flowing red cape
  final cape = Path()
    ..moveTo(44, 42)
    ..lineTo(58, 42)
    ..cubicTo(52, 60, 46 + sw, 78, 28 + sw, 88)
    ..cubicTo(26, 78, 32, 56, 44, 42)
    ..close();
  _path(
    c,
    cape,
    _grad(
      const Rect.fromLTRB(26, 42, 58, 88),
      const Color(0xFFF06292),
      const Color(0xFF880E4F),
    ),
  );

  _chibiLegs(c, 70, step, p.moving, const Color(0xFFF5F5F5));
  // royal robe with gold hem
  _body(c, 34, 42, 66, 78, const Color(0xFFF48FB1), const Color(0xFFAD1457));
  _rect(
    c,
    34,
    72,
    66,
    80,
    const Color(0xFFFFE082),
    const Color(0xFFFFA000),
    rad: 3,
    ow: 1.8,
  );
  // ermine collar
  const collar = Rect.fromLTRB(36, 38, 68, 52);
  c.drawOval(collar, _fill(const Color(0xFFFFFFFF)));
  c.drawOval(collar, _line(2));
  for (var i = 0; i < 4; i++) {
    c.drawCircle(Offset(42.0 + i * 7, 46), 1.4, _fill(_ink));
  }
  // long hair
  final hair = Path()
    ..moveTo(42, 30)
    ..cubicTo(36, 52 + sw * 0.3, 40, 62, 46, 62)
    ..lineTo(50, 40)
    ..lineTo(58, 40)
    ..lineTo(62, 62)
    ..cubicTo(68, 62, 72, 52 + sw * 0.3, 66, 30)
    ..close();
  _path(
    c,
    hair,
    _grad(
      const Rect.fromLTRB(36, 30, 72, 62),
      const Color(0xFF8D6E63),
      const Color(0xFF4E342E),
    ),
    w: 2,
  );
  _head(c, 54, 31);
  // fringe
  c.drawArc(
    const Rect.fromLTRB(44, 21, 64, 35),
    pi,
    pi,
    false,
    _line(4, const Color(0xFF6D4C41)),
  );
  // crown
  _path(
    c,
    _poly([40, 20, 38, 4, 46, 12, 54, 1, 62, 12, 70, 4, 68, 20]),
    _grad(
      const Rect.fromLTRB(38, 1, 70, 20),
      const Color(0xFFFFF176),
      const Color(0xFFFFA000),
    ),
    w: 2,
  );
  c.drawCircle(const Offset(54, 15), 2.6, _fill(const Color(0xFFE91E63)));
  c.drawCircle(const Offset(46, 15), 2, _fill(const Color(0xFF42A5F5)));
  c.drawCircle(const Offset(62, 15), 2, _fill(const Color(0xFF66BB6A)));

  // Starlight Glaive: the same swing timing as the King's hammer.
  final swing = _royalSwing(p);
  const hand = Offset(70, 56);
  _arm(c, const Offset(62, 50), hand, const Color(0xFFAD1457));
  _starGlaive(c, hand, swing, p);
  c.restore();
}

// ------------------------------------------------------- royal weapons
//
// The King carries the Titan Warhammer, the Queen the Starlight Glaive. Both
// swing with the SAME timeline (_royalSwing): wind-up (0-30%), strike (30-55%,
// the blow lands at 55%, see strikeAt in battle_sim.dart), recover. The fight
// code also lets them start a swing only on a shared beat (royalCycle), so the
// two always strike at the same moment.

class _Swing {
  const _Swing(this.a, this.strike, this.impact);
  final double a; // angle of the weapon (radians, sprite space)
  final double strike; // 0..1 while the weapon comes down
  final double impact; // 0..1 just after the blow landed (shockwave)
}

_Swing _royalSwing(UnitPose p) {
  // village: held up, raised and waved when the royal gives an order
  var a = p.moving ? -1.2 : -1.4;
  if (p.act >= 0) a = -1.4 + sin(p.act * pi * 4) * 0.4 - 0.2 * sin(p.act * pi);
  var strike = 0.0, impact = 0.0;
  if (p.fight && p.act >= 0) {
    // real fight: wind up, smash down, come back
    final u = p.act.clamp(0.0, 1.0).toDouble();
    if (u < 0.3) {
      a = -1.4 + (-2.4 + 1.4) * (u / 0.3);
    } else if (u < 0.55) {
      final k = (u - 0.3) / 0.25;
      strike = k;
      a = -2.4 + (0.7 + 2.4) * Curves.easeIn.transform(k);
    } else {
      a = 0.7 + (-1.4 - 0.7) * ((u - 0.55) / 0.45);
      if (u < 0.85) impact = (u - 0.55) / 0.30;
    }
  }
  return _Swing(a, strike, impact);
}

Paint _glow(Color c, double alpha, double blur) => Paint()
  ..color = c.withAlpha((alpha.clamp(0.0, 1.0) * 255).round())
  ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);

/// The King's Titan Warhammer: a huge steel head with golden caps, a front
/// spike and a burning ruby. It glows brighter as it comes down and sends a
/// shockwave across the ground when it lands.
void _titanHammer(Canvas c, Offset hand, _Swing s, UnitPose p) {
  final heat = 0.3 + 0.12 * sin(p.t * pi * 2) + 0.55 * s.strike;
  if (s.strike > 0) {
    // fire trail behind the swing
    final arc = Rect.fromCircle(center: hand, radius: 42);
    c.drawArc(
      arc,
      -2.2,
      2.4 * s.strike,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..color = Color.fromRGBO(255, 140, 30, 0.75 - 0.35 * s.strike)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    c.drawArc(
      arc,
      -2.2,
      2.4 * s.strike,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = Color.fromRGBO(255, 255, 255, 0.85 - 0.4 * s.strike),
    );
  }
  c.save();
  c.translate(hand.dx, hand.dy);
  c.rotate(s.a);
  // haft with golden bands and a pommel
  c.drawLine(const Offset(-10, 0), const Offset(40, 0), _line(8.5));
  c.drawLine(
    const Offset(-10, 0),
    const Offset(40, 0),
    _line(5.4, const Color(0xFF8D6E63)),
  );
  for (final x in const [0.0, 14.0, 28.0]) {
    c.drawLine(Offset(x, -3.6), Offset(x, 3.6), _line(3.4, _gold));
  }
  c.drawCircle(const Offset(-10, 0), 4, _fill(_gold));
  c.drawCircle(const Offset(-10, 0), 4, _line(1.6));
  // fire glow around the head
  c.drawCircle(
    const Offset(47, 0),
    19,
    _glow(const Color(0xFFFF6D00), heat * 0.75, 7),
  );
  // head: steel block, golden end caps, front spike
  const headR = Rect.fromLTRB(37, -16, 57, 16);
  final head = RRect.fromRectAndRadius(headR, const Radius.circular(3));
  c.drawRRect(
    head,
    _grad(headR, const Color(0xFFECEFF1), const Color(0xFF546E7A)),
  );
  c.drawRRect(head, _line(2.4));
  _rect(
    c,
    35,
    -20,
    59,
    -13,
    const Color(0xFFFFF176),
    const Color(0xFFF57F17),
    rad: 2,
    ow: 2,
  );
  _rect(
    c,
    35,
    13,
    59,
    20,
    const Color(0xFFFFF176),
    const Color(0xFFF57F17),
    rad: 2,
    ow: 2,
  );
  _path(
    c,
    _poly([57, -6, 71, 0, 57, 6]),
    _fill(const Color(0xFFCFD8DC)),
    w: 2.2,
  );
  // burning ruby
  c.drawCircle(
    const Offset(47, 0),
    6.5,
    _glow(const Color(0xFFFF1744), 0.8, 3),
  );
  _circle(
    c,
    47,
    0,
    5,
    const Color(0xFFFF8A80),
    const Color(0xFFB71C1C),
    ow: 1.8,
  );
  c.drawCircle(const Offset(45.5, -1.8), 1.4, _fill(const Color(0xFFFFFFFF)));
  c.restore();

  if (s.impact > 0) {
    // shockwave where the hammer landed
    final d = Offset(cos(s.a), sin(s.a));
    final at = hand + d * 50;
    final k = s.impact;
    final ring = Rect.fromCenter(
      center: at,
      width: 12 + 40 * k,
      height: 5 + 15 * k,
    );
    c.drawOval(
      ring,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2 * (1 - k) + 0.6
        ..color = Color.fromRGBO(255, 183, 77, 0.9 * (1 - k)),
    );
    for (var i = 0; i < 7; i++) {
      final ang = -pi + i * pi / 6;
      c.drawLine(
        at + Offset(cos(ang), sin(ang) * 0.5) * (6 + 14 * k),
        at + Offset(cos(ang), sin(ang) * 0.5) * (10 + 22 * k),
        _line(2, Color.fromRGBO(255, 224, 130, 0.9 * (1 - k))),
      );
    }
  }
}

/// The Queen's Starlight Glaive: a long staff with a glowing crystal blade, a
/// winged golden guard and a fluttering ribbon. Light trails behind the blade
/// when it sweeps down.
void _starGlaive(Canvas c, Offset hand, _Swing s, UnitPose p) {
  final shine = 0.35 + 0.12 * sin(p.t * pi * 2 + 1) + 0.55 * s.strike;
  if (s.strike > 0) {
    final arc = Rect.fromCircle(center: hand, radius: 46);
    c.drawArc(
      arc,
      -2.2,
      2.4 * s.strike,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..color = Color.fromRGBO(240, 98, 146, 0.7 - 0.3 * s.strike)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    c.drawArc(
      arc,
      -2.2,
      2.4 * s.strike,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = Color.fromRGBO(128, 222, 234, 0.9 - 0.4 * s.strike),
    );
  }
  c.save();
  c.translate(hand.dx, hand.dy);
  c.rotate(s.a);
  // ribbon fluttering from the staff
  final fl = sin(p.t * pi * 3) * 3 + (p.moving ? sin(p.walk * 2) * 3 : 0);
  final ribbon = Path()
    ..moveTo(18, 0)
    ..cubicTo(8, 7 + fl, -2, 13 - fl, -16, 11 + fl);
  c.drawPath(ribbon, _line(5));
  c.drawPath(ribbon, _line(2.8, const Color(0xFFF06292)));
  // staff
  c.drawLine(const Offset(-12, 0), const Offset(30, 0), _line(8));
  c.drawLine(
    const Offset(-12, 0),
    const Offset(30, 0),
    _line(5, const Color(0xFFECEFF1)),
  );
  for (final x in const [-4.0, 8.0, 20.0]) {
    c.drawLine(
      Offset(x, -3.4),
      Offset(x, 3.4),
      _line(3, const Color(0xFFF48FB1)),
    );
  }
  c.drawCircle(const Offset(-12, 0), 3.6, _fill(_gold));
  c.drawCircle(const Offset(-12, 0), 3.6, _line(1.5));
  // star glow around the blade
  c.drawCircle(
    const Offset(48, 0),
    21,
    _glow(const Color(0xFF80DEEA), shine * 0.8, 8),
  );
  // winged golden guard
  _path(
    c,
    _poly([28, -3, 22, -14, 35, -7]),
    _grad(
      const Rect.fromLTRB(22, -14, 35, -3),
      const Color(0xFFFFF176),
      const Color(0xFFFFA000),
    ),
    w: 1.8,
  );
  _path(
    c,
    _poly([28, 3, 22, 14, 35, 7]),
    _grad(
      const Rect.fromLTRB(22, 3, 35, 14),
      const Color(0xFFFFF176),
      const Color(0xFFFFA000),
    ),
    w: 1.8,
  );
  // crystal blade
  final blade = Path()
    ..moveTo(30, -6.5)
    ..cubicTo(44, -11, 58, -6, 74, 0)
    ..cubicTo(58, 6, 44, 11, 30, 6.5)
    ..close();
  c.drawPath(
    blade,
    Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFFFFFFF), Color(0xFF80DEEA), Color(0xFFF48FB1)],
      ).createShader(const Rect.fromLTRB(30, -11, 74, 11)),
  );
  c.drawPath(blade, _line(2.2));
  c.drawLine(
    const Offset(34, 0),
    const Offset(68, 0),
    _line(1.6, const Color(0xCCFFFFFF)),
  );
  // pink gem where the blade meets the staff
  c.drawCircle(
    const Offset(30, 0),
    5.5,
    _glow(const Color(0xFFFF4081), 0.8, 3),
  );
  _circle(
    c,
    30,
    0,
    4.2,
    const Color(0xFFFF80AB),
    const Color(0xFFC51162),
    ow: 1.6,
  );
  c.restore();

  // twinkle at the tip of the blade
  final tip = hand + Offset(cos(s.a), sin(s.a)) * 74;
  final tw = 2.5 + 2.2 * (0.5 + 0.5 * sin(p.t * pi * 4)) + 3 * s.strike;
  final star = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..strokeCap = StrokeCap.round
    ..color = const Color(0xFFFFFFFF);
  c.drawLine(tip - Offset(tw, 0), tip + Offset(tw, 0), star);
  c.drawLine(tip - Offset(0, tw), tip + Offset(0, tw), star);

  if (s.impact > 0) {
    // a ring of light where the blade landed (the same moment the hammer lands)
    final at = hand + Offset(cos(s.a), sin(s.a)) * 52;
    final k = s.impact;
    c.drawOval(
      Rect.fromCenter(center: at, width: 12 + 36 * k, height: 5 + 13 * k),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * (1 - k) + 0.6
        ..color = Color.fromRGBO(128, 222, 234, 0.9 * (1 - k)),
    );
  }
}

// ----------------------------------------------- animated preview widget

/// A unit that keeps marching and attacking: used in the shop and army sheets.
class AnimatedUnit extends StatefulWidget {
  const AnimatedUnit(this.icon, {super.key, this.size = 52});
  final GIcon icon;
  final double size;
  @override
  State<AnimatedUnit> createState() => _AnimatedUnitState();
}

class _AnimatedUnitState extends State<AnimatedUnit>
    with SingleTickerProviderStateMixin {
  late final AnimationController ctl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat();

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.size,
    height: widget.size,
    child: CustomPaint(painter: _UnitPreviewPainter(widget.icon, ctl)),
  );
}

class _UnitPreviewPainter extends CustomPainter {
  _UnitPreviewPainter(this.icon, this.ctl) : super(repaint: ctl);
  final GIcon icon;
  final AnimationController ctl;

  @override
  void paint(Canvas canvas, Size size) {
    final v = ctl.value; // first half: marching, second half: attacking
    final pose = UnitPose(
      walk: v * 2 * pi * 8,
      moving: v < 0.5,
      act: v >= 0.5 ? (v - 0.5) * 2 : -1,
      t: v * 4,
    );
    // the sprites are a bit wider than tall: shrink so weapons stay inside
    paintUnit(
      canvas,
      icon,
      Offset(size.width * 0.42, size.height * 0.96),
      size.width * 0.78,
      pose: pose,
    );
  }

  @override
  bool shouldRepaint(covariant _UnitPreviewPainter old) => old.icon != icon;
}

// ------------------------------------------------- village landmarks
// A market stall with a seller who bobs, waves and tosses a coin, and a
// traditional sailing ship with a knight on deck. Both are drawn straight
// onto the village map (next to the river), not as buttons in the top bar.

/// The shop stall with its animated seller. [foot] = bottom centre.
void paintMarketStall(
  Canvas canvas,
  Offset foot,
  double size,
  double t, {
  bool closed = false,
}) {
  canvas.save();
  canvas.translate(foot.dx - size / 2, foot.dy - size * 0.99);
  canvas.scale(size / 100);
  // wooden floor: the seller has his own booth, not just a picture
  _rect(
    canvas,
    2,
    86,
    98,
    96,
    const Color(0xFFBCAAA4),
    const Color(0xFF795548),
    rad: 2,
    ow: 2,
  );
  for (var x = 12.0; x < 96; x += 12) {
    canvas.drawLine(
      Offset(x, 87.5),
      Offset(x, 94.5),
      _line(1, const Color(0x665D4037)),
    );
  }
  _shopBack(canvas);
  _seller(canvas, t);
  _shopFront(canvas, t, 1.3);
  // corner posts
  const woodTop = Color(0xFF8D6E63), woodBot = Color(0xFF4E342E);
  _rect(canvas, 1, 8, 9, 92, woodTop, woodBot, rad: 2, ow: 2.4);
  _rect(canvas, 91, 8, 99, 92, woodTop, woodBot, rad: 2, ow: 2.4);
  if (closed) {
    // wooden shutter over the counter + a red CLOSED board with a white X
    _rect(
      canvas,
      9,
      34,
      91,
      88,
      const Color(0xFF8D6E63),
      const Color(0xFF4E342E),
      rad: 2,
      ow: 2.2,
    );
    for (var y = 44.0; y < 88; y += 10) {
      canvas.drawLine(
        Offset(10, y),
        Offset(90, y),
        _line(1.4, const Color(0x884E342E)),
      );
    }
    _rect(
      canvas,
      24,
      46,
      76,
      76,
      const Color(0xFFEF5350),
      const Color(0xFFB71C1C),
      rad: 5,
      ow: 2.4,
    );
    final xs = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(38, 54), const Offset(62, 68), xs);
    canvas.drawLine(const Offset(62, 54), const Offset(38, 68), xs);
    canvas.restore();
    return;
  }
  // swinging lanterns under the awning
  for (final lx in const [22.0, 78.0]) {
    final sw = sin(t * pi + lx) * 1.6;
    canvas.drawLine(Offset(lx, 38), Offset(lx + sw, 45), _line(1.2));
    _rect(
      canvas,
      lx + sw - 3,
      45,
      lx + sw + 3,
      53,
      const Color(0xFFFFF59D),
      const Color(0xFFFFB300),
      rad: 1.5,
      ow: 1.5,
    );
  }
  canvas.restore();
}

void _seller(Canvas c, double t) {
  final bob = sin(t * pi) * 1.2; // breathing, 2s loop
  final wave = sin(t * 2 * pi); // waving hand, 1s loop
  final blink = (t % 4) > 3.8; // blinks every 4s
  const green = Color(0xFF66BB6A);
  const greenDk = Color(0xFF2E7D32);

  // body + apron
  _rect(c, 39, 58 + bob, 61, 76, green, greenDk, rad: 5, ow: 2);
  _rect(
    c,
    44,
    64 + bob,
    56,
    76,
    const Color(0xFFFFFDE7),
    const Color(0xFFFFE082),
    rad: 3,
    ow: 1.6,
  );

  // left arm waves at the customers
  _arm(
    c,
    Offset(41, 62 + bob),
    Offset(29 + wave * 2.5, 50 + wave * 4 + bob),
    green,
  );
  // right arm tosses a coin
  final k = (t * 0.5) % 1.0; // 2s toss
  final hgt = sin(k * pi) * 13;
  final flip = cos(k * 2 * pi * 3).abs();
  _arm(c, Offset(59, 62 + bob), Offset(66, 67 + bob), green);
  final coinC = Offset(66, 60 + bob - hgt);
  c.save();
  c.translate(coinC.dx, coinC.dy);
  c.scale(flip * 0.9 + 0.12, 1);
  c.drawCircle(Offset.zero, 4.6, _fill(const Color(0xFFFFEE58)));
  c.drawCircle(Offset.zero, 4.6, _line(1.6, const Color(0xFFEF6C00)));
  c.restore();

  // head
  _circle(c, 50, 49 + bob, 9, _skin, _skinDk, ow: 2.2);
  if (blink) {
    c.drawLine(Offset(45.5, 50 + bob), Offset(48.5, 50 + bob), _line(1.4));
    c.drawLine(Offset(51.5, 50 + bob), Offset(54.5, 50 + bob), _line(1.4));
  } else {
    c.drawCircle(Offset(47, 50 + bob), 1.3, _fill(_ink));
    c.drawCircle(Offset(53, 50 + bob), 1.3, _fill(_ink));
  }
  // smile + moustache
  final smile = Path()
    ..moveTo(46.5, 54 + bob)
    ..quadraticBezierTo(50, 57.5 + bob, 53.5, 54 + bob);
  c.drawPath(smile, _line(1.4));
  c.drawLine(
    Offset(45, 52.6 + bob),
    Offset(55, 52.6 + bob),
    _line(1.6, const Color(0xFF6D4C41)),
  );
  // merchant cap
  _path(
    c,
    _poly([40, 44 + bob, 42, 35 + bob, 58, 35 + bob, 60, 44 + bob]),
    _grad(
      Rect.fromLTRB(40, 35 + bob, 60, 44 + bob),
      const Color(0xFFEF5350),
      const Color(0xFFB71C1C),
    ),
    w: 2,
  );
  _rect(
    c,
    38,
    42.5 + bob,
    62,
    46.5 + bob,
    const Color(0xFFFFCA28),
    const Color(0xFFF9A825),
    rad: 2,
    ow: 1.6,
  );
}

/// The raiding ship. [center] = middle of a 120 x 100 box scaled to [size]
/// wide. [sailing] 0 = moored (gentle bobbing), 1 = under way (sail full,
/// leaning forward, foam wake behind).
void paintSailingShip(
  Canvas canvas,
  Offset center,
  double size,
  double t, {
  double sailing = 0,
  int cannons = 0, // cannons standing on the deck (0..4, ship upgrades)
  List<double>? gunRecoil, // battle: how far each barrel kicks back
  int gunFace = 1, // battle: 1 = guns point right, -1 = point left
}) {
  canvas.save();
  canvas.translate(center.dx - size / 2, center.dy - size * 100 / 120 / 2);
  canvas.scale(size / 120);
  _ship(canvas, t, sailing, cannons, gunRecoil, gunFace);
  canvas.restore();
}

/// One cannon standing on the planks at ([x], [y]) of the ship picture: wooden
/// truck carriage with two wheels and an iron barrel raised on its trunnion
/// (always pointing up, ready to fire) with brass rings and a flared muzzle.
/// [face] 1 = points to the right, -1 = to the left. [recoil] = kick back.
void _deckCannon(Canvas c, double x, double y, int face, double recoil) {
  const woodDark = Color(0xFF3E2410);
  const gold = Color(0xFFC9A227), goldDark = Color(0xFF5D4A0A);
  c.save();
  c.translate(x, y);
  c.scale(face * shipGunScale, shipGunScale);
  // carriage
  final carriage = Path()
    ..moveTo(-4.6, 0)
    ..lineTo(-4.6, -2.4)
    ..lineTo(-2.6, -3.4)
    ..lineTo(3, -2.4)
    ..lineTo(4.6, -1.6)
    ..lineTo(4.6, 0)
    ..close();
  _path(c, carriage, _fill(const Color(0xFF8D5A34)), w: 1.0);
  // barrel, raised on its pin; it kicks back along its own axis
  c.save();
  c.translate(0, -4.4);
  c.rotate(-shipGunElev);
  c.translate(-recoil, 0);
  _circle(
    c,
    -5.6,
    0,
    1.2,
    const Color(0xFF2B2F33),
    const Color(0xFF0F1113),
    ow: 0.7,
  );
  _rect(
    c,
    -5,
    -2.1,
    6.4,
    2.1,
    const Color(0xFF59616A),
    const Color(0xFF15181A),
    rad: 1.2,
    ow: 1.0,
  );
  c.drawLine(
    const Offset(-4.4, -1.1),
    const Offset(5.6, -0.9),
    _line(0.6, const Color(0x66FFFFFF)),
  );
  _rect(c, -2.4, -2.5, -1.4, 2.5, gold, goldDark, rad: 0.3, ow: 0.5);
  _rect(c, 1.6, -2.4, 2.6, 2.4, gold, goldDark, rad: 0.3, ow: 0.5);
  _rect(c, 5.8, -2.7, 7.6, 2.7, gold, goldDark, rad: 0.6, ow: 0.6);
  c.drawOval(
    Rect.fromCenter(center: const Offset(7.6, 0), width: 1.4, height: 3.2),
    _fill(const Color(0xFF050505)),
  );
  c.restore();
  // trunnion pin and wheels
  _circle(c, 0, -4.4, 0.9, gold, goldDark, ow: 0.4);
  for (final wx in const [-2.6, 2.8]) {
    _circle(c, wx, -0.7, 1.7, const Color(0xFF6B4423), woodDark, ow: 0.7);
    c.drawCircle(Offset(wx, -0.7), 0.5, _fill(const Color(0xFFB0BEC5)));
  }
  c.restore();
}

void _ship(
  Canvas c,
  double t,
  double sailing, [
  int cannons = 0,
  List<double>? gunRecoil,
  int gunFace = 1,
]) {
  // ripples on the water (the water itself does not bob)
  for (var i = 0; i < 3; i++) {
    final f = ((t * 0.5 + i / 3) % 1.0);
    final a = ((1 - f) * 150).round();
    c.drawOval(
      Rect.fromCenter(
        center: const Offset(60, 84),
        width: 70 + f * 46,
        height: 8 + f * 8,
      ),
      _line(1.6, Color.fromARGB(a, 255, 255, 255)),
    );
  }
  // foam wake while under way
  if (sailing > 0) {
    for (var k = 0; k < 4; k++) {
      final f = ((t * 1.5 + k / 4) % 1.0);
      c.drawOval(
        Rect.fromCenter(
          center: Offset(60 + sin(k * 2.0) * 6, 90 + f * 22),
          width: 54 - f * 24,
          height: 7,
        ),
        _fill(Color.fromARGB(((1 - f) * 190 * sailing).round(), 255, 255, 255)),
      );
    }
  }

  final bob = sin(t * pi) * 2.2;
  final roll = sin(t * 0.8 * pi) * 0.035 + sailing * 0.05;
  c.save();
  c.translate(0, bob);
  c.translate(60, 80);
  c.rotate(roll);
  c.translate(-60, -80);

  // knight standing on the stern castle
  paintUnit(c, GIcon.swordsman, const Offset(19, 41), 34, pose: UnitPose(t: t));

  // hull
  final hull = Path()
    ..moveTo(10, 56)
    ..lineTo(112, 51)
    ..quadraticBezierTo(108, 76, 86, 86)
    ..lineTo(30, 86)
    ..quadraticBezierTo(12, 78, 10, 56)
    ..close();
  _path(
    c,
    hull,
    _grad(
      const Rect.fromLTRB(10, 51, 112, 86),
      const Color(0xFFA1704A),
      const Color(0xFF5D3A20),
    ),
    w: 3,
  );
  c.save();
  c.clipPath(hull);
  c.drawLine(
    const Offset(8, 66),
    const Offset(114, 62),
    _line(1.3, const Color(0x663E2723)),
  );
  c.drawLine(
    const Offset(8, 75),
    const Offset(114, 73),
    _line(1.3, const Color(0x663E2723)),
  );
  c.restore();
  // gold trim + round shields along the side
  c.drawLine(const Offset(10, 56), const Offset(112, 51), _line(3.2, _gold));
  for (var i = 0; i < 5; i++) {
    // small round shields hung on the rail, just under the gold trim
    final x = 24.0 + i * 16;
    _circle(
      c,
      x,
      56 - (x - 10) * 5 / 102 + 5.6,
      2.7,
      i.isEven ? const Color(0xFFEF5350) : const Color(0xFFFFEE58),
      i.isEven ? const Color(0xFFB71C1C) : const Color(0xFFF9A825),
      ow: 1.1,
    );
  }
  // stern castle
  _rect(
    c,
    6,
    41,
    32,
    58,
    const Color(0xFF8D6E63),
    const Color(0xFF4E342E),
    rad: 3,
    ow: 2.6,
  );
  _circle(
    c,
    19,
    50,
    2.1,
    const Color(0xFFFFF59D),
    const Color(0xFFFFB300),
    ow: 1.0,
  );

  // mast, crow's nest and rigging
  _rect(
    c,
    58,
    14,
    63,
    60,
    const Color(0xFF8D6E63),
    const Color(0xFF5D4037),
    rad: 1.5,
    ow: 2,
  );
  _rect(
    c,
    55,
    14,
    66,
    19,
    const Color(0xFFA1887F),
    const Color(0xFF5D4037),
    rad: 1.5,
    ow: 1.8,
  );
  c.drawLine(const Offset(60.5, 14), const Offset(60.5, 3), _line(2));
  c.drawLine(
    const Offset(60.5, 16),
    const Offset(112, 52),
    _line(1.1, const Color(0xAA3E2723)),
  );
  c.drawLine(
    const Offset(60.5, 16),
    const Offset(10, 56),
    _line(1.1, const Color(0xAA3E2723)),
  );

  // jib sail between the mast and the bowsprit
  final jb = 2 + sin(t * pi * 1.5 + 1) * 1.5 + sailing * 3;
  c.drawLine(
    const Offset(110, 52),
    const Offset(124, 46),
    _line(2.4, const Color(0xFF5D4037)),
  );
  final jib = Path()
    ..moveTo(64, 20)
    ..quadraticBezierTo(98 + jb, 34, 122, 46)
    ..lineTo(66, 50)
    ..close();
  _path(c, jib, _fill(const Color(0xFFFFF8E1)), w: 2);

  // main square sail with a red cross, it billows in the wind
  final bil = 3 + sin(t * pi * 1.5) * 2.2 + sailing * 5;
  final sail = Path()
    ..moveTo(36, 22)
    ..lineTo(86, 22)
    ..quadraticBezierTo(86 + bil, 38, 84, 54)
    ..quadraticBezierTo(61, 54 + bil * 0.5, 38, 54)
    ..quadraticBezierTo(36 - bil * 0.6, 38, 36, 22)
    ..close();
  c.drawPath(
    sail,
    _grad(
      const Rect.fromLTRB(36, 22, 86, 54),
      const Color(0xFFFFFDF5),
      const Color(0xFFFFE9B0),
    ),
  );
  c.save();
  c.clipPath(sail);
  c.drawRect(
    const Rect.fromLTRB(56, 20, 66, 58),
    _fill(const Color(0xFFD32F2F)),
  );
  c.drawRect(
    const Rect.fromLTRB(34, 33, 90, 41),
    _fill(const Color(0xFFD32F2F)),
  );
  c.restore();
  c.drawPath(sail, _line(2.4));
  c.drawLine(
    const Offset(33, 22),
    const Offset(89, 22),
    _line(3, const Color(0xFF5D4037)),
  );

  // deck cannons (one more for every ship upgrade)
  final slots = shipCannonSlots[cannons.clamp(0, 4)];
  for (var i = 0; i < slots.length; i++) {
    final r = (gunRecoil != null && i < gunRecoil.length) ? gunRecoil[i] : 0.0;
    _deckCannon(c, slots[i], shipDeckY(slots[i]), gunFace, r);
  }

  // pennant on top
  _flag(c, 61, 2, 20, 9, const Color(0xFFD32F2F), t, amp: 2 + sailing * 2);

  c.restore();
}

/// A builder with a yellow hard hat who hammers away. Feet at [foot];
/// [phase] (0..1) shifts the hammering so several builders are not in sync.
void paintBuilder(
  Canvas canvas,
  Offset foot,
  double size,
  double t, {
  double phase = 0,
  bool flip = false,
  double flee = 0, // 0..1: drops the hammer and runs away (enemies attack)
}) {
  canvas.save();
  canvas.translate(foot.dx - size / 2, foot.dy - size * 0.93);
  canvas.scale(size / 100);
  final running = flee > 0.01;
  if (running) {
    canvas.saveLayer(
      const Rect.fromLTWH(-30, -30, 160, 160),
      Paint()..color = Color.fromRGBO(255, 255, 255, 1 - flee),
    );
  }
  if (flip) {
    canvas.translate(50, 0);
    canvas.scale(-1, 1);
    canvas.translate(-50, 0);
  }
  final u = (t + phase) % 1.0; // one hammer swing per second
  final w = running ? 0.1 : sin(u * 2 * pi) * 0.5 + 0.5;
  final bob = running
      ? -sin((t + phase) * 2 * pi * 3.5).abs() *
            5 // fast running hops
      : (w > 0.85 ? 1.5 : 0.0);
  canvas.translate(0, bob);

  // legs + boots
  _rect(
    canvas,
    39,
    66,
    49,
    86,
    const Color(0xFF6D4C41),
    const Color(0xFF4E342E),
    rad: 3,
    ow: 2.2,
  );
  _rect(
    canvas,
    51,
    66,
    61,
    86,
    const Color(0xFF6D4C41),
    const Color(0xFF4E342E),
    rad: 3,
    ow: 2.2,
  );
  _rect(
    canvas,
    36,
    84,
    50,
    92,
    const Color(0xFF455A64),
    const Color(0xFF263238),
    rad: 3,
    ow: 2,
  );
  _rect(
    canvas,
    50,
    84,
    64,
    92,
    const Color(0xFF455A64),
    const Color(0xFF263238),
    rad: 3,
    ow: 2,
  );
  // orange work vest
  _body(
    canvas,
    35,
    42,
    65,
    70,
    const Color(0xFFFFA726),
    const Color(0xFFE65100),
  );
  canvas.drawLine(
    const Offset(35, 58),
    const Offset(65, 58),
    _line(3, const Color(0xFFFFF59D)),
  );
  // head + yellow hard hat
  _head(canvas, 50, 32, r: 13);
  final hat = Path()
    ..moveTo(35, 30)
    ..quadraticBezierTo(50, 2, 65, 30)
    ..close();
  _path(
    canvas,
    hat,
    _grad(
      const Rect.fromLTRB(35, 8, 65, 30),
      const Color(0xFFFFEE58),
      const Color(0xFFF9A825),
    ),
    w: 2.4,
  );
  _rect(
    canvas,
    31,
    28,
    69,
    33,
    const Color(0xFFFFCA28),
    const Color(0xFFF57F17),
    rad: 2,
    ow: 2,
  );

  // arm swinging a hammer: raised behind, then down onto the work
  const shoulder = Offset(62, 50);
  final a = -2.0 + 2.3 * w * w;
  final dir = Offset(cos(a), sin(a));
  final hand = shoulder + dir * 15;
  _arm(canvas, shoulder, hand, const Color(0xFFE65100));
  final tip = hand + dir * 15;
  canvas.drawLine(hand, tip, _line(4.2));
  canvas.drawLine(hand, tip, _line(2.4, const Color(0xFF8D6E63)));
  final perp = Offset(-dir.dy, dir.dx);
  canvas.drawLine(tip - perp * 7, tip + perp * 7, _line(8));
  canvas.drawLine(
    tip - perp * 7,
    tip + perp * 7,
    _line(5.2, const Color(0xFFB0BEC5)),
  );
  // sparks on the hit
  if (w > 0.8) {
    final hit = tip + dir * 5;
    for (var i = 0; i < 4; i++) {
      final ang = i * 1.6 + 0.4;
      canvas.drawCircle(
        hit + Offset(cos(ang), sin(ang) - 0.4) * (4 + (w - 0.8) * 30),
        2.2,
        _fill(const Color(0xFFFFF176)),
      );
    }
  }
  if (running) canvas.restore(); // fade layer
  canvas.restore();
}

/// The shop owner's own little booth: a tiny wooden house with a red roof,
/// a lit window, a chimney with rising smoke and a gold coin over the door.
void paintOwnerBooth(Canvas canvas, Offset foot, double size, double t) {
  final c = canvas;
  c.save();
  c.translate(foot.dx - size / 2, foot.dy - size * 0.99);
  c.scale(size / 100);
  c.drawOval(
    const Rect.fromLTRB(4, 86, 96, 99),
    _fill(const Color(0x33000000)),
  );

  // chimney behind the roof
  _rect(
    c,
    64,
    6,
    78,
    36,
    const Color(0xFFBF6B4B),
    const Color(0xFF8D4A33),
    rad: 2,
    ow: 2.2,
  );
  _rect(
    c,
    62,
    4,
    80,
    10,
    const Color(0xFF8D6E63),
    const Color(0xFF5D4037),
    rad: 2,
    ow: 2,
  );

  // walls with planks
  _rect(
    c,
    12,
    42,
    88,
    90,
    const Color(0xFFE0C08F),
    const Color(0xFFA9794A),
    rad: 3,
    ow: 2.6,
  );
  for (var x = 22.0; x < 88; x += 10) {
    c.drawLine(Offset(x, 44), Offset(x, 88), _line(1, const Color(0x445D4037)));
  }
  // door (arched), knob
  final door = Path()
    ..moveTo(40, 90)
    ..lineTo(40, 68)
    ..arcTo(const Rect.fromLTRB(40, 58, 60, 78), pi, pi, false)
    ..lineTo(60, 90)
    ..close();
  _path(
    c,
    door,
    _grad(
      const Rect.fromLTRB(40, 58, 60, 90),
      const Color(0xFF8D6E63),
      const Color(0xFF4E342E),
    ),
    w: 2.4,
  );
  c.drawLine(
    const Offset(50, 60),
    const Offset(50, 90),
    _line(1.2, const Color(0x663E2723)),
  );
  c.drawCircle(const Offset(56, 79), 1.6, _fill(_gold));
  // lit windows (the light flickers a little)
  final glow = Color.lerp(
    const Color(0xFFFFE082),
    const Color(0xFFFFB300),
    0.5 + 0.5 * sin(t * 3 * pi),
  )!;
  for (final x in const [17.0, 68.0]) {
    _rect(c, x, 54, x + 15, 70, glow, const Color(0xFFFFCA28), rad: 2, ow: 2.2);
    c.drawLine(Offset(x + 7.5, 54), Offset(x + 7.5, 70), _line(1.6));
    c.drawLine(Offset(x, 62), Offset(x + 15, 62), _line(1.6));
  }
  // flower pot by the door
  _rect(
    c,
    32,
    82,
    38,
    90,
    const Color(0xFFEF6C00),
    const Color(0xFFBF360C),
    rad: 1.5,
    ow: 1.4,
  );
  c.drawCircle(const Offset(35, 80), 3.2, _fill(const Color(0xFFEC407A)));
  c.drawCircle(const Offset(35, 80), 3.2, _line(1, _ink));

  // red roof with a row of shingles and a gold ridge
  final roof = Path()
    ..moveTo(3, 46)
    ..lineTo(50, 8)
    ..lineTo(97, 46)
    ..close();
  _path(
    c,
    roof,
    _grad(
      const Rect.fromLTRB(3, 8, 97, 46),
      const Color(0xFFEF5350),
      const Color(0xFFB71C1C),
    ),
    w: 3,
  );
  c.save();
  c.clipPath(roof);
  for (var row = 0; row < 3; row++) {
    final y = 20.0 + row * 9;
    for (var x = -4.0 + (row.isOdd ? 6 : 0); x < 104; x += 12) {
      c.drawArc(
        Rect.fromLTWH(x, y, 12, 10),
        0,
        pi,
        false,
        _line(1.2, const Color(0x663E2723)),
      );
    }
  }
  c.restore();
  c.drawLine(const Offset(3, 46), const Offset(97, 46), _line(3.2, _gold));
  // gold coin sign over the door
  c.drawCircle(const Offset(50, 38), 6.5, _fill(const Color(0xFFFFEE58)));
  c.drawCircle(const Offset(50, 38), 6.5, _line(1.8, const Color(0xFFEF6C00)));
  c.drawCircle(const Offset(50, 38), 3, _line(1.2, const Color(0xFFEF6C00)));

  // smoke curling up from the chimney
  for (var i = 0; i < 3; i++) {
    final f = (t * 0.4 + i / 3) % 1.0;
    c.drawCircle(
      Offset(71 + sin(f * 7 + i) * 4, 2 - f * 24),
      3 + f * 5,
      _fill(Color.fromARGB(((1 - f) * 150).round(), 235, 235, 235)),
    );
  }
  c.restore();
}

/// The shop owner's small trading boat, loaded with barrels, crates and
/// sacks. [center] = middle of a 120 x 100 box scaled to [size] wide.
void paintTradeBoat(Canvas canvas, Offset center, double size, double t) {
  canvas.save();
  canvas.translate(center.dx - size / 2, center.dy - size * 100 / 120 / 2);
  canvas.scale(size / 120);
  final c = canvas;

  // ripples
  for (var i = 0; i < 3; i++) {
    final f = ((t * 0.5 + i / 3) % 1.0);
    c.drawOval(
      Rect.fromCenter(
        center: const Offset(60, 84),
        width: 64 + f * 40,
        height: 8 + f * 8,
      ),
      _line(1.6, Color.fromARGB(((1 - f) * 150).round(), 255, 255, 255)),
    );
  }

  final bob = sin(t * pi + 1) * 2;
  final roll = sin(t * 0.8 * pi + 1) * 0.04;
  c.save();
  c.translate(0, bob);
  c.translate(60, 80);
  c.rotate(roll);
  c.translate(-60, -80);

  // cargo on deck: barrel, stacked crates, sack
  _rect(
    c,
    22,
    36,
    40,
    60,
    const Color(0xFFA1704A),
    const Color(0xFF6D4325),
    rad: 5,
    ow: 2.4,
  );
  c.drawLine(
    const Offset(22, 43),
    const Offset(40, 43),
    _line(2, const Color(0xFF455A64)),
  );
  c.drawLine(
    const Offset(22, 53),
    const Offset(40, 53),
    _line(2, const Color(0xFF455A64)),
  );
  _rect(
    c,
    44,
    42,
    64,
    60,
    const Color(0xFFBCAAA4),
    const Color(0xFF8D6E63),
    rad: 2,
    ow: 2.4,
  );
  c.drawLine(
    const Offset(44, 51),
    const Offset(64, 51),
    _line(1.4, const Color(0x885D4037)),
  );
  _rect(
    c,
    48,
    26,
    64,
    42,
    const Color(0xFFD7CCC8),
    const Color(0xFFA1887F),
    rad: 2,
    ow: 2.2,
  );
  c.drawLine(
    const Offset(48, 34),
    const Offset(64, 34),
    _line(1.4, const Color(0x885D4037)),
  );
  final sack = Path()
    ..moveTo(68, 60)
    ..quadraticBezierTo(66, 40, 76, 38)
    ..quadraticBezierTo(86, 40, 84, 60)
    ..close();
  _path(
    c,
    sack,
    _grad(
      const Rect.fromLTRB(66, 38, 86, 60),
      const Color(0xFFFFF3C4),
      const Color(0xFFE0C27A),
    ),
    w: 2.4,
  );
  c.drawLine(
    const Offset(72, 41),
    const Offset(80, 41),
    _line(2.2, const Color(0xFF8D6E63)),
  );
  _circle(
    c,
    76,
    50,
    4,
    const Color(0xFFFFEE58),
    const Color(0xFFF9A825),
    ow: 1.4,
  );

  // hull with teal trim
  final hull = Path()
    ..moveTo(12, 58)
    ..lineTo(108, 54)
    ..quadraticBezierTo(102, 78, 82, 86)
    ..lineTo(36, 86)
    ..quadraticBezierTo(16, 78, 12, 58)
    ..close();
  _path(
    c,
    hull,
    _grad(
      const Rect.fromLTRB(12, 54, 108, 86),
      const Color(0xFFD2A877),
      const Color(0xFF7B5232),
    ),
    w: 3,
  );
  c.save();
  c.clipPath(hull);
  c.drawLine(
    const Offset(10, 68),
    const Offset(110, 64),
    _line(1.3, const Color(0x663E2723)),
  );
  c.drawLine(
    const Offset(10, 77),
    const Offset(110, 74),
    _line(1.3, const Color(0x663E2723)),
  );
  c.restore();
  c.drawLine(
    const Offset(12, 58),
    const Offset(108, 54),
    _line(3.4, const Color(0xFF26A69A)),
  );

  // stern post with a swinging lantern
  _rect(
    c,
    10,
    38,
    15,
    60,
    const Color(0xFF8D6E63),
    const Color(0xFF4E342E),
    rad: 1.5,
    ow: 2,
  );
  final sw = sin(t * pi) * 1.8;
  c.drawLine(const Offset(15, 42), Offset(21 + sw, 46), _line(1.2));
  _rect(
    c,
    18 + sw,
    46,
    25 + sw,
    54,
    const Color(0xFFFFF59D),
    const Color(0xFFFFB300),
    rad: 1.5,
    ow: 1.5,
  );

  // little mast with a striped sail and a gold pennant
  _rect(
    c,
    88,
    12,
    93,
    58,
    const Color(0xFF8D6E63),
    const Color(0xFF5D4037),
    rad: 1.5,
    ow: 2,
  );
  final bil = 2 + sin(t * pi * 1.5) * 2;
  final sail = Path()
    ..moveTo(93, 14)
    ..quadraticBezierTo(108 + bil, 32, 116, 52)
    ..lineTo(93, 52)
    ..close();
  c.drawPath(sail, _fill(const Color(0xFFFFFDF5)));
  c.save();
  c.clipPath(sail);
  for (var i = 0; i < 4; i++) {
    final y = 14.0 + i * 10;
    if (i.isEven)
      c.drawRect(
        Rect.fromLTRB(90, y, 122, y + 10),
        _fill(const Color(0xFFE53935)),
      );
  }
  c.restore();
  c.drawPath(sail, _line(2.2));
  _flag(c, 91, 4, 15, 8, const Color(0xFFFFB300), t, amp: 2);

  c.restore();
  canvas.restore();
}

// ------------------------------------------------------- signature looks
// Every building type grows its OWN things as it levels up (instead of one
// shared wall-and-tower wrapper). Levels 11 and 12 keep the crystal island.
//   Coin Mine : timber frame, ore cart, lanterns, winch tower, gold, gems
//   Food Farm : fence, hay bales, windmill, orchard, beehive, flowers
//   Army Hall : weapon rack, dummy, target, tents, banners, gem standards
//   Coin Hall : treasure chests, coin stacks, gems
//   Food Hall : barrels, sacks, crates, loaves, wheat, grain silo
//   Town Hall : banners, red carpet, hedges, lamps, golden crown

bool _hasSig(GIcon i) =>
    i == GIcon.coinMine ||
    i == GIcon.foodFarm ||
    i == GIcon.armyHall ||
    i == GIcon.coinHall ||
    i == GIcon.foodHall ||
    i == GIcon.townHall;

const Color _wood = Color(0xFF8D6E63);
const Color _woodDark = Color(0xFF5D4037);
const Color _goldTop = Color(0xFFFFF59D);
const Color _goldBot = Color(0xFFFFB300);

void _coinDot(Canvas c, double x, double y, double r) =>
    _circle(c, x, y, r, _goldTop, _goldBot, ow: 1.2);

void _lamp(Canvas c, double x, double base, double h) {
  c.drawLine(Offset(x, base), Offset(x, base - h), _line(2.2, _woodDark));
  c.drawCircle(Offset(x, base - h - 2), 7, _fill(const Color(0x55FFE082)));
  c.drawCircle(Offset(x, base - h - 2), 3.2, _fill(const Color(0xFFFFCA28)));
  c.drawCircle(Offset(x, base - h - 2), 3.2, _line(1.2));
}

void _sigBack(Canvas c, GIcon icon, int level, double t) {
  _ground(c, level);
  switch (icon) {
    case GIcon.coinMine:
      _mineBack(c, level, t);
      break;
    case GIcon.foodFarm:
      _farmBack(c, level, t);
      break;
    case GIcon.armyHall:
      _armyBack(c, level, t);
      break;
    case GIcon.foodHall:
      _foodHallBack(c, level);
      break;
    case GIcon.townHall:
      _townBack(c, level, t);
      break;
    default:
      break;
  }
}

void _sigFront(Canvas c, GIcon icon, int level, double t) {
  switch (icon) {
    case GIcon.coinMine:
      _mineFront(c, level);
      break;
    case GIcon.foodFarm:
      _farmFront(c, level);
      break;
    case GIcon.armyHall:
      _armyFront(c, level);
      break;
    case GIcon.coinHall:
      _coinHallFront(c, level);
      break;
    case GIcon.foodHall:
      _foodHallFront(c, level);
      break;
    case GIcon.townHall:
      _townFront(c, level);
      break;
    default:
      break;
  }
}

// ---- Coin Mine
void _mineBack(Canvas c, int level, double t) {
  if (level >= 5) {
    // winch tower with a turning wheel and a bucket on a rope
    c.drawLine(const Offset(10, 84), const Offset(20, 40), _line(3, _woodDark));
    c.drawLine(const Offset(34, 84), const Offset(26, 40), _line(3, _woodDark));
    _rect(c, 12, 36, 34, 42, _wood, _woodDark, rad: 2, ow: 1.8);
    c.save();
    c.translate(23, 30);
    c.rotate(t * 2 * pi * 0.3);
    c.drawCircle(Offset.zero, 8, _fill(const Color(0xFFBCAAA4)));
    c.drawCircle(Offset.zero, 8, _line(2));
    for (var i = 0; i < 4; i++) {
      final a = i * pi / 2;
      c.drawLine(Offset.zero, Offset(8 * cos(a), 8 * sin(a)), _line(1.6));
    }
    c.restore();
    c.drawLine(
      const Offset(23, 38),
      const Offset(23, 68),
      _line(1.2, _woodDark),
    );
    _rect(c, 19, 66, 27, 74, _wood, _woodDark, rad: 2, ow: 1.6);
  }
  if (level >= 7) {
    _crystal(c, 84, 90, 12, 40, col: const Color(0xFFFFB300));
    _crystal(c, 72, 92, 9, 24, col: const Color(0xFFFF7043));
  }
  if (level >= 9) {
    _crystal(c, 93, 92, 10, 32, col: const Color(0xFFE040FB));
  }
}

void _mineFront(Canvas c, int level) {
  if (level >= 2) {
    for (final x in [8.0, 92.0]) {
      _rect(c, x - 3, 56, x + 3, 97, _wood, _woodDark, rad: 1.5, ow: 1.6);
    }
    _rect(c, 2, 52, 16, 58, _wood, _woodDark, rad: 1.5, ow: 1.6);
    _rect(c, 84, 52, 98, 58, _wood, _woodDark, rad: 1.5, ow: 1.6);
  }
  if (level >= 3) {
    // rails and an ore cart full of coins
    c.drawLine(const Offset(40, 96), const Offset(98, 96), _line(2, _woodDark));
    _rect(
      c,
      62,
      84,
      84,
      94,
      const Color(0xFF90A4AE),
      const Color(0xFF455A64),
      rad: 2,
      ow: 1.8,
    );
    for (final x in [68.0, 74.0, 80.0]) {
      _coinDot(c, x, 83, 3.6);
    }
    for (final x in [67.0, 79.0]) {
      c.drawCircle(Offset(x, 96), 3, _fill(const Color(0xFF37474F)));
    }
  }
  if (level >= 4) _lamp(c, 24, 97, 22);
  if (level >= 6) {
    for (var i = 0; i < 6; i++) {
      _coinDot(c, 8 + (i % 3) * 7.0, 94 - (i ~/ 3) * 6.0, 4);
    }
  }
  if (level >= 8) {
    _gem(c, 38, 92, 5, const Color(0xFF26C6DA));
    _gem(c, 47, 95, 4, const Color(0xFFE040FB));
  }
  if (level >= 10) {
    // stacked gold bars
    _rect(c, 44, 90, 58, 97, _goldTop, _goldBot, rad: 1.5, ow: 1.4);
    _rect(c, 46, 83, 56, 90, _goldTop, _goldBot, rad: 1.5, ow: 1.4);
  }
}

// ---- Food Farm
void _farmBack(Canvas c, int level, double t) {
  if (level >= 5) {
    // windmill with turning blades
    final body = _poly([12, 86, 18, 46, 30, 46, 36, 86]);
    _path(
      c,
      body,
      _grad(
        const Rect.fromLTRB(12, 46, 36, 86),
        const Color(0xFFFFF3E0),
        const Color(0xFFD7CCC8),
      ),
      w: 2,
    );
    _path(
      c,
      _poly([14, 48, 24, 34, 34, 48]),
      _grad(
        const Rect.fromLTRB(14, 34, 34, 48),
        const Color(0xFFEF5350),
        const Color(0xFFC62828),
      ),
      w: 2,
    );
    c.save();
    c.translate(24, 44);
    c.rotate(t * 2 * pi * 0.25);
    for (var i = 0; i < 4; i++) {
      c.rotate(pi / 2);
      const blade = Rect.fromLTWH(-2.5, -22, 5, 20);
      c.drawRect(blade, _fill(const Color(0xFFFFF8E1)));
      c.drawRect(blade, _line(1.4));
    }
    c.restore();
    c.drawCircle(const Offset(24, 44), 3, _fill(_woodDark));
  }
  if (level >= 7) {
    // an apple tree (golden apples from the golden tier)
    _rect(c, 82, 64, 88, 88, _wood, _woodDark, rad: 1, ow: 1.5);
    _circle(
      c,
      85,
      54,
      16,
      const Color(0xFF81C784),
      const Color(0xFF388E3C),
      ow: 2,
    );
    final apple = _tier(level) >= 3
        ? const Color(0xFFFFCA28)
        : const Color(0xFFE53935);
    for (final o in const [
      Offset(78, 52),
      Offset(88, 46),
      Offset(92, 58),
      Offset(81, 60),
    ]) {
      c.drawCircle(o, 2.8, _fill(apple));
      c.drawCircle(o, 2.8, _line(1));
    }
  }
}

void _farmFront(Canvas c, int level) {
  if (level >= 2) {
    // wooden fence at both sides
    for (final x in [6.0, 16.0, 26.0, 74.0, 84.0, 94.0]) {
      c.drawLine(Offset(x, 97), Offset(x, 85), _line(3, _woodDark));
    }
    c.drawLine(const Offset(4, 90), const Offset(28, 90), _line(2, _wood));
    c.drawLine(const Offset(72, 90), const Offset(96, 90), _line(2, _wood));
  }
  if (level >= 3) {
    for (final x in [32.0, 58.0]) {
      _rect(
        c,
        x,
        88,
        x + 14,
        98,
        const Color(0xFFFFF176),
        const Color(0xFFFBC02D),
        rad: 4,
        ow: 1.6,
      );
      c.drawLine(Offset(x + 7, 88), Offset(x + 7, 98), _line(1, _woodDark));
    }
  }
  if (level >= 4) {
    // sunflowers
    for (final x in [30.0, 72.0]) {
      c.drawLine(
        Offset(x, 98),
        Offset(x, 84),
        _line(2, const Color(0xFF388E3C)),
      );
      c.drawCircle(Offset(x, 82), 4.5, _fill(const Color(0xFFFFD54F)));
      c.drawCircle(Offset(x, 82), 2.2, _fill(_woodDark));
    }
  }
  if (level >= 6) {
    // beehive
    _rect(
      c,
      46,
      86,
      56,
      97,
      const Color(0xFFFFE082),
      const Color(0xFFFFA000),
      rad: 4,
      ow: 1.6,
    );
    c.drawLine(const Offset(47, 91), const Offset(55, 91), _line(1.2));
  }
  if (level >= 8) {
    for (var i = 0; i < 6; i++) {
      c.drawCircle(
        Offset(10 + i * 16.0, 98),
        2.4,
        _fill(i.isEven ? const Color(0xFFF48FB1) : const Color(0xFFCE93D8)),
      );
    }
  }
  if (level >= 9) {
    c.drawCircle(const Offset(40, 96), 4.5, _fill(const Color(0xFFFF9800)));
    c.drawCircle(const Offset(40, 96), 4.5, _line(1.2));
  }
  if (level >= 10) {
    // golden harvest sparkles
    _gem(c, 18, 24, 4, const Color(0xFFFFD54F));
    _gem(c, 82, 30, 4, const Color(0xFFFFD54F));
    _gem(c, 50, 10, 4.5, const Color(0xFFFFD54F));
  }
}

// ---- Army Hall
void _armyBack(Canvas c, int level, double t) {
  if (level >= 3) {
    for (final x in [2.0, 70.0]) {
      _path(
        c,
        _poly([x, 86, x + 14, 60, x + 28, 86]),
        _grad(
          Rect.fromLTRB(x, 60, x + 28, 86),
          const Color(0xFFEF5350),
          const Color(0xFFC62828),
        ),
        w: 2,
      );
      c.drawLine(
        Offset(x + 14, 60),
        Offset(x + 14, 86),
        _line(1.4, const Color(0xFFFFFFFF)),
      );
    }
  }
  if (level >= 5) {
    for (final x in [6.0, 78.0]) {
      c.drawLine(Offset(x, 62), Offset(x, 12), _line(2.5));
      _flag(c, x, 12, 20, 13, const Color(0xFFD32F2F), t + x * 0.01);
    }
  }
  if (level >= 9) {
    for (final x in [50.0]) {
      c.drawLine(Offset(x, 30), Offset(x, 6), _line(2.5));
      _gem(c, x, 3, 5, const Color(0xFFFFD54F));
    }
  }
  if (level >= 10) {
    for (final x in [6.0, 78.0]) {
      _gem(c, x, 8, 4.5, const Color(0xFFFFD54F));
    }
  }
}

void _armyFront(Canvas c, int level) {
  if (level >= 2) {
    // weapon rack with spears
    c.drawLine(
      const Offset(74, 97),
      const Offset(74, 80),
      _line(2.5, _woodDark),
    );
    c.drawLine(
      const Offset(92, 97),
      const Offset(92, 80),
      _line(2.5, _woodDark),
    );
    c.drawLine(const Offset(72, 84), const Offset(94, 84), _line(2.5, _wood));
    for (final x in [78.0, 83.0, 88.0]) {
      c.drawLine(Offset(x, 96), Offset(x, 66), _line(1.8, _woodDark));
      _path(
        c,
        _poly([x - 2.5, 68, x, 60, x + 2.5, 68]),
        _fill(const Color(0xFFECEFF1)),
        w: 1.2,
      );
    }
  }
  if (level >= 3) {
    // training dummy
    c.drawLine(const Offset(14, 97), const Offset(14, 68), _line(3, _woodDark));
    c.drawLine(const Offset(6, 76), const Offset(22, 76), _line(3, _wood));
    _circle(
      c,
      14,
      64,
      5,
      const Color(0xFFFFF59D),
      const Color(0xFFFBC02D),
      ow: 1.6,
    );
  }
  if (level >= 4) {
    // archery target
    c.drawLine(const Offset(32, 97), const Offset(36, 82), _line(2, _woodDark));
    c.drawLine(const Offset(40, 97), const Offset(36, 82), _line(2, _woodDark));
    c.drawCircle(const Offset(36, 78), 8, _fill(const Color(0xFFFFFFFF)));
    c.drawCircle(const Offset(36, 78), 5.5, _fill(const Color(0xFFE53935)));
    c.drawCircle(const Offset(36, 78), 2.5, _fill(const Color(0xFFFFFFFF)));
    c.drawCircle(const Offset(36, 78), 8, _line(1.5));
  }
  if (level >= 7) {
    // crossed swords crest
    c.drawLine(
      const Offset(54, 96),
      const Offset(66, 84),
      _line(2.4, const Color(0xFFCFD8DC)),
    );
    c.drawLine(
      const Offset(66, 96),
      const Offset(54, 84),
      _line(2.4, const Color(0xFFCFD8DC)),
    );
  }
  if (level >= 6) {
    // war drum
    _rect(
      c,
      44,
      86,
      56,
      97,
      const Color(0xFFEF5350),
      const Color(0xFF8D2B2B),
      rad: 5,
      ow: 1.8,
    );
    c.drawLine(
      const Offset(44, 91),
      const Offset(56, 91),
      _line(1.4, const Color(0xFFFFE082)),
    );
  }
  if (level >= 8) {
    // golden shields on the tents
    _circle(c, 16, 76, 5, _goldTop, _goldBot, ow: 1.4);
    _circle(c, 84, 76, 5, _goldTop, _goldBot, ow: 1.4);
  }
}

// ---- Coin Hall
void _coinHallFront(Canvas c, int level) {
  void chest(double x) {
    _rect(c, x, 84, x + 20, 97, _wood, _woodDark, rad: 3, ow: 1.8);
    _rect(c, x, 88, x + 20, 91, _goldTop, _goldBot, rad: 1, ow: 1.2);
    for (var i = 0; i < 3; i++) {
      _coinDot(c, x + 4 + i * 6.0, 83, 3.4);
    }
  }

  if (level >= 2) chest(4);
  if (level >= 4) chest(76);
  if (level >= 6) {
    for (final x in [38.0, 62.0]) {
      for (var i = 0; i < 4; i++) {
        c.drawOval(
          Rect.fromCenter(
            center: Offset(x, 95 - i * 4.0),
            width: 11,
            height: 4.5,
          ),
          _grad(Rect.fromLTRB(x - 5, 90, x + 5, 97), _goldTop, _goldBot),
        );
        c.drawOval(
          Rect.fromCenter(
            center: Offset(x, 95 - i * 4.0),
            width: 11,
            height: 4.5,
          ),
          _line(1),
        );
      }
    }
  }
  if (level >= 8) {
    _gem(c, 14, 78, 4.5, const Color(0xFFE040FB));
    _gem(c, 86, 78, 4.5, const Color(0xFF26C6DA));
  }
  if (level >= 3) {
    for (var i = 0; i < 4; i++) {
      _coinDot(c, 46 + (i % 3) * 4.0, 95 - (i ~/ 3) * 4.0, 3.4);
    }
  }
  if (level >= 5) {
    _lamp(c, 28, 97, 20);
    _lamp(c, 72, 97, 20);
  }
  if (level >= 7) {
    // a big golden coin on show
    _circle(c, 50, 84, 8, _goldTop, _goldBot, ow: 2);
    c.drawCircle(
      const Offset(50, 84),
      4.5,
      _line(1.4, const Color(0xFFBF8F00)),
    );
  }
  if (level >= 9) {
    _gem(c, 30, 70, 4, const Color(0xFFFF7043));
    _gem(c, 70, 70, 4, const Color(0xFF80DEEA));
  }
  if (level >= 10) {
    // a floating golden coin above the roof
    _circle(c, 50, 8, 8, _goldTop, _goldBot, ow: 2);
    _gem(c, 50, 8, 3.5, const Color(0xFFFF7043));
  }
}

// ---- Food Hall
void _foodHallBack(Canvas c, int level) {
  if (level >= 9) {
    _rect(
      c,
      4,
      40,
      22,
      86,
      const Color(0xFFFFE082),
      const Color(0xFFFFA000),
      rad: 3,
      ow: 2,
    );
    _dome(c, 13, 42, 18, 12);
  }
}

void _foodHallFront(Canvas c, int level) {
  if (level >= 2) {
    // barrel
    _rect(c, 6, 78, 22, 97, _wood, _woodDark, rad: 5, ow: 1.8);
    c.drawLine(const Offset(6, 84), const Offset(22, 84), _line(1.6));
    c.drawLine(const Offset(6, 92), const Offset(22, 92), _line(1.6));
  }
  if (level >= 3) {
    // grain sack
    _rect(
      c,
      76,
      82,
      92,
      97,
      const Color(0xFFFFF3E0),
      const Color(0xFFD7B98E),
      rad: 6,
      ow: 1.8,
    );
    c.drawLine(const Offset(78, 85), const Offset(90, 85), _line(1.6));
  }
  if (level >= 4) {
    // crate of apples
    _rect(c, 26, 88, 42, 98, _wood, _woodDark, rad: 2, ow: 1.8);
    for (final x in [30.0, 34.0, 38.0]) {
      c.drawCircle(Offset(x, 87), 3, _fill(const Color(0xFFE53935)));
      c.drawCircle(Offset(x, 87), 3, _line(1));
    }
  }
  if (level >= 6) {
    // loaves of bread
    for (final x in [58.0, 68.0]) {
      final r = Rect.fromCenter(center: Offset(x, 94), width: 11, height: 6);
      c.drawOval(r, _grad(r, const Color(0xFFFFCC80), const Color(0xFFD08A3C)));
      c.drawOval(r, _line(1.2));
    }
  }
  if (level >= 8) {
    // golden wheat
    for (var i = -2; i <= 2; i++) {
      c.drawLine(
        const Offset(50, 98),
        Offset(50 + i * 4.0, 84),
        _line(1.8, const Color(0xFFFFCA28)),
      );
    }
  }
  if (level >= 5) _lamp(c, 97, 97, 24);
  if (level >= 7) {
    // hanging herbs beside the door
    for (final x in [30.0, 70.0]) {
      c.drawLine(Offset(x, 56), Offset(x, 64), _line(1.4, _woodDark));
      for (var i = 0; i < 3; i++) {
        c.drawCircle(
          Offset(x - 3 + i * 3.0, 67 + (i % 2) * 2.0),
          2.6,
          _fill(const Color(0xFF66BB6A)),
        );
      }
    }
  }
  if (level >= 10) {
    // a pennant on the silo
    c.drawLine(const Offset(13, 32), const Offset(13, 16), _line(2));
    _path(
      c,
      _poly([13, 16, 27, 21, 13, 26]),
      _fill(const Color(0xFFE53935)),
      w: 1.2,
    );
  }
}

// ---- Town Hall
void _townBack(Canvas c, int level, double t) {
  if (level >= 2) {
    for (final x in [6.0, 78.0]) {
      c.drawLine(Offset(x, 64), Offset(x, 16), _line(2.5));
      _flag(c, x, 16, 18, 13, const Color(0xFF1E88E5), t + x * 0.01);
    }
  }
  if (level >= 8) {
    _path(
      c,
      _poly([40, 12, 40, 2, 45, 7, 50, 0, 55, 7, 60, 2, 60, 12]),
      _grad(const Rect.fromLTRB(40, 0, 60, 12), _goldTop, _goldBot),
      w: 1.8,
    );
    if (level >= 10) _gem(c, 50, -4, 4, const Color(0xFFE040FB));
  }
}

void _townFront(Canvas c, int level) {
  if (level >= 2) {
    // red carpet to the door
    _path(
      c,
      _poly([44, 98, 56, 98, 61, 88, 39, 88]),
      _fill(const Color(0xFFD32F2F)),
      w: 1.6,
    );
  }
  if (level >= 3) {
    for (final x in [2.0, 76.0]) {
      _rect(
        c,
        x,
        86,
        x + 22,
        97,
        const Color(0xFF81C784),
        const Color(0xFF2E7D32),
        rad: 6,
        ow: 1.8,
      );
    }
  }
  if (level >= 4) {
    // round topiary trees on the hedges
    for (final x in [13.0, 87.0]) {
      c.drawLine(Offset(x, 90), Offset(x, 80), _line(2.4, _woodDark));
      _circle(
        c,
        x,
        74,
        7,
        const Color(0xFF81C784),
        const Color(0xFF2E7D32),
        ow: 1.6,
      );
    }
  }
  if (level >= 5) {
    // two royal guards beside the door
    for (final x in [40.0, 60.0]) {
      c.drawLine(Offset(x + 6, 97), Offset(x + 6, 76), _line(1.8, _woodDark));
      _rect(
        c,
        x - 4,
        84,
        x + 4,
        95,
        const Color(0xFF1E88E5),
        const Color(0xFF0D47A1),
        rad: 2,
        ow: 1.4,
      );
      _circle(
        c,
        x,
        80,
        3.6,
        const Color(0xFFFFCCBC),
        const Color(0xFFE0A58B),
        ow: 1.2,
      );
      c.drawArc(
        Rect.fromCircle(center: Offset(x, 79.5), radius: 4.2),
        pi,
        pi,
        true,
        _fill(const Color(0xFFFFCA28)),
      );
    }
  }
  if (level >= 6) {
    _lamp(c, 32, 97, 22);
    _lamp(c, 68, 97, 22);
  }
  if (level >= 7) {
    // golden trim on the hedges
    c.drawLine(
      const Offset(2, 87),
      const Offset(24, 87),
      _line(2.6, const Color(0xFFFFCA28)),
    );
    c.drawLine(
      const Offset(76, 87),
      const Offset(98, 87),
      _line(2.6, const Color(0xFFFFCA28)),
    );
  }
  if (level >= 9) {
    _statue(c, 8, 98);
    _statue(c, 92, 98);
  }
}

/// A small, realistic flying arrow: thin wooden shaft, a little steel
/// head and pale feathers. [tip] is the point, [ang] the direction.
void paintFlyingArrow(
  Canvas canvas,
  Offset tip,
  double ang, {
  double scale = 1,
}) {
  canvas.save();
  canvas.translate(tip.dx, tip.dy);
  canvas.rotate(ang);
  canvas.scale(scale);
  const len = 11.0;
  Paint stroke(double w, Color c) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.butt;
  // thin shaft: a dark edge and a lighter wood line on top
  canvas.drawLine(
    const Offset(-len, 0),
    const Offset(-2.5, 0),
    stroke(1.5, const Color(0xFF4E342E)),
  );
  canvas.drawLine(
    const Offset(-len, 0),
    const Offset(-2.5, 0),
    stroke(0.7, const Color(0xFFBF9B6B)),
  );
  // small feathers at the tail
  for (final sgn in const [-1.0, 1.0]) {
    final p = Path()
      ..moveTo(-len, 0)
      ..lineTo(-len - 1.6, sgn * 1.9)
      ..lineTo(-len + 2.6, sgn * 1.9)
      ..lineTo(-len + 4.2, 0)
      ..close();
    canvas.drawPath(p, Paint()..color = const Color(0xFFECEFF1));
    canvas.drawPath(p, stroke(0.45, const Color(0xFF5D4037)));
  }
  // little steel head
  final head = Path()
    ..moveTo(0, 0)
    ..lineTo(-3.8, -1.7)
    ..lineTo(-3.0, 0)
    ..lineTo(-3.8, 1.7)
    ..close();
  canvas.drawPath(head, Paint()..color = const Color(0xFFB0BEC5));
  canvas.drawPath(head, stroke(0.5, const Color(0xFF37474F)));
  canvas.restore();
}
