import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'battle_sim.dart';
import 'game_icons.dart';
import 'lawn.dart';
import 'main.dart';
import 'profile.dart';
import 'raid_map.dart';
import 'save_game.dart';
import 'sounds.dart';
import 'village_backdrop.dart';

// Raid screens:
//   RaidMapScreen  - the sea map: 100 villages + an endless chain after them
//   BattleScreen   - drop your troops, smash the village, take the loot
// The fight itself is in battle_sim.dart. Opened from the swords button
// in the top bar of the village (see openRaid() in main.dart).

String _clock(double secs) {
  final s = secs.ceil();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

Color _ratingColor(String rating) {
  switch (rating) {
    case 'Easy':
      return const Color(0xFF43A047);
    case 'Medium':
      return const Color(0xFFFB8C00);
    case 'Hard':
      return const Color(0xFFE64A19);
    case 'Very hard':
      return const Color(0xFFC62828);
    case 'Legendary':
      return const Color(0xFF212121);
    default:
      return const Color(0xFF6A1B9A);
  }
}

// ============================================================ village list

class RaidMapScreen extends StatefulWidget {
  const RaidMapScreen({
    super.key,
    required this.units,
    required this.stars,
    required this.coinSpace,
    required this.foodSpace,
    required this.onResult,
  });
  final Map<UType, int> units; // the real army (same map as the game uses)
  final Map<int, int> stars; // best stars per village
  final int Function() coinSpace; // room left in coin storage
  final int Function() foodSpace; // room left in food storage
  final void Function(BattleResult) onResult;

  @override
  State<RaidMapScreen> createState() => _RaidMapScreenState();
}

class _RaidMapScreenState extends State<RaidMapScreen> {
  bool practice =
      false; // fallen troops are gone for good unless you turn this on
  int? selected; // village the ship sails to (shown at the bottom)
  bool showInfo = false; // army / practice panel at the top
  final ValueNotifier<int> recenter = ValueNotifier<int>(0);

  @override
  void dispose() {
    recenter.dispose();
    super.dispose();
  }

  int get totalUnits => widget.units.values.fold(0, (a, b) => a + b);

  // the only village you may attack now (you win them one by one)
  int get frontier => raidFrontier(widget.stars);

  void locked(int i) {
    final f = frontier;
    final msg = i < f
        ? '${villageAt(i).name} is already yours.'
        : 'Win ${villageAt(f).name} (village ${f + 1}) first!';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
      );
  }

  Future<void> attack(int i) async {
    // make sure every sound is ready before the fight starts (phone)
    await Sound.prewarm().timeout(const Duration(seconds: 3), onTimeout: () {});
    Sound.play(Sfx.battleStart, volume: 0.9); // also wakes up browser audio
    final army = <UType, int>{
      for (final e in widget.units.entries)
        if (e.value > 0 && Profile.owns(e.key)) e.key: e.value,
    };
    final r = await Navigator.of(context).push<BattleResult>(
      MaterialPageRoute(
        builder: (_) => BattleScreen(
          index: i,
          army: army,
          practice: practice,
          coinSpace: widget.coinSpace(),
          foodSpace: widget.foodSpace(),
        ),
      ),
    );
    if (r != null) widget.onResult(r);
    if (mounted) {
      setState(() {
        // you won: the ship sails on to the next (new) village by itself
        final f = frontier;
        if (selected != null && selected != f) selected = f;
      });
    }
  }

  // number of villages you have won (they are always 0 .. frontier-1)
  int get conquered => frontier;

  Widget header() {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Your army',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final t in UType.values)
                  if ((widget.units[t] ?? 0) > 0)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GameIcon(uinfos[t]!.icon, size: 30),
                        const SizedBox(width: 3),
                        Text(
                          '${widget.units[t]}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const GameIcon(coinIcon, size: 20),
                const SizedBox(width: 4),
                Text('room ${widget.coinSpace()}'),
                const SizedBox(width: 16),
                const GameIcon(foodIcon, size: 20),
                const SizedBox(width: 4),
                Text('room ${widget.foodSpace()}'),
              ],
            ),
            const Text(
              'Loot above your storage room is lost. '
              'Build or upgrade Coin / Food Halls for more room.',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 4),
            Text(
              'Conquered: $conquered villages  -  next: village ${conquered + 1}.\n'
              'Win a village (${winStars == 3 ? '3 stars' : '$winStars stars: Town Hall + half of the village'}) '
              'to open the next one. The sea never ends!',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF2E7D32),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Practice mode (no losses)'),
              subtitle: Text(
                'OFF: troops that fall are gone for good. If YOU (the '
                '${Profile.title.toUpperCase()}) fall you lose '
                '${Profile.hardcore ? 'EVERYTHING and start the game again! ' : 'your army and half of your treasure, and go back to your last treasure village. '}'
                'ON: nobody dies for real. Loot always counts.',
              ),
              value: practice,
              onChanged: (v) => setState(() => practice = v),
            ),
          ],
        ),
      ),
    );
  }

  Widget villageCard(int i) {
    final v = villageAt(i).withPower(villageAt(i).power * raidMercy(i));
    final tired = ((1 - raidMercy(i)) * 100).round();
    final stars = widget.stars[i] ?? 0;
    final col = _ratingColor(v.rating);
    final attackBtn = FilledButton.icon(
      style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
      icon: const GameIcon(GIcon.swordsman, size: 20),
      onPressed: totalUnits > 0 ? () => attack(i) : null,
      label: Text(totalUnits > 0 ? 'Attack' : 'No army'),
    );
    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: Color(v.grassA),
              child: Text(
                '${i + 1}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    v.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  Text(
                    '${v.ruler}  -  ${v.rating}',
                    style: TextStyle(
                      color: col,
                      fontWeight: FontWeight.w600,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            for (var s = 0; s < 3; s++)
              Icon(
                s < stars ? Icons.star_rounded : Icons.star_outline_rounded,
                color: const Color(0xFFFFB300),
                size: 18,
              ),
          ],
        ),
        const SizedBox(height: 4),
        DefaultTextStyle.merge(
          style: const TextStyle(fontSize: 12),
          child: Wrap(
            spacing: 12,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const GameIcon(coinIcon, size: 18),
                  const SizedBox(width: 4),
                  Text(
                    '${v.coin}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const GameIcon(foodIcon, size: 18),
                  const SizedBox(width: 4),
                  Text(
                    '${v.food}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              Text('${v.buildingCount} buildings'),
              Text('${v.defenseCount} cannons / towers'),
            ],
          ),
        ),
        if (tired > 0)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              'The defenders are tired from your last fight: -$tired% strength',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Color(0xFF2E7D32),
              ),
            ),
          ),
        if (v.boss || (i + 1) % 10 == 0)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              v.boss && (i + 1) % 10 == 0
                  ? 'BOSS + TREASURE village: win it for a big bonus!'
                  : v.boss
                  ? 'BOSS village: tougher, but the loot is bigger.'
                  : 'TREASURE village: win it for a big bonus!',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Color(0xFFB71C1C),
              ),
            ),
          ),
        const SizedBox(height: 4),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Defenders',
              style: TextStyle(fontSize: 11.5, color: Colors.black87),
            ),
            const SizedBox(width: 8),
            for (final e in v.army.entries) ...[
              GameIcon(uinfos[e.key]!.icon, size: 22),
              const SizedBox(width: 2),
              Text(
                '${e.value}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ],
    );
    // glass card: you can see the sea (and the ship) moving behind it
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              // frosted white, brighter at the top-left like real glass
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: 0.32),
                  Colors.white.withValues(alpha: 0.12),
                ],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.75),
                width: 1.4,
              ),
            ),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: DefaultTextStyle.merge(
              style: const TextStyle(
                shadows: [Shadow(color: Color(0xCCFFFFFF), blurRadius: 4)],
              ),
              child: LayoutBuilder(
                builder: (context, box) {
                  // the info scrolls if needed; the Attack button never leaves
                  // the screen (beside the info when wide, below it when narrow)
                  final scroll = SingleChildScrollView(child: info);
                  if (box.maxWidth >= 440) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(child: scroll),
                        const SizedBox(width: 12),
                        attackBtn,
                      ],
                    );
                  }
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: scroll),
                      const SizedBox(height: 8),
                      Align(alignment: Alignment.centerRight, child: attackBtn),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Round "back home" button that floats over the sea.
  Widget homeButton() {
    return Tooltip(
      message: 'Back to your village',
      child: Material(
        color: Colors.transparent,
        elevation: 6,
        shadowColor: Colors.black87,
        borderRadius: BorderRadius.circular(30),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF81C784), Color(0xFF2E7D32)],
            ),
            border: Border.all(color: Colors.white, width: 2.2),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(30),
            onTap: () => Navigator.of(context).maybePop(),
            child: const Padding(
              padding: EdgeInsets.fromLTRB(8, 4, 16, 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GameIcon(GIcon.townHall, size: 36),
                  SizedBox(width: 6),
                  Text(
                    'Home',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      shadows: [
                        Shadow(color: Color(0x88000000), blurRadius: 3),
                      ],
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

  Widget armyBar() {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final t in UType.values)
                      if ((widget.units[t] ?? 0) > 0)
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Row(
                            children: [
                              GameIcon(uinfos[t]!.icon, size: 26),
                              const SizedBox(width: 2),
                              Text(
                                '${widget.units[t]}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                    const GameIcon(coinIcon, size: 18),
                    const SizedBox(width: 3),
                    Text('${widget.coinSpace()}'),
                    const SizedBox(width: 10),
                    const GameIcon(foodIcon, size: 18),
                    const SizedBox(width: 3),
                    Text('${widget.foodSpace()}'),
                    Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.emoji_events_rounded,
                            size: 20,
                            color: Color(0xFFFFB300),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            'Village ${frontier + 1}  (best ${max(SaveGame.best, frontier)})',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                    ),
                    if (practice)
                      const Padding(
                        padding: EdgeInsets.only(left: 10),
                        child: Text(
                          'Practice',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF2E7D32),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Go to the next village',
              icon: const Icon(Icons.my_location_rounded),
              onPressed: () => recenter.value++,
            ),
            IconButton(
              tooltip: 'Army and settings',
              icon: Icon(showInfo ? Icons.expand_less : Icons.tune),
              onPressed: () => setState(() => showInfo = !showInfo),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sel = selected;
    final h = MediaQuery.of(context).size.height;
    return Scaffold(
      backgroundColor: const Color(0xFF16457F),
      body: Stack(
        children: [
          Positioned.fill(
            child: SeaMap(
              stars: widget.stars,
              selected: sel,
              ratingColor: _ratingColor,
              onSelect: (i) => setState(() => selected = i),
              onLocked: locked,
              recenter: recenter,
            ),
          ),
          Positioned(
            top: 0,
            left: 8,
            right: 8,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            homeButton(),
                            const SizedBox(width: 8),
                            Expanded(child: armyBar()),
                          ],
                        ),
                        if (showInfo)
                          ConstrainedBox(
                            constraints: BoxConstraints(maxHeight: h * 0.55),
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.only(top: 6),
                              child: header(),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (sel == null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 16,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xCC263238),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'Tap the glowing island to sail there  -  drag to explore',
                      style: TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                ),
              ),
            )
          else
            Positioned(
              left: 8,
              right: 8,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 640,
                      maxHeight: h * 0.45,
                    ),
                    child: villageCard(sel),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ================================================================== battle

class BattleScreen extends StatefulWidget {
  const BattleScreen({
    super.key,
    required this.index,
    required this.army,
    required this.practice,
    required this.coinSpace,
    required this.foodSpace,
  });
  final int index;
  final Map<UType, int> army;
  final bool practice;
  final int coinSpace, foodSpace;

  @override
  State<BattleScreen> createState() => _BattleScreenState();
}

class _BattleScreenState extends State<BattleScreen>
    with SingleTickerProviderStateMixin {
  // defenders get 8% weaker for every fight you lost here (see raidMercy)
  late final EnemyVillage village = villageAt(widget.index)
      .withPower(villageAt(widget.index).power * raidMercy(widget.index));
  late final BattleSim sim = BattleSim(
    village,
    widget.army,
    seed: DateTime.now().millisecondsSinceEpoch & 0xFFFF,
  );
  late final Ticker ticker;
  final TransformationController tc = TransformationController();
  bool viewReady = false;
  double viewW = 0, viewH = 0, fitScale = 0.5;

  Matrix4 fitMatrix() {
    final dx = (viewW - isoW * fitScale) / 2 - padX * fitScale;
    final dy = (viewH - isoH * fitScale) / 2 - padY * fitScale;
    return Matrix4.identity()
      ..translate(dx, dy)
      ..scale(fitScale);
  }

  Duration lastFrame = Duration.zero;
  double clock = 0; // animation time, runs from the start
  double speed = 1;
  UType? selected;
  DateTime lastDrop = DateTime(2000);
  String? hintText;
  DateTime hintUntil = DateTime(2000);
  bool showResult = false;
  BattleResult? result;

  @override
  void initState() {
    super.initState();
    pickNext();
    ticker = createTicker(onFrame)..start();
  }

  @override
  void dispose() {
    Sound.stopAll();
    ticker.dispose();
    tc.dispose();
    super.dispose();
  }

  void pickNext() {
    selected = null;
    for (final t in UType.values) {
      if ((sim.reserve[t] ?? 0) > 0) {
        selected = t;
        return;
      }
    }
  }

  void onFrame(Duration elapsed) {
    if (Sound.suspended) {
      lastFrame = elapsed; // app in the background: the fight stands still
      return;
    }
    final dt = ((elapsed - lastFrame).inMicroseconds / 1e6)
        .clamp(0.0, 0.1)
        .toDouble();
    lastFrame = elapsed;
    clock += dt;
    var left = dt * speed;
    while (left > 0) {
      final h = min(0.05, left);
      sim.step(h);
      left -= h;
    }
    playFx();
    // the King fell in a real raid: the battle is over, the game is lost
    if (sim.kingFell && !widget.practice && !sim.over) sim.finish();
    if (sim.over && !showResult) {
      showResult = true;
      result = sim.result(widget.index, widget.practice);
      final lostKing = sim.kingFell && !widget.practice;
      Sound.stopAll(); // cancel late battle sounds
      Sound.play(sim.stars > 0 && !lostKing ? Sfx.levelUp : Sfx.error);
    }
    if (selected != null && (sim.reserve[selected!] ?? 0) <= 0) pickNext();
    if (mounted) setState(() {});
  }

  void playFx() {
    for (final f in sim.fx) {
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
    sim.fx.clear();
  }

  void hint(String s) {
    hintText = s;
    hintUntil = DateTime.now().add(const Duration(milliseconds: 1800));
  }

  void dropAt(Offset p) {
    final t = selected;
    if (t == null || sim.over) return;
    final w = isoInverse(p.dx - padX, p.dy - padY); // tap -> diamond map
    if (!sim.deploy(t, w.x, w.y)) {
      hint('Drop troops on the glowing border of the map');
      return;
    }
    // played right here, inside the tap, so the browser always allows it
    if (t == UType.dragon) {
      Sound.play(Sfx.roar, volume: 0.9);
    } else if (t == UType.elephant) {
      Sound.play(Sfx.trumpet, volume: 0.9);
    } else {
      Sound.play(Sfx.deploy, volume: 0.9);
    }
  }

  void leave() {
    if (showResult) {
      Navigator.of(context).pop(result);
      return;
    }
    if (!sim.started) {
      Navigator.of(context).pop();
      return;
    }
    sim.finish(); // the next frame shows the result card
  }

  // ------------------------------------------------------------------ UI

  Widget pill(Widget lead, String text, {Color color = Colors.white}) {
    return Container(
      margin: const EdgeInsets.only(left: 8),
      padding: const EdgeInsets.fromLTRB(4, 3, 10, 3),
      decoration: BoxDecoration(
        color: Colors.white12,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          lead,
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }

  Widget hud() {
    final low = sim.started && sim.timeLeft < 20;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0x55263238), // see the village behind it
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white24, width: 1.2),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                FilledButton.tonal(
                  onPressed: leave,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(sim.started ? 'End battle' : 'Back'),
                ),
                pill(
                  const Icon(
                    Icons.timer_rounded,
                    color: Colors.white70,
                    size: 22,
                  ),
                  _clock(sim.started ? sim.timeLeft : battleTimeLimit),
                  color: low ? Colors.redAccent : Colors.white,
                ),
                pill(
                  const Icon(
                    Icons.local_fire_department_rounded,
                    color: Color(0xFFFF7043),
                    size: 22,
                  ),
                  '${sim.percent}%',
                ),
                if (shipSupport && sim.started)
                  pill(
                    Icon(
                      Icons.directions_boat_rounded,
                      color: sim.shipAlive
                          ? const Color(0xFF4FC3F7)
                          : Colors.redAccent,
                      size: 22,
                    ),
                    sim.shipAlive
                        ? '${(sim.shipHp / shipMaxHp * 100).ceil()}%'
                        : 'Sunk',
                    color: sim.shipAlive ? Colors.white : Colors.redAccent,
                  ),
                pill(const GameIcon(coinIcon, size: 24), '${sim.coinLoot}'),
                pill(const GameIcon(foodIcon, size: 24), '${sim.foodLoot}'),
                IconButton(
                  tooltip: Sound.enabled ? 'Sound on' : 'Sound off',
                  icon: Icon(
                    Sound.enabled
                        ? Icons.volume_up_rounded
                        : Icons.volume_off_rounded,
                    color: Colors.white,
                  ),
                  onPressed: () {
                    Sound.enabled = !Sound.enabled;
                    if (Sound.enabled) Sound.play(Sfx.levelUp);
                  },
                ),
                TextButton(
                  onPressed: () => speed = speed >= 3 ? 1.0 : speed + 1,
                  child: Text(
                    'x${speed.toInt()}',
                    style: const TextStyle(
                      color: Colors.amber,
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget unitCard(UType t, {bool vertical = false}) {
    final n = sim.reserve[t] ?? 0;
    final sel = selected == t;
    return GestureDetector(
      onTap: n > 0 ? () => selected = t : null,
      child: Opacity(
        opacity: n > 0 ? 1 : 0.35,
        child: Container(
          width: 62,
          height: vertical ? 66 : null,
          margin: vertical
              ? const EdgeInsets.only(bottom: 6)
              : const EdgeInsets.only(right: 8),
          decoration: BoxDecoration(
            color: sel ? Colors.white24 : Colors.white10,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: sel ? Colors.amber : Colors.transparent,
              width: 2,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              GameIcon(uinfos[t]!.icon, size: vertical ? 34 : 38),
              Text(
                'x$n',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The "Send all" button: a glossy orange pill with an arrow icon.
  Widget sendAllButton({required bool compact}) {
    final enabled = sim.reserveCount > 0 && !sim.over;
    const shadow = [Shadow(color: Color(0x88000000), blurRadius: 3)];
    final icon = Icon(
      Icons.double_arrow_rounded,
      color: Colors.white,
      size: compact ? 22 : 24,
      shadows: shadow,
    );
    const label = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        'Send all',
        maxLines: 1,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w900,
          fontSize: 14,
          shadows: shadow,
        ),
      ),
    );
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: enabled ? 1 : 0.4,
      child: Container(
        width: compact ? double.infinity : 104,
        height: compact ? 54 : 52,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(compact ? 14 : 26),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFCA28), Color(0xFFFB8C00), Color(0xFFE65100)],
            stops: [0.0, 0.55, 1.0],
          ),
          border: Border.all(color: const Color(0xCCFFFFFF), width: 1.6),
          boxShadow: enabled
              ? const [
                  BoxShadow(
                    color: Color(0x66000000),
                    blurRadius: 6,
                    offset: Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(compact ? 14 : 26),
            onTap: enabled
                ? () {
                    Sound.play(Sfx.charge);
                    sim.deployAll(includeKing: widget.practice);
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: compact
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [icon, label],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        icon,
                        const SizedBox(width: 4),
                        Flexible(child: label),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget tray({bool side = false}) {
    final types = [
      for (final t in UType.values)
        if (widget.army.containsKey(t)) t,
    ];
    if (side) {
      return Container(
        width: 78,
        color: barColor,
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        child: Column(
          children: [
            Expanded(
              child: ListView(
                children: [for (final t in types) unitCard(t, vertical: true)],
              ),
            ),
            const SizedBox(height: 4),
            sendAllButton(compact: true),
          ],
        ),
      );
    }
    return Container(
      color: barColor,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: SizedBox(
        height: 70,
        child: Row(
          children: [
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [for (final t in types) unitCard(t)],
              ),
            ),
            const SizedBox(width: 4),
            sendAllButton(compact: false),
          ],
        ),
      ),
    );
  }

  Widget resultCard() {
    final r = result!;
    final kingGone = r.kingDied && !r.practice;
    final coinGain = kingGone ? 0 : min(r.coin, widget.coinSpace);
    final foodGain = kingGone ? 0 : min(r.food, widget.foodSpace);
    // you win a village with winStars stars: only then the next one opens
    final win = r.stars >= winStars && !kingGone; // King died = never a victory
    final shownStars = kingGone ? 0 : r.stars;
    final bonusMul = win ? winBonus(widget.index, 0, r.stars) : 0.0;
    final bonusCoin = (village.coin * bonusMul).round();
    final bonusFood = (village.food * bonusMul).round();
    final treasure = win && (widget.index + 1) % 10 == 0;
    final title = win
        ? 'Victory!'
        : r.stars > 0 && !kingGone
        ? 'Not enough'
        : 'Defeat';
    final titleColor = win ? Colors.green.shade700 : Colors.red.shade700;
    return LayoutBuilder(
      builder: (context, box) {
        // short screens (phone on its side): smaller type, tighter spacing
        final compact = box.maxHeight < 430;
        final gap = compact ? 6.0 : 12.0;
        final starSize = compact ? 30.0 : 44.0;
        final rewardIcon = compact ? 24.0 : 30.0;
        final rewardText = TextStyle(
          fontSize: compact ? 17 : 20,
          fontWeight: FontWeight.w800,
        );
        final titleText = Text(
          title,
          style: TextStyle(
            fontSize: compact ? 24 : 30,
            fontWeight: FontWeight.w900,
            color: titleColor,
          ),
        );
        final stars = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var s = 0; s < 3; s++)
              Icon(
                s < shownStars
                    ? Icons.star_rounded
                    : Icons.star_outline_rounded,
                color: const Color(0xFFFFB300),
                size: starSize,
              ),
          ],
        );
        final rewards = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GameIcon(coinIcon, size: rewardIcon),
            const SizedBox(width: 6),
            Text('+$coinGain', style: rewardText),
            SizedBox(width: compact ? 16 : 24),
            GameIcon(foodIcon, size: rewardIcon),
            const SizedBox(width: 6),
            Text('+$foodGain', style: rewardText),
          ],
        );
        final details = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${village.name}: ${r.percent}% destroyed',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: compact ? 13 : 15),
            ),
            SizedBox(height: gap),
            rewards,
            if (bonusMul > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${treasure ? 'TREASURE! ' : ''}Victory bonus: '
                  '+$bonusCoin coin, +$bonusFood food',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF2E7D32),
                  ),
                ),
              ),
            if (coinGain < r.coin || foodGain < r.food)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Storage full: ${r.coin - coinGain} coin and '
                  '${r.food - foodGain} food were lost.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.red.shade700, fontSize: 12),
                ),
              ),
            SizedBox(height: gap),
            if (!kingGone)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  win
                      ? 'Well done, ${Profile.title} ${Profile.name}! '
                            'The next village is waiting.'
                      : r.stars > 0
                      ? 'Destroy the Town Hall and half of the village to '
                            'win. Try again, ${Profile.title} ${Profile.name}!'
                      : '${Profile.title} ${Profile.name}, try again!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: compact ? 14 : 16,
                    color: Colors.red.shade700,
                  ),
                ),
              ),
            if (kingGone)
              Text(
                '${Profile.title.toUpperCase()} ${Profile.name.toUpperCase()} HAS FALLEN!\n${Profile.hardcore ? 'You lose everything and start again from the beginning.' : 'You lose your army and half of your treasure.'}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.red.shade800,
                  fontWeight: FontWeight.w900,
                  fontSize: compact ? 14 : 16,
                ),
              )
            else if (r.practice)
              const Text(
                'Practice mode: your army is safe.',
                style: TextStyle(color: Colors.black54),
              )
            else if (r.lost.isEmpty)
              const Text(
                'No units lost.',
                style: TextStyle(color: Colors.black54),
              )
            else
              Column(
                children: [
                  const Text(
                    'Units lost for good - buy new ones in the shop',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.black54),
                  ),
                  Wrap(
                    spacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final e in r.lost.entries)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GameIcon(uinfos[e.key]!.icon, size: 28),
                            Text(
                              'x${e.value}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
          ],
        );
        final button = FilledButton(
          onPressed: leave,
          child: Text(kingGone ? 'Start again' : 'Back to map'),
        );
        return Container(
          color: Colors.black54,
          alignment: Alignment.center,
          padding: EdgeInsets.all(compact ? 8 : 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: EdgeInsets.all(compact ? 12 : 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // everything scrolls if it is still too tall; the button
                    // below always stays on screen
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (compact)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  titleText,
                                  const SizedBox(width: 12),
                                  stars,
                                ],
                              )
                            else ...[
                              titleText,
                              const SizedBox(height: 4),
                              stars,
                            ],
                            SizedBox(height: compact ? 4 : 0),
                            details,
                          ],
                        ),
                      ),
                    ),
                    SizedBox(height: compact ? 8 : 16),
                    button,
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final showHint = DateTime.now().isBefore(hintUntil) && hintText != null;
    // phone on its side: the troops move to a rail on the left, so the
    // battlefield gets the full height of the screen
    final mq = MediaQuery.of(context).size;
    final side = mq.width > mq.height && mq.height < 520;
    final Widget mapArea = Stack(
      children: [
        LayoutBuilder(
          builder: (context, box) {
            viewW = box.maxWidth;
            viewH = box.maxHeight;
            fitScale = min(viewW / isoW, viewH / isoH);
            if (!viewReady) {
              viewReady = true;
              tc.value = fitMatrix(); // start zoomed out
            }
            // You can only look around the village and its scenery, never past
            // the edge of the picture (that was the black background). The
            // allowed area is at least as big as the screen at the most
            // zoomed-out view, so no black strip can show up there either.
            final extraW = (viewW / fitScale - isoW + 8).clamp(180.0, 2 * padX);
            final extraH = (viewH / fitScale - isoH + 8).clamp(160.0, 2 * padY);
            return InteractiveViewer(
              transformationController: tc,
              constrained: false,
              minScale: fitScale,
              maxScale: 3.0,
              boundaryMargin: EdgeInsets.fromLTRB(
                -padX + extraW / 2,
                -padY + extraH / 2,
                -padX + extraW / 2,
                -padY + extraH / 2,
              ),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => dropAt(d.localPosition),
                // hold, then drag along the border to drop many
                onLongPressStart: (d) => dropAt(d.localPosition),
                onLongPressMoveUpdate: (d) {
                  final now = DateTime.now();
                  if (now.difference(lastDrop).inMilliseconds > 130) {
                    lastDrop = now;
                    dropAt(d.localPosition);
                  }
                },
                child: CustomPaint(
                  size: const Size(isoW + 2 * padX, isoH + 2 * padY),
                  painter: BattlePainter(
                    sim,
                    selected != null && !sim.over,
                    clock,
                  ),
                ),
              ),
            );
          },
        ),
        Positioned(top: 6, left: 8, right: 8, child: hud()),
        Positioned(
          left: 10,
          bottom: 10,
          child: FloatingActionButton.small(
            heroTag: 'battlefit',
            tooltip: 'See whole village',
            onPressed: () => tc.value = fitMatrix(),
            child: const Icon(Icons.fit_screen),
          ),
        ),
        if (!sim.started && !showHint)
          Positioned(
            top: 58,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x66263238),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.white24),
                      ),
                      // first pick a troop, then tap the glowing edge
                      child: Text(
                        selected == null
                            ? 'Choose a troop below'
                            : 'Tap the glowing edge to send it in',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (showHint)
          Positioned(
            top: 58,
            left: 0,
            right: 0,
            child: Center(
              child: Card(
                color: Colors.red.shade700,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Text(
                    hintText!,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
        if (showResult && result != null) Positioned.fill(child: resultCard()),
      ],
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leave();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF1B2327),
        body: SafeArea(
          child: Column(
            children: [
              if (side)
                Expanded(
                  child: Row(
                    children: [
                      tray(side: true),
                      Expanded(child: mapArea),
                    ],
                  ),
                )
              else ...[
                Expanded(child: mapArea),
                tray(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ================================================================= painter

// The picture is bigger than the diamond map: the extra room around it shows
// the same scenery as your own village (forest, mountains, river, lake).
const double padX = 400;
const double padY = 700;

class _It {
  _It(this.y, this.draw);
  final double y;
  final VoidCallback draw;
}

class BattlePainter extends CustomPainter {
  BattlePainter(this.sim, this.zone, this.clock);
  final BattleSim sim;
  final bool zone; // show the drop zone
  final double clock;

  Offset _p(double x, double y) => Offset(isoX(x, y), isoY(x, y));

  /// A square of the map (x0, y0)-(x1, y1) as a diamond on the screen.
  Path _quad(double x0, double y0, double x1, double y1) => Path()
    ..moveTo(isoX(x0, y0), isoY(x0, y0))
    ..lineTo(isoX(x1, y0), isoY(x1, y0))
    ..lineTo(isoX(x1, y1), isoY(x1, y1))
    ..lineTo(isoX(x0, y1), isoY(x0, y1))
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(padX, padY); // the diamond map starts inside the margin

    // the scenery of your own village (forest, mountains, river, lake), turned
    // into the same 45 degree view and standing around the diamond map
    final mid = Offset(
      isoX(worldPx / 2, worldPx / 2),
      isoY(worldPx / 2, worldPx / 2),
    );
    VillageBackdrop.paintIsoBack(canvas, clock % 20, mid, isoA);

    // ground: a diamond of tiles. The dirt border, the fence and the soft
    // shadow around it come from the village scenery (like your own village)
    // the lawn in the colours of the island (no grid: you do not build here)
    final v = sim.village;
    Lawn.paintIso(canvas, Color(v.grassA), Color(v.grassB));
    _ship(canvas); // on the river, behind the map

    // drop zone: the border band
    if (zone) {
      final glow = 0.22 + 0.12 * sin(clock * 4);
      final inner = 2 * cell;
      final band = Path()
        ..fillType = PathFillType.evenOdd
        ..addPath(_quad(0, 0, worldPx, worldPx), Offset.zero)
        ..addPath(
          _quad(inner, inner, worldPx - inner, worldPx - inner),
          Offset.zero,
        );
      canvas.drawPath(
        band,
        Paint()..color = Color.fromRGBO(255, 255, 255, glow),
      );
      canvas.drawPath(
        _quad(inner, inner, worldPx - inner, worldPx - inner),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xB3FFFFFF),
      );
    }

    // rubble first (flat on the ground)
    for (final b in sim.buildings) {
      if (b.destroyed) _rubble(canvas, b);
    }

    // buildings and units back to front (the nearer to the bottom corner of
    // the diamond, the later it is drawn)
    final items = <_It>[];
    for (final b in sim.buildings) {
      if (!b.destroyed) {
        items.add(
          _It((b.x + b.y + b.size * 1.5) * cell, () => _building(canvas, b)),
        );
      }
    }
    for (final f in sim.fighters) {
      items.add(
        _It(f.x + f.y + (f.flying ? 3000 : 0), () => _fighter(canvas, f)),
      );
    }
    items.sort((p, q) => p.y.compareTo(q.y));
    for (final i in items) {
      i.draw();
    }

    // trees in front of the near edges of the map
    VillageBackdrop.paintIsoFront(canvas, clock % 20, mid, isoA);

    for (final s in sim.shots) {
      _shot(canvas, s);
    }
    for (final p in sim.puffs) {
      _puff(canvas, p);
    }
    for (final p in sim.popups) {
      _popup(canvas, p);
    }
    canvas.restore();
  }

  /// Your ship, on the river. It brings the soldiers, fires with them, has
  /// a health bar, and sinks when the enemy defenses sink it.
  void _ship(Canvas canvas) {
    if (!shipSupport) return;
    final base = Offset(isoX(sim.shipX, sim.shipY), isoY(sim.shipX, sim.shipY));
    final sinkU = sim.shipSinkT < 0
        ? 0.0
        : (sim.shipSinkT / 1.6).clamp(0.0, 1.0).toDouble();
    final fade = 1 - sinkU;
    if (fade <= 0) return;
    final area = Rect.fromCenter(center: base, width: 260, height: 200);
    canvas.saveLayer(
      area,
      Paint()..color = Color.fromRGBO(255, 255, 255, fade),
    );
    final c = Offset(base.dx, base.dy - 6 + 30 * sinkU);
    // the cannons stand ON the ship's deck (they are part of the ship picture):
    // the barrels point up and kick back when they fire
    final face = (sim.shipAiming && sim.shipAimX < base.dx) ? -1 : 1;
    final recoils = <double>[
      for (var i = 0; i < shipCannons; i++)
        sim.shipShot[i] < 0.2 ? 5.0 * (1 - sim.shipShot[i] / 0.2) : 0.0,
    ];
    paintSailingShip(
      canvas,
      c,
      shipDrawSize,
      clock,
      sailing: sim.shipSailing ? 1.0 : 0.0,
      cannons: shipCannons,
      gunRecoil: recoils,
      gunFace: face,
    );
    if (sim.shipHitT > 0) {
      canvas.drawOval(
        Rect.fromCenter(center: c, width: 90, height: 60),
        Paint()..color = const Color(0x55FFFFFF),
      );
    }
    // muzzle flash and smoke at the end of each raised barrel
    final bob = sin(clock * pi) * 2.2;
    for (var i = 0; i < shipCannons; i++) {
      final age = sim.shipShot[i];
      if (age >= 0.25) continue;
      final pivot = Offset(
        base.dx + shipGunDX(i),
        base.dy + shipGunDY(i) + bob + 30 * sinkU,
      );
      final k = 1 - age / 0.25;
      final tip =
          pivot +
          Offset(face * cos(shipGunElev), -sin(shipGunElev)) * (shipGunLen + 2);
      canvas.drawCircle(
        tip,
        10 * k + 3,
        Paint()..color = Color.fromRGBO(255, 170, 50, 0.85 * k),
      );
      canvas.drawCircle(
        tip + Offset(0, -10 * (1 - k)),
        8 * (1 - k) + 3,
        Paint()..color = Color.fromRGBO(160, 150, 140, 0.55 * k),
      );
    }
    canvas.restore();
    if (sim.started && sim.shipAlive) {
      _bar(
        canvas,
        Offset(base.dx, base.dy - 58),
        70,
        sim.shipHp / shipMaxHp,
        false,
      );
    }
  }

  void _rubble(Canvas canvas, EBuilding b) {
    final x0 = b.x * cell + 4, y0 = b.y * cell + 4;
    final x1 = (b.x + b.size) * cell - 4, y1 = (b.y + b.size) * cell - 4;
    canvas.drawPath(
      _quad(x0, y0, x1, y1),
      Paint()..color = const Color(0x66000000),
    );
    final rnd = Random(b.x * 31 + b.y);
    for (var i = 0; i < 4 + b.size * 3; i++) {
      final wx = x0 + 4 + rnd.nextDouble() * (x1 - x0 - 8);
      final wy = y0 + 4 + rnd.nextDouble() * (y1 - y0 - 8);
      final rad = 2.5 + rnd.nextDouble() * 2.5;
      canvas.drawOval(
        Rect.fromCenter(
          center: _p(wx, wy),
          width: rad * 2.2,
          height: rad * 1.4,
        ),
        Paint()..color = Color(rnd.nextBool() ? 0xFF6D6358 : 0xFF4E4740),
      );
    }
  }

  void _building(Canvas canvas, EBuilding b) {
    final sz = bIconSize(b.size);
    final c = _p(b.cx, b.cy);
    final mid = Offset(c.dx, c.dy - bIconLift(b.size)); // middle of the sprite
    final foot = _quad(
      b.x * cell + 3,
      b.y * cell + 3,
      (b.x + b.size) * cell - 3,
      (b.y + b.size) * cell - 3,
    );
    // the footprint on the ground
    canvas.drawPath(foot, Paint()..color = const Color(0x33000000));
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx, c.dy + 2),
        width: sz * 0.95,
        height: sz * 0.34,
      ),
      Paint()..color = const Color(0x44000000),
    );
    paintGameIcon(
      canvas,
      infos[b.type]!.icon,
      mid,
      sz,
      t: clock + (b.x * 7 + b.y * 3) * 0.15,
      level: b.level,
      workers: 1 - sim.hide,
      // cannons and archers look at their target; they only fire when the
      // sim says so (no free-running shooting animation)
      aim: b.defense && b.facing ? isoAngle(b.aim) : null,
      shotAge: b.defense ? b.shotAge : null,
      shootAct: b.defense ? b.act : null,
    );
    if (b.hitT > 0) {
      canvas.drawPath(foot, Paint()..color = const Color(0x55FFFFFF));
    }
    if (b.hp < b.maxHp) {
      _bar(
        canvas,
        Offset(c.dx, mid.dy - sz / 2 - 3),
        22.0 + 12 * b.size,
        b.hp / b.maxHp,
        true,
      );
    }
  }

  void _fighter(Canvas canvas, Fighter f) {
    final info = uinfos[f.type]!;
    final sp = _p(f.x, f.y); // where it stands on the screen
    final big = f.type == UType.cavalry || f.type == UType.artillery;
    final mine = isRuler(f.type) && !f.enemy; // your King / Queen
    final size = f.type == UType.dragon
        ? 54.0
        : f.type == UType.elephant
        ? 52.0
        : (big ? 40.0 : (isRuler(f.type) ? 34.0 : 30.0));
    final pop = f.age < 0.4 ? Curves.easeOutBack.transform(f.age / 0.4) : 1.0;
    final ringW =
        (f.type == UType.dragon || f.type == UType.elephant
            ? 34.0
            : (big ? 28.0 : 19.0)) *
        pop;
    final lift = f.flying ? 16.0 : 0.0;
    final foot = Offset(sp.dx, sp.dy + 1);
    final dead = !f.alive;
    final fade = dead ? (1 - f.deathT / 0.7).clamp(0.0, 1.0).toDouble() : 1.0;

    if (dead) {
      canvas.saveLayer(
        Rect.fromCenter(center: foot, width: 120, height: 120),
        Paint()..color = Color.fromRGBO(255, 255, 255, fade),
      );
    }
    canvas.drawOval(
      Rect.fromCenter(center: foot, width: ringW, height: ringW * 0.45),
      Paint()..color = const Color(0x55000000),
    );
    canvas.drawOval(
      Rect.fromCenter(center: foot, width: ringW + 4, height: ringW * 0.45 + 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = f.enemy ? const Color(0xFFE53935) : info.color.withAlpha(230),
    );
    paintUnit(
      canvas,
      info.icon,
      Offset(sp.dx, sp.dy - lift),
      size * pop,
      pose: UnitPose(
        walk: f.walk,
        moving: f.moving,
        act: f.act,
        t: clock,
        fight: true,
        aim: f.aim,
      ),
      flip: f.flip,
    );
    if (mine && !dead) {
      nameTag(
        canvas,
        Profile.name,
        Offset(sp.dx, sp.dy - lift - size * pop - 8),
        f.type == UType.queen
            ? const Color(0xFFF06292)
            : const Color(0xFFFFA000),
        hp: f.hp / f.maxHp,
        level: f.level,
      );
    }
    if (f.healT > 0 && !dead) {
      // the Queen's light: a green glow that fades
      canvas.drawCircle(
        Offset(sp.dx, sp.dy - lift - size * 0.4),
        size * 0.45,
        Paint()..color = Color.fromRGBO(102, 255, 140, 0.45 * (f.healT / 0.7)),
      );
    }
    if (f.hitT > 0 && !dead) {
      canvas.drawCircle(
        Offset(sp.dx, sp.dy - lift - size * 0.4),
        size * 0.3,
        Paint()..color = const Color(0x55FF1744),
      );
    }
    if (dead) canvas.restore();

    if (!dead && f.hp < f.maxHp && !mine) {
      _bar(
        canvas,
        Offset(sp.dx, sp.dy - lift - size * 0.98),
        big || f.type == UType.dragon || f.type == UType.elephant ? 28 : 22,
        f.hp / f.maxHp,
        f.enemy,
      );
    }
  }

  void _bar(Canvas canvas, Offset center, double w, double frac, bool enemy) {
    final rect = Rect.fromCenter(center: center, width: w, height: 5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.inflate(1), const Radius.circular(3)),
      Paint()..color = const Color(0xCC000000),
    );
    final fill = Rect.fromLTWH(
      rect.left,
      rect.top,
      w * frac.clamp(0.0, 1.0),
      rect.height,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(fill, const Radius.circular(2)),
      Paint()
        ..color = enemy ? const Color(0xFFEF5350) : const Color(0xFF66BB6A),
    );
  }

  void _shot(Canvas canvas, Shot s) {
    final u = (s.t / s.dur).clamp(0.0, 1.0).toDouble();
    final x = s.x1 + (s.x2 - s.x1) * u;
    final y = s.y1 + (s.y2 - s.y1) * u;
    if (s.kind == 0) {
      // arrow: short stick pointing at the target
      final ang = atan2(s.y2 - s.y1, s.x2 - s.x1);
      final arc = sin(u * pi) * 8;
      paintFlyingArrow(canvas, Offset(x, y - arc), ang);
    } else if (s.kind == 1) {
      // cannon ball flies in a little arc
      final arc = sin(u * pi) * 14;
      canvas.drawCircle(
        Offset(x, y - arc),
        3.6,
        Paint()..color = const Color(0xFF212121),
      );
      canvas.drawCircle(
        Offset(x - 1, y - arc - 1),
        1.2,
        Paint()..color = const Color(0xFF9E9E9E),
      );
    } else if (s.kind == 3) {
      // rifle bullet: a fast bright streak
      final ang = atan2(s.y2 - s.y1, s.x2 - s.x1);
      final tail = Offset(x - cos(ang) * 12, y - sin(ang) * 12);
      canvas.drawLine(
        tail,
        Offset(x, y),
        Paint()
          ..color = const Color(0x88FFB300)
          ..strokeWidth = 3.4
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        tail,
        Offset(x, y),
        Paint()
          ..color = const Color(0xFFFFF59D)
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    } else {
      // dragon fire
      canvas.drawCircle(
        Offset(x, y),
        6,
        Paint()..color = const Color(0xAAFF6D00),
      );
      canvas.drawCircle(
        Offset(x, y),
        3,
        Paint()..color = const Color(0xFFFFEB3B),
      );
    }
  }

  void _puff(Canvas canvas, Puff p) {
    final sx = isoX(p.x, p.y), sy = isoY(p.x, p.y) - (p.big ? 12 : 0);
    final u = (p.t / 1.2).clamp(0.0, 1.0).toDouble();
    final a = 1 - u;
    if (p.big && p.t < 0.25) {
      canvas.drawCircle(
        Offset(sx, sy),
        30 * (p.t / 0.25) + 8,
        Paint()..color = Color.fromRGBO(255, 160, 40, 0.7 * (1 - p.t / 0.25)),
      );
    }
    final n = p.big ? 7 : 4;
    for (var i = 0; i < n; i++) {
      final ang = i * 2 * pi / n + 0.5;
      final d = (p.big ? 28.0 : 10.0) * u;
      final rad = (p.big ? 14.0 : 7.0) * (0.6 + u);
      canvas.drawCircle(
        Offset(sx + cos(ang) * d, sy + sin(ang) * d - 10 * u),
        rad,
        Paint()..color = Color.fromRGBO(130, 120, 110, 0.65 * a),
      );
    }
  }

  void _popup(Canvas canvas, Popup p) {
    final u = (p.t / 1.6).clamp(0.0, 1.0).toDouble();
    final alpha = u < 0.6 ? 1.0 : 1 - (u - 0.6) / 0.4;
    final eo = 1 - (1 - u) * (1 - u);
    final pos = Offset(isoX(p.x, p.y), isoY(p.x, p.y) - 20 - 46 * eo);
    final label = '+${p.amount}';
    final icon = p.coin ? coinIcon : foodIcon;
    final fill = p.coin ? const Color(0xFFFFE082) : const Color(0xFFFFAB91);

    TextPainter make({Paint? fg, Color? color}) => TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w900,
          foreground: fg,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final body = make(color: fill.withAlpha((255 * alpha).round()));
    final stroke = make(
      fg: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF3E2723).withAlpha((255 * alpha).round()),
    );
    final total = 20 + 4 + body.width;
    final o = pos + Offset(-total / 2 + 24, -body.height / 2);
    canvas.saveLayer(
      Rect.fromCenter(center: pos, width: total + 30, height: 40),
      Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
    );
    paintGameIcon(canvas, icon, pos + Offset(-total / 2 + 10, 0), 20);
    canvas.restore();
    stroke.paint(canvas, o);
    body.paint(canvas, o);
  }

  @override
  bool shouldRepaint(covariant BattlePainter old) => true;
}
