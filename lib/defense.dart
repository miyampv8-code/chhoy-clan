import 'dart:math';

import 'battle_sim.dart'
    show
        Fx,
        Puff,
        Shot,
        Tip,
        UStat,
        UnitTraining,
        attackLen,
        bhp,
        defActLen,
        defCd,
        defDmg,
        homeDefRange,
        isDefense,
        isRuler,
        kingBuildingMul,
        kingSlamRadius,
        queenHealReach,
        royalCycle,
        rulerDmgMul,
        rulerHpMul,
        rulerLevel,
        flightTime,
        strikeAt,
        towerArcherRelease,
        ustats,
        walkBoost,
        weaponAim,
        weaponTip,
        worldPx;
import 'main.dart' show Agent, BType, Building, UType, cell, uinfos;
import 'perks.dart' show defDmgMul;
import 'profile.dart' show Profile;
import 'village_backdrop.dart' show VillageBackdrop;

// Enemy attacks on YOUR village. No drawing in here (defense_paint.dart draws).
//
// TUNING: everything you may want to change is in this block.
const int raidMinSeconds = 300; // first enemy shows up after 5..10 minutes
const int raidMaxSeconds = 600; // (random), then again 5..10 minutes later
const double raidWarnSeconds = 30; // scouts warn you this long before
const double defensePrep =
    4; // seconds between the war horn and the first enemy
const double groundPrep =
    5.5; // seconds the enemy army needs to march in (in formation)
const double shipPrep = 6.5; // seconds the enemy ship needs to sail in
const double shipChance = 0.45; // share of attacks that come by ship
// the enemy ship lands on the left bank between these two heights (world y):
// south of the shop stall and the owner's booth, which end at y 498
const double shipLandMinY = 545;
const double shipLandMaxY = 650;
const double defenseTimeLimit = 150; // enemies give up after this many seconds
const double defenseBuildingHpMul =
    2.5; // your buildings are sturdier than raid targets
const double raidStealShare =
    0.35; // max share of your coin / food they can take
const double winCoinShare =
    0.12; // win bonus = this share of the enemy army's value
const double winFoodShare = 0.06; // (small: they only steal a little too)
const bool kingCanDie = false; // false: a beaten King is only wounded, not lost

int nextRaidDelay(Random r) =>
    raidMinSeconds + r.nextInt(raidMaxSeconds - raidMinSeconds + 1);

// ------------------------------------------------------------------- waves

class _Theme {
  const _Theme(this.name, this.minWave, this.weights);
  final String name;
  final int minWave;
  final Map<UType, int> weights;
}

const List<_Theme> _themes = [
  _Theme('Raiders', 0, {
    UType.swordsman: 5,
    UType.spearman: 4,
    UType.archer: 2,
    UType.cavalry: 1,
  }),
  _Theme('Archer band', 0, {
    UType.archer: 6,
    UType.swordsman: 2,
    UType.spearman: 2,
    UType.artillery: 1,
  }),
  _Theme('Cavalry charge', 1, {
    UType.cavalry: 6,
    UType.spearman: 2,
    UType.swordsman: 1,
  }),
  _Theme('Siege party', 1, {
    UType.artillery: 4,
    UType.elephant: 2,
    UType.swordsman: 3,
    UType.spearman: 2,
  }),
  _Theme('War beasts', 2, {
    UType.elephant: 3,
    UType.dragon: 2,
    UType.swordsman: 2,
    UType.cavalry: 1,
  }),
  _Theme('Rifle line', 2, {
    UType.rifleman: 5,
    UType.swordsman: 2,
    UType.spearman: 2,
  }),
  _Theme('Dragon flight', 3, {UType.dragon: 5, UType.archer: 1}),
  _Theme('Warband', 0, {
    UType.swordsman: 2,
    UType.spearman: 2,
    UType.archer: 2,
    UType.rifleman: 1,
    UType.artillery: 1,
    UType.cavalry: 1,
    UType.elephant: 1,
  }),
];

class Wave {
  Wave(this.name, this.army, this.hpMul, this.dmgMul);
  final String name;
  final Map<UType, int> army;
  final double hpMul, dmgMul;
  int get count => army.values.fold(0, (a, b) => a + b);
  int get value =>
      army.entries.fold(0, (a, e) => a + uinfos[e.key]!.cost * e.value);
}

/// How strong your village is (army + cannons + archer towers).
double villagePower(Map<UType, int> units, List<Building> buildings) {
  var p = 0.0;
  // the King and the Queen grow with the Town Hall: stronger royals, stronger raids
  var thLevel = 1;
  for (final b in buildings) {
    if (b.type == BType.townHall) thLevel = b.level;
  }
  units.forEach((t, n) {
    p +=
        n *
        uinfos[t]!.cost *
        (isRuler(t) ? 0.6 * (1 + 0.1 * (thLevel - 1)) : 1.0);
  });
  for (final b in buildings) {
    if (isDefense(b.type)) p += b.info.coin * (1 + 0.6 * (b.level - 1)) * 0.9;
  }
  return p;
}

/// A random army whose size follows your strength. [number] = raids so far.
Wave makeWave(Random r, {required double power, required int number}) {
  // the first two raids are gentler so a new village has time to prepare
  final ease = number == 0 ? 0.6 : (number == 1 ? 0.8 : 1.0);
  final budget =
      (120 + power * (0.4 + r.nextDouble() * 0.6) + number * 15) * ease;
  final themes = _themes.where((t) => t.minWave <= number).toList();
  final theme = themes[r.nextInt(themes.length)];
  final army = <UType, int>{};
  var left = budget;
  var n = 0;
  while (n < 24) {
    final ok = theme.weights.entries
        .where((e) => uinfos[e.key]!.cost <= left)
        .toList();
    if (ok.isEmpty) break;
    final total = ok.fold(0, (a, e) => a + e.value);
    var pick = r.nextInt(total);
    var type = ok.first.key;
    for (final e in ok) {
      if (pick < e.value) {
        type = e.key;
        break;
      }
      pick -= e.value;
    }
    army[type] = (army[type] ?? 0) + 1;
    left -= uinfos[type]!.cost;
    n++;
  }
  if (n < 2) army[UType.swordsman] = (army[UType.swordsman] ?? 0) + 2;
  return Wave(
    theme.name,
    army,
    min(1.8, 1 + 0.04 * number),
    min(1.5, 1 + 0.03 * number),
  );
}

// -------------------------------------------------------------- live things

/// Fight state of one of YOUR buildings.
class BState {
  BState(this.b) : maxHp = bhp(b.type, b.level) * defenseBuildingHpMul {
    hp = maxHp;
  }
  final Building b;
  double maxHp; // for a farm in a 2x2 field: the HP of all four together
  late double hp;
  bool wrecked = false;
  // the 4 farms of a 2x2 field share one pool of HP and fall together:
  // [topLeft, topRight, bottomLeft, bottomRight]; null for everything else
  List<BState>? group;
  bool get isLead => group == null || identical(group!.first, this);
  double hitT = 0, cdLeft = 0, aim = 0;
  double face = 0; // direction the cannon / tower looks (radians)
  bool facing = false; // true once it has seen an enemy
  double act = -1; // archer on the tower: draw / release animation 0..1
  double shotAge = 99; // cannon: seconds since it fired (muzzle flash, recoil)
  double strikeT = -1; // archer: seconds until the arrow leaves the bow
  DFighter? strikeTarget; // who the archer is drawing the bow on
  int coinShare = 0, foodShare = 0; // what the enemy takes if it falls

  int get size => b.type == BType.laboratory ? 1 : b.info.size;
  double get cx => (b.x + size / 2) * cell;
  double get cy => (b.y + size / 2) * cell;
  double get half => size * cell / 2 - 4;
  bool get defense => isDefense(b.type);
}

/// Finds 2x2 squares of farms (same rule as the village painter): each
/// square is [topLeft, topRight, bottomLeft, bottomRight]; a farm is in at
/// most one square.
List<List<Building>> farmSquaresOf(Iterable<Building> all) {
  final farms = [
    for (final f in all)
      if (f.type == BType.foodFarm) f,
  ]..sort((p, q) => p.y != q.y ? p.y.compareTo(q.y) : p.x.compareTo(q.x));
  Building? at(int x, int y) {
    for (final f in farms) {
      if (f.x == x && f.y == y) return f;
    }
    return null;
  }

  final used = <Building>{};
  final out = <List<Building>>[];
  for (final b in farms) {
    if (used.contains(b)) continue;
    final r = at(b.x + 1, b.y);
    final d = at(b.x, b.y + 1);
    final rd = at(b.x + 1, b.y + 1);
    if (r == null || d == null || rd == null) continue;
    if (used.contains(r) || used.contains(d) || used.contains(rd)) continue;
    final sq = [b, r, d, rd];
    used.addAll(sq);
    out.add(sq);
  }
  return out;
}

class DFighter {
  DFighter(
    this.type,
    this.enemy,
    this.x,
    this.y, {
    this.agent,
    double hpMul = 1,
    double dmgMul = 1,
    this.level = 1, // only the King / Queen use it (= Town Hall level)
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
  }

  final int level;
  final UType type;
  final bool enemy; // true = attacker, false = your soldier
  final Agent? agent; // your soldiers are the people walking in the village
  final UStat st;
  double x, y;
  final double maxHp, dmg;
  late double hp;

  // a blow / shot that has started but has not landed yet
  double strikeT = -1; // seconds until it lands (-1 = nothing pending)
  DFighter? strikeTf;
  BState? strikeTb;

  DFighter? tf;
  BState? tb;
  BState? lastBlocker;
  double cdLeft = 0.3, retarget = 0;
  double bestD = 1e9, progressT = 0;
  double slot = 0; // spreads your soldiers around the gathering point

  // arriving: walks to (gx, gy) first (off the ship / in from the map edge)
  double? gx, gy;
  double gSpeed = 0;

  // anti-stuck: watches whether a walking unit really gets anywhere
  bool wantMove = false; // true when it tried to walk during this step
  double wantX = 0, wantY = 0; // the way it wanted to go (unit vector)
  double chkT = 0, chkX = 0, chkY = 0; // progress check clock / last place
  int stuckN = 0; // how many checks in a row it did not get anywhere
  double escT = 0, escX = 0, escY = 0; // > 0: walking an escape heading
  double ghostT = 0; // > 0: slips past everything (last resort)
  int detour = 0; // +1 / -1: which side it walks around an obstacle

  // drawing helpers
  double walk = 0, act = -1, age = 0, hitT = 0, deathT = -1;
  double healT = 0; // green glow after the Queen mended it
  double aim = 0; // weapon angle while shooting
  bool flip = false, moving = false;
  bool inside = false; // the King is indoors (Town Hall): unseen, untouchable
  bool passing =
      false; // the King is walking home: slips past cannons and soldiers

  bool get alive => hp > 0;
  bool get flying => type == UType.dragon;

  // which way it is facing / hitting (unit vector)
  double dirX = 0, dirY = 0;

  // melee fighters lunge toward the target when they swing, and a unit that
  // is hit jolts a little: these offsets are used when drawing
  double get _lunge =>
      (act >= 0 && st.range <= 50) ? sin(act.clamp(0.0, 1.0) * pi) * 8 : 0;
  double get drawDx =>
      dirX * _lunge + (hitT > 0 ? sin(hitT * 90) * 2.2 : 0) * (flip ? -1 : 1);
  double get drawDy => dirY * _lunge * 0.6;
}

/// A hit: yellow sparks + the damage number floating up.
class DHit {
  DHit(this.x, this.y, this.dmg, this.onEnemy, this.ranged);
  final double x, y;
  final int dmg;
  final bool onEnemy, ranged;
  double t = 0;
}

class DPop {
  DPop(this.x, this.y, this.coin, this.amount, this.gain);
  final double x, y;
  final bool coin, gain;
  final int amount;
  double t = 0;
}

enum DefenseOutcome { victory, repelled, defeat }

class DefenseResult {
  DefenseResult({
    required this.wave,
    required this.outcome,
    required this.killed,
    required this.wrecked,
    required this.coinStolen,
    required this.foodStolen,
    required this.coinReward,
    required this.foodReward,
    required this.lost,
    required this.kingWounded,
  });
  final Wave wave;
  final DefenseOutcome outcome;
  final int killed, wrecked;
  final int coinStolen, foodStolen, coinReward, foodReward;
  final Map<UType, int> lost;
  final bool kingWounded;
}

// ------------------------------------------------------------------ the fight

class DefenseSim {
  DefenseSim({
    required this.agents,
    required this.buildings,
    required this.units,
    required int coin,
    required int food,
    required this.wave,
    int seed = 1,
  }) : rng = Random(seed) {
    UnitTraining.startDeal();
    _syncStates();
    _linkFarmFields();
    _splitLoot(coin, food);
    final sideCount = wave.count > 8 && rng.nextBool() ? 2 : 1;
    final first = rng.nextInt(4);
    for (var i = 0; i < sideCount; i++) {
      sides.add((first + i * 2) % 4);
    }
    wave.army.forEach((t, n) {
      for (var i = 0; i < n; i++) {
        queue.add(t);
      }
    });
    queue.shuffle(rng);
    _linkNewAgents();
    // how they come: sailing down the river on a ship, or as a marching
    // army formation from the edge of the map
    byShip = rng.nextDouble() < shipChance;
    if (byShip) {
      sides
        ..clear()
        ..add(3); // the river is on the left
      // it stops BELOW the shop and the owner's booth (they stand at y 376 -
      // 498): landing next to them made the soldiers get stuck behind them
      shipY = shipLandMinY + rng.nextDouble() * (shipLandMaxY - shipLandMinY);
      prep = shipPrep;
    } else {
      prep = groundPrep;
      _spawnFormation();
    }
  }

  bool byShip = false;
  double shipY = 0; // where the enemy ship lands (left bank)
  double shipOutT = 0; // > 0 once everybody is ashore and the ship leaves
  double get shipX => VillageBackdrop.riverX(shipY) + 12;
  // 0 = still far up the river, 1 = docked
  double get shipArrive =>
      byShip ? (1 - prep / shipPrep).clamp(0.0, 1.0).toDouble() : 1.0;

  // the whole army appears off-map in ranks (melee in front, shooters
  // behind) and marches in together, so it arrives when the horn ends
  void _spawnFormation() {
    final groups = <int, List<UType>>{for (final s in sides) s: <UType>[]};
    for (var i = 0; i < queue.length; i++) {
      groups[sides[i % sides.length]]!.add(queue[i]);
    }
    queue.clear();
    groups.forEach((side, list) {
      if (list.isEmpty) return;
      list.sort((a, b) => ustats[a]!.range.compareTo(ustats[b]!.range));
      final ix = side == 3
          ? 1.0
          : side == 1
          ? -1.0
          : 0.0;
      final iy = side == 0
          ? 1.0
          : side == 2
          ? -1.0
          : 0.0;
      final lx = -iy, ly = ix; // sideways along the rank
      final cols = max(3, min(7, sqrt(list.length * 1.5).ceil()));
      final rows = (list.length / cols).ceil();
      var fs = 1e9;
      for (final t in list) {
        fs = min(fs, ustats[t]!.speed * walkBoost);
      }
      fs *= 0.95; // everybody keeps the pace of the slowest
      final dist = fs * groundPrep;
      final c = worldPx * (0.35 + rng.nextDouble() * 0.3);
      for (var i = 0; i < list.length; i++) {
        final r = i ~/ cols, k = i % cols;
        final inRow = min(cols, list.length - r * cols);
        final off = (k - (inRow - 1) / 2) * 32;
        final depth = 60.0 + (rows - 1 - r) * 30; // where it ends up
        final ex =
            (ix != 0 ? (ix > 0 ? 0.0 : worldPx) : c) + ix * depth + lx * off;
        final ey =
            (iy != 0 ? (iy > 0 ? 0.0 : worldPx) : c) + iy * depth + ly * off;
        final f = DFighter(
          list[i],
          true,
          ex - ix * dist,
          ey - iy * dist,
          hpMul: wave.hpMul,
          dmgMul: wave.dmgMul,
        );
        f.gx = ex;
        f.gy = ey;
        f.gSpeed = fs;
        fighters.add(f);
      }
    });
  }

  final List<Agent> agents; // live list from the village
  final List<Building> buildings; // live list from the village
  final Map<UType, int> units; // live counts: fallen soldiers are removed here
  final Wave wave;
  final Random rng;

  final Map<Building, BState> states = {};
  final List<DFighter> fighters = [];
  final List<Shot> shots = [];
  final List<Puff> puffs = [];
  final List<DPop> popups = [];
  final List<DHit> hits = [];
  bool kingHides =
      false; // the King and Queen stay at the Town Hall and never fight
  // the King's and the Queen's shared clock (see royalCycle)
  double royalT = 0;
  bool royalBeat = false; // true for the one step in which a new beat starts
  int _beat = -1;
  final List<Fx> fx = []; // the screen plays these sounds, then clears them
  final List<int> sides = []; // 0 top, 1 right, 2 bottom, 3 left
  final List<UType> queue = [];
  final Set<Agent> _seen = {};
  final Set<Agent> engaged = {};
  final Map<UType, int> lost = {};
  double? rallyX, rallyY;

  double hide = 0; // 0..1: miners and farmers run and hide during the attack
  double prep = defensePrep;
  double time = 0; // seconds since the first enemy arrived
  double _spawnT = 0;
  double endT = 0;
  bool started = false, over = false;
  bool townHallFell = false, kingWounded = false;
  int killed = 0, wrecked = 0;
  int coinStolen = 0, foodStolen = 0;
  DefenseOutcome outcome = DefenseOutcome.victory;

  bool get done => over && endT > 1.2;
  bool get hasRally => rallyX != null;
  int get enemiesLeft =>
      queue.length + fighters.where((f) => f.enemy && f.alive).length;
  double get timeLeft => max(0, defenseTimeLimit - time);
  BState? stateOf(Building b) => states[b];
  bool inFight(Agent a) => engaged.contains(a);

  void setRally(double x, double y) {
    rallyX = x;
    rallyY = y;
  }

  void clearRally() {
    rallyX = null;
    rallyY = null;
  }

  // ---- setup

  void _syncStates() {
    for (final b in buildings) {
      states.putIfAbsent(b, () => BState(b));
    }
    if (states.length != buildings.length) {
      states.removeWhere((b, _) => !buildings.contains(b));
    }
  }

  // 4 farms in a square are ONE field with one health bar: add their HP up
  void _linkFarmFields() {
    for (final sq in farmSquaresOf(buildings)) {
      final g = [for (final b in sq) states[b]!];
      final total = g.fold(0.0, (a, m) => a + m.maxHp);
      for (final m in g) {
        m.maxHp = total;
        m.hp = total;
        m.group = g;
      }
    }
  }

  void _splitLoot(int coin, int food) {
    double wCoin(BType t) => t == BType.townHall || t == BType.coinHall
        ? 3
        : t == BType.coinMine
        ? 2
        : 0;
    double wFood(BType t) => t == BType.townHall || t == BType.foodHall
        ? 3
        : t == BType.foodFarm
        ? 2
        : 0;
    final tc = states.keys.fold(0.0, (a, b) => a + wCoin(b.type));
    final tf = states.keys.fold(0.0, (a, b) => a + wFood(b.type));
    for (final s in states.values) {
      if (tc > 0) {
        s.coinShare = (coin * raidStealShare * wCoin(s.b.type) / tc).round();
      }
      if (tf > 0) {
        s.foodShare = (food * raidStealShare * wFood(s.b.type) / tf).round();
      }
    }
  }

  void _linkNewAgents() {
    for (final a in agents) {
      if (!_seen.add(a)) continue;
      final f = DFighter(
        a.type,
        false,
        a.pos.dx,
        a.pos.dy,
        agent: a,
        level: rulerLevel,
      );
      f.slot = rng.nextDouble() * 2 * pi;
      f.age = 1;
      fighters.add(f);
      engaged.add(a);
    }
  }

  DFighter? fighterOf(Agent a) {
    for (final f in fighters) {
      if (identical(f.agent, a)) return f;
    }
    return null;
  }

  // your King / Queen, if standing in this fight
  DFighter? _myKing() {
    DFighter? other;
    for (final o in fighters) {
      if (o.enemy || !o.alive || !isRuler(o.type)) continue;
      if (o.type == Profile.ruler) return o;
      other = o;
    }
    return other;
  }

  /// The King's / Queen's other half (null if it is gone).
  DFighter? _partnerOf(DFighter f) {
    final want = f.type == UType.king ? UType.queen : UType.king;
    for (final o in fighters) {
      if (o.enemy == f.enemy && o.type == want && o.alive) return o;
    }
    return null;
  }

  /// A royal swings only on the beat, so King and Queen strike together. If
  /// the other one is gone it just attacks whenever it is ready.
  bool _royalReady(DFighter f) {
    if (!isRuler(f.type)) return true;
    return _partnerOf(f) == null || royalBeat;
  }

  // ---- queries

  BState? blockerAt(double px, double py) {
    for (final s in states.values) {
      if (s.wrecked) continue;
      final b = s.b;
      if (px > b.x * cell + 4 &&
          px < (b.x + s.size) * cell - 4 &&
          py > b.y * cell + 4 &&
          py < (b.y + s.size) * cell - 4) {
        return s;
      }
    }
    return null;
  }

  double _dist(double ax, double ay, double bx, double by) {
    final dx = ax - bx, dy = ay - by;
    return sqrt(dx * dx + dy * dy);
  }

  // ---- the main step

  void step(double dt) {
    _effects(dt);
    if (over) {
      endT += dt;
      hide = max(0.0, hide - dt * 1.5); // they come back out
      return;
    }
    hide = min(1.0, hide + dt * 2);
    royalT += dt;
    final beat = (royalT / royalCycle).floor();
    royalBeat = beat != _beat;
    _beat = beat;
    _syncStates();
    _linkNewAgents();
    if (!started) {
      prep -= dt;
      if (prep <= 0) {
        started = true;
        fx.add(Fx.drop);
      }
    } else {
      time += dt;
      if (byShip && queue.isEmpty) shipOutT += dt;
      if (queue.isNotEmpty) {
        _spawnT -= dt;
        if (_spawnT <= 0) {
          _spawnT = 0.35;
          _spawn(queue.removeAt(0));
        }
      }
    }

    for (final f in fighters) {
      if (!f.alive) {
        if (f.deathT >= 0) f.deathT += dt;
        continue;
      }
      f.wantMove = false;
      _updateFighter(f, dt);
      _watchStuck(f, dt);
    }
    _separate();
    for (final s in states.values) {
      if (!s.wrecked) _updateDefense(s, dt);
    }
    fighters.removeWhere((f) => !f.alive && f.deathT > 0.7);
    if (started) _checkEnd();
  }

  // ship attack: they step off the ship and walk to the village
  void _spawn(UType t) {
    final f = DFighter(
      t,
      true,
      shipX + (rng.nextDouble() - 0.5) * 34,
      shipY + 8 + (rng.nextDouble() - 0.5) * 8,
      hpMul: wave.hpMul,
      dmgMul: wave.dmgMul,
    );
    f.gx = 18 + rng.nextDouble() * 22;
    // they walk inland south of the shop, never into it
    f.gy = (shipY + (rng.nextDouble() - 0.5) * 60).clamp(
      shipLandMinY - 30,
      worldPx - 24.0,
    );
    f.gSpeed = f.st.speed * walkBoost * 1.1;
    fighters.add(f);
    fx.add(Fx.drop);
  }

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
        s.onHit?.call(); // the damage lands with the shot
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
    for (final h in hits) {
      h.t += dt;
    }
    hits.removeWhere((h) => h.t >= 0.7);
    for (final s in states.values) {
      if (s.hitT > 0) s.hitT -= dt;
    }
  }

  void _checkEnd() {
    if (enemiesLeft == 0) {
      _finish(DefenseOutcome.victory);
    } else if (townHallFell) {
      _finish(DefenseOutcome.defeat);
    } else if (time >= defenseTimeLimit) {
      _finish(
        coinStolen + foodStolen > 0
            ? DefenseOutcome.defeat
            : DefenseOutcome.repelled,
      );
    }
  }

  void _finish(DefenseOutcome o) {
    over = true;
    outcome = o;
    queue.clear();
    for (final f in fighters) {
      if (f.enemy && f.alive) {
        puffs.add(Puff(f.x, f.y - 8, false)); // the rest run away
        f.hp = 0;
        f.deathT = 5;
      }
    }
    for (final f in fighters) {
      if (!f.enemy && f.alive) {
        f.act = -1;
        f.moving = false;
      }
    }
    engaged.clear();
  }

  // ---- units

  void _updateFighter(DFighter f, double dt) {
    f.age += dt;
    f.cdLeft = max(0, f.cdLeft - dt);
    if (f.hitT > 0) f.hitT -= dt;
    if (f.healT > 0) f.healT -= dt;
    if (f.act >= 0) {
      f.act += dt / max(0.5, f.st.cd);
      if (f.act >= 1) f.act = -1;
    }
    f.moving = false;
    final mx = f.gx, my = f.gy;
    if (mx != null && my != null) {
      // still arriving: walking in from the ship / the edge of the map
      final ddx = mx - f.x, ddy = my - f.y;
      final dd = sqrt(ddx * ddx + ddy * ddy);
      final stp = f.gSpeed * dt;
      if (dd <= stp) {
        f.x = mx;
        f.y = my;
        f.gx = null;
        f.gy = null;
      } else {
        // the shop and the owner's booth are solid: walk around them
        f.wantMove = true;
        f.wantX = ddx / dd;
        f.wantY = ddy / dd;
        var ax = ddx / dd, ay = ddy / dd;
        if (f.ghostT > 0) f.ghostT -= dt;
        if (f.escT > 0) {
          f.escT -= dt; // the stuck-watch sent it sideways for a moment
          ax = f.escX;
          ay = f.escY;
        }
        _stepAround(f, ax, ay, stp);
        f.moving = true;
        f.walk += dt * f.st.speed * 0.35;
        if (ddx.abs() > 0.05) f.flip = ddx < 0;
      }
      return;
    }
    f.passing = false;
    // "Let king fight": the moment he is no longer hiding he steps out of the
    // Town Hall (before, he only came out when he had nothing to fight, so he
    // fought while still "indoors": unseen and untouchable)
    if (!f.enemy && isRuler(f.type) && !kingHides) f.inside = false;

    // a blow / shot that is on its way: it lands when the animation says so
    if (f.strikeT >= 0) {
      final stf = f.strikeTf, stb = f.strikeTb;
      final lost =
          (stf != null && (!stf.alive || stf.inside)) ||
          (stb != null && stb.wrecked);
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
        final py = stf != null ? stf.y - 10 : stb!.cy;
        if ((px - f.x).abs() > 1) f.flip = px < f.x; // keep facing it
        if (f.st.range > 50) {
          f.aim = weaponAim(f.type, f.x, f.y, f.flip, px, py);
        }
        if (f.strikeT <= 0) _release(f);
      }
    }
    f.retarget -= dt;
    if (f.tf != null && (!f.tf!.alive || f.tf!.inside)) f.tf = null;
    if (f.tb != null && f.tb!.wrecked) f.tb = null;
    if (!f.enemy && isRuler(f.type) && kingHides) f.tf = null;
    if (f.retarget <= 0 || (f.tf == null && f.tb == null)) {
      _pickTarget(f);
      f.retarget = 0.5;
    }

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
      if (!f.enemy && isRuler(f.type)) {
        BState? hall;
        for (final s in states.values) {
          if (!s.wrecked && s.b.type == BType.townHall) hall = s;
        }
        if (hall == null) {
          f.inside = false; // no Town Hall left to hide in
        } else if (kingHides) {
          // hidden: walk to the door of the Town Hall and go inside
          if (!f.inside) {
            final gx = hall.cx, gy = hall.cy + hall.half + 3;
            final d = _dist(f.x, f.y, gx, gy);
            if (d > 9) {
              f.passing = true; // nothing of ours blocks the way home
              _move(f, (gx - f.x) / d, (gy - f.y) / d, dt, null, through: true);
            } else {
              f.x = gx;
              f.y = gy;
              f.inside = true;
            }
          }
        } else {
          // the ruler waits safely next to the Town Hall
          f.inside = false; // come back out through the door
          // the King waits left of the door, the Queen right of it
          final gx = hall.cx + (f.type == UType.king ? -16.0 : 16.0),
              gy = hall.cy + hall.half + 14;
          final d = _dist(f.x, f.y, gx, gy);
          if (d > 10) {
            f.passing = true;
            _move(f, (gx - f.x) / d, (gy - f.y) / d, dt, null, through: true);
          }
        }
      } else if (!f.enemy) {
        // soldiers stand guard around the ruler (or at your rally point)
        final king = _myKing();
        double? gx, gy;
        if (hasRally) {
          gx = rallyX! + cos(f.slot) * 26;
          gy = rallyY! + sin(f.slot) * 26;
        } else if (king != null) {
          gx = king.x + cos(f.slot) * 36;
          gy = king.y + sin(f.slot) * 36;
        }
        if (gx != null && gy != null) {
          final d = _dist(f.x, f.y, gx, gy);
          if (d > 8) _move(f, (gx - f.x) / d, (gy - f.y) / d, dt, null);
        }
      }
      _writeBack(f);
      return;
    }

    // while the weapon swings the unit stands still (no sliding around)
    if (f.act >= 0) {
      _writeBack(f);
      return;
    }

    final dx = tx - f.x, dy = ty - f.y;
    final d = max(0.001, sqrt(dx * dx + dy * dy));
    f.dirX = dx / d;
    f.dirY = dy / d;
    if (f.tf != null &&
        (f.type == UType.archer || f.type == UType.rifleman) &&
        d < f.st.range * 0.45 &&
        f.cdLeft > 0.15) {
      // archers step back from enemies that get too close while reloading
      _move(f, -dx / d, -dy / d, dt, null);
      if (dx.abs() > 0.05) f.flip = dx < 0; // backs away but keeps facing them
      _writeBack(f);
      return;
    }
    if (d <= reach) {
      if (dx.abs() > 1) f.flip = dx < 0;
      f.progressT = 0;
      f.bestD = 1e9;
      if (f.cdLeft <= 0 && _royalReady(f)) _attack(f);
    } else {
      _move(f, dx / d, dy / d, dt, d);
    }
    _writeBack(f);
  }

  // your soldiers are the village people: copy the fight state to them
  void _writeBack(DFighter f) {
    final a = f.agent;
    if (a == null || !f.alive) return;
    a.place(f.x + f.drawDx, f.y + f.drawDy);
    a.moving = f.moving;
    a.walk = f.walk;
    a.act = f.act;
    a.aim = f.aim;
    a.flip = f.flip;
    a.wait = 1;
    a.target = a.pos;
  }

  void _pickTarget(DFighter f) {
    DFighter? bf;
    var bd = 1e9;
    for (final o in fighters) {
      if (o.enemy == f.enemy || !o.alive || o.inside) continue;
      final d = _dist(f.x, f.y, o.x, o.y);
      if (d < bd) {
        bd = d;
        bf = o;
      }
    }

    if (!f.enemy && isRuler(f.type)) {
      f.tb = null;
      if (kingHides) {
        f.tf = null; // hidden: stays at the Town Hall and never fights
        return;
      }
      // "Let him fight": he goes out and defends the Town Hall. First choice
      // = whoever is smashing (or standing near) the Town Hall, otherwise
      // the nearest attacker, however far away.
      BState? hall;
      for (final s in states.values) {
        if (!s.wrecked && s.b.type == BType.townHall) hall = s;
      }
      DFighter? pick;
      var pd = 1e9;
      if (hall != null) {
        for (final o in fighters) {
          if (!o.enemy || !o.alive || o.inside) continue;
          final dh = _dist(o.x, o.y, hall.cx, hall.cy);
          if ((o.tb == hall || dh < 180) && dh < pd) {
            pd = dh;
            pick = o;
          }
        }
      }
      f.tf = pick ?? bf;
      // the Queen fights whatever the King fights (when she is near him), so
      // both hit the same foe at the same moment
      if (f.type == UType.queen) {
        final k = _partnerOf(f);
        if (k != null &&
            _dist(f.x, f.y, k.x, k.y) < 200 &&
            k.tf != null &&
            k.tf!.alive &&
            !k.tf!.inside) {
          f.tf = k.tf;
        }
      }
      return;
    }

    if (!f.enemy) {
      // protect the ruler first: rush whoever is close to him or targets him
      final king = _myKing();
      if (king != null) {
        DFighter? threat;
        var td = 1e9;
        for (final o in fighters) {
          if (!o.enemy || !o.alive) continue;
          final dk = _dist(o.x, o.y, king.x, king.y);
          if ((dk < 170 || o.tf == king) && dk < td) {
            td = dk;
            threat = o;
          }
        }
        if (threat != null) {
          f.tf = threat;
          f.tb = null;
          return;
        }
      }
      // your soldiers: hunt the nearest attacker, or hold the gathering point
      if (bf != null &&
          (!hasRally ||
              bd < 140 ||
              _dist(rallyX!, rallyY!, bf.x, bf.y) < 140)) {
        f.tf = bf;
      } else {
        f.tf = null;
      }
      f.tb = null;
      return;
    }

    final aggro = f.st.range > 60 ? f.st.range + 30 : 110.0;
    if (bf != null && bd <= aggro) {
      f.tf = bf;
      f.tb = null;
      return;
    }
    BState? bb;
    var bs = 1e9;
    for (final s in states.values) {
      if (s.wrecked) continue;
      var d = _dist(f.x, f.y, s.cx, s.cy);
      if (s.defense) d *= 0.55; // attackers love to smash defenses first
      if (d < bs) {
        bs = d;
        bb = s;
      }
    }
    if (bb != null) {
      f.tb = bb;
      f.tf = null;
      return;
    }
    f.tf = bf;
    f.tb = null;
  }

  // the shop stall and the owner's booth by the river (in world coordinates)
  static const List<List<double>> _stalls = [
    [-138, 376, -18, 498], // shop: left, top, right, bottom
    [-206, 410, -134, 490], // owner's booth
  ];
  static bool _inStall(double x, double y) {
    for (final r in _stalls) {
      if (x >= r[0] && x <= r[2] && y >= r[1] && y <= r[3]) return true;
    }
    return false;
  }

  // [through]: walk straight, ignoring buildings (the King going home
  // through his own cannons)
  /// True if a walking unit cannot stand here: a building, the shop or the
  /// owner's booth.
  bool _solid(double x, double y) => blockerAt(x, y) != null || _inStall(x, y);

  /// Which way leads out of whatever the point is inside (null if free).
  List<double>? _exitDir(double x, double y) {
    double? l, t, r, bt;
    final s = blockerAt(x, y);
    if (s != null) {
      l = s.b.x * cell;
      t = s.b.y * cell;
      r = (s.b.x + s.size) * cell;
      bt = (s.b.y + s.size) * cell;
    } else {
      for (final q in _stalls) {
        if (x >= q[0] && x <= q[2] && y >= q[1] && y <= q[3]) {
          l = q[0];
          t = q[1];
          r = q[2];
          bt = q[3];
        }
      }
    }
    if (l == null || t == null || r == null || bt == null) return null;
    final dl = x - l, dr = r - x, dt = y - t, db = bt - y;
    final m = min(min(dl, dr), min(dt, db));
    if (m == dl) return [-1.0, 0.0];
    if (m == dr) return [1.0, 0.0];
    if (m == dt) return [0.0, -1.0];
    return [0.0, 1.0];
  }

  /// One walking step of length [sp] in direction (ux, uy) that goes AROUND
  /// whatever is in the way (buildings, the shop, the booth) instead of
  /// pushing against it. Returns true if the unit moved.
  bool _stepAround(DFighter f, double ux, double uy, double sp) {
    if (f.flying || f.ghostT > 0) {
      f.x += ux * sp;
      f.y += uy * sp;
      return true;
    }
    final out = _exitDir(f.x, f.y);
    if (out != null) {
      // stuck inside something (one was dropped on it): walk straight out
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
          if (_solid(nx, ny)) continue;
          if (pass == 0 && _solid(f.x + dx * look, f.y + dy * look)) continue;
          if (a == 0) {
            f.detour = 0; // the way is free again
          } else {
            f.detour = sg; // keep to the same side until it is free
          }
          f.x = nx;
          f.y = ny;
          return true;
        }
      }
    }
    return false;
  }

  /// Watches a walking unit. If it does not get anywhere for a while it
  /// tries a sidestep, then the other side, and as a last resort slips past
  /// everything for a moment, so nobody can stay stuck for ever.
  void _watchStuck(DFighter f, double dt) {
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
      // sidestep: walk along the wall for a moment
      f.escX = -f.wantY * sg;
      f.escY = f.wantX * sg;
      f.escT = 0.6;
    } else {
      // nothing works: slip through everything for a short time
      f.ghostT = 1.0;
      f.stuckN = 0;
    }
  }

  // [through]: walk straight, ignoring buildings (the King going home
  // through his own cannons)
  void _move(
    DFighter f,
    double ux,
    double uy,
    double dt,
    double? dTarget, {
    bool through = false,
  }) {
    final sp = f.st.speed * walkBoost * dt;
    var moved = false;
    f.wantMove = true;
    f.wantX = ux;
    f.wantY = uy;
    if (f.ghostT > 0) f.ghostT -= dt;
    if (f.escT > 0 && !through) {
      f.escT -= dt;
      ux = f.escX;
      uy = f.escY;
    }
    if (through) {
      f.x += ux * sp;
      f.y += uy * sp;
      moved = true;
    } else {
      final before = f.lastBlocker;
      moved = _stepAround(f, ux, uy, sp);
      if (!moved) {
        // boxed in on every side: remember what blocks us (it may be smashed)
        f.lastBlocker = blockerAt(f.x + ux * 6, f.y + uy * 6) ?? before;
      } else if (blockerAt(f.x + ux * 8, f.y + uy * 8) != null) {
        f.lastBlocker = blockerAt(f.x + ux * 8, f.y + uy * 8);
      }
    }
    f.x = f.x.clamp(4.0, worldPx - 4);
    f.y = f.y.clamp(4.0, worldPx - 4);
    if (moved) {
      f.moving = true;
      f.walk += dt * f.st.speed * 0.35;
      // King and Queen share one gait clock: their steps are in unison
      if (isRuler(f.type)) f.walk = royalT * f.st.speed * 0.35;
      if (ux.abs() > 0.05) f.flip = ux < 0;
    }

    // attackers that cannot get closer smash whatever is in the way
    if (f.enemy && dTarget != null && !f.flying) {
      if (dTarget < f.bestD - 4) {
        f.bestD = dTarget;
        f.progressT = 0;
      } else {
        f.progressT += dt;
        final b = f.lastBlocker;
        if (f.progressT > 1.5 && b != null && !b.wrecked) {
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
    final live = fighters.where((f) => f.alive && !f.inside).toList();
    for (var i = 0; i < live.length; i++) {
      for (var j = i + 1; j < live.length; j++) {
        final a = live[i], b = live[j];
        if (a.flying != b.flying) continue;
        // the King walking home slips between his own soldiers
        if (!a.enemy && !b.enemy && (a.passing || b.passing)) continue;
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
        if (a.flying || !_solid(ax, ay)) {
          a.x = ax;
          a.y = ay;
        }
        if (b.flying || !_solid(bx, by)) {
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
  void _attack(DFighter f) {
    f.cdLeft = f.st.cd;
    f.act = 0;
    f.strikeTf = f.tf;
    f.strikeTb = f.tf == null ? f.tb : null;
    f.strikeT = (strikeAt[f.type] ?? 0.5) * attackLen(f.type);
    // turn to face the enemy (or building) that is being attacked
    final faceX = f.tf != null ? f.tf!.x : (f.tb != null ? f.tb!.cx : null);
    if (faceX != null && (faceX - f.x).abs() > 0.05) f.flip = faceX < f.x;
  }

  /// The blow lands / the shot leaves the weapon.
  void _release(DFighter f) {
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
        f.aim = weaponAim(f.type, f.x, f.y, f.flip, tf.x, tf.y - 10);
        final m = weaponTip(f.type, f.x, f.y, f.flip, f.aim);
        fx.add(_attackFx(f.type));
        final shot = Shot(
          m.x,
          m.y,
          tf.x,
          tf.y - 10,
          kind,
          flightTime(kind, _dist(m.x, m.y, tf.x, tf.y - 10)),
        );
        shot.follow = () => tf.alive ? Tip(tf.x, tf.y - 10) : null;
        shot.onHit = () => _hurt(tf, dmg, from: f);
        shots.add(shot);
      } else {
        // a melee blow only lands if the target is still within reach
        if (_dist(f.x, f.y, tf.x, tf.y) > f.st.range + 6 + 14) return;
        fx.add(_attackFx(f.type));
        _hurt(tf, dmg, from: f);
        _royalPerk(f, tf, dmg);
      }
    } else if (tb != null) {
      if (tb.wrecked) return;
      final dmg =
          f.dmg *
          (f.type == UType.artillery
              ? 1.8
              : (f.type == UType.king ? kingBuildingMul : 1.0));
      if (ranged) {
        f.aim = weaponAim(f.type, f.x, f.y, f.flip, tb.cx, tb.cy);
        final m = weaponTip(f.type, f.x, f.y, f.flip, f.aim);
        fx.add(_attackFx(f.type));
        final shot = Shot(
          m.x,
          m.y,
          tb.cx,
          tb.cy,
          kind,
          flightTime(kind, _dist(m.x, m.y, tb.cx, tb.cy)),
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
  void _royalPerk(DFighter f, DFighter tf, double dmg) {
    if (f.type == UType.king) {
      puffs.add(Puff(tf.x, tf.y - 4, true));
      for (final o in List<DFighter>.of(fighters)) {
        if (o == tf || o.enemy == f.enemy || !o.alive || o.inside) continue;
        if (_dist(o.x, o.y, tf.x, tf.y) <= kingSlamRadius) _hurt(o, dmg * 0.5);
      }
    } else if (f.type == UType.queen) {
      DFighter? best;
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

  void _hurt(DFighter t, double dmg, {DFighter? from}) {
    if (!t.alive) return;
    t.hp -= dmg;
    t.hitT = 0.22;
    if (from != null && from.st.range <= 50 && t.type != UType.elephant) {
      // a melee hit shoves the target back a little
      final kx = t.x - from.x, ky = t.y - from.y;
      final kd = max(1.0, sqrt(kx * kx + ky * ky));
      final nx = t.x + kx / kd * 3.5, ny = t.y + ky / kd * 2.0;
      if (!_solid(nx, ny)) {
        t.x = nx;
        t.y = ny;
      }
    }
    hits.add(DHit(t.x, t.y - 20, max(1, dmg.round()), t.enemy, false));
    if (t.hp > 0) return;
    t.hp = 0;
    t.act = -1;
    puffs.add(Puff(t.x, t.y - 8, false));
    puffs.add(Puff(t.x + 7, t.y - 2, false)); // dust where it fell
    puffs.add(Puff(t.x - 7, t.y - 4, false));
    fx.add(Fx.die);
    if (t.enemy) {
      t.deathT = 0;
      killed++;
      return;
    }
    final a = t.agent;
    if (a != null) engaged.remove(a);
    if (isRuler(t.type) && !kingCanDie) {
      // the King / Queen is only wounded: limps back home, nothing is lost
      kingWounded = true;
      t.deathT = 5;
      if (a != null) {
        a.act = -1;
        a.moving = false;
        a.wait = 1;
        a.target = a.pos;
      }
      return;
    }
    t.deathT = 0;
    lost[t.type] = (lost[t.type] ?? 0) + 1;
    units[t.type] = max(0, (units[t.type] ?? 0) - 1);
    if (a != null) agents.remove(a);
  }

  void _hurtBuilding(BState s, double dmg) {
    if (s.wrecked) return;
    final g = s.group;
    if (g != null) {
      // a hit on any farm of the field hurts the whole field
      final hp = s.hp - dmg;
      for (final m in g) {
        m.hp = max(0.0, hp);
        m.hitT = 0.15;
      }
      if (hp <= 0) _wreckField(g);
      return;
    }
    s.hp -= dmg;
    s.hitT = 0.15;
    if (s.hp <= 0) _wreck(s);
  }

  // the whole field falls at once: one boom, one pile of rubble, one loot pop
  void _wreckField(List<BState> g) {
    var coin = 0, food = 0;
    for (final m in g) {
      m.hp = 0;
      m.wrecked = true;
      coin += m.coinShare;
      food += m.foodShare;
    }
    wrecked++;
    coinStolen += coin;
    foodStolen += food;
    final tl = g.first.b;
    final cx = (tl.x + 1) * cell, cy = (tl.y + 1) * cell;
    puffs.add(Puff(cx, cy, true));
    fx.add(Fx.boom);
    var dy = 0.0;
    if (coin > 0) {
      popups.add(DPop(cx, cy - 10 - dy, true, coin, false));
      dy += 22;
    }
    if (food > 0) {
      popups.add(DPop(cx, cy - 10 - dy, false, food, false));
    }
  }

  void _wreck(BState s) {
    s.hp = 0;
    s.wrecked = true;
    wrecked++;
    if (s.b.type == BType.townHall) townHallFell = true;
    coinStolen += s.coinShare;
    foodStolen += s.foodShare;
    puffs.add(Puff(s.cx, s.cy, true));
    fx.add(Fx.boom);
    var dy = 0.0;
    if (s.coinShare > 0) {
      popups.add(DPop(s.cx, s.cy - 10 - dy, true, s.coinShare, false));
      dy += 22;
    }
    if (s.foodShare > 0) {
      popups.add(DPop(s.cx, s.cy - 10 - dy, false, s.foodShare, false));
    }
  }

  // where a shot leaves the building: the end of the cannon barrel, or the
  // archer's bow on top of the tower (same spots as in game_icons.dart)
  Tip _towerMuzzle(BState s) {
    final left = s.facing && cos(s.face) < 0;
    double ax, ay;
    if (s.b.type == BType.cannon) {
      final tilt = s.facing
          ? (atan2(sin(s.face), cos(s.face).abs()) * 0.6 - 0.2)
                .clamp(-0.8, 0.15)
                .toDouble()
          : -0.45;
      ax = 50 + 44 * cos(tilt); // barrel tip, turned by the barrel angle
      ay = 54 + 44 * sin(tilt);
      if (left) ax = 100 - ax;
    } else {
      ax = left ? 36 : 64; // the bow, held out in front of the archer
      ay = 26.5;
    }
    final lv = s.b.level;
    if (lv > 1) {
      final xf = lv <= 2
          ? [0.95, 88.0]
          : lv == 3
          ? [0.9, 86.0]
          : lv == 4
          ? [0.86, 86.0]
          : lv <= 6
          ? [0.8, 84.0]
          : lv <= 8
          ? [0.76, 84.0]
          : lv <= 10
          ? [0.72, 84.0]
          : [0.7, 78.0];
      ax = 50 + (ax - 50) * xf[0];
      ay = xf[1] + (ay - xf[1]) * xf[0];
    }
    final size = s.size * cell - 2;
    final k = size / 100;
    return Tip(s.cx - size / 2 + ax * k, s.cy - size / 2 + ay * k);
  }

  // ---- your cannons and archer towers

  void _updateDefense(BState s, double dt) {
    if (!s.defense || s.b.upgrading) return;
    s.cdLeft = max(0, s.cdLeft - dt);
    s.shotAge += dt;
    if (s.act >= 0) {
      s.act += dt / defActLen(s.b.type);
      if (s.act >= 1) s.act = -1;
    }
    // an archer that is drawing the bow: the arrow leaves at the release
    final pend = s.strikeTarget;
    if (pend != null) {
      if (!pend.alive) {
        // the target died while the bow was drawn: lower it, no arrow
        s.strikeTarget = null;
        s.strikeT = -1;
        s.act = -1;
        s.cdLeft = min(s.cdLeft, 0.2);
      } else {
        s.strikeT -= dt;
        if (s.strikeT <= 0) {
          s.strikeTarget = null;
          s.strikeT = -1;
          _fireTower(s, pend);
        }
      }
    }
    // always turn toward the closest enemy, also while reloading
    DFighter? near;
    var nd = 1e9;
    for (final o in fighters) {
      if (!o.enemy || !o.alive) continue;
      if (s.b.type == BType.cannon && o.flying) continue;
      final dd = _dist(s.cx, s.cy, o.x, o.y);
      if (dd < nd) {
        nd = dd;
        near = o;
      }
    }
    if (near != null) {
      final want = atan2(near.y - s.cy, near.x - s.cx);
      if (!s.facing) {
        s.face = want;
        s.facing = true;
      } else {
        var diff = want - s.face;
        while (diff > pi) diff -= 2 * pi;
        while (diff < -pi) diff += 2 * pi;
        s.face += diff * min(1.0, dt * 8);
      }
    }
    if (s.strikeTarget != null) return; // archer is drawing the bow
    if (s.cdLeft > 0) return;
    final range = homeDefRange(s.b.type);
    DFighter? best;
    var bd = 1e9;
    for (final o in fighters) {
      if (!o.enemy || !o.alive) continue;
      if (s.b.type == BType.cannon && o.flying) continue; // cannons miss air
      final d = _dist(s.cx, s.cy, o.x, o.y);
      if (d < range && d < bd) {
        bd = d;
        best = o;
      }
    }
    if (best == null) return;
    // only shoot once the barrel / bow really points at the target
    var turnLeft = atan2(best.y - s.cy, best.x - s.cx) - s.face;
    while (turnLeft > pi) turnLeft -= 2 * pi;
    while (turnLeft < -pi) turnLeft += 2 * pi;
    if (turnLeft.abs() > 0.35) return;
    s.cdLeft = defCd(s.b.type);
    s.aim = atan2(best.y - s.cy, best.x - s.cx);
    if (s.b.type == BType.cannon) {
      _fireTower(s, best); // muzzle flash and ball leave together
    } else {
      s.act = 0; // start drawing the bow: the arrow follows at the release
      s.strikeTarget = best;
      s.strikeT = towerArcherRelease * defActLen(s.b.type);
    }
  }

  /// The cannon fires / the archer lets go: the shot flies from the muzzle and
  /// hurts the target when it lands.
  void _fireTower(BState s, DFighter tg) {
    final isCannon = s.b.type == BType.cannon;
    final kind = isCannon ? 1 : 0;
    final m = _towerMuzzle(s);
    s.shotAge = 0;
    fx.add(isCannon ? Fx.cannon : Fx.arrow);
    final dmg = defDmg(s.b.type, s.b.level) * defDmgMul(s.b.type, s.b.level);
    final shot = Shot(
      m.x,
      m.y,
      tg.x,
      tg.y - 10,
      kind,
      flightTime(kind, _dist(m.x, m.y, tg.x, tg.y - 10)),
    );
    shot.follow = () => tg.alive ? Tip(tg.x, tg.y - 10) : null;
    shot.onHit = () => _hurt(tg, dmg);
    shots.add(shot);
  }

  // ---- result

  DefenseResult result() {
    final win = outcome == DefenseOutcome.victory;
    final half = outcome == DefenseOutcome.repelled;
    final v = wave.value;
    return DefenseResult(
      wave: wave,
      outcome: outcome,
      killed: killed,
      wrecked: wrecked,
      coinStolen: coinStolen,
      foodStolen: foodStolen,
      coinReward: win
          ? (v * winCoinShare).round()
          : (half ? (v * winCoinShare / 2).round() : 0),
      foodReward: win
          ? (v * winFoodShare).round()
          : (half ? (v * winFoodShare / 2).round() : 0),
      lost: Map.of(lost),
      kingWounded: kingWounded,
    );
  }
}
