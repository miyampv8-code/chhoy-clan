import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'battle_sim.dart' show isoA, isoTop, worldPx;
import 'main.dart' show gridSize, cell;

// The grass of a village (yours and the enemy ones). It is a real lawn: soft
// patches, grass tufts and, on green ground, a few flowers. It is drawn once
// into a Picture per colour theme and then re-used on every frame.
//
// The squares of the grid are only a very faint hint in your own village
// (and clearer while you place or move a building). Enemy villages have none.
class Lawn {
  static final Map<int, ui.Picture> _cache = {};
  static const double _w = gridSize * cell;

  static const Color homeDark = Color(0xFF7AAF43);
  static const Color homeLight = Color(0xFF8DC153);

  /// Your village (flat view). [gridAlpha] 0 = no grid at all.
  static void paint(Canvas canvas, {double gridAlpha = 0}) {
    canvas.drawPicture(_pic(homeDark, homeLight));
    if (gridAlpha > 0) _grid(canvas, gridAlpha);
  }

  /// An enemy village (45 degree view) in the colours of its island.
  /// The ground is turned into the diamond, but the grass blades and flowers
  /// stay UPRIGHT (like the buildings and trees), so they do not look skewed.
  static void paintIso(Canvas canvas, Color dark, Color light) {
    canvas.save();
    canvas.translate(worldPx * isoA, isoTop);
    canvas.save();
    canvas.transform(
      Float64List.fromList([
        isoA, isoA * 0.5, 0, 0, //
        -isoA, isoA * 0.5, 0, 0, //
        0, 0, 1, 0, //
        0, 0, 0, 1, //
      ]),
    );
    canvas.drawPicture(_pic(dark, light, details: false));
    canvas.restore();
    canvas.drawPicture(_isoDetails(dark, light));
    canvas.restore();
  }

  static final Map<int, ui.Picture> _isoCache = {};

  static ui.Picture _isoDetails(Color dark, Color light) =>
      _isoCache.putIfAbsent(
        dark.value * 31 + light.value,
        () => _buildIsoDetails(dark, light),
      );

  /// Grass tufts and flowers placed on the diamond, but drawn upright.
  static ui.Picture _buildIsoDetails(Color dark, Color light) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final r = Random(23);
    final bladeDark = Color.lerp(dark, Colors.black, 0.30)!;
    final bladeLight = Color.lerp(light, Colors.white, 0.40)!;
    // flat ground position -> screen position (same maths as isoX / isoY,
    // relative to the corner the canvas was moved to)
    Offset at(double x, double y) =>
        Offset((x - y) * isoA, (x + y) * isoA * 0.5);

    final pd = Path(), pl = Path();
    for (var i = 0; i < 520; i++) {
      final p = at(r.nextDouble() * _w, r.nextDouble() * _w);
      final h = (5 + r.nextDouble() * 5) * 0.9;
      final path = r.nextBool() ? pd : pl;
      for (var b = -1; b <= 1; b++) {
        path.moveTo(p.dx + b * 2.2, p.dy);
        path.quadraticBezierTo(
          p.dx + b * 2.2 + b * 1.2,
          p.dy - h * 0.6,
          p.dx + b * 3.4,
          p.dy - h,
        );
      }
    }
    final blade = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    c.drawPath(pd, blade..color = bladeDark.withAlpha(0x88));
    c.drawPath(pl, blade..color = bladeLight.withAlpha(0x88));

    final green = dark.green > dark.red * 1.1 && dark.green > dark.blue * 1.2;
    if (green) {
      final groups = <Color, List<Offset>>{
        const Color(0xFFFFFFFF): [],
        const Color(0xFFFFEB3B): [],
        const Color(0xFFF48FB1): [],
      };
      final keys = groups.keys.toList();
      for (var i = 0; i < 60; i++) {
        groups[keys[r.nextInt(keys.length)]]!.add(
          at(r.nextDouble() * _w, r.nextDouble() * _w),
        );
      }
      groups.forEach((col, pts) {
        c.drawPoints(
          ui.PointMode.points,
          pts,
          Paint()
            ..color = col
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round,
        );
      });
    }
    return rec.endRecording();
  }

  static ui.Picture _pic(Color dark, Color light, {bool details = true}) =>
      _cache.putIfAbsent(
        (dark.value * 31 + light.value) * 2 + (details ? 1 : 0),
        () => _build(dark, light, details),
      );

  static void _grid(Canvas canvas, double alpha) {
    final p = Path();
    for (var i = 0; i <= gridSize; i++) {
      p.moveTo(i * cell, 0);
      p.lineTo(i * cell, _w);
      p.moveTo(0, i * cell);
      p.lineTo(_w, i * cell);
    }
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Color.fromRGBO(255, 255, 255, alpha),
    );
  }

  static ui.Picture _build(Color dark, Color light, bool details) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final r = Random(11);
    final area = Rect.fromLTWH(0, 0, _w, _w);

    final patchLight = Color.lerp(light, Colors.white, 0.35)!;
    final patchDark = Color.lerp(dark, Colors.black, 0.25)!;
    final bladeDark = Color.lerp(dark, Colors.black, 0.30)!;
    final bladeLight = Color.lerp(light, Colors.white, 0.40)!;

    // base colour: a little lighter in the middle
    c.drawRect(
      area,
      Paint()
        ..shader = ui.Gradient.radial(const Offset(_w / 2, _w / 2), _w * 0.78, [
          light,
          dark,
        ]),
    );

    // big soft patches of lighter and darker ground (no hard edges)
    for (var i = 0; i < 150; i++) {
      final lt = r.nextBool();
      final cx = r.nextDouble() * _w;
      final cy = r.nextDouble() * _w;
      final rad = 28 + r.nextDouble() * 60;
      final col = lt ? patchLight : patchDark;
      for (var k = 0; k < 3; k++) {
        final f = 1 - k * 0.3;
        c.drawOval(
          Rect.fromCenter(
            center: Offset(cx, cy),
            width: rad * 2 * f,
            height: rad * 1.4 * f,
          ),
          Paint()..color = col.withAlpha(lt ? 20 : 17),
        );
      }
    }

    if (!details) return rec.endRecording(); // enemy view: see paintIso

    // tufts: three little blades each
    final pd = Path(), pl = Path();
    for (var i = 0; i < 520; i++) {
      final x = r.nextDouble() * _w;
      final y = r.nextDouble() * _w;
      final h = 5 + r.nextDouble() * 5;
      final path = r.nextBool() ? pd : pl;
      for (var b = -1; b <= 1; b++) {
        path.moveTo(x + b * 2.2, y);
        path.quadraticBezierTo(
          x + b * 2.2 + b * 1.5,
          y - h * 0.6,
          x + b * 4.0,
          y - h,
        );
      }
    }
    final blade = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    c.drawPath(pd, blade..color = bladeDark.withAlpha(0x88));
    c.drawPath(pl, blade..color = bladeLight.withAlpha(0x88));

    // flowers only on green ground (not on snow, desert or lava)
    final green = dark.green > dark.red * 1.1 && dark.green > dark.blue * 1.2;
    if (green) {
      final groups = <Color, List<Offset>>{
        const Color(0xFFFFFFFF): [],
        const Color(0xFFFFEB3B): [],
        const Color(0xFFF48FB1): [],
      };
      final keys = groups.keys.toList();
      for (var i = 0; i < 60; i++) {
        groups[keys[r.nextInt(keys.length)]]!.add(
          Offset(r.nextDouble() * _w, r.nextDouble() * _w),
        );
      }
      groups.forEach((col, pts) {
        c.drawPoints(
          ui.PointMode.points,
          pts,
          Paint()
            ..color = col
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round,
        );
      });
    }

    return rec.endRecording();
  }
}
