import 'dart:math';

import 'package:flutter/material.dart';

import 'battle_sim.dart' show Puff, Shot, isRuler, worldPx;
import 'defense.dart';
import 'game_icons.dart';
import 'main.dart' show UType, cell, coinIcon, foodIcon, uinfos;
import 'village_backdrop.dart' show VillageBackdrop;

// Drawing for enemy attacks on your village (the logic is in defense.dart).
// GamePainter in main.dart calls these.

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
    Paint()..color = enemy ? const Color(0xFFEF5350) : const Color(0xFF66BB6A),
  );
}

/// A building that was smashed during the fight (it is rebuilt afterwards):
/// scorched ground, broken stones and planks, and rising smoke.
void paintRubble(Canvas canvas, BState s, [double time = 0]) {
  // a field of 4 farms leaves ONE big pile (drawn for its top-left farm)
  if (!s.isLead) return;
  final sz = s.group != null ? 2 : s.size;
  final cx = s.b.x * cell + sz * cell / 2;
  final cy = s.b.y * cell + sz * cell / 2;
  final rw = sz * cell / 2 - 6;
  final rnd = Random(s.b.x * 31 + s.b.y);
  // soot / burnt ground
  canvas.drawOval(
    Rect.fromCenter(
      center: Offset(cx, cy + 4),
      width: rw * 2,
      height: rw * 1.5,
    ),
    Paint()..color = const Color(0x99261C16),
  );
  canvas.drawOval(
    Rect.fromCenter(center: Offset(cx, cy + 4), width: rw * 1.4, height: rw),
    Paint()..color = const Color(0xAA120D0A),
  );
  // broken planks
  for (var i = 0; i < 3 + sz; i++) {
    final p = Offset(
      cx + (rnd.nextDouble() - 0.5) * rw * 1.5,
      cy + (rnd.nextDouble() - 0.4) * rw,
    );
    final ang = rnd.nextDouble() * pi;
    final len = 8 + rnd.nextDouble() * 10;
    canvas.drawLine(
      p - Offset(cos(ang), sin(ang)) * len / 2,
      p + Offset(cos(ang), sin(ang)) * len / 2,
      Paint()
        ..color = Color(rnd.nextBool() ? 0xFF5D4037 : 0xFF3E2723)
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );
  }
  // stones
  for (var i = 0; i < 4 + sz * 3; i++) {
    final p = Offset(
      cx + (rnd.nextDouble() - 0.5) * rw * 1.6,
      cy + (rnd.nextDouble() - 0.35) * rw * 1.1,
    );
    final r = 2.5 + rnd.nextDouble() * 3.5;
    canvas.drawCircle(
      p + const Offset(1, 1.5),
      r,
      Paint()..color = const Color(0x66000000),
    );
    canvas.drawCircle(
      p,
      r,
      Paint()..color = Color(rnd.nextBool() ? 0xFF8D8478 : 0xFF6D6358),
    );
  }
  // glowing embers + smoke that keeps rising
  for (var i = 0; i < 3; i++) {
    final ph = (time * 0.5 + i / 3) % 1.0;
    final sx = cx + sin(i * 2.1 + s.b.x) * 8;
    canvas.drawCircle(
      Offset(sx + sin(time * 2 + i) * 3, cy - 4 - 34 * ph),
      5 + 8 * ph,
      Paint()..color = Color.fromRGBO(90, 85, 80, 0.5 * (1 - ph)),
    );
  }
  canvas.drawCircle(
    Offset(cx - 5, cy + 2),
    2.5,
    Paint()..color = Color.fromRGBO(255, 138, 40, 0.6 + 0.3 * sin(time * 8)),
  );
}

/// White flash when hit + health bar once a building is damaged.
void paintBuildingDamage(Canvas canvas, BState s) {
  // a field of 4 farms has ONE flash and ONE health bar (on its top-left farm)
  if (!s.isLead) return;
  final sz = s.group != null ? 2 : s.size;
  final r = Rect.fromLTWH(
    s.b.x * cell + 3,
    s.b.y * cell + 3,
    sz * cell - 6,
    sz * cell - 6,
  );
  if (s.hitT > 0) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, const Radius.circular(10)),
      Paint()..color = const Color(0x55FFFFFF),
    );
  }
  if (s.hp < s.maxHp) {
    _bar(
      canvas,
      Offset(r.center.dx, r.top - 3),
      22.0 + 12 * sz,
      s.hp / s.maxHp,
      false,
    );
  }
}

/// An enemy (red ring) or one of your soldiers while it is falling.
void paintDFighter(Canvas canvas, DFighter f, double time) {
  final info = uinfos[f.type]!;
  final big = f.type == UType.cavalry || f.type == UType.artillery;
  final size = f.type == UType.dragon
      ? 54.0
      : f.type == UType.elephant
      ? 52.0
      : (big ? 40.0 : 30.0);
  final pop = f.age < 0.4 ? Curves.easeOutBack.transform(f.age / 0.4) : 1.0;
  final ringW =
      (f.type == UType.dragon || f.type == UType.elephant
          ? 34.0
          : (big ? 28.0 : 19.0)) *
      pop;
  final lift = f.flying ? 16.0 : 0.0;
  final foot = Offset(f.x, f.y + 1);
  final dead = !f.alive;
  final fade = dead ? (1 - f.deathT / 0.7).clamp(0.0, 1.0).toDouble() : 1.0;
  if (dead && fade <= 0) return;

  if (dead) {
    canvas.saveLayer(
      Rect.fromCenter(center: foot, width: 120, height: 120),
      Paint()..color = Color.fromRGBO(255, 255, 255, fade),
    );
  }
  canvas.drawOval(
    Rect.fromCenter(center: foot, width: ringW, height: 7 * pop),
    Paint()..color = const Color(0x55000000),
  );
  canvas.drawOval(
    Rect.fromCenter(center: foot, width: ringW + 4, height: 8 * pop),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..color = f.enemy ? const Color(0xFFE53935) : info.color.withAlpha(230),
  );
  paintUnit(
    canvas,
    info.icon,
    Offset(f.x + f.drawDx, f.y - lift + f.drawDy),
    size * pop,
    pose: UnitPose(
      walk: f.walk,
      moving: f.moving,
      act: f.act,
      t: time,
      fight: true,
      aim: f.aim,
    ),
    flip: f.flip,
  );
  if (f.hitT > 0 && !dead) {
    canvas.drawCircle(
      Offset(f.x, f.y - lift - size * 0.4),
      size * 0.3,
      Paint()..color = const Color(0x55FF1744),
    );
  }
  if (dead) canvas.restore();
  if (!dead && f.hp < f.maxHp) {
    _bar(
      canvas,
      Offset(f.x, f.y - lift - size * 0.98),
      big || f.type == UType.dragon || f.type == UType.elephant ? 28 : 22,
      f.hp / f.maxHp,
      f.enemy,
    );
  }
}

/// Health bar / hit flash for your own soldiers (the sprite itself is drawn
/// by GamePainter, because they are the normal village people).
void paintFriendBar(Canvas canvas, DFighter f) {
  if (!f.alive || f.inside) return;
  final big = f.type == UType.cavalry || f.type == UType.artillery;
  final size = f.type == UType.dragon
      ? 54.0
      : f.type == UType.elephant
      ? 52.0
      : (big ? 40.0 : 30.0);
  final lift = f.flying ? 16.0 : 0.0;
  if (f.hitT > 0) {
    canvas.drawCircle(
      Offset(f.x, f.y - lift - size * 0.4),
      size * 0.3,
      Paint()..color = const Color(0x55FF1744),
    );
  }
  if (f.healT > 0) {
    // the Queen's light: a green glow that fades
    canvas.drawCircle(
      Offset(f.x, f.y - lift - size * 0.4),
      size * 0.45,
      Paint()..color = Color.fromRGBO(102, 255, 140, 0.45 * (f.healT / 0.7)),
    );
  }
  if (f.hp < f.maxHp && !isRuler(f.type)) {
    // (the King's / Queen's health is shown inside the name tag)
    _bar(
      canvas,
      Offset(f.x + f.drawDx, f.y - lift - size * 0.98),
      big || f.type == UType.dragon || f.type == UType.elephant ? 28 : 22,
      f.hp / f.maxHp,
      false,
    );
  }
}

/// Shots, smoke, "-N" loot popups, rally flag and the "they come from here" glow.
void paintDefenseFx(Canvas canvas, DefenseSim d, double time) {
  if (!d.started) {
    final glow = 0.25 + 0.15 * sin(time * 6);
    final p = Paint()..color = Color.fromRGBO(229, 57, 53, glow);
    const t = 36.0;
    for (final s in d.sides) {
      switch (s) {
        case 0:
          canvas.drawRect(const Rect.fromLTWH(0, 0, worldPx, t), p);
          break;
        case 1:
          canvas.drawRect(const Rect.fromLTWH(worldPx - t, 0, t, worldPx), p);
          break;
        case 2:
          canvas.drawRect(const Rect.fromLTWH(0, worldPx - t, worldPx, t), p);
          break;
        default:
          canvas.drawRect(const Rect.fromLTWH(0, 0, t, worldPx), p);
      }
    }
  }
  for (final s in d.shots) {
    _shot(canvas, s);
  }
  for (final p in d.puffs) {
    _puff(canvas, p);
  }
  for (final p in d.popups) {
    _popup(canvas, p);
  }
  for (final h in d.hits) {
    _hit(canvas, h);
  }
  if (d.hasRally) _flag(canvas, Offset(d.rallyX!, d.rallyY!), time);
}

void _hit(Canvas canvas, DHit h) {
  final u = (h.t / 0.7).clamp(0.0, 1.0).toDouble();
  // spark burst in the first moments
  if (u < 0.35) {
    final k = u / 0.35;
    final p = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.2
      ..color = Color.fromRGBO(255, 240, 150, 1 - k);
    for (var i = 0; i < 6; i++) {
      final ang = i * pi / 3 + 0.4;
      final r0 = 4 + 5 * k, r1 = 9 + 10 * k;
      canvas.drawLine(
        Offset(h.x + cos(ang) * r0, h.y + sin(ang) * r0),
        Offset(h.x + cos(ang) * r1, h.y + sin(ang) * r1),
        p,
      );
    }
  }
  // small damage number
  final alpha = u < 0.6 ? 1.0 : 1 - (u - 0.6) / 0.4;
  final pos = Offset(h.x, h.y - 6 - 16 * u);
  final color = h.onEnemy ? const Color(0xFFFFF59D) : const Color(0xFFFF8A80);
  TextPainter make({Paint? fg, Color? col}) => TextPainter(
    text: TextSpan(
      text: '${h.dmg}',
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w900,
        foreground: fg,
        color: col,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final stroke = make(
    fg: Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Color.fromRGBO(62, 39, 35, alpha),
  );
  final body = make(col: color.withAlpha((255 * alpha).round()));
  final o = pos - Offset(body.width / 2, body.height / 2);
  stroke.paint(canvas, o);
  body.paint(canvas, o);
}

void _flag(Canvas canvas, Offset p, double time) {
  canvas.drawOval(
    Rect.fromCenter(center: p, width: 46, height: 18),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xAA42A5F5),
  );
  canvas.drawLine(
    p,
    p + const Offset(0, -26),
    Paint()
      ..color = const Color(0xFF4E342E)
      ..strokeWidth = 2.5,
  );
  final w = 3 * sin(time * 5);
  final flag = Path()
    ..moveTo(p.dx, p.dy - 26)
    ..lineTo(p.dx + 16 + w, p.dy - 21)
    ..lineTo(p.dx, p.dy - 15)
    ..close();
  canvas.drawPath(flag, Paint()..color = const Color(0xFF1E88E5));
}

void _shot(Canvas canvas, Shot s) {
  final u = (s.t / s.dur).clamp(0.0, 1.0).toDouble();
  final x = s.x1 + (s.x2 - s.x1) * u;
  final y = s.y1 + (s.y2 - s.y1) * u;
  if (s.kind == 0) {
    final ang = atan2(s.y2 - s.y1, s.x2 - s.x1);
    paintFlyingArrow(canvas, Offset(x, y), ang);
  } else if (s.kind == 1) {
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
  final u = (p.t / 1.2).clamp(0.0, 1.0).toDouble();
  final a = 1 - u;
  if (p.big && p.t < 0.25) {
    canvas.drawCircle(
      Offset(p.x, p.y),
      30 * (p.t / 0.25) + 8,
      Paint()..color = Color.fromRGBO(255, 160, 40, 0.7 * (1 - p.t / 0.25)),
    );
  }
  final n = p.big ? 7 : 4;
  for (var i = 0; i < n; i++) {
    final ang = i * 2 * pi / n + 0.5;
    final dd = (p.big ? 28.0 : 10.0) * u;
    final rad = (p.big ? 14.0 : 7.0) * (0.6 + u);
    canvas.drawCircle(
      Offset(p.x + cos(ang) * dd, p.y + sin(ang) * dd - 10 * u),
      rad,
      Paint()..color = Color.fromRGBO(130, 120, 110, 0.65 * a),
    );
  }
}

void _popup(Canvas canvas, DPop p) {
  final u = (p.t / 1.6).clamp(0.0, 1.0).toDouble();
  final alpha = u < 0.6 ? 1.0 : 1 - (u - 0.6) / 0.4;
  final eo = 1 - (1 - u) * (1 - u);
  final pos = Offset(p.x, p.y - 46 * eo);
  final label = '${p.gain ? '+' : '-'}${p.amount}';
  final icon = p.coin ? coinIcon : foodIcon;
  final fill = p.gain ? const Color(0xFFC5E1A5) : const Color(0xFFFF8A80);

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

/// The enemy ship: sails down the river, lands the army on the left bank and
/// leaves again once everybody is ashore.
void paintEnemyShip(Canvas canvas, DefenseSim d, double time) {
  // a = how far up the river it is: 0 = docked, 1 = far away
  final a = d.started
      ? Curves.easeIn.transform((d.shipOutT / 2.5).clamp(0.0, 1.0))
      : 1 - Curves.easeOut.transform(d.shipArrive);
  if (a >= 0.995) return;
  const size = 84.0;
  final y = d.shipY + a * 540; // comes in from the bottom of the map
  final x = VillageBackdrop.riverX(y) + 12 * (1 - a);
  final scale = 1 - 0.55 * a;
  final fade = a < 0.6 ? 1.0 : (1 - (a - 0.6) / 0.4).clamp(0.0, 1.0);
  if (fade < 1) {
    canvas.saveLayer(
      Rect.fromCenter(center: Offset(x, y), width: 200, height: 200),
      Paint()..color = Color.fromARGB((255 * fade).round(), 255, 255, 255),
    );
  }
  // red ring on the water: this ship is hostile
  canvas.drawOval(
    Rect.fromCenter(
      center: Offset(x, y + size * 0.36 * scale),
      width: size * 0.95 * scale,
      height: 14 * scale,
    ),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xCCE53935),
  );
  paintSailingShip(
    canvas,
    Offset(x, y),
    size * scale,
    time,
    sailing: min(1.0, a * 8 + (d.started ? 0.0 : 1.0)),
  );
  if (fade < 1) canvas.restore();
}
