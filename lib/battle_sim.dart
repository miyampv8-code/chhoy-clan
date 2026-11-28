import 'dart:math';

import 'main.dart' show UType, BType, gridSize, cell, uinfos;
import 'profile.dart' show Profile;
import 'village_backdrop.dart' show VillageBackdrop;

// Raid / battle logic. No drawing in here: battle.dart draws it.
// All positions are world pixels (the village is gridSize * cell = 800 px).
//
// TUNING: every number you may want to change is in this file:
//   ustats  -> unit hp / damage / range / attack speed / walk speed
//   bhp()   -> building hit points
//   villages (bottom of file) -> 10 hand-made + 90 generated: loot, defenders, building counts and levels

const double worldPx = gridSize * cell;

// ---------------------------------------------------------------------------
// ISOMETRIC VIEW (45 degrees, like Clash of Clans)
//
// The fight itself still runs on the flat square map (x, y). Only the picture
// is turned: every tile becomes a diamond and every soldier / building stands
// upright on its tile. isoX / isoY turn a map point into a screen point.
// ---------------------------------------------------------------------------
const double isoA = 0.6; // screen width of half a tile step (zoom of the view)
const double isoTop = 72; // room above the far corner for tall sprites
const double isoW = worldPx * isoA * 2;
const double isoH = worldPx * isoA + isoTop + 24;

double isoX(double x, double y) => (x - y) * isoA + worldPx * isoA;
double isoY(double x, double y) => (x + y) * isoA * 0.5 + isoTop;

/// Turns the screen back into the map (used for tapping to drop troops).
Tip isoInverse(double sx, double sy) {
  final u = (sx - worldPx * isoA) / isoA; // x - y
  final v = (sy - isoTop) / (isoA * 0.5); // x + y
  return Tip((u + v) / 2, (v - u) / 2);
}

/// A map direction angle as seen on the isometric screen.
double isoAngle(double a) => atan2((cos(a) + sin(a)) * 0.5, cos(a) - sin(a));

/// Does a map move of ([dx], [dy]) go to the LEFT on the screen?
bool isoLeft(double dx, double dy) => dx - dy < 0;

/// Size of a building sprite and how high its middle sits above the ground.
double bIconSize(num size) => size * cell * 1.15 - 2;
double bIconLift(num size) => bIconSize(size) * 0.22;
const double battleTimeLimit = 180; // seconds, starts at the first drop
const double walkBoost = 1.4; // battle walking speed vs village walking speed

// ---- YOUR SHIP: it sails on the river (left of the map), lands the soldiers
// on the bank and fires with them. Everything to tune is here:
const bool shipSupport = true; // false = no ship (the old rules)
const double shipMaxHp = 900; // hit points of the ship
const double shipRange =
    750; // how far the cannons reach (px): over half of the map

// The ship starts WITHOUT cannons. Every ship upgrade (bought in the Shop,
// tab "Ship") puts one more cannon on the deck. Each one fires on its own.
class ShipUpgrade {
  static const int maxLevel = 4;
  static int level = 0; // saved with the game
  static const List<int> costs = [400, 900, 1800, 3200]; // coin for level 1..4
  static const List<String> names = [
    'Plain ship',
    'One cannon',
    'Two cannons',
    'Three cannons',
    'Four cannons',
  ];
  static int get cannons => level;
  static bool get isMax => level >= maxLevel;
  static int get nextCost => isMax ? 0 : costs[level];
  static String get name => names[level.clamp(0, maxLevel)];
  static String get nextName => isMax ? '' : names[level + 1];
}

// ------------------------------------------------------- Laboratory training
// Every ordinary unit type has THREE training levels (the King and the Queen
// grow with the Town Hall instead):
//   0 = New recruits, 1 = Trained soldiers, 2 = Soldiers with advanced training
// Training is bought in the Laboratory (Shop tab "Lab" or the Laboratory's own
// menu). It makes every soldier of that type tougher and stronger, in raids
// and when they defend the village.
/// A group of soldiers of one type that trains at the Laboratory right now.
/// All of them have the same level and finish together.
class TrainJob {
  TrainJob(this.from, this.n, {this.secs = 0, this.debt = 0});
  final int from; // the level they have now (0 = new recruits)
  int n; // how many soldiers train together
  double secs; // training done so far (a better Laboratory counts more)
  double debt; // weapon coin that is still to be paid
}

/// Every single soldier has its own level (0, 1, 2 = Level 1, 2, 3).
/// New soldiers are Level 1. They walk to the Laboratory by themselves and
/// train there together, in the training yard (one zone for each type).
class UnitTraining {
  static const int maxTier = 2;
  static const List<String> tierNames = [
    'Level 1 (new recruit)',
    'Level 2 (trained)',
    'Level 3 (advanced)',
  ];
  static const List<double> hpBonus = [0, 0.25, 0.60];
  static const List<double> dmgBonus = [0, 0.20, 0.50];
  // training time in seconds for the step from level 1->2 and 2->3
  static const List<double> trainSecs = [45, 120];
  // weapon coin for ONE soldier = unit price x this (paid while training)
  static const List<int> weaponMul = [1, 3];
  // while training a soldier eats this much MORE food (2 = three times)
  static const double extraEat = 2.0;
  // Laboratory level needed for level 2 and level 3
  static const List<int> labLevelNeeded = [1, 3];

  // how many soldiers of each type stand at each level
  static final Map<UType, List<int>> counts = {};
  // the group of each type that trains right now
  static final Map<UType, TrainJob> jobs = {};
  // false = this type does not go to train
  static final Map<UType, bool> auto = {};

  static bool isAuto(UType t) => auto[t] ?? true;
  static List<int> of(UType t) => counts.putIfAbsent(t, () => [0, 0, 0]);

  /// The best level any soldier of this type has (for the stars).
  static int tierOf(UType t) {
    if (isRuler(t)) return 0;
    final c = of(t);
    for (var k = maxTier; k > 0; k--) {
      if (c[k] > 0) return k;
    }
    return 0;
  }

  /// The lowest level that still can be trained (-1 = all fully trained).
  static int nextToTrain(UType t) {
    if (isRuler(t)) return -1;
    final c = of(t);
    for (var k = 0; k < maxTier; k++) {
      if (c[k] > 0) return k;
    }
    return -1;
  }

  /// Makes the level counts match how many soldiers we really have: new
  /// soldiers are Level 1, lost soldiers are the lowest levels first.
  static void normalize(Map<UType, int> units) {
    for (final t in UType.values) {
      if (isRuler(t)) continue;
      final want = units[t] ?? 0;
      final c = of(t);
      final have = c[0] + c[1] + c[2];
      if (want > have) {
        c[0] += want - have;
      } else {
        var extra = have - want;
        for (var k = 0; k <= maxTier && extra > 0; k++) {
          final cut = min(c[k], extra);
          c[k] -= cut;
          extra -= cut;
        }
      }
      final j = jobs[t];
      if (j != null) {
        if (j.n > c[j.from]) j.n = c[j.from];
        if (j.n <= 0) jobs.remove(t);
      }
    }
  }

  // ---- battles: the soldiers are handed out best level first. Fighter()
  // asks for hpMul and then dmgMul, in this order, once for each soldier.
  static final Map<UType, int> _dealt = {};
  static void startDeal() => _dealt.clear();
  static int _dealTier(UType t) {
    if (isRuler(t)) return 0;
    var i = _dealt[t] ?? 0;
    final c = of(t);
    for (var k = maxTier; k >= 0; k--) {
      if (i < c[k]) return k;
      i -= c[k];
    }
    return 0;
  }

  static double hpMul(UType t) => 1 + hpBonus[_dealTier(t)];
  static double dmgMul(UType t) {
    final m = 1 + dmgBonus[_dealTier(t)];
    if (!isRuler(t)) _dealt[t] = (_dealt[t] ?? 0) + 1; // next soldier
    return m;
  }

  static int weaponCost(UType t, int from) => uinfos[t]!.cost * weaponMul[from];

  static void reset() {
    counts.clear();
    jobs.clear();
    auto.clear();
  }

  static Map<String, dynamic> toJson() => {
    'lv': {
      for (final e in counts.entries)
        if (!isRuler(e.key)) e.key.name: List<int>.from(e.value),
    },
    'jobs': {
      for (final e in jobs.entries)
        e.key.name: {
          'f': e.value.from,
          'n': e.value.n,
          's': e.value.secs,
          'd': e.value.debt,
        },
    },
    'auto': {
      for (final e in auto.entries)
        if (!e.value) e.key.name: false,
    },
  };

  static void fromJson(Object? m, Map<UType, int> units) {
    reset();
    if (m is! Map) return;
    final types = UType.values.asNameMap();
    if (m.containsKey('lv')) {
      (m['lv'] as Map).forEach((k, v) {
        final t = types[k as String];
        if (t == null || isRuler(t) || v is! List) return;
        final c = [0, 0, 0];
        for (var i = 0; i < 3 && i < v.length; i++) {
          c[i] = (v[i] as num).toInt();
        }
        counts[t] = c;
      });
      ((m['jobs'] as Map?) ?? {}).forEach((k, v) {
        final t = types[k as String];
        if (t == null || isRuler(t)) return;
        final from = ((v['f'] as num).toInt()).clamp(0, maxTier - 1).toInt();
        jobs[t] = TrainJob(
          from,
          ((v['n'] as num?)?.toInt() ?? 1).clamp(1, 9999).toInt(),
          secs: (v['s'] as num).toDouble(),
          debt: (v['d'] as num).toDouble(),
        );
      });
      ((m['auto'] as Map?) ?? {}).forEach((k, v) {
        final t = types[k as String];
        if (t != null) auto[t] = v == true;
      });
    } else {
      // an old save: one level for the whole type
      m.forEach((k, v) {
        final t = types[k as String];
        if (t == null || isRuler(t)) return;
        final tier = (v as num).toInt().clamp(0, maxTier).toInt();
        final c = [0, 0, 0];
        c[tier] = units[t] ?? 0;
        counts[t] = c;
      });
    }
  }
}

int get shipCannons => ShipUpgrade.cannons; // cannons on the deck right now
const double shipFireCd = 3.0; // seconds between two shots of ONE cannon
const double shipDmg = 14; // per cannon ball (units and buildings)
const double shipDefenseReach =
    400; // enemy cannons / towers reach the ship from this far
const double shipDefenseMul =
    0.6; // ... and hit it softer than they hit soldiers
const double shipIdleLimit =
    6; // no soldiers + nothing to shoot for this long: it sails away
const double shipStartY = 20; // the ship comes down the river from here ...
const double shipLandY = 300; // ... and anchors here (map y on the river)
const double shipMinY = 120, shipMaxY = 480; // it never sails further than this
// ---- where the cannons stand on the deck. The ship picture is a 120 x 100
// box (game_icons.dart); these are the x places on its deck for 1..4 cannons.
// They keep clear of the mast and the stern castle.
const List<List<double>> shipCannonSlots = [
  [],
  [88],
  [48, 90],
  [44, 78, 100],
  [42, 72, 87, 102],
];
double shipDeckY(double lx) => 54.6 - (lx - 10) * 5 / 102; // the planks
const double shipGunScale = 1.3; // size of one cannon on the ship picture
const double shipGunElev = 0.5; // the barrels point up (radians, ~29 degrees)
const double shipDrawSize = 100; // the ship is drawn this wide in a battle
const double _shipK = shipDrawSize / 120;
// barrel pivot of cannon [i] (screen px from the ship's anchor point)
double shipGunDX(int i) => (shipCannonSlots[shipCannons][i] - 60) * _shipK;
double shipGunDY(int i) =>
    -6 -
    shipDrawSize * 100 / 120 / 2 +
    (shipDeckY(shipCannonSlots[shipCannons][i]) - 4.4 * shipGunScale) * _shipK;
const double shipGunLen = 8.5; // pivot to muzzle (screen px)
const double shipArriveSpeed = 120; // px/s when it first sails in
const double shipFollowSpeed = 45; // px/s when it follows your soldiers

// ---------------------------------------------------------------- unit stats

class UStat {
  const UStat(this.hp, this.dmg, this.range, this.cd, this.speed);
  final double hp; // hit points
  final double dmg; // damage per attack
  final double range; // attack reach in pixels (small = melee)
  final double cd; // seconds between attacks
  final double speed; // walking speed, pixels per second
}

const Map<UType, UStat> ustats = {
  UType.swordsman: UStat(120, 14, 22, 0.9, 40),
  UType.spearman: UStat(100, 16, 34, 1.0, 40),
  UType.archer: UStat(70, 11, 110, 0.9, 40),
  UType.rifleman: UStat(85, 22, 150, 1.7, 40),
  UType.artillery: UStat(80, 30, 130, 2.0, 30),
  UType.cavalry: UStat(200, 22, 26, 0.8, 90),
  UType.elephant: UStat(600, 45, 30, 1.4, 32),
  UType.dragon: UStat(450, 40, 70, 1.3, 55),
  // The two rulers share the same attack time (1.1 s) and walking speed so they
  // fight in step (see royalCycle). Their numbers are for Town Hall level 1:
  // both grow with the Town Hall (see rulerHpMul / rulerDmgMul).
  UType.king: UStat(
    800,
    48,
    30,
    1.1,
    28,
  ), // Titan Warhammer: crushes, shockwave
  UType.queen: UStat(
    620,
    40,
    48,
    1.1,
    28,
  ), // Starlight Glaive: long reach, heals
};

// ------------------------------------------------------ King & Queen (rulers)

bool isRuler(UType t) => t == UType.king || t == UType.queen;

/// Level of your King and Queen = the level of your Town Hall. main.dart keeps
/// this up to date; fights read it when they put your rulers on the field.
int rulerLevel = 1;

/// Every Town Hall level makes the rulers sturdier and stronger.
double rulerHpMul(int level) => 1 + 0.20 * (level - 1);
double rulerDmgMul(int level) => 1 + 0.15 * (level - 1);

/// Enemy kings / queens (villages of level 10+) are elite but not as strong as
/// yours at the same level: they use this level for the numbers above.
int enemyRulerLevel(int villageLevel) => max(1, (villageLevel + 1) ~/ 3);

/// The King and the Queen only start a swing on the beat of this clock, so they
/// strike in perfect unison. It is a little longer than their 1.1 s swing so
/// both are always ready when the next beat comes.
const double royalCycle = 1.25;

/// Warhammer shockwave: everybody this close to the target is hit too (x0.5).
const double kingSlamRadius = 34;

/// Glaive: heals the most wounded friend within this reach, by 60% of the blow.
const double queenHealReach = 110;

/// The hammer breaks walls: the King does this much more damage to buildings.
const double kingBuildingMul = 1.5;

// order troops leave the gate when you press "Send all"
const List<UType> sendOrder = [
  UType.elephant,
  UType.king,
  UType.queen,
  UType.cavalry,
  UType.swordsman,
  UType.spearman,
  UType.dragon,
  UType.artillery,
  UType.rifleman,
  UType.archer,
];

// ---------------------------------------------------------- attack timing
// Fraction of the attack animation (UnitPose.act, 0..1, see game_icons.dart) at
// which the blow lands or the shot leaves the weapon. The damage, the sound and
// the projectile all wait for this moment, so they match what you see.
const Map<UType, double> strikeAt = {
  UType.swordsman: 0.58, // blade comes down (see _slash)
  UType.spearman: 0.48, // spear fully thrust out
  UType.archer: 0.65, // string is released
  UType.rifleman: 0.5, // muzzle flash
  UType.artillery: 0.3, // gun recoils
  UType.cavalry: 0.55, // hooves come down
  UType.elephant: 0.5, // trunk at its highest
  UType.dragon: 0.3, // flames start
  UType.king: 0.55, // warhammer smashes down
  UType.queen: 0.55, // glaive comes down: same moment as the King
};

/// Seconds the attack animation of [t] lasts (same rule the fighters use).
double attackLen(UType t) => max(0.5, ustats[t]!.cd);

/// How long a projectile of [kind] (0 arrow, 1 cannon ball, 2 fire,
/// 3 bullet) needs to fly [dist] pixels.
double flightTime(int kind, double dist) {
  final speed = kind == 3
      ? 900.0
      : (kind == 0 ? 420.0 : (kind == 1 ? 320.0 : 300.0));
  return (dist / speed).clamp(0.1, 0.7).toDouble();
}

// ------------------------------------------------------------ building stats

int bsize(BType t) =>
    (t == BType.townHall ||
        t == BType.armyHall ||
        t == BType.coinHall ||
        t == BType.foodHall ||
        t == BType.laboratory)
    ? 2
    : 1;

const Map<BType, double> _baseHp = {
  BType.townHall: 900,
  BType.armyHall: 500,
  BType.coinHall: 450,
  BType.foodHall: 450,
  BType.laboratory: 450,
  BType.coinMine: 300,
  BType.foodFarm: 300,
  BType.cannon: 350,
  BType.archerTower: 300,
};

double bhp(BType t, int level) => _baseHp[t]! * (1 + 0.18 * (level - 1));

bool isDefense(BType t) => t == BType.cannon || t == BType.archerTower;

// cannon: ground only, hits hard. archer tower: hits ground and air.
double defDmg(BType t, int level) =>
    (t == BType.cannon ? 24.0 : 10.0) * (1 + 0.22 * (level - 1));
// Same reach as the cannons / towers in your own village.
double defRange(BType t) => homeDefRange(t);
double defCd(BType t) => t == BType.cannon ? 1.5 : 0.8;

/// Archer tower: the arrow leaves the bow this far into the draw animation
/// (same moment as an archer unit: the string is released at 65%).
const double towerArcherRelease = 0.65;

/// Seconds the archer on a tower needs for one draw-and-release animation.
double defActLen(BType t) => max(0.5, defCd(t));

/// Where a shot leaves a cannon / archer tower: the end of the barrel, or the
/// bow of the archer on top. [face] = direction it looks (null = not turned
/// yet), [size] = the building's size in pixels. Same spots as game_icons.dart.
Tip buildingMuzzle(
  BType type,
  int level,
  double cx,
  double cy,
  double size,
  double? face,
) {
  final fc = face;
  final left = fc != null && cos(fc) < 0;
  double ax, ay;
  if (type == BType.cannon) {
    final tilt = fc != null
        ? (atan2(sin(fc), cos(fc).abs()) * 0.6 - 0.2)
              .clamp(-0.8, 0.15)
              .toDouble()
        : -0.45;
    ax = 50 + 44 * cos(tilt);
    ay = 54 + 44 * sin(tilt);
    if (left) ax = 100 - ax;
  } else {
    ax = left ? 36 : 64;
    ay = 26.5;
  }
  if (level > 1) {
    final xf = level <= 2
        ? [0.95, 88.0]
        : level == 3
        ? [0.9, 86.0]
        : level == 4
        ? [0.86, 86.0]
        : level <= 6
        ? [0.8, 84.0]
        : level <= 8
        ? [0.76, 84.0]
        : level <= 10
        ? [0.72, 84.0]
        : [0.7, 78.0];
    ax = 50 + (ax - 50) * xf[0];
    ay = xf[1] + (ay - xf[1]) * xf[0];
  }
  final k = size / 100;
  return Tip(cx - size / 2 + ax * k, cy - size / 2 + ay * k);
}

// Reach of the cannons / towers that guard YOUR village against raids. Enemy
// riflemen shoot 150 px + half a building (about 166 px), so the old 150 / 170
// let them hit a cannon without ever being hit back. Home defenses now outreach
// every enemy: cannon 190, archer tower 210. (Attacking another village still
// uses [defRange].)
double homeDefRange(BType t) => t == BType.cannon ? 190.0 : 210.0;

// ------------------------------------------------------------ village data

class EB {
  const EB(this.type, this.x, this.y, this.level);
  final BType type;
  final int x, y, level;
}

class EnemyVillage {
  const EnemyVillage({
    required this.name,
    required this.ruler,
    required this.rating,
    required this.level,
    required this.coin,
    required this.food,
    required this.grassA,
    required this.grassB,
    required this.counts,
    required this.army,
    required this.seed,
    this.power = 1.0,
    this.boss = false,
  });
  final double power; // 1 = normal. Defenders' strength (endless villages)
  final bool boss; // every 5th endless village is a boss village
  final String name;
  final String ruler;
  final String rating; // Easy / Medium / Hard ...
  final int level; // level of the buildings and strength of the defenders
  final int coin; // total coin you can take
  final int food; // total food you can take
  final int grassA, grassB; // ground colors (ARGB ints)
  final Map<BType, int> counts; // buildings (a Town Hall is always added)
  final Map<UType, int> army; // defenders
  final int seed; // same seed = same layout every time

  /// Same village, but the defenders are weaker / stronger ([p] = new power).
  EnemyVillage withPower(double p) => EnemyVillage(
    name: name,
    ruler: ruler,
    rating: rating,
    level: level,
    coin: coin,
    food: food,
    grassA: grassA,
    grassB: grassB,
    counts: counts,
    army: army,
    seed: seed,
    power: p,
    boss: boss,
  );

  int get buildingCount => 1 + counts.values.fold(0, (a, b) => a + b);
  int get defenseCount =>
      (counts[BType.cannon] ?? 0) + (counts[BType.archerTower] ?? 0);
}

/// Builds the layout of a village: Town Hall in the middle, storage and
/// army halls around it, mines and farms nearby, cannons and towers outside.
/// Everything stays 3 cells away from the map edge (that is the drop zone).
List<EB> buildLayout(EnemyVillage v) {
  final r = Random(v.seed);
  final occ = List.generate(gridSize, (_) => List.filled(gridSize, false));
  final out = <EB>[];
  final defenseCells = <Point<int>>[];

  bool fits(int x, int y, int s, int pad) {
    if (x < 3 || y < 3 || x + s > gridSize - 3 || y + s > gridSize - 3) {
      return false;
    }
    for (var i = x - pad; i < x + s + pad; i++) {
      for (var j = y - pad; j < y + s + pad; j++) {
        if (i < 0 || j < 0 || i >= gridSize || j >= gridSize) continue;
        if (occ[i][j]) return false;
      }
    }
    return true;
  }

  void mark(int x, int y, int s) {
    for (var i = 0; i < s; i++) {
      for (var j = 0; j < s; j++) {
        occ[x + i][y + j] = true;
      }
    }
  }

  int levelFor(BType t) {
    if (t == BType.townHall) return min(12, v.level + 1);
    return max(1, v.level - r.nextInt(2));
  }

  void place(BType t, int minD, int maxD) {
    final s = bsize(t);
    for (var tries = 0; tries < 400; tries++) {
      final pad = tries < 250 ? 1 : 0;
      final x = 3 + r.nextInt(gridSize - 6 - s + 1);
      final y = 3 + r.nextInt(gridSize - 6 - s + 1);
      // distance from the middle of the map, in cells
      final cx = x + s / 2 - gridSize / 2;
      final cy = y + s / 2 - gridSize / 2;
      final d = max(cx.abs(), cy.abs());
      if (d < minD || d > maxD) continue;
      if (!fits(x, y, s, pad)) continue;
      if (isDefense(t)) {
        // keep defenses apart from each other
        final tooClose = defenseCells.any(
          (p) => max((p.x - x).abs(), (p.y - y).abs()) < 3,
        );
        if (tooClose && tries < 300) continue;
        defenseCells.add(Point(x, y));
      }
      mark(x, y, s);
      out.add(EB(t, x, y, levelFor(t)));
      return;
    }
  }

  // Town Hall in the centre
  mark(9, 9, 2);
  out.add(EB(BType.townHall, 9, 9, levelFor(BType.townHall)));

  // inner ring first, outer ring last
  const order = [
    [BType.armyHall, 2, 5],
    [BType.coinHall, 2, 5],
    [BType.foodHall, 2, 5],
    [BType.coinMine, 2, 6],
    [BType.foodFarm, 2, 6],
    [BType.archerTower, 3, 7],
    [BType.cannon, 3, 7],
  ];
  for (final o in order) {
    final t = o[0] as BType;
    final n = v.counts[t] ?? 0;
    for (var i = 0; i < n; i++) {
      place(t, o[1] as int, o[2] as int);
    }
  }
  return out;
}

// ------------------------------------------- the 10 hand-made villages

const List<EnemyVillage> _firstVillages = [
  EnemyVillage(
    name: 'Mudwater Hamlet',
    ruler: 'Chief Mudfoot',
    rating: 'Easy',
    level: 1,
    coin: 150,
    food: 120,
    grassA: 0xFF7CB342,
    grassB: 0xFF8BC34A,
    counts: {BType.coinMine: 2, BType.foodFarm: 2, BType.armyHall: 1},
    army: {UType.swordsman: 2},
    seed: 11,
  ),
  EnemyVillage(
    name: 'Pinewood Camp',
    ruler: 'Ranger Elm',
    rating: 'Easy',
    level: 1,
    coin: 250,
    food: 200,
    grassA: 0xFF689F38,
    grassB: 0xFF74AA42,
    counts: {
      BType.coinMine: 2,
      BType.foodFarm: 2,
      BType.armyHall: 1,
      BType.archerTower: 1,
    },
    army: {UType.swordsman: 3, UType.spearman: 1},
    seed: 22,
  ),
  EnemyVillage(
    name: 'Stonebridge',
    ruler: 'Baron Flint',
    rating: 'Medium',
    level: 2,
    coin: 350,
    food: 280,
    grassA: 0xFF7CA85A,
    grassB: 0xFF88B565,
    counts: {
      BType.coinMine: 2,
      BType.foodFarm: 2,
      BType.coinHall: 1,
      BType.armyHall: 1,
      BType.archerTower: 1,
      BType.cannon: 1,
    },
    army: {UType.swordsman: 3, UType.spearman: 2, UType.archer: 1},
    seed: 33,
  ),
  EnemyVillage(
    name: 'Redfang Fort',
    ruler: 'Warlord Redfang',
    rating: 'Medium',
    level: 2,
    coin: 500,
    food: 400,
    grassA: 0xFF9E8A52,
    grassB: 0xFFA9965C,
    counts: {
      BType.coinMine: 2,
      BType.foodFarm: 2,
      BType.coinHall: 1,
      BType.foodHall: 1,
      BType.armyHall: 1,
      BType.archerTower: 1,
      BType.cannon: 2,
    },
    army: {UType.swordsman: 4, UType.spearman: 3, UType.archer: 2},
    seed: 44,
  ),
  EnemyVillage(
    name: 'Ironhold',
    ruler: 'Lady Ironhand',
    rating: 'Hard',
    level: 3,
    coin: 700,
    food: 550,
    grassA: 0xFF7D8F6A,
    grassB: 0xFF879974,
    counts: {
      BType.coinMine: 3,
      BType.foodFarm: 2,
      BType.coinHall: 1,
      BType.foodHall: 1,
      BType.armyHall: 1,
      BType.archerTower: 2,
      BType.cannon: 2,
    },
    army: {
      UType.swordsman: 4,
      UType.spearman: 3,
      UType.archer: 3,
      UType.artillery: 1,
    },
    seed: 55,
  ),
  EnemyVillage(
    name: 'Sandstorm Bazaar',
    ruler: 'Sultan Zahir',
    rating: 'Hard',
    level: 4,
    coin: 900,
    food: 700,
    grassA: 0xFFD7B56D,
    grassB: 0xFFDFC07C,
    counts: {
      BType.coinMine: 3,
      BType.foodFarm: 3,
      BType.coinHall: 1,
      BType.foodHall: 1,
      BType.armyHall: 2,
      BType.archerTower: 2,
      BType.cannon: 3,
    },
    army: {
      UType.swordsman: 4,
      UType.spearman: 3,
      UType.archer: 3,
      UType.cavalry: 2,
      UType.artillery: 1,
    },
    seed: 66,
  ),
  EnemyVillage(
    name: 'Frostpeak Keep',
    ruler: 'Ice Queen Skadi',
    rating: 'Very hard',
    level: 5,
    coin: 1200,
    food: 900,
    grassA: 0xFFCFE3EC,
    grassB: 0xFFDDEDF4,
    counts: {
      BType.coinMine: 3,
      BType.foodFarm: 3,
      BType.coinHall: 1,
      BType.foodHall: 1,
      BType.armyHall: 2,
      BType.archerTower: 3,
      BType.cannon: 3,
    },
    army: {
      UType.swordsman: 5,
      UType.spearman: 4,
      UType.archer: 4,
      UType.cavalry: 2,
      UType.elephant: 1,
      UType.artillery: 2,
    },
    seed: 77,
  ),
  EnemyVillage(
    name: 'Emerald Dominion',
    ruler: 'Dragon Tamer Vex',
    rating: 'Very hard',
    level: 6,
    coin: 1500,
    food: 1150,
    grassA: 0xFF2E7D4F,
    grassB: 0xFF378A58,
    counts: {
      BType.coinMine: 3,
      BType.foodFarm: 3,
      BType.coinHall: 2,
      BType.foodHall: 1,
      BType.armyHall: 2,
      BType.archerTower: 3,
      BType.cannon: 4,
    },
    army: {
      UType.swordsman: 5,
      UType.spearman: 4,
      UType.archer: 5,
      UType.cavalry: 3,
      UType.elephant: 2,
      UType.dragon: 1,
      UType.artillery: 2,
    },
    seed: 88,
  ),
  EnemyVillage(
    name: 'Shadow Citadel',
    ruler: 'Lord Umbra',
    rating: 'Brutal',
    level: 7,
    coin: 1900,
    food: 1450,
    grassA: 0xFF4E4660,
    grassB: 0xFF584F6C,
    counts: {
      BType.coinMine: 4,
      BType.foodFarm: 3,
      BType.coinHall: 2,
      BType.foodHall: 2,
      BType.armyHall: 2,
      BType.archerTower: 4,
      BType.cannon: 4,
    },
    army: {
      UType.swordsman: 6,
      UType.spearman: 5,
      UType.archer: 6,
      UType.cavalry: 4,
      UType.elephant: 3,
      UType.dragon: 2,
      UType.artillery: 3,
    },
    seed: 99,
  ),
  EnemyVillage(
    name: 'Dragon Throne',
    ruler: 'Emperor Drakon',
    rating: 'Brutal',
    level: 9,
    coin: 2500,
    food: 2000,
    grassA: 0xFF8E3B2F,
    grassB: 0xFF9A4538,
    counts: {
      BType.coinMine: 4,
      BType.foodFarm: 4,
      BType.coinHall: 2,
      BType.foodHall: 2,
      BType.armyHall: 3,
      BType.archerTower: 5,
      BType.cannon: 5,
    },
    army: {
      UType.swordsman: 8,
      UType.spearman: 6,
      UType.archer: 8,
      UType.cavalry: 5,
      UType.elephant: 4,
      UType.dragon: 3,
      UType.artillery: 4,
      UType.king: 1,
    },
    seed: 1010,
  ),
];

// ------------------------------------------------ 90 more villages (by code)
//
// The 10 villages above are hand-made. The generator below makes 90 more,
// from level 1 up to level 12, and everything is sorted by difficulty so the
// raid list gets harder as you scroll down. Want more? Change the 90.

final List<EnemyVillage> villages = _allVillages(90);

List<EnemyVillage> _allVillages(int extra) {
  final all = [..._firstVillages, ..._makeVillages(extra)];
  all.sort((a, b) {
    final c = a.level.compareTo(b.level);
    if (c != 0) return c;
    final d = a.coin.compareTo(b.coin);
    if (d != 0) return d;
    return a.seed.compareTo(b.seed);
  });
  return all;
}

// ================================================== ENDLESS MODE
//
// The 100 villages above are the "campaign". After that the sea never ends:
// villageAt(i) makes village i from its number (same number = same village
// every time), so the player can sail forever.
//
// What keeps it fun for ever (change the numbers to taste):
//  * a WAVE of 5: breather, normal, normal, hard, BOSS. So there is always an
//    easier village coming after a hard one. No wall.
//  * the power curve grows fast at first and then flattens out (max +50%),
//    so it stays beatable as long as the player keeps upgrading.
//  * the loot keeps growing, so every village feels worth more than the last.
//  * every 10th village is a treasure village (see winBonus).
//  * tired defenders: if you lose, the next try is a bit easier (raidMercy).

/// Stars needed to WIN a village and open the next one.
/// 2 = Town Hall destroyed + half of the village. Set it to 3 if you want the
/// player to destroy everything.
const int winStars = 2;

/// Number of villages in the campaign (before the endless part starts).
int get campaignCount => villages.length;

final Map<int, EnemyVillage> _endlessCache = {};

/// Village number [i] (0 = the first one). Works for any number.
EnemyVillage villageAt(int i) {
  if (i < villages.length) return villages[i];
  return _endlessCache.putIfAbsent(i, () => _endlessVillage(i));
}

/// The first village the player has not won yet = the only one they can
/// attack. Villages must be won one by one: no jumping.
int raidFrontier(Map<int, int> stars) {
  var i = 0;
  while ((stars[i] ?? 0) >= winStars) {
    i++;
  }
  return i;
}

/// How many times the player lost against each village (for raidMercy).
final Map<int, int> raidFails = {};

/// 1.0 = normal. Every lost fight makes the defenders 8% weaker for the next
/// try (never below 68%), so a player can not get stuck for ever.
double raidMercy(int i) => 1 - 0.08 * min(4, raidFails[i] ?? 0);

/// Extra loot (as a part of the village loot) the first time it is won.
double winBonus(int index, int oldStars, int newStars) {
  var m = 0.0;
  if (oldStars < winStars && newStars >= winStars) {
    m += 0.25; // victory bonus
    if (newStars >= 3) m += 0.25; // perfect bonus
    if ((index + 1) % 10 == 0) m += 1.0; // treasure village
  }
  return m;
}

const _endPrefixes = [
  'Amber', 'Ash', 'Black', 'Bright', 'Cinder', 'Crow', 'Dawn', 'Dusk',
  'Elder', 'Fern', 'Gold', 'Grim', 'Hollow', 'Iron', 'Jade', 'Moon',
  'Oak', 'Raven', 'Silver', 'Storm', 'Thorn', 'Wolf', //
];
const _endSuffixes = [
  'Haven', 'Hold', 'Reach', 'Vale', 'Watch', 'Ford', 'Gate', 'Rock',
  'Moor', 'Spire', 'Landing', //
];
const _endTitles = [
  'Chief', 'Baron', 'Lady', 'Lord', 'Captain', 'Warden', 'Duke',
  'Countess', 'Warlord', 'Queen', //
];
const _endRulers = [
  'Ash', 'Bram', 'Cato', 'Dara', 'Edda', 'Fenn', 'Gorm', 'Hale', 'Ivo',
  'Jora', 'Kael', 'Lira', 'Mord', 'Nessa', 'Orin', 'Pike', 'Quill',
  'Rhea', 'Sven', 'Tarn', 'Ulla', 'Vance', 'Wren', 'Yara', 'Zane', //
];
const _bossNames = [
  'Dread', 'Doom', 'Blood', 'Night', 'Skull', 'Thunder', 'Ruin', //
];

EnemyVillage _endlessVillage(int i) {
  final k = i - villages.length; // 0 = the first endless village
  final rng = Random(900000 + i * 7919);
  const l = 12; // buildings stay at the top level

  final step = k % 5; // 0 breather, 1-2 normal, 3 hard, 4 boss
  final boss = step == 4;
  const waveMul = [0.85, 1.0, 1.0, 1.1, 1.2];

  // grows fast at first, flattens out at +50%
  final curve = 1 + 0.5 * (1 - exp(-k / 80));
  final power = curve * waveMul[step];

  // a few more defenders as you go (up to 2x), more in a boss village
  final crowd = (1 + min(1.0, k / 150)) * (boss ? 1.25 : 1.0);
  final loot = (1 + k * 0.02) * (boss ? 1.5 : 1.0);
  final jit = rng.nextInt(2);
  final theme = _grassThemes[rng.nextInt(_grassThemes.length)];

  int round50(num v) => (v / 50).round() * 50;
  int n(num v, int lo, int hi) => min(hi, max(lo, v.round()));
  int c(num v, int lo, int hi) => n(v * crowd, lo, hi);

  final coin = round50(
    (150 + 290 * (l - 1)) * loot * (0.9 + rng.nextDouble() * 0.2),
  );
  final food = round50(coin * 0.8);

  final counts = <BType, int>{
    BType.coinMine: 5,
    BType.foodFarm: 5,
    BType.coinHall: 2,
    BType.foodHall: 2,
    BType.armyHall: 3,
    BType.archerTower: n(5 + jit + (boss ? 1 : 0), 0, 6),
    BType.cannon: n(5 + jit + (boss ? 1 : 0), 0, 6),
  };

  final army = <UType, int>{
    UType.swordsman: c(9 + rng.nextInt(2), 1, 30),
    UType.spearman: c(6, 1, 20),
    UType.archer: c(8, 1, 24),
    UType.rifleman: c(5, 1, 16),
    UType.artillery: c(4, 1, 12),
    UType.cavalry: c(5, 1, 16),
    UType.elephant: c(4, 1, 12),
    UType.dragon: c(3, 1, 10),
    UType.king: 1,
    UType.queen: 1,
  };

  final p = _endPrefixes[rng.nextInt(_endPrefixes.length)];
  final s = _endSuffixes[rng.nextInt(_endSuffixes.length)];
  final round = k ~/ 242; // names repeat after a while: add a number
  final base = '$p $s${round > 0 ? ' ${round + 1}' : ''}';

  return EnemyVillage(
    name: boss ? '${_bossNames[rng.nextInt(_bossNames.length)]} $s' : base,
    ruler: boss
        ? 'Boss ${_endRulers[rng.nextInt(_endRulers.length)]}'
        : '${_endTitles[rng.nextInt(_endTitles.length)]} '
              '${_endRulers[rng.nextInt(_endRulers.length)]}',
    rating: boss ? 'Boss' : 'Legendary',
    level: l,
    coin: coin,
    food: food,
    grassA: theme[0],
    grassB: theme[1],
    counts: counts,
    army: army,
    seed: 900000 + i * 37,
    power: power,
    boss: boss,
  );
}

// ground colors: [dark, light]
const List<List<int>> _grassThemes = [
  [0xFF6FA84A, 0xFF7CB357], // meadow
  [0xFF5B9A5F, 0xFF67A66B], // forest
  [0xFFD7B56D, 0xFFDFC07C], // desert
  [0xFFCFE3EC, 0xFFDDEDF4], // snow
  [0xFF9E8A52, 0xFFA9965C], // dry plains
  [0xFF7D8F6A, 0xFF879974], // sage
  [0xFF4E4660, 0xFF584F6C], // shadow
  [0xFF8E3B2F, 0xFF9A4538], // volcano
  [0xFF2E7D4F, 0xFF378A58], // emerald
  [0xFF6B8E9E, 0xFF779AAA], // lake
  [0xFFB08968, 0xFFBC9575], // clay
  [0xFF5D6B3A, 0xFF69774A], // olive
];

List<EnemyVillage> _makeVillages(int count) {
  const prefixes = [
    'Amber', 'Ash', 'Black', 'Bright', 'Cinder', 'Crow', 'Dawn', 'Dusk',
    'Elder', 'Fern', 'Gold', 'Grim', 'Hollow', 'Iron', 'Jade', 'Moon',
    'Oak', 'Raven', 'Silver', 'Storm', 'Thorn', 'Wolf', //
  ];
  const suffixes = [
    'Haven', 'Hold', 'Reach', 'Vale', 'Watch', 'Ford', 'Gate', 'Rock',
    'Moor', 'Spire', 'Landing', //
  ];
  const titles = [
    'Chief', 'Baron', 'Lady', 'Lord', 'Captain', 'Warden', 'Duke',
    'Countess', 'Warlord', 'Queen', //
  ];
  const rulerNames = [
    'Ash', 'Bram', 'Cato', 'Dara', 'Edda', 'Fenn', 'Gorm', 'Hale', 'Ivo',
    'Jora', 'Kael', 'Lira', 'Mord', 'Nessa', 'Orin', 'Pike', 'Quill',
    'Rhea', 'Sven', 'Tarn', 'Ulla', 'Vance', 'Wren', 'Yara', 'Zane', //
  ];

  // 22 x 11 = 242 different names, shuffled the same way every time
  final names = <String>[
    for (final p in prefixes)
      for (final s in suffixes) '$p $s',
  ]..shuffle(Random(5));
  final rng = Random(2024);

  String rating(int l) {
    if (l <= 1) return 'Easy';
    if (l == 2) return 'Medium';
    if (l <= 4) return 'Hard';
    if (l <= 6) return 'Very hard';
    if (l <= 9) return 'Brutal';
    return 'Legendary';
  }

  int round50(num v) => (v / 50).round() * 50;
  int n(num v, int lo, int hi) => min(hi, max(lo, v.round()));

  final out = <EnemyVillage>[];
  for (var k = 0; k < count; k++) {
    final p = count > 1 ? k / (count - 1) : 0.0; // 0 = easiest, 1 = hardest
    final l = 1 + (p * 11).round(); // level 1 .. 12
    final jit = rng.nextInt(2); // a little variety between neighbours
    final theme = _grassThemes[rng.nextInt(_grassThemes.length)];

    final coin = max(
      200,
      round50((150 + 290 * (l - 1)) * (0.85 + rng.nextDouble() * 0.3)),
    );
    final food = round50(coin * 0.8);

    final counts = <BType, int>{
      BType.coinMine: n(2 + l ~/ 4 + jit, 2, 5),
      BType.foodFarm: n(2 + l ~/ 4 + jit, 2, 5),
      BType.coinHall: l >= 7 ? 2 : (l >= 2 ? 1 : 0),
      BType.foodHall: l >= 8 ? 2 : (l >= 4 ? 1 : 0),
      BType.armyHall: l >= 8 ? 3 : (l >= 4 ? 2 : 1),
      BType.archerTower: n(l * 0.5 + jit, 0, 6),
      BType.cannon: n((l - 1) * 0.5 + jit, 0, 6),
    }..removeWhere((_, v) => v <= 0);

    final army = <UType, int>{
      UType.swordsman: n(1 + l * 0.7 + rng.nextInt(2), 1, 12),
      UType.spearman: n((l + 1) * 0.5, 1, 8),
      if (l >= 2) UType.archer: n(l * 0.7, 1, 10),
      if (l >= 3) UType.rifleman: n((l - 2) * 0.5, 1, 6),
      if (l >= 3) UType.artillery: n((l - 1) * 0.4, 1, 5),
      if (l >= 4) UType.cavalry: n((l - 2) * 0.5, 1, 6),
      if (l >= 5) UType.elephant: n((l - 3) * 0.4, 1, 5),
      if (l >= 6) UType.dragon: n((l - 4) * 0.4, 1, 4),
      if (l >= 10) UType.king: 1,
      if (l >= 11) UType.queen: 1,
    };

    out.add(
      EnemyVillage(
        name: names[k],
        ruler:
            '${titles[rng.nextInt(titles.length)]} '
            '${rulerNames[rng.nextInt(rulerNames.length)]}',
        rating: rating(l),
        level: l,
        coin: coin,
        food: food,
        grassA: theme[0],
        grassB: theme[1],
        counts: counts,
        army: army,
        seed: 5000 + k * 37,
      ),
    );
  }
  return out;
}

// ---------------------------------------------------------------- live things

class Fighter {
  Fighter(
    this.type,
    this.enemy,
    this.x,
    this.y, {
    double hpMul = 1,
    double dmgMul = 1,
    this.level = 1, // only the King / Queen use it
  }) : st = ustats[type]!,
       maxHp =
           ustats[type]!.hp *
           hpMul *
           (isRuler(type) ? rulerHpMul(level) : 1) *
           (enemy ? 1 : UnitTraining.hpMul(type)),
       dmg =
           ustats[type]!.dmg *
           dmgMul *
           (isRuler(type) ? rulerDmgMul(level) : 1) *
           (enemy ? 1 : UnitTraining.dmgMul(type)) {
    hp = maxHp;
    homeX = x;
    homeY = y;
  }

  final int level;
  final UType type;
  final bool enemy; // true = defender, false = your troop
  final UStat st;
  double x, y;
  late double homeX, homeY;
  final double maxHp, dmg;
  late double hp;

  // a blow / shot that has started but has not landed yet
  double strikeT = -1; // seconds until it lands (-1 = nothing pending)
  Fighter? strikeTf; // who it was aimed at...
  EBuilding? strikeTb; // ...or which building

  Fighter? tf; // current target: a unit...
  EBuilding? tb; // ...or a building
  EBuilding? lastBlocker;
  double cdLeft = 0.3;
  double retarget = 0;
  double bestD = 1e9;
  double progressT = 0;

  // drawing helpers
  double walk = 0;
  double act = -1; // 0..1 attack animation, -1 = none
  double aim = 0; // weapon angle while shooting (see weaponAim)
  double age = 0;
  double hitT = 0; // red flash after being hit
  double healT = 0; // green glow after the Queen mended it
  double deathT = -1; // >= 0 once dead (fades out)
  bool flip = false;
  bool moving = false;
  double? landX, landY; // just off the ship: walking to the map edge here

  // anti-stuck: watches whether a walking unit really gets anywhere
  bool wantMove = false; // true when it tried to walk during this step
  double wantX = 0, wantY = 0; // the way it wanted to go (unit vector)
  double chkT = 0, chkX = 0, chkY = 0; // progress check clock / last place
  int stuckN = 0; // how many checks in a row it did not get anywhere
  double escT = 0, escX = 0, escY = 0; // > 0: walking an escape heading
  double ghostT = 0; // > 0: slips past everything (last resort)
  int detour = 0; // +1 / -1: which side it walks around an obstacle

  bool get alive => hp > 0;
  bool get flying => type == UType.dragon;
}

class EBuilding {
  EBuilding(this.type, this.x, this.y, this.level)
    : size = bsize(type),
      maxHp = bhp(type, level) {
    hp = maxHp;
  }
  final BType type;
  final int x, y, level, size;
  final double maxHp;
  late double hp;
  int coin = 0, food = 0; // loot you get when it falls
  bool destroyed = false;
  double hitT = 0;
  double cdLeft = 0;
  double aim = 0; // direction the cannon / tower looks (drawing)
  bool facing = false; // true once it has turned toward an enemy
  double act = -1; // archer on the tower: draw / release animation 0..1
  double shotAge = 99; // cannon: seconds since it fired (muzzle flash, recoil)
  double strikeT = -1; // archer: seconds until the arrow leaves the bow
  Fighter? strikeTarget; // who the archer is drawing the bow on

  double get cx => (x + size / 2) * cell;
  double get cy => (y + size / 2) * cell;
  double get half => size * cell / 2 - 4;
  bool get defense => isDefense(type);
}

/// A point on the map (world pixels).
class Tip {
  const Tip(this.x, this.y);
  final double x, y;
}

/// Pivot of the weapon on the 100 x 100 sprite (facing right) and the weapon
/// tip relative to that pivot when it points straight ahead.
class _Rig {
  const _Rig(this.px, this.py, this.len, this.ty, this.size, this.base);
  final double px, py; // pivot on the sprite
  final double len, ty; // tip offset along / across the weapon
  final double size; // sprite size in world px
  final double base; // resting angle of the weapon (radians)
}

_Rig? _rigOf(UType type) {
  switch (type) {
    case UType.archer:
      return const _Rig(62, 50, 18, 0, 30, 0); // just in front of the bow
    case UType.rifleman:
      return const _Rig(60, 52, 46, -1, 30, 0); // end of the rifle barrel
    case UType.artillery:
      return const _Rig(52, 58, 49, 0, 40, -0.12); // muzzle of the little gun
    default:
      return null;
  }
}

/// Angle (sprite space: facing right, positive = down) the weapon must have to
/// point at ([tx], [ty]). Together with the left / right flip this covers the
/// full 360 degrees.
double weaponAim(
  UType type,
  double x,
  double y,
  bool flip,
  double tx,
  double ty,
) {
  final r = _rigOf(type);
  if (r == null) return 0;
  final k = r.size / 100;
  final wx = x - r.size / 2 + (flip ? 100 - r.px : r.px) * k;
  final wy = y + 1 - r.size * 0.93 + r.py * k;
  final dx = (tx - wx) * (flip ? -1 : 1);
  final dy = ty - wy;
  return atan2(dy, dx) - r.base;
}

/// Where a shot leaves a unit: the bow of an archer, the barrel of a rifle or
/// the muzzle of a field gun, turned by [aim]. ([x], [y]) = where the unit
/// stands, [flip] = it faces left.
Tip weaponTip(UType type, double x, double y, bool flip, [double aim = 0]) {
  final r = _rigOf(type);
  if (r == null) return Tip(x, y - 14);
  final a = aim + r.base;
  final ax = r.px + r.len * cos(a) - r.ty * sin(a);
  final ay = r.py + r.len * sin(a) + r.ty * cos(a);
  final k = r.size / 100;
  final px = x - r.size / 2 + (flip ? 100 - ax : ax) * k;
  final py = y + 1 - r.size * 0.93 + ay * k;
  return Tip(px, py);
}

class Shot {
  Shot(this.x1, this.y1, this.x2, this.y2, this.kind, this.dur);
  final double x1, y1; // SCREEN position (isometric) where the shot starts
  double x2, y2; // SCREEN position of the target, it follows it while it flies
  final int kind; // 0 arrow, 1 cannon ball, 2 fire, 3 rifle bullet
  final double dur;
  double t = 0;
  bool landed = false;
  Tip? Function()? follow; // where the target is now (null = it is gone)
  void Function()? onHit; // the damage: runs when the shot lands
}

class Puff {
  Puff(this.x, this.y, this.big);
  final double x, y;
  final bool big;
  double t = 0;
}

class Popup {
  Popup(this.x, this.y, this.coin, this.amount);
  final double x, y;
  final bool coin;
  final int amount;
  double t = 0;
}

enum Fx { hit, arrow, rifle, cannon, roar, boom, loot, drop, die }

class BattleResult {
  BattleResult({
    required this.village,
    required this.coin,
    required this.food,
    required this.percent,
    required this.stars,
    required this.lost,
    required this.practice,
    this.kingDied = false,
    this.consortDown = false,
  });
  final bool kingDied; // your ruler fell: game over
  final bool consortDown; // your other royal fell: wounded, comes back
  final int village;
  final int coin, food;
  final int percent, stars;
  final Map<UType, int> lost;
  final bool practice;
}

// ------------------------------------------------------------------ the fight

class BattleSim {
  BattleSim(this.village, Map<UType, int> army, {int? seed})
    : rng = Random(seed ?? 7) {
    UnitTraining.startDeal();
    reserve = {for (final e in army.entries) e.key: e.value};
    for (final e in buildLayout(village)) {
      buildings.add(EBuilding(e.type, e.x, e.y, e.level));
    }
    _splitLoot();
    _placeDefenders();
  }

  final EnemyVillage village;
  final Random rng;
  final List<EBuilding> buildings = [];
  final List<Fighter> fighters = [];
  final List<Shot> shots = [];
  final List<Puff> puffs = [];
  final List<Popup> popups = [];
  final List<Fx> fx = []; // the screen plays these sounds, then clears them
  late final Map<UType, int> reserve; // your troops not dropped yet
  final Map<UType, int> lost = {};
  final List<UType> queue = []; // troops waiting to leave the gate
  double _queueT = 0;

  // ---- your ship (sails on the river; x follows the river, y is its place)
  double shipY = shipStartY;
  double get shipX => VillageBackdrop.riverX(shipY) + 14;
  bool shipArrived = !shipSupport; // false while it first sails in
  bool shipSailing = false; // true while it moves (for the drawing)
  double shipHp = shipMaxHp;
  // one reload timer and one muzzle-flash timer for every cannon (they are
  // started a little apart, so the ship fires one after the other)
  final List<double> shipCd = List.generate(
    shipCannons,
    (i) => 0.4 + i * shipFireCd / shipCannons,
  );
  final List<double> shipShot = List.filled(shipCannons, 99.0);
  // where the cannons aim right now (screen point), for the drawing
  bool shipAiming = false;
  double shipAimX = 0, shipAimY = 0;
  double shipHitT = 0; // white flash after being hit
  double shipSinkT = -1; // >= 0 once the ship has sunk
  double shipIdleT = 0; // seconds with nothing in reach
  bool get shipAlive => shipSupport && shipHp > 0;

  double time = 0; // seconds since the first drop
  double hide = 0; // 0..1: miners and farmers hide once the fight starts
  bool started = false;
  bool over = false;
  bool kingFell = false; // YOUR ruler (the one you chose) was killed: game over
  bool consortFell = false; // your other royal was beaten (not lost for good)

  // the King's and the Queen's shared clock (see royalCycle)
  double royalT = 0;
  bool royalBeat = false; // true for the one step in which a new beat starts
  int _beat = -1;
  double? _royalPx; // where the first royal dropped: the other lands next to it
  int coinLoot = 0, foodLoot = 0;
  int destroyed = 0;

  double get timeLeft => max(0, battleTimeLimit - time);
  int get percent =>
      buildings.isEmpty ? 0 : destroyed * 100 ~/ buildings.length;
  bool get townHallDown =>
      buildings.any((b) => b.type == BType.townHall && b.destroyed);
  int get stars {
    var s = 0;
    if (percent >= 50) s++;
    if (townHallDown) s++;
    if (percent >= 100) s++;
    return s;
  }

  int get reserveCount => reserve.values.fold(0, (a, b) => a + b);
  int get playersAlive => fighters.where((f) => !f.enemy && f.alive).length;

  // ---- setup

  void _splitLoot() {
    double wCoin(BType t) => t == BType.townHall
        ? 3
        : t == BType.coinHall
        ? 3
        : t == BType.coinMine
        ? 2
        : 0;
    double wFood(BType t) => t == BType.townHall
        ? 3
        : t == BType.foodHall
        ? 3
        : t == BType.foodFarm
        ? 2
        : 0;
    final tc = buildings.fold(0.0, (a, b) => a + wCoin(b.type));
    final tf = buildings.fold(0.0, (a, b) => a + wFood(b.type));
    for (final b in buildings) {
      if (tc > 0) b.coin = (village.coin * wCoin(b.type) / tc).round();
      if (tf > 0) b.food = (village.food * wFood(b.type) / tf).round();
    }
  }

  void _placeDefenders() {
    final th = buildings.firstWhere((b) => b.type == BType.townHall);
    // Enemy defenders use exactly the same stats as your own troops (ustats).
    // power is 1.0 for the 100 normal villages. Endless villages (and tired
    // defenders after you lost) change it.
    final hpMul = village.power;
    final dmgMul = 1 + (village.power - 1) * 0.6;
    for (final e in village.army.entries) {
      for (var i = 0; i < e.value; i++) {
        var px = th.cx, py = th.cy + 60;
        for (var k = 0; k < 40; k++) {
          final ang = rng.nextDouble() * 2 * pi;
          final rad = 55 + rng.nextDouble() * 85;
          final x = th.cx + cos(ang) * rad;
          final y = th.cy + sin(ang) * rad;
          if (x > 30 &&
              y > 30 &&
              x < worldPx - 30 &&
              y < worldPx - 30 &&
              blockerAt(x, y) == null) {
            px = x;
            py = y;
            break;
          }
        }
        fighters.add(
          Fighter(
            e.key,
            true,
            px,
            py,
            hpMul: hpMul,
            dmgMul: dmgMul,
            level: enemyRulerLevel(village.level),
          ),
        );
      }
    }
  }

  // ---- queries

  EBuilding? blockerAt(double px, double py) {
    for (final b in buildings) {
      if (b.destroyed) continue;
      if (px > b.x * cell + 4 &&
          px < (b.x + b.size) * cell - 4 &&
          py > b.y * cell + 4 &&
          py < (b.y + b.size) * cell - 4) {
        return b;
      }
    }
    return null;
  }

  /// Troops may only be dropped in the 2-cell band around the map edge.
  bool inDropZone(double px, double py) {
    const m = 2 * cell;
    if (px < 8 || py < 8 || px > worldPx - 8 || py > worldPx - 8) return false;
    return (px < m || py < m || px > worldPx - m || py > worldPx - m) &&
        blockerAt(px, py) == null;
  }

  // ---- deploying

  bool deploy(UType t, double px, double py) {
    if ((reserve[t] ?? 0) <= 0 || over) return false;
    if (!inDropZone(px, py)) return false;
    reserve[t] = reserve[t]! - 1;
    fighters.add(Fighter(t, false, px, py, level: rulerLevel));
    started = true;
    return true; // the screen plays the drop sound itself (inside the tap)
  }

  /// Sends everything that is left (the King only if [includeKing]), one troop every 0.2 s along the bottom.
  void deployAll({bool includeKing = true}) {
    for (final t in sendOrder) {
      if (isRuler(t) && !includeKing) continue; // the royals stay home
      for (var i = 0; i < (reserve[t] ?? 0); i++) {
        queue.add(t);
      }
      reserve[t] = 0;
    }
    if (queue.isNotEmpty) started = true;
  }

  // ---- the main step

  void step(double dt) {
    _effects(dt);
    if (over) return;
    if (started) time += dt;
    if (started) hide = min(1.0, hide + dt * 2);
    royalT += dt;
    final beat = (royalT / royalCycle).floor();
    royalBeat = beat != _beat;
    _beat = beat;

    if (queue.isNotEmpty && shipArrived) {
      _queueT -= dt;
      if (_queueT <= 0) {
        _queueT = 0.2;
        final t = queue.removeAt(0);
        if (!shipSupport) {
          var px = 90 + rng.nextDouble() * (worldPx - 180);
          if (isRuler(t)) {
            // the King and the Queen leave the ship side by side
            final other = _royalPx;
            if (other != null) {
              px = (other + 28).clamp(60.0, worldPx - 60).toDouble();
              _royalPx = null;
            } else {
              _royalPx = px.clamp(60.0, worldPx - 100).toDouble();
              px = _royalPx!;
            }
          }
          fighters.add(Fighter(t, false, px, worldPx - 26, level: rulerLevel));
        } else {
          // everybody leaves the ship on the river and walks over the bank
          // onto the map (y = where on the left edge they come ashore)
          var py = (shipY + (rng.nextDouble() - 0.5) * 110)
              .clamp(60.0, worldPx - 60)
              .toDouble();
          if (isRuler(t)) {
            // the King and the Queen leave the ship side by side
            final other = _royalPx;
            if (other != null) {
              py = (other + 28).clamp(60.0, worldPx - 60).toDouble();
              _royalPx = null;
            } else {
              py = shipY.clamp(60.0, worldPx - 100).toDouble();
              _royalPx = py;
            }
          }
          final f = shipAlive
              ? (Fighter(t, false, shipX, shipY, level: rulerLevel)
                  ..landX = 26
                  ..landY = py)
              : Fighter(t, false, 26, py, level: rulerLevel);
          fighters.add(f);
        }
        fx.add(Fx.drop);
      }
    }

    for (final f in fighters) {
      if (!f.alive) {
        f.deathT += dt;
        continue;
      }
      f.wantMove = false;
      _updateFighter(f, dt);
      _watchStuck(f, dt);
    }
    _separate();
    for (final b in buildings) {
      if (!b.destroyed) _updateDefense(b, dt);
    }
    _updateShip(dt);
    fighters.removeWhere((f) => !f.alive && f.deathT > 0.7);

    if (started) _checkEnd();
  }

  // ---- isometric helpers: where things are on the screen
  double _liftOf(Fighter f) => f.flying ? 16.0 : 0.0;

  /// The chest of a soldier on the screen (what the arrows aim for).
  Tip _fScr(Fighter t) => Tip(isoX(t.x, t.y), isoY(t.x, t.y) - 10 - _liftOf(t));

  /// The middle of a building on the screen (a little above the ground).
  Tip _bScr(EBuilding b) =>
      Tip(isoX(b.cx, b.cy), isoY(b.cx, b.cy) - bIconSize(b.size) * 0.35);

  /// Angle the weapon of [f] needs to point at the screen point ([sx], [sy]).
  double _aimAtScr(Fighter f, double sx, double sy) => weaponAim(
    f.type,
    isoX(f.x, f.y),
    isoY(f.x, f.y) - _liftOf(f),
    f.flip,
    sx,
    sy,
  );

  /// Where the shot leaves the weapon of [f], on the screen.
  Tip _tipOf(Fighter f) => weaponTip(
    f.type,
    isoX(f.x, f.y),
    isoY(f.x, f.y) - _liftOf(f),
    f.flip,
    f.aim,
  );

  void _effects(double dt) {
    for (final s in List<Shot>.of(shots)) {
      s.t += dt;
      final at = s.follow?.call();
      if (at != null) {
        s.x2 = at.x;
        s.y2 = at.y;
      }
      if (s.t >= s.dur && !s.landed) {
        s.landed = true;
        if (!over) s.onHit?.call(); // the damage lands with the shot
      }
    }
    shots.removeWhere((s) => s.t >= s.dur);
    for (final p in puffs) {
      p.t += dt;
    }
    puffs.removeWhere((p) => p.t >= 1.2);
    for (final p in popups) {
      p.t += dt;
    }
    popups.removeWhere((p) => p.t >= 1.6);
    for (final b in buildings) {
      if (b.hitT > 0) b.hitT -= dt;
    }
  }

  void _checkEnd() {
    if (destroyed == buildings.length || time >= battleTimeLimit) {
      over = true;
      return;
    }
    final noTroops = reserveCount == 0 && queue.isEmpty && playersAlive == 0;
    if (!noTroops) return;
    if (!shipSupport) {
      over = true;
      return;
    }
    // every soldier is gone, but the ship fights on until it is sunk (or it
    // has nothing left in reach and sails away)
    if (shipHp > 0) {
      if (shipIdleT >= shipIdleLimit) over = true;
    } else if (shipSinkT >= 1.6) {
      over = true;
    }
  }

  /// Ends the battle right now (the "End battle" button).
  void finish() => over = true;

  // ---- units

  double _dist(double ax, double ay, double bx, double by) {
    final dx = ax - bx, dy = ay - by;
    return sqrt(dx * dx + dy * dy);
  }

  void _updateFighter(Fighter f, double dt) {
    f.age += dt;
    f.cdLeft = max(0, f.cdLeft - dt);
    if (f.hitT > 0) f.hitT -= dt;
    if (f.healT > 0) f.healT -= dt;
    if (f.act >= 0) {
      f.act += dt / max(0.5, f.st.cd);
      if (f.act >= 1) f.act = -1;
    }
    f.moving = false;

    // just stepped off the ship: walks over the river bank onto the map
    final lx = f.landX, ly = f.landY;
    if (lx != null && ly != null) {
      final dx = lx - f.x, dy = ly - f.y;
      final d = sqrt(dx * dx + dy * dy);
      final sp = f.st.speed * walkBoost * dt;
      if (d <= sp + 1) {
        f.x = lx;
        f.y = ly;
        f.landX = null;
        f.landY = null;
      } else {
        f.x += dx / d * sp;
        f.y += dy / d * sp;
        f.moving = true;
        f.walk += dt * f.st.speed * 0.35;
        if (isRuler(f.type)) f.walk = royalT * f.st.speed * 0.35;
        if ((dx - dy).abs() > 1) f.flip = isoLeft(dx, dy);
      }
      return;
    }

    // a blow / shot that is on its way: it lands when the animation says so
    if (f.strikeT >= 0) {
      final stf = f.strikeTf, stb = f.strikeTb;
      final lost =
          (stf != null && !stf.alive) || (stb != null && stb.destroyed);
      if (lost) {
        // the target is gone: lower the weapon instead of hitting thin air
        f.strikeT = -1;
        f.strikeTf = null;
        f.strikeTb = null;
        f.act = -1;
        f.cdLeft = min(f.cdLeft, 0.1);
      } else {
        f.strikeT -= dt;
        final px = stf != null ? stf.x : stb!.cx;
        final py = stf != null ? stf.y : stb!.cy;
        if ((px - f.x - (py - f.y)).abs() > 1) {
          f.flip = isoLeft(px - f.x, py - f.y); // keep facing it
        }
        if (f.st.range > 50) {
          final to = stf != null ? _fScr(stf) : _bScr(stb!);
          f.aim = _aimAtScr(f, to.x, to.y);
        }
        if (f.strikeT <= 0) _release(f);
      }
    }
    f.retarget -= dt;
    if (f.tf != null && !f.tf!.alive) f.tf = null;
    if (f.tb != null && f.tb!.destroyed) f.tb = null;
    if (f.retarget <= 0 || (f.tf == null && f.tb == null)) {
      _pickTarget(f);
      f.retarget = 0.5;
    }

    // while the weapon swings the unit stands still (no sliding around)
    if (f.act >= 0) return;

    double tx, ty, reach;
    if (f.tf != null) {
      tx = f.tf!.x;
      ty = f.tf!.y;
      reach = f.st.range + 6;
    } else if (f.tb != null) {
      tx = f.tb!.cx;
      ty = f.tb!.cy;
      reach = f.st.range + f.tb!.half;
    } else {
      // nothing to do: defenders walk back home
      if (f.enemy) {
        final d = _dist(f.x, f.y, f.homeX, f.homeY);
        if (d > 6) _move(f, (f.homeX - f.x) / d, (f.homeY - f.y) / d, dt, null);
      }
      return;
    }

    final dx = tx - f.x, dy = ty - f.y;
    final d = max(0.001, sqrt(dx * dx + dy * dy));
    if (d <= reach) {
      if ((dx - dy).abs() > 1) f.flip = isoLeft(dx, dy);
      f.progressT = 0;
      f.bestD = 1e9;
      if (f.cdLeft <= 0 && _royalReady(f)) _attack(f);
    } else {
      _move(f, dx / d, dy / d, dt, d);
    }
  }

  /// The King's / Queen's other half (null if it is gone).
  Fighter? _partnerOf(Fighter f) {
    final want = f.type == UType.king ? UType.queen : UType.king;
    for (final o in fighters) {
      if (o.enemy == f.enemy && o.type == want && o.alive) return o;
    }
    return null;
  }

  /// A royal swings only on the beat, so King and Queen strike together. If
  /// the other one is gone it just attacks whenever it is ready.
  bool _royalReady(Fighter f) {
    if (!isRuler(f.type)) return true;
    return _partnerOf(f) == null || royalBeat;
  }

  void _pickTarget(Fighter f) {
    // nearest enemy unit
    Fighter? bf;
    var bd = 1e9;
    for (final o in fighters) {
      if (o.enemy == f.enemy || !o.alive) continue;
      final d = _dist(f.x, f.y, o.x, o.y);
      if (d < bd) {
        bd = d;
        bf = o;
      }
    }

    if (f.enemy) {
      // defenders chase troops that come close, but never far from home
      if (bf != null && bd < 150 && _dist(f.homeX, f.homeY, bf.x, bf.y) < 240) {
        f.tf = bf;
      } else {
        f.tf = null;
      }
      f.tb = null;
      return;
    }

    // the Queen fights whatever the King fights (when she is near him), so
    // both hit the same foe at the same moment
    if (f.type == UType.queen) {
      final k = _partnerOf(f);
      if (k != null &&
          _dist(f.x, f.y, k.x, k.y) < 170 &&
          ((k.tf != null && k.tf!.alive) ||
              (k.tb != null && !k.tb!.destroyed))) {
        f.tf = k.tf;
        f.tb = k.tb;
        return;
      }
    }

    // your troops: fight units that are close, otherwise go for buildings
    final aggro = f.st.range > 60 ? f.st.range + 30 : 110.0;
    if (bf != null && bd <= aggro) {
      f.tf = bf;
      f.tb = null;
      return;
    }
    EBuilding? bb;
    var bs = 1e9;
    for (final b in buildings) {
      if (b.destroyed) continue;
      var d = _dist(f.x, f.y, b.cx, b.cy);
      if (b.defense) d *= 0.55; // troops love to smash defenses first
      if (d < bs) {
        bs = d;
        bb = b;
      }
    }
    if (bb != null) {
      f.tb = bb;
      f.tf = null;
      return;
    }
    f.tf = bf; // no buildings left: hunt the last defenders
    f.tb = null;
  }

  /// Which way leads out of the building the point is inside (null if free).
  List<double>? _exitDir(double x, double y) {
    final b = blockerAt(x, y);
    if (b == null) return null;
    final dl = x - b.x * cell, dr = (b.x + b.size) * cell - x;
    final dt = y - b.y * cell, db = (b.y + b.size) * cell - y;
    final m = min(min(dl, dr), min(dt, db));
    if (m == dl) return [-1.0, 0.0];
    if (m == dr) return [1.0, 0.0];
    if (m == dt) return [0.0, -1.0];
    return [0.0, 1.0];
  }

  /// One walking step of length [sp] in direction (ux, uy) that goes AROUND
  /// buildings instead of pushing against them. Returns true if it moved.
  bool _stepAround(Fighter f, double ux, double uy, double sp) {
    if (f.flying || f.ghostT > 0) {
      f.x += ux * sp;
      f.y += uy * sp;
      return true;
    }
    final out = _exitDir(f.x, f.y);
    if (out != null) {
      // stuck inside a building: walk straight out
      f.x += out[0] * sp * 1.3;
      f.y += out[1] * sp * 1.3;
      return true;
    }
    const look = 26.0; // also check a little further ahead: no corner traps
    const angles = [0.0, 0.6, 1.1, 1.6, 2.2, 3.14159];
    final side = f.detour == 0 ? 1 : f.detour;
    for (var pass = 0; pass < 2; pass++) {
      for (final a in angles) {
        for (final sg in a == 0 ? const [1] : [side, -side]) {
          final ca = cos(a * sg), sa = sin(a * sg);
          final dx = ux * ca - uy * sa, dy = ux * sa + uy * ca;
          final nx = f.x + dx * sp, ny = f.y + dy * sp;
          if (blockerAt(nx, ny) != null) continue;
          if (pass == 0 &&
              blockerAt(f.x + dx * look, f.y + dy * look) != null) {
            continue;
          }
          f.detour = a == 0 ? 0 : sg; // keep to one side until the way is free
          f.x = nx;
          f.y = ny;
          return true;
        }
      }
    }
    return false;
  }

  /// If a walking unit does not get anywhere for a while it tries a
  /// sidestep, then the other side, and as a last resort slips past
  /// everything for a moment, so nobody can stay stuck for ever.
  void _watchStuck(Fighter f, double dt) {
    if (!f.wantMove || f.flying || f.ghostT > 0 || f.act >= 0) {
      f.chkT = 0;
      f.chkX = f.x;
      f.chkY = f.y;
      if (!f.wantMove) f.stuckN = 0;
      return;
    }
    f.chkT += dt;
    if (f.chkT < 0.7) return;
    final moved = _dist(f.x, f.y, f.chkX, f.chkY);
    final expect = f.st.speed * walkBoost * f.chkT;
    f.chkT = 0;
    f.chkX = f.x;
    f.chkY = f.y;
    if (moved >= expect * 0.3) {
      f.stuckN = 0;
      return;
    }
    f.stuckN++;
    final sg = f.stuckN.isOdd ? 1.0 : -1.0;
    if (f.stuckN <= 3) {
      f.escX = -f.wantY * sg;
      f.escY = f.wantX * sg;
      f.escT = 0.6;
    } else {
      f.ghostT = 1.0;
      f.stuckN = 0;
    }
  }

  void _move(Fighter f, double ux, double uy, double dt, double? dToTarget) {
    final sp = f.st.speed * walkBoost * dt;
    f.wantMove = true;
    f.wantX = ux;
    f.wantY = uy;
    if (f.ghostT > 0) f.ghostT -= dt;
    if (f.escT > 0) {
      f.escT -= dt;
      ux = f.escX;
      uy = f.escY;
    }
    final before = f.lastBlocker;
    final moved = _stepAround(f, ux, uy, sp);
    if (!moved) {
      f.lastBlocker = blockerAt(f.x + ux * 6, f.y + uy * 6) ?? before;
    } else {
      final ahead = blockerAt(f.x + ux * 8, f.y + uy * 8);
      if (ahead != null) f.lastBlocker = ahead;
    }
    f.x = f.x.clamp(4.0, worldPx - 4);
    f.y = f.y.clamp(4.0, worldPx - 4);
    if (moved) {
      f.moving = true;
      f.walk += dt * f.st.speed * 0.35;
      // King and Queen share one gait clock: their steps are in unison
      if (isRuler(f.type)) f.walk = royalT * f.st.speed * 0.35;
      if ((ux - uy).abs() > 0.05) f.flip = isoLeft(ux, uy);
    }

    // not getting closer for a while: smash the thing in the way
    if (!f.enemy && dToTarget != null && !f.flying) {
      if (dToTarget < f.bestD - 4) {
        f.bestD = dToTarget;
        f.progressT = 0;
      } else {
        f.progressT += dt;
        final b = f.lastBlocker;
        if (f.progressT > 1.5 && b != null && !b.destroyed) {
          f.tb = b;
          f.tf = null;
          f.retarget = 3;
          f.progressT = 0;
          f.bestD = 1e9;
        }
      }
    }
  }

  void _separate() {
    final live = fighters.where((f) => f.alive).toList();
    for (var i = 0; i < live.length; i++) {
      for (var j = i + 1; j < live.length; j++) {
        final a = live[i], b = live[j];
        if (a.flying != b.flying) continue;
        var dx = a.x - b.x, dy = a.y - b.y;
        var d = sqrt(dx * dx + dy * dy);
        if (d >= 12) continue;
        if (d < 0.01) {
          final ang = rng.nextDouble() * 2 * pi;
          dx = cos(ang);
          dy = sin(ang);
          d = 1;
        }
        final push = (12 - d) * 0.35 / d;
        final ax = a.x + dx * push, ay = a.y + dy * push;
        final bx = b.x - dx * push, by = b.y - dy * push;
        if (a.flying || blockerAt(ax, ay) == null) {
          a.x = ax;
          a.y = ay;
        }
        if (b.flying || blockerAt(bx, by) == null) {
          b.x = bx;
          b.y = by;
        }
      }
    }
  }

  int _shotKind(UType t) => t == UType.archer
      ? 0
      : t == UType.artillery
      ? 1
      : t == UType.rifleman
      ? 3
      : 2;

  Fx _attackFx(UType t) => t == UType.archer
      ? Fx.arrow
      : t == UType.rifleman
      ? Fx.rifle
      : t == UType.artillery
      ? Fx.cannon
      : t == UType.dragon
      ? Fx.roar
      : Fx.hit;

  /// Starts the attack animation. Nothing is hurt yet: the damage, the sound
  /// and the projectile come in [_release], at the moment of the blow.
  void _attack(Fighter f) {
    f.cdLeft = f.st.cd;
    f.act = 0;
    f.strikeTf = f.tf;
    f.strikeTb = f.tf == null ? f.tb : null;
    f.strikeT = (strikeAt[f.type] ?? 0.5) * attackLen(f.type);
    // turn to face the enemy (or building) that is being attacked
    final faceX = f.tf != null ? f.tf!.x : (f.tb != null ? f.tb!.cx : null);
    final faceY = f.tf != null ? f.tf!.y : (f.tb != null ? f.tb!.cy : null);
    if (faceX != null &&
        faceY != null &&
        (faceX - f.x - (faceY - f.y)).abs() > 0.05) {
      f.flip = isoLeft(faceX - f.x, faceY - f.y);
    }
  }

  /// The blow lands / the shot leaves the weapon.
  void _release(Fighter f) {
    final tf = f.strikeTf, tb = f.strikeTb;
    f.strikeT = -1;
    f.strikeTf = null;
    f.strikeTb = null;
    final ranged = f.st.range > 50;
    final kind = _shotKind(f.type);
    if (tf != null) {
      if (!tf.alive) return;
      final dmg = f.dmg;
      if (ranged) {
        final to = _fScr(tf);
        f.aim = _aimAtScr(f, to.x, to.y);
        final m = _tipOf(f);
        fx.add(_attackFx(f.type));
        final shot = Shot(
          m.x,
          m.y,
          to.x,
          to.y,
          kind,
          flightTime(kind, _dist(f.x, f.y, tf.x, tf.y)),
        );
        shot.follow = () => tf.alive ? _fScr(tf) : null;
        shot.onHit = () => _hurt(tf, dmg);
        shots.add(shot);
      } else {
        // a melee blow only lands if the target is still within reach
        if (_dist(f.x, f.y, tf.x, tf.y) > f.st.range + 6 + 14) return;
        fx.add(_attackFx(f.type));
        _hurt(tf, dmg);
        _royalPerk(f, tf, dmg);
      }
    } else if (tb != null) {
      if (tb.destroyed) return;
      final dmg =
          f.dmg *
          (f.type == UType.artillery
              ? 1.8
              : (f.type == UType.king ? kingBuildingMul : 1.0));
      if (ranged) {
        final to = _bScr(tb);
        f.aim = _aimAtScr(f, to.x, to.y);
        final m = _tipOf(f);
        fx.add(_attackFx(f.type));
        final shot = Shot(
          m.x,
          m.y,
          to.x,
          to.y,
          kind,
          flightTime(kind, _dist(f.x, f.y, tb.cx, tb.cy)),
        );
        shot.onHit = () => _hurtBuilding(tb, dmg);
        shots.add(shot);
      } else {
        if (_dist(f.x, f.y, tb.cx, tb.cy) > f.st.range + tb.half + 14) return;
        fx.add(_attackFx(f.type));
        _hurtBuilding(tb, dmg);
      }
    }
  }

  /// What the royal weapons add to a blow on a unit.
  /// King (Titan Warhammer): a shockwave that hurts everyone next to the target.
  /// Queen (Starlight Glaive): the light of the blade heals the most hurt friend.
  void _royalPerk(Fighter f, Fighter tf, double dmg) {
    if (f.type == UType.king) {
      puffs.add(Puff(tf.x, tf.y - 4, true));
      for (final o in List<Fighter>.of(fighters)) {
        if (o == tf || o.enemy == f.enemy || !o.alive) continue;
        if (_dist(o.x, o.y, tf.x, tf.y) <= kingSlamRadius) _hurt(o, dmg * 0.5);
      }
    } else if (f.type == UType.queen) {
      Fighter? best;
      var worst = 1.0;
      for (final o in fighters) {
        if (o.enemy != f.enemy || !o.alive) continue;
        if (_dist(o.x, o.y, f.x, f.y) > queenHealReach) continue;
        final frac = o.hp / o.maxHp;
        if (frac < worst) {
          worst = frac;
          best = o;
        }
      }
      if (best != null) {
        best.hp = min(best.maxHp, best.hp + dmg * 0.6);
        best.healT = 0.7;
      }
    }
  }

  void _hurt(Fighter t, double dmg) {
    if (!t.alive) return;
    t.hp -= dmg;
    t.hitT = 0.15;
    if (t.hp <= 0) {
      t.hp = 0;
      t.deathT = 0;
      t.act = -1;
      puffs.add(Puff(t.x, t.y - 8, false));
      fx.add(Fx.die);
      if (!t.enemy && t.type == Profile.ruler) kingFell = true;
      // your fallen troops are gone for good
      if (!t.enemy) {
        lost[t.type] = (lost[t.type] ?? 0) + 1;
      }
    }
  }

  void _hurtBuilding(EBuilding b, double dmg) {
    if (b.destroyed) return;
    b.hp -= dmg;
    b.hitT = 0.15;
    if (b.hp <= 0) _destroy(b);
  }

  void _destroy(EBuilding b) {
    b.hp = 0;
    b.destroyed = true;
    destroyed++;
    coinLoot += b.coin;
    foodLoot += b.food;
    puffs.add(Puff(b.cx, b.cy, true));
    fx.add(Fx.boom);
    var dy = 0.0;
    if (b.coin > 0) {
      popups.add(Popup(b.cx, b.cy - 10 - dy, true, b.coin));
      dy += 22;
    }
    if (b.food > 0) {
      popups.add(Popup(b.cx, b.cy - 10 - dy, false, b.food));
    }
    if (b.coin > 0 || b.food > 0) fx.add(Fx.loot);
  }

  // ---- your ship

  bool _shipInReach(EBuilding b) =>
      shipAlive &&
      started &&
      _dist(b.cx, b.cy, shipX, shipY) < shipDefenseReach;

  /// A cannon / archer of the village shoots at your ship.
  void _fireAtShip(EBuilding b) {
    final isCannon = b.type == BType.cannon;
    final kind = isCannon ? 1 : 0;
    final m = buildingMuzzle(
      b.type,
      b.level,
      isoX(b.cx, b.cy),
      isoY(b.cx, b.cy) - bIconLift(b.size),
      bIconSize(b.size),
      b.facing ? isoAngle(b.aim) : null,
    );
    b.shotAge = 0;
    if (!isCannon) b.act = 0;
    fx.add(isCannon ? Fx.cannon : Fx.arrow);
    final dmg = defDmg(b.type, b.level) * shipDefenseMul;
    final to = Tip(isoX(shipX, shipY), isoY(shipX, shipY) - 14);
    final shot = Shot(
      m.x,
      m.y,
      to.x,
      to.y,
      kind,
      flightTime(kind, _dist(b.cx, b.cy, shipX, shipY)),
    );
    shot.onHit = () => _hurtShip(dmg);
    shots.add(shot);
  }

  void _hurtShip(double dmg) {
    if (!shipAlive) return;
    shipHp -= dmg;
    shipHitT = 0.15;
    if (shipHp <= 0) {
      shipHp = 0;
      shipSinkT = 0;
      shipSailing = false;
      shipAiming = false;
      shipArrived = true; // soldiers still on board come ashore at the bank
      puffs.add(Puff(shipX, shipY - 10, true));
      fx.add(Fx.boom);
    }
  }

  /// The ship sails down the river to its place, then slowly follows your
  /// soldiers up and down the river so its cannon stays useful.
  void _sailShip(double dt) {
    var goal = shipY;
    if (!shipArrived) {
      goal = shipLandY;
    } else if (started) {
      var sum = 0.0, n = 0;
      for (final o in fighters) {
        if (o.enemy || !o.alive) continue;
        sum += o.y;
        n++;
      }
      if (n > 0) {
        final avg = (sum / n).clamp(shipMinY, shipMaxY).toDouble();
        if ((avg - shipY).abs() > 40) goal = avg;
      }
    }
    final d = goal - shipY;
    final step = (shipArrived ? shipFollowSpeed : shipArriveSpeed) * dt;
    shipSailing = d.abs() > 1;
    if (d.abs() <= step) {
      shipY = goal;
      shipArrived = true;
    } else {
      shipY += d.sign * step;
    }
  }

  /// The ship's cannon: troops that fight your soldiers first, then the
  /// defenses in reach, then any other building in reach.
  void _updateShip(double dt) {
    if (!shipSupport) return;
    if (shipHitT > 0) shipHitT -= dt;
    for (var i = 0; i < shipCannons; i++) {
      shipShot[i] += dt;
    }
    if (shipHp <= 0) {
      if (shipSinkT >= 0) shipSinkT += dt;
      return;
    }
    _sailShip(dt);
    if (!started) return;
    if (shipCannons == 0) {
      // a plain ship has no guns: it only carries the soldiers
      shipIdleT += dt;
      shipAiming = false;
      return;
    }
    for (var i = 0; i < shipCannons; i++) {
      shipCd[i] = max(0, shipCd[i] - dt);
    }

    Fighter? tf;
    EBuilding? tb;
    var bd = 1e9;
    for (final o in fighters) {
      if (!o.enemy || !o.alive || o.flying) continue; // a ball misses the air
      final d = _dist(shipX, shipY, o.x, o.y);
      if (d <= shipRange && d < bd) {
        bd = d;
        tf = o;
      }
    }
    if (tf == null) {
      var bestScore = 1e9;
      for (final b in buildings) {
        if (b.destroyed) continue;
        final d = _dist(shipX, shipY, b.cx, b.cy) - b.half;
        if (d > shipRange) continue;
        final score = d - (b.defense ? 150 : 0); // defenses first
        if (score < bestScore) {
          bestScore = score;
          tb = b;
          bd = d;
        }
      }
    }
    if (tf == null && tb == null) {
      shipIdleT += dt;
      shipAiming = false;
      return;
    }
    shipIdleT = 0;

    final victim = tf, house = tb;
    final aim = victim != null ? _fScr(victim) : _bScr(house!);
    shipAiming = true;
    shipAimX = aim.x;
    shipAimY = aim.y;
    for (var i = 0; i < shipCannons; i++) {
      if (shipCd[i] > 0) continue;
      shipCd[i] = shipFireCd;
      shipShot[i] = 0;
      // the ball leaves the muzzle of this cannon, pointing at the target
      final px = isoX(shipX, shipY) + shipGunDX(i);
      final py = isoY(shipX, shipY) + shipGunDY(i);
      // the barrel is raised: the ball leaves the muzzle, up and forward
      final face = aim.x >= isoX(shipX, shipY) ? 1.0 : -1.0;
      final mx = px + face * cos(shipGunElev) * shipGunLen;
      final my = py - sin(shipGunElev) * shipGunLen;
      fx.add(Fx.cannon);
      final flight = flightTime(1, bd);
      if (victim != null) {
        final shot = Shot(mx, my, aim.x, aim.y, 1, flight);
        shot.follow = () => victim.alive ? _fScr(victim) : null;
        shot.onHit = () => _hurt(victim, shipDmg);
        shots.add(shot);
      } else if (house != null) {
        final shot = Shot(mx, my, aim.x, aim.y, 1, flight);
        shot.onHit = () => _hurtBuilding(house, shipDmg);
        shots.add(shot);
      }
    }
  }

  // ---- cannons and archer towers

  void _updateDefense(EBuilding b, double dt) {
    if (!b.defense) return;
    b.cdLeft = max(0, b.cdLeft - dt);
    b.shotAge += dt;
    if (b.act >= 0) {
      b.act += dt / defActLen(b.type);
      if (b.act >= 1) b.act = -1;
    }
    // an archer that is already drawing the bow keeps its target
    var best = b.strikeTarget;
    if (best != null && !best.alive) {
      // the target died while the bow was drawn: lower it, no arrow
      best = null;
      b.strikeTarget = null;
      b.strikeT = -1;
      b.act = -1;
      b.cdLeft = min(b.cdLeft, 0.2);
    }
    Fighter? near = best; // the closest troop at any distance (to look at)
    if (best == null) {
      final range = defRange(b.type);
      var bd = 1e9, nd = 1e9;
      for (final o in fighters) {
        if (o.enemy || !o.alive) continue;
        if (b.type == BType.cannon && o.flying) continue; // cannons miss air
        final d = _dist(b.cx, b.cy, o.x, o.y);
        if (d < nd) {
          nd = d;
          near = o;
        }
        if (d < range && d < bd) {
          bd = d;
          best = o;
        }
      }
    }
    // no troop in reach but your ship is: shoot at the ship
    final atShip = best == null && _shipInReach(b);
    final double lookX, lookY;
    if (atShip) {
      lookX = shipX;
      lookY = shipY;
    } else {
      final look = best ?? near;
      if (look == null) return; // nobody on the field: the tower stays quiet
      lookX = look.x;
      lookY = look.y;
    }

    // turn toward the closest troop, also while reloading and also while it is
    // still out of reach (like the defenses of your own village do)
    final want = atan2(lookY - b.cy, lookX - b.cx);
    var diff = want - b.aim;
    while (diff > pi) diff -= 2 * pi;
    while (diff < -pi) diff += 2 * pi;
    if (!b.facing) {
      b.aim = want;
      b.facing = true;
      diff = 0;
    } else {
      final turn = min(1.0, dt * 8);
      b.aim += diff * turn;
      diff *= 1 - turn;
    }
    if (best == null) {
      if (!atShip) return; // troops are out of reach: it only watches them
      if (b.cdLeft > 0 || diff.abs() > 0.35) return; // reloading / turning
      b.cdLeft = defCd(b.type);
      _fireAtShip(b);
      return;
    }

    if (b.strikeTarget != null) {
      // archer: the arrow leaves the bow when the animation lets go of the string
      b.strikeT -= dt;
      if (b.strikeT <= 0) {
        b.strikeTarget = null;
        b.strikeT = -1;
        _fireDefense(b, best);
      }
      return;
    }
    if (b.cdLeft > 0 || diff.abs() > 0.35) return; // reloading / still turning
    b.cdLeft = defCd(b.type);
    if (b.type == BType.cannon) {
      _fireDefense(b, best); // muzzle flash and ball leave together
    } else {
      b.act = 0; // start drawing the bow: the arrow follows at the release
      b.strikeTarget = best;
      b.strikeT = towerArcherRelease * defActLen(b.type);
    }
  }

  /// The cannon fires / the archer lets go: the shot flies from the muzzle and
  /// hurts the target when it lands.
  void _fireDefense(EBuilding b, Fighter tg) {
    final isCannon = b.type == BType.cannon;
    final kind = isCannon ? 1 : 0;
    final m = buildingMuzzle(
      b.type,
      b.level,
      isoX(b.cx, b.cy),
      isoY(b.cx, b.cy) - bIconLift(b.size),
      bIconSize(b.size),
      b.facing ? isoAngle(b.aim) : null,
    );
    b.shotAge = 0;
    fx.add(isCannon ? Fx.cannon : Fx.arrow);
    final dmg = defDmg(b.type, b.level);
    final to = _fScr(tg);
    final shot = Shot(
      m.x,
      m.y,
      to.x,
      to.y,
      kind,
      flightTime(kind, _dist(b.cx, b.cy, tg.x, tg.y)),
    );
    shot.follow = () => tg.alive ? _fScr(tg) : null;
    shot.onHit = () => _hurt(tg, dmg);
    shots.add(shot);
  }

  // ---- result

  BattleResult result(int villageIndex, bool practice) => BattleResult(
    village: villageIndex,
    coin: coinLoot,
    food: foodLoot,
    percent: percent,
    stars: stars,
    lost: Map.of(lost),
    practice: practice,
    kingDied: kingFell,
    consortDown: consortFell,
  );
}
