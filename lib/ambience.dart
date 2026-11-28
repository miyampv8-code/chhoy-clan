import 'dart:async';

import 'package:flutter/foundation.dart';

import 'dart:math';

import 'sounds.dart';

// Countryside ambience that follows day and night.
//
// Default (no files needed): only gentle, well spaced animal sounds.
//   day   (06:00-18:00): songbirds, chirps, doves, a cuckoo
//   night (18:00-06:00): crickets, nightingale, frogs, an owl
// No wind or water noise is synthesized, because noise made in code can
// sound like waving or marching.
//
// For a rich, real countryside sound, put two recordings in assets/audio/
// (see Ambience.dayFile / nightFile), list the folder under "assets:" in
// pubspec.yaml, and set Ambience.useRecordings = true. They loop forever
// and fade into each other at dusk and dawn.
class Ambience {
  /// Set to true after adding the two recording files.
  static bool useRecordings = false;
  static const String dayFile = 'audio/day_countryside.mp3';
  static const String nightFile = 'audio/night_countryside.mp3';

  // true while the player is away attacking: nothing is played
  static bool muted = false;
  static Timer? _timer; // random animal sounds
  static Timer? _fade; // volume + start-up checks
  static final Random _rng = Random();

  /// null = follow the clock, true = always night, false = always day.
  static bool? nightOverride;

  static bool get isNight {
    final o = nightOverride;
    if (o != null) return o;
    if (testCycle) return nightLevel >= 0.5;
    final h = DateTime.now().hour;
    return h < 6 || h >= 18;
  }

  // ---- TEST MODE: a fake day / night cycle, so you do not have to wait for
  // the real clock. Switch it on in the Settings sheet (moon icon).
  static bool testCycle = true;
  static const int testDaySeconds = 600; // 10 minutes of day ...
  static const int testNightSeconds = 300; // ... then 5 minutes of night
  static const int testRampSeconds = 40; // dusk / dawn: a slow fade
  static DateTime _testStart = DateTime.now().subtract(
    const Duration(seconds: testRampSeconds),
  );

  static void setTestCycle(bool on) {
    testCycle = on;
    // start in the middle of the day (the dawn is already over)
    _testStart = DateTime.now().subtract(
      const Duration(seconds: testRampSeconds),
    );
  }

  /// Seconds left of the current test day / night (only in test mode).
  static int get testSecondsLeft {
    final cyc = testDaySeconds + testNightSeconds;
    final p = (DateTime.now().difference(_testStart).inSeconds) % cyc;
    return p < testDaySeconds ? testDaySeconds - p : cyc - p;
  }

  /// 0 = full day, 1 = full night, with a soft dusk and dawn in between.
  static double get nightLevel {
    const ramp = 40.0; // = testRampSeconds: dusk / dawn in the test cycle
    final o = nightOverride;
    if (o != null) return o ? 1.0 : 0.0;
    if (testCycle) {
      const cyc = testDaySeconds + testNightSeconds;
      final p =
          (DateTime.now().difference(_testStart).inMilliseconds / 1000.0) % cyc;
      if (p < ramp) return 1 - p / ramp; // dawn
      if (p < testDaySeconds) return 0.0;
      if (p < testDaySeconds + ramp) return (p - testDaySeconds) / ramp; // dusk
      return 1.0;
    }
    final now = DateTime.now();
    final h = now.hour + now.minute / 60;
    if (h >= 18.25 || h < 5.75) return 1.0;
    if (h >= 18) return (h - 18) / 0.25;
    if (h >= 5.75 && h < 6) return 1 - (h - 5.75) / 0.25;
    return 0.0;
  }

  static bool _on = false;
  static double _day = 0, _night = 0;

  // ---- dogs at dusk, roosters at dawn
  static double? _prevLevel; // nightLevel at the previous check
  static final List<Timer> _calls = []; // pending howls / crows

  // Real recordings for the dusk dogs and the dawn roosters. Put the files
  // in assets/audio/ (and list that folder under "assets:" in pubspec.yaml).
  // A missing file falls back to the synthesized sound.
  static const Map<Sfx, String> _animalFiles = {
    Sfx.dogHowl: 'audio/dog_howl_1.mp3',
    Sfx.dogHowl2: 'audio/dog_howl_2.mp3',
    Sfx.rooster: 'audio/rooster_1.mp3',
    Sfx.rooster2: 'audio/rooster_2.mp3',
  };

  static Future<void> _animal(Sfx s, double v) async {
    if (muted) return;
    final file = _animalFiles[s];
    if (file != null) {
      final ok = await Sound.playAssetOnce(file, volume: min(1.0, v * _boost));
      if (ok) return;
    }
    _p(s, v);
  }

  // plays [list] one after the other: (sound, delay in ms, volume)
  static void _chorus(
    List<(Sfx, int, double)> list,
    bool Function() stillValid,
  ) {
    for (final c in list) {
      late final Timer tm;
      tm = Timer(Duration(milliseconds: c.$2), () {
        _calls.remove(tm);
        if (muted || !Sound.enabled || !_on || !stillValid()) return;
        _animal(c.$1, c.$3);
      });
      _calls.add(tm);
    }
  }

  // night begins: a dog howls, another answers from far away
  static void _duskDogs() => _chorus(const [
    (Sfx.dogHowl, 1500, 0.55),
    (Sfx.dogHowl2, 5200, 0.40),
    (Sfx.dogHowl, 10500, 0.25),
  ], () => nightLevel > 0.05);

  // day breaks: a rooster crows, a neighbour answers
  static void _dawnRoosters() => _chorus(const [
    (Sfx.rooster, 800, 0.60),
    (Sfx.rooster2, 4500, 0.45),
    (Sfx.rooster, 9000, 0.30),
  ], () => nightLevel < 0.95);

  static void start() {
    if (_fade != null) return;
    _fade = Timer.periodic(const Duration(milliseconds: 250), (_) => _step());
    _schedule();
  }

  static void stop() {
    for (final t in _calls) {
      t.cancel();
    }
    _calls.clear();
    _prevLevel = null;
    _timer?.cancel();
    _timer = null;
    _fade?.cancel();
    _fade = null;
    _stopLoops();
  }

  static void _stopLoops() {
    if (!_on) return;
    _on = false;
    Sound.stopAssetLoop('day');
    Sound.stopAssetLoop('night');
  }

  static double _toward(double cur, double target, [double stepSize = 0.012]) {
    // 0.012 = about 8 s for a full dusk / dawn fade
    if ((cur - target).abs() <= stepSize) return target;
    return cur + (target > cur ? stepSize : -stepSize);
  }

  static void _step() {
    if (Sound.suspended) return;
    if (!Sound.enabled) {
      _stopLoops();
      _prevLevel = null;
      return;
    }
    final level = nightLevel;
    final prev = _prevLevel;
    _prevLevel = level;
    if (!_on) {
      Sound.wake(); // Chrome needs one tap before it allows sound
      if (!Sound.ready) return;
      _on = true;
      final night = isNight;
      _day = night ? 0.0 : 0.5;
      _night = night ? 0.5 : 0.0;
      if (useRecordings) {
        Sound.startAssetLoop('day', dayFile, _day);
        Sound.startAssetLoop('night', nightFile, _night);
      }
      return;
    }
    if (prev != null) {
      if (prev <= 0.05 && level > 0.05) _duskDogs(); // night begins
      if (prev >= 0.95 && level < 0.95) _dawnRoosters(); // day breaks
    }
    if (!useRecordings) return;
    // as soon as dusk starts the day sounds (birds) fade out fast, and they
    // only come back when the day is fully there again
    final dark = level > 0.05;
    _day = _toward(_day, dark ? 0.0 : 0.5, dark ? 0.06 : 0.012);
    _night = _toward(_night, dark ? 0.5 : 0.0);
    Sound.setAssetLoopVolume('day', muted ? 0.0 : _day);
    Sound.setAssetLoopVolume('night', muted ? 0.0 : _night);
  }

  static void _schedule() {
    // a few seconds apart, never in a steady beat
    final ms =
        (useRecordings ? 6000 : 1800) +
        _rng.nextInt(useRecordings ? 6000 : 4500);
    _timer = Timer(Duration(milliseconds: ms), () {
      if (_timer == null) return;
      if (!Sound.suspended) _once();
      _schedule();
    });
  }

  // everything a bit louder than before (the sounds were very quiet)
  static const double _boost = 1.0; // master volume: lower = quieter
  static void _p(Sfx s, double v) {
    if (muted) return;
    debugPrint('Ambience: $s');
    Sound.play(s, volume: min(1.0, v * _boost));
  }

  static double _v(double lo, double hi) => lo + _rng.nextDouble() * (hi - lo);

  static void _once() {
    if (muted || !Sound.enabled || !_on) return;
    final r = _rng.nextDouble();
    // night (and dusk): NO bird sounds at all, only crickets and frogs
    if (nightLevel > 0.05) {
      if (r < 0.55) {
        _p(Sfx.cricket, _v(0.3, 0.5));
      } else {
        _p(Sfx.frog, _v(0.3, 0.5));
      }
    } else {
      if (r < 0.36) {
        _p(Sfx.songbird, _v(0.45, 0.75));
      } else if (r < 0.58) {
        _p(Sfx.bird, _v(0.3, 0.55));
      } else if (r < 0.74) {
        _p(Sfx.bird2, _v(0.3, 0.55));
      } else if (r < 0.88) {
        _p(Sfx.dove, _v(0.35, 0.55));
      } else {
        _p(Sfx.cuckoo, _v(0.3, 0.5));
      }
    }
  }
}
