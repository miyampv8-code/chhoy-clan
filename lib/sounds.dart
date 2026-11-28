import 'dart:convert' show base64Encode;
import 'dart:io' show Directory, File;
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_soloud/flutter_soloud.dart' as so;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'web_audio_stub.dart'
    if (dart.library.js_interop) 'web_audio.dart'
    as web;

// Game sounds. No audio files needed: every sound is synthesized in code
// the first time it is played, then cached as a tiny WAV in memory.
// Needs one package:  flutter pub add audioplayers

enum Sfx {
  tap,
  coin,
  collect,
  buy,
  sell,
  build,
  error,
  levelUp,
  cannon,
  arrow,
  rifle,
  roar,
  trumpet,
  sword,
  spear,
  hurt,
  crumble,
  horn,
  deploy,
  battleStart, // big war horn + drums when a fight begins
  charge, // drums + horn blast for "send all"
  bird,
  bird2,
  cricket,
  owl,
  breeze,
  songbird,
  dove,
  nightingale,
  frog,
  stream, // endless loop: river
  wind, // endless loop: wind in the trees
  crickets, // endless loop: night crickets
  cuckoo,
  dogHowl, // a dog howling at the moon (dusk)
  dogHowl2, // a second, smaller dog that answers
  rooster, // cock-a-doodle-doo (dawn)
  rooster2, // another rooster, a bit lower
}

class Sound {
  static bool enabled = true;

  /// True while the app is in the background / the screen is off.
  /// Nothing may make a sound then.
  static bool suspended = false;

  /// App left the screen: silence everything (effects and loops).
  static void suspend() {
    suspended = true;
    stopAll();
    for (final s in List<Sfx>.from(_webLoops.keys)) {
      try {
        stopLoop(s);
      } catch (_) {}
    }
    for (final s in List<Sfx>.from(_nativeLoops.keys)) {
      try {
        stopLoop(s);
      } catch (_) {}
    }
    for (final k in List<String>.from(_assetLoops.keys)) {
      try {
        stopAssetLoop(k);
      } catch (_) {}
    }
  }

  /// App is back on the screen.
  static void resume() => suspended = false;

  static const int _rate = 22050;
  static final Map<Sfx, Uint8List> _cache = {};
  static final Map<Sfx, DateTime> _last = {};
  static final List<AudioPlayer> _pool = [];
  static int _next = 0;

  /// Browser audio status (for the speaker-button test).
  static String status() => kIsWeb ? web.audioState() : 'native';

  // ---- tuning (phone). Higher sound count = lower numbers here.
  // If sounds get late again, make these bigger. If you want more sounds,
  // make them smaller.
  static const int fightGapMs = 80; // same fight sound: min gap
  static const int anyGapMs = 25; // any two fight sounds: min gap
  static const int maxBusy = 5; // sounds allowed to be starting at once
  static const int playerCount = 8; // audio players in the whole game

  static DateTime? _lastFight;
  static bool _isFight(Sfx s) =>
      s == Sfx.sword ||
      s == Sfx.spear ||
      s == Sfx.arrow ||
      s == Sfx.rifle ||
      s == Sfx.hurt ||
      s == Sfx.deploy ||
      s == Sfx.cannon ||
      s == Sfx.roar ||
      s == Sfx.crumble ||
      s == Sfx.coin;

  static int _melee = 0;

  /// Sword clash or spear thrust, so fighting does not sound the same
  /// every time.
  static Sfx meleeSfx() => (_melee++ % 3 == 1) ? Sfx.spear : Sfx.sword;

  /// Plays a sound effect. Safe to call anywhere; never throws.
  /// Problems are printed in the debug console as "Sound error: ...".
  static void play(Sfx s, {double volume = 1.0}) {
    if (!enabled || suspended) return;
    final now = DateTime.now();
    final last = _last[s];
    // fight sounds repeat a lot: on a phone they must not come too often
    final gap = _isFight(s) ? (_soReady ? 40 : fightGapMs) : 70;
    if (last != null && now.difference(last).inMilliseconds < gap) return;
    // phone: at most one new fight sound every 60 ms, whatever it is
    if (!kIsWeb && _isFight(s)) {
      final any = _lastFight;
      final minGap = _soReady ? 8 : anyGapMs;
      if (any != null && now.difference(any).inMilliseconds < minGap) {
        return;
      }
      _lastFight = now;
    }
    _last[s] = now;
    if (kIsWeb) {
      _playWeb(s, volume);
    } else {
      _go(s, volume);
    }
  }

  // ------------------------------------- real recordings (optional)
  // Put mp3 / ogg / wav files in assets/audio/ and list them in pubspec.yaml.
  static final Map<String, AudioPlayer> _assetLoops = {};

  static Future<void> startAssetLoop(
    String key,
    String path,
    double volume,
  ) async {
    if (_assetLoops.containsKey(key)) {
      setAssetLoopVolume(key, volume);
      return;
    }
    try {
      final p = AudioPlayer();
      _assetLoops[key] = p;
      await p.setReleaseMode(ReleaseMode.loop);
      await p.setVolume(volume.clamp(0.0, 1.0).toDouble());
      await p.play(AssetSource(path));
    } catch (e) {
      debugPrint('Sound error: $e');
      _assetLoops.remove(key);
    }
  }

  static void setAssetLoopVolume(String key, double volume) {
    _assetLoops[key]?.setVolume(volume.clamp(0.0, 1.0).toDouble());
  }

  static void stopAssetLoop(String key) {
    final p = _assetLoops.remove(key);
    if (p != null) {
      p.stop();
      p.dispose();
    }
  }

  // ---------------------------------- one-shot real recordings (optional)
  static final Map<String, bool> _assetOk = {};

  /// True when the file [path] (relative to assets/, e.g. 'audio/x.mp3')
  /// is really part of the app. Checked once, then remembered.
  static Future<bool> hasAsset(String path) async {
    final known = _assetOk[path];
    if (known != null) return known;
    var ok = false;
    try {
      await rootBundle.load('assets/$path');
      ok = true;
    } catch (_) {}
    _assetOk[path] = ok;
    return ok;
  }

  /// Plays a recording once. Returns false when the file is not there (or
  /// cannot be played), so the caller can use something else instead.
  static Future<bool> playAssetOnce(String path, {double volume = 1.0}) async {
    if (!enabled) return true;
    if (!await hasAsset(path)) return false;
    try {
      final p = AudioPlayer();
      await p.setReleaseMode(ReleaseMode.release);
      await p.setVolume(volume.clamp(0.0, 1.0).toDouble());
      p.onPlayerComplete.listen((_) => p.dispose());
      await p.play(AssetSource(path));
      return true;
    } catch (e) {
      debugPrint('Sound error: $e');
      return false;
    }
  }

  // ------------------------------------------------------ endless loops
  static final Map<Sfx, int> _webLoops = {};
  static final Map<Sfx, AudioPlayer> _nativeLoops = {};
  static final Set<Sfx> _starting = {};

  /// True when sound can really start (Chrome needs one tap first).
  static bool get ready => !kIsWeb || web.audioState() == 'running';

  /// Asks the browser to unlock audio (it still needs a tap on the page).
  static void wake() {
    if (kIsWeb) {
      web.installUnlock(); // listens for the first click / tap / key
      web.wakeAudio();
    } else {
      prewarm(); // phone: get every sound ready on the first touch
    }
  }

  /// Web only: sound is switched on in Settings but the browser still
  /// blocks it (waiting for one click / tap on the page).
  static bool get needsTap =>
      enabled && kIsWeb && web.audioState() != 'running';

  static Float32List _webData(Sfx s) => _samples.putIfAbsent(
    s,
    () => Float32List.fromList(
      _build(s).map((v) => v.clamp(-1.0, 1.0).toDouble()).toList(),
    ),
  );

  /// Starts [s] as an endless loop (does nothing if it already runs).
  static void startLoop(Sfx s, double volume) {
    if (suspended) return;
    final v = volume.clamp(0.0, 1.0).toDouble();
    if (_webLoops.containsKey(s) ||
        _nativeLoops.containsKey(s) ||
        _starting.contains(s)) {
      setLoopVolume(s, v);
      return;
    }
    try {
      if (kIsWeb) {
        _webLoops[s] = web.startLoop(_webData(s), _rate, v);
      } else {
        _startNative(s, v);
      }
    } catch (e) {
      debugPrint('Sound error: $e');
    }
  }

  static Future<void> _startNative(Sfx s, double v) async {
    _starting.add(s);
    try {
      final p = AudioPlayer();
      await p.setReleaseMode(ReleaseMode.loop);
      await p.setVolume(v);
      final bytes = _cache.putIfAbsent(s, () => _wav(_build(s)));
      await p.play(await _source(s, bytes));
      _nativeLoops[s] = p;
    } catch (e) {
      debugPrint('Sound error: $e');
    } finally {
      _starting.remove(s);
    }
  }

  static void setLoopVolume(Sfx s, double volume) {
    final v = volume.clamp(0.0, 1.0).toDouble();
    final id = _webLoops[s];
    if (id != null) web.setLoopVolume(id, v);
    _nativeLoops[s]?.setVolume(v);
  }

  static void stopLoop(Sfx s) {
    final id = _webLoops.remove(s);
    if (id != null) web.stopLoop(id);
    final p = _nativeLoops.remove(s);
    if (p != null) {
      p.stop();
      p.dispose();
    }
  }

  // Chrome: play through the browser's Web Audio API
  static final Map<Sfx, Float32List> _samples = {};
  static void _playWeb(Sfx s, double volume) {
    try {
      final data = _samples.putIfAbsent(
        s,
        () => Float32List.fromList(
          _build(s).map((v) => v.clamp(-1.0, 1.0).toDouble()).toList(),
        ),
      );
      web.playSamples(data, _rate, volume.clamp(0.0, 1.0).toDouble());
      debugPrint('Sound played (web): ${s.name}');
    } catch (e) {
      debugPrint('Sound error: $e');
    }
  }

  // ---- phone fix: few players, sounds ready in advance -------------------
  // Every sound is built and saved as a small file ONCE (prewarm). Only 6
  // players exist for the whole game (many players crash a phone). Playing
  // is one quick call, and when the phone is busy the sound is skipped
  // instead of queued, so nothing arrives late or after the battle.
  static final Map<Sfx, Source> _src = {};
  static final Set<Sfx> _preparing = {};
  static Future<void>? _warming;
  static int _inflight = 0;
  static bool _playersMade = false;

  // ---- game audio engine (SoLoud): plays straight from memory, like the
  // browser's Web Audio does. No slow calls to the phone's media player.
  static final Map<Sfx, so.AudioSource> _so = {};
  static bool _soReady = false;
  static final List<so.SoundHandle> _handles = [];

  static Future<void> _initSoLoud(List<Sfx> list) async {
    try {
      if (!so.SoLoud.instance.isInitialized) {
        await so.SoLoud.instance.init();
      }
      for (final s in list) {
        if (_so.containsKey(s)) continue;
        final bytes = _cache[s] ?? (_cache[s] = _wav(_build(s)));
        _so[s] = await so.SoLoud.instance.loadMem('sfx_${s.name}.wav', bytes);
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      _soReady = true;
    } catch (e) {
      debugPrint('Sound error (soloud, using backup): $e');
      _soReady = false;
    }
  }

  /// Kept so the battle code can still call it.
  static void stopAll() {
    if (_soReady) {
      for (final h in List<so.SoundHandle>.from(_handles)) {
        try {
          so.SoLoud.instance.stop(h);
        } catch (_) {}
      }
      _handles.clear();
    }
    for (final p in _pool) {
      try {
        p.stop();
      } catch (_) {}
    }
  }

  static Future<void> _makePlayers() async {
    if (_playersMade) return;
    _playersMade = true;
    for (var i = 0; i < playerCount; i++) {
      final p = AudioPlayer();
      await p.setReleaseMode(ReleaseMode.stop);
      _pool.add(p);
    }
  }

  static Future<void> _prepare(Sfx s) async {
    if (_src.containsKey(s) || _preparing.contains(s)) return;
    _preparing.add(s);
    try {
      final bytes = _cache[s] ?? (_cache[s] = _wav(_build(s)));
      _src[s] = await _source(s, bytes); // temp file, written once
    } catch (e) {
      debugPrint('Sound error: $e');
    } finally {
      _preparing.remove(s);
    }
  }

  /// Prepares every sound (call early; safe to call many times).
  static Future<void> prewarm([List<Sfx>? list]) {
    if (kIsWeb) return Future.value();
    return _warming ??= () async {
      const defaults = [
        Sfx.battleStart, Sfx.sword, Sfx.spear, Sfx.arrow, Sfx.rifle,
        Sfx.cannon, Sfx.hurt, Sfx.deploy, Sfx.roar, Sfx.crumble, Sfx.coin,
        Sfx.trumpet, Sfx.levelUp, Sfx.error, Sfx.charge, Sfx.horn,
        Sfx.tap, Sfx.build, Sfx.buy, Sfx.sell, Sfx.collect,
        // day and night sounds of the village (birds, crickets, dogs ...)
        Sfx.songbird, Sfx.bird, Sfx.bird2, Sfx.dove, Sfx.cuckoo,
        Sfx.nightingale, Sfx.cricket, Sfx.frog, Sfx.owl,
        Sfx.dogHowl, Sfx.dogHowl2, Sfx.rooster, Sfx.rooster2,
      ];
      final todo = list ?? defaults;
      await _initSoLoud(todo);
      if (_soReady) return; // fast engine works: backup players not needed
      await _makePlayers();
      for (final s in todo) {
        await _prepare(s);
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }();
  }

  static Future<void> _go(Sfx s, double volume) async {
    if (_soReady) {
      try {
        var fast = _so[s];
        // a sound that was not in the first list: load it now
        fast ??= _so[s] = await so.SoLoud.instance.loadMem(
          'sfx_${s.name}.wav',
          _cache[s] ?? (_cache[s] = _wav(_build(s))),
        );
        final h = so.SoLoud.instance.play(
          fast,
          volume: volume.clamp(0.0, 1.0).toDouble(),
        );
        _handles.add(h);
        if (_handles.length > 40) _handles.removeAt(0);
      } catch (e) {
        debugPrint('Sound error: $e');
      }
      return;
    }
    final src = _src[s];
    if (src == null || _pool.isEmpty) {
      prewarm();
      _prepare(s); // not ready yet: get ready for next time
      return;
    }
    if (_inflight >= maxBusy && _isFight(s)) return; // phone busy: skip
    _inflight++;
    try {
      final p = _pool[_next];
      _next = (_next + 1) % _pool.length;
      await p
          .play(src, volume: volume.clamp(0.0, 1.0).toDouble())
          .timeout(const Duration(milliseconds: 500));
    } catch (e) {
      debugPrint('Sound error: $e');
    } finally {
      if (_inflight > 0) _inflight--;
    }
  }

  // Windows / Linux can't play audio straight from memory, so there the
  // sound is saved once as a small temp file. Everywhere else it plays
  // from memory.
  static final Map<Sfx, String> _files = {};
  static Future<Source> _source(Sfx s, Uint8List bytes) async {
    if (kIsWeb) {
      return UrlSource('data:audio/wav;base64,${base64Encode(bytes)}');
    }
    var path = _files[s];
    if (path == null) {
      final f = File('${Directory.systemTemp.path}/village_sfx_${s.name}.wav');
      await f.writeAsBytes(bytes, flush: true);
      path = f.path;
      _files[s] = path;
    }
    return DeviceFileSource(path);
  }

  // ------------------------------------------------------------ the sounds

  static List<double> _build(Sfx s) {
    final b = _Buf();
    switch (s) {
      case Sfx.tap:
        b.add(_tone(720, 520, 0.07, decay: 5, vol: 0.45));
        break;
      case Sfx.coin: // ka-ching
        b.add(_tone(988, 988, 0.08, decay: 3, vol: 0.5, harm: 0.3));
        b.add(_tone(1319, 1319, 0.40, decay: 5, vol: 0.55, harm: 0.35), 0.07);
        break;
      case Sfx.collect: // soft rising sparkle
        b.add(_tone(500, 1000, 0.14, decay: 3, vol: 0.4));
        b.add(_tone(1568, 1568, 0.16, decay: 6, vol: 0.35, harm: 0.3), 0.10);
        b.add(_tone(2093, 2093, 0.22, decay: 6, vol: 0.3, harm: 0.3), 0.17);
        break;
      case Sfx.buy: // happy three-note
        b.add(_tone(784, 784, 0.10, decay: 3, vol: 0.5, harm: 0.3));
        b.add(_tone(1047, 1047, 0.10, decay: 3, vol: 0.5, harm: 0.3), 0.08);
        b.add(_tone(1319, 1319, 0.32, decay: 5, vol: 0.55, harm: 0.3), 0.16);
        break;
      case Sfx.sell: // coins sliding down
        b.add(_tone(1319, 1319, 0.09, decay: 3, vol: 0.5, harm: 0.3));
        b.add(_tone(988, 988, 0.09, decay: 3, vol: 0.5, harm: 0.3), 0.08);
        b.add(_tone(784, 784, 0.28, decay: 5, vol: 0.5, harm: 0.3), 0.16);
        break;
      case Sfx.build: // thud + hammer
        b.add(_tone(170, 60, 0.28, decay: 7, vol: 0.8));
        b.add(_noise(0.12, decay: 9, vol: 0.35, smooth: 0.6));
        b.add(_tone(520, 380, 0.06, decay: 6, vol: 0.35), 0.16);
        break;
      case Sfx.error: // low double buzz
        b.add(_tone(200, 170, 0.13, decay: 2, vol: 0.28, wave: 1));
        b.add(_tone(180, 150, 0.16, decay: 3, vol: 0.28, wave: 1), 0.15);
        break;
      case Sfx.levelUp: // fanfare arpeggio
        const notes = [523.0, 659.0, 784.0, 1047.0];
        for (var i = 0; i < notes.length; i++) {
          final last = i == notes.length - 1;
          b.add(
            _tone(
              notes[i],
              notes[i],
              last ? 0.55 : 0.14,
              decay: last ? 4 : 3,
              vol: 0.5,
              harm: 0.35,
            ),
            i * 0.11,
          );
        }
        break;
      case Sfx.arrow: // bow twang + whoosh
        b.add(_tone(300, 140, 0.12, decay: 5, vol: 0.4, wave: 1));
        b.add(_noise(0.22, decay: 5, vol: 0.28, smooth: 0.15), 0.03);
        break;
      case Sfx.rifle: // gunshot: sharp crack, blast, thump, rolling echo
        b.add(_nz(0.012, decay: 3, vol: 0.7, hp: 0.55, seed: 3));
        b.add(_nz(0.10, decay: 7, vol: 0.55, lp: 0.55, seed: 4));
        b.add(_tone(130, 45, 0.16, decay: 9, vol: 0.5));
        b.add(_nz(0.45, decay: 5, vol: 0.22, lp: 0.82, seed: 5), 0.03);
        break;
      case Sfx.roar: // growl + fire whoosh
        b.add(_tone(150, 70, 0.55, decay: 2.5, vol: 0.6, wave: 1));
        b.add(_tone(110, 55, 0.55, decay: 2.5, vol: 0.5, wave: 1), 0.03);
        b.add(_noise(0.5, decay: 3, vol: 0.5, smooth: 0.5), 0.1);
        break;
      case Sfx.trumpet: // elephant: rough, rising, airy trumpet + growl
        b.add(_elephant(1.15));
        break;
      case Sfx.sword: // steel on steel: strike, ringing overtones, scrape
        b.add(_nz(0.02, decay: 4, vol: 0.6, hp: 0.4, seed: 21));
        for (final p in const [
          [1210.0, 0.30, 7.0],
          [1890.0, 0.26, 8.0],
          [2770.0, 0.20, 10.0],
          [3650.0, 0.13, 12.0],
          [5200.0, 0.08, 14.0],
        ]) {
          b.add(_tone(p[0], p[0] * 0.996, 0.38, decay: p[2], vol: p[1]), 0.002);
        }
        b.add(_nz(0.12, decay: 6, vol: 0.22, hp: 0.72, seed: 22), 0.02);
        break;
      case Sfx.spear: // air swish, then a thrust into armour
        b.add(_swish(0.2, vol: 0.34, seed: 31));
        b.add(_tone(160, 70, 0.11, decay: 9, vol: 0.55), 0.17);
        b.add(_nz(0.03, decay: 5, vol: 0.35, hp: 0.5, seed: 32), 0.17);
        b.add(_tone(2400, 2300, 0.14, decay: 10, vol: 0.10), 0.175);
        break;
      case Sfx.hurt: // dull thud when a troop falls
        b.add(_tone(220, 70, 0.22, decay: 5, vol: 0.8, wave: 1));
        b.add(_noise(0.12, decay: 8, vol: 0.35, smooth: 0.7));
        break;
      case Sfx.crumble: // building falls apart
        b.add(_noise(0.9, decay: 3, vol: 0.9, smooth: 0.85));
        b.add(_tone(80, 28, 0.8, decay: 3, vol: 0.9));
        b.add(_noise(0.5, decay: 4, vol: 0.4, smooth: 0.3), 0.12);
        break;
      case Sfx.horn: // war horn: troops are coming (two long blasts)
        b.add(_brass(110, 118, 1.5, vol: 0.9));
        b.add(_brass(165, 176, 1.5, vol: 0.6));
        b.add(_brass(131, 140, 1.2, vol: 0.9), 1.55);
        b.add(_brass(196, 208, 1.2, vol: 0.6), 1.55);
        b.add(_drum(90, 0.4, vol: 0.5));
        b.add(_drum(90, 0.4, vol: 0.5), 1.55);
        break;
      case Sfx.battleStart: // the fight begins: drums, horn, crash
        for (var i = 0; i < 9; i++) {
          b.add(_drum(i.isEven ? 95 : 78, 0.3, vol: 0.5 + 0.04 * i), i * 0.21);
        }
        b.add(_brass(110, 120, 1.8, vol: 0.95), 0.15);
        b.add(_brass(165, 180, 1.8, vol: 0.7), 0.15);
        b.add(_brass(220, 238, 1.7, vol: 0.35), 0.2);
        b.add(_noise(1.0, decay: 3, vol: 0.4, smooth: 0.2), 1.9);
        b.add(_tone(70, 38, 0.7, decay: 4, vol: 0.9), 1.9);
        b.add(_brass(131, 142, 1.1, vol: 0.9), 1.95);
        b.add(_brass(196, 212, 1.1, vol: 0.6), 1.95);
        break;
      case Sfx.charge: // send everyone in
        for (var i = 0; i < 6; i++) {
          b.add(
            _drum(i.isEven ? 100 : 82, 0.26, vol: 0.55 + 0.05 * i),
            i * 0.14,
          );
        }
        b.add(_brass(147, 160, 1.1, vol: 0.9), 0.05);
        b.add(_brass(220, 236, 1.1, vol: 0.55), 0.05);
        b.add(_noise(0.5, decay: 4, vol: 0.3, smooth: 0.25), 0.8);
        break;
      case Sfx.deploy: // troop dropped: thump + whoosh + rising note
        b.add(_drum(115, 0.2, vol: 0.7));
        b.add(_noise(0.28, decay: 5, vol: 0.25, smooth: 0.3), 0.02);
        b.add(_tone(260, 560, 0.28, decay: 3, vol: 0.4, harm: 0.2), 0.03);
        break;
      case Sfx.cannon: // heavy blast, sub boom, rumbling tail
        b.add(_nz(0.06, decay: 3, vol: 0.5, hp: 0.3, seed: 11));
        b.add(_nz(0.32, decay: 5, vol: 0.7, lp: 0.9, seed: 12));
        b.add(_tone(82, 26, 0.9, decay: 3.2, vol: 0.85));
        b.add(_nz(1.1, decay: 3, vol: 0.4, lp: 0.96, seed: 13), 0.05);
        b.add(_nz(0.35, decay: 7, vol: 0.14, hp: 0.6, seed: 14), 0.15);
        break;
      case Sfx.bird: // quick "tsi-tsi-tsi-tsiu"
        for (var k = 0; k < 4; k++) {
          b.add(
            _song(3300.0 + k * 120, 4300.0 + k * 90, 0.075, vol: 0.45),
            k * 0.115,
          );
        }
        b.add(_song(4300, 3300, 0.14, vol: 0.4, vib: 30, vibDepth: 120), 0.5);
        _norm(b.data, 0.5);
        break;
      case Sfx.bird2: // "tweet ... tweet-tweeeet"
        b.add(_song(2600, 3600, 0.16, vol: 0.45));
        b.add(_song(3000, 4000, 0.11, vol: 0.45), 0.45);
        b.add(_song(3100, 4300, 0.11, vol: 0.45), 0.6);
        b.add(_song(4200, 3400, 0.30, vol: 0.4, vib: 22, vibDepth: 150), 0.75);
        _norm(b.data, 0.5);
        break;
      case Sfx.songbird: // a small melody of 8 notes
        {
          final r = Random(31);
          var at = 0.0;
          for (var k = 0; k < 8; k++) {
            final f = 2300 + r.nextInt(7) * 260.0;
            final d = 0.07 + r.nextDouble() * 0.10;
            b.add(
              _song(
                f,
                f + (r.nextBool() ? 350 : -350),
                d,
                vol: 0.4,
                vib: 24,
                vibDepth: 60,
              ),
              at,
            );
            at += d + 0.035;
          }
          _norm(b.data, 0.5);
        }
        break;
      case Sfx.dove: // "hoo-hooo, hoo-hoo"
        b.add(_song(430, 470, 0.22, vol: 0.5));
        b.add(_song(520, 500, 0.55, vol: 0.55, vib: 6, vibDepth: 8), 0.30);
        b.add(_song(480, 470, 0.20, vol: 0.45), 1.05);
        b.add(_song(500, 460, 0.30, vol: 0.45), 1.35);
        _norm(b.data, 0.5);
        break;
      case Sfx.cuckoo: // "cu-ckoo, cu-ckoo"
        for (var k = 0; k < 2; k++) {
          final t = k * 0.9;
          b.add(_song(800, 790, 0.20, vol: 0.5, vib: 5, vibDepth: 6), t);
          b.add(_song(660, 640, 0.34, vol: 0.5, vib: 5, vibDepth: 6), t + 0.30);
        }
        _norm(b.data, 0.5);
        break;
      case Sfx.nightingale: // quick trills and a long rising whistle
        {
          for (var k = 0; k < 7; k++) {
            b.add(_song(2600, 3400, 0.05, vol: 0.4), k * 0.07);
          }
          b.add(_song(1800, 3600, 0.5, vol: 0.45, vib: 12, vibDepth: 80), 0.6);
          for (var k = 0; k < 9; k++) {
            b.add(_song(3800, 2800, 0.045, vol: 0.4), 1.3 + k * 0.06);
          }
          b.add(_song(3000, 2200, 0.3, vol: 0.4, vib: 18, vibDepth: 100), 1.9);
          _norm(b.data, 0.5);
        }
        break;
      case Sfx.cricket: // three short bursts of chirps
        for (var g = 0; g < 3; g++) {
          for (var p = 0; p < 4; p++) {
            b.add(
              _tone(4400, 4400, 0.016, decay: 1.2, vol: 0.5),
              g * 0.45 + p * 0.032,
            );
          }
        }
        _norm(b.data, 0.45);
        break;
      case Sfx.frog: // "rrribbit, rrribbit"
        for (var k = 0; k < 2; k++) {
          final n = (0.22 * _rate).round();
          final x = List<double>.filled(n, 0);
          var ph = 0.0;
          for (var i = 0; i < n; i++) {
            final u = i / n;
            ph += 2 * pi * (170 + 90 * u) / _rate;
            final pulse = 0.55 + 0.45 * sin(2 * pi * 38 * i / _rate);
            final env = sin(pi * u);
            x[i] =
                (sin(ph) + 0.5 * sin(ph * 2) + 0.3 * sin(ph * 3)) *
                pulse *
                env *
                0.4;
          }
          b.add(x, k * 0.38);
        }
        _norm(b.data, 0.5);
        break;
      case Sfx.owl: // "hoo, hoo-hoooo"
        b.add(_song(390, 360, 0.28, vol: 0.5), 0);
        b.add(_song(400, 380, 0.22, vol: 0.45), 0.7);
        b.add(_song(400, 330, 0.75, vol: 0.5, vib: 5, vibDepth: 6), 1.05);
        _norm(b.data, 0.5);
        break;
      case Sfx.breeze:
        b.add(_swish(2.2, vol: 0.5, seed: 4));
        _norm(b.data, 0.35);
        break;
      case Sfx.stream:
        b.add(_riverBed(6));
        break;
      case Sfx.wind:
        b.add(_windBed(6));
        break;
      case Sfx.crickets:
        b.add(_cricketBed(6));
        _norm(b.data, 0.5);
        break;
      case Sfx.dogHowl:
        b.add(_howl(2.9, 300, 490, 340, vol: 0.9, vibRate: 5.0, seed: 1));
        _norm(b.data, 0.5);
        break;
      case Sfx.dogHowl2:
        b.add(_howl(2.3, 430, 660, 460, vol: 0.9, vibRate: 6.2, seed: 2));
        _norm(b.data, 0.5);
        break;
      case Sfx.rooster:
        b.add(_rooster(1.0, 11));
        _norm(b.data, 0.5);
        break;
      case Sfx.rooster2:
        b.add(_rooster(0.88, 21));
        _norm(b.data, 0.5);
        break;
    }
    switch (s) {
      case Sfx.bird:
      case Sfx.bird2:
      case Sfx.cuckoo:
      case Sfx.songbird:
      case Sfx.dove:
      case Sfx.nightingale:
      case Sfx.owl:
      case Sfx.frog:
      case Sfx.dogHowl:
      case Sfx.dogHowl2:
      case Sfx.rooster:
      case Sfx.rooster2:
      case Sfx.rifle:
      case Sfx.cannon:
        return _echo(b.data); // a little distance, like open countryside
      default:
        return b.data;
    }
  }

  // ------------------------------------------------------------ synthesis

  // A brassy horn note: harmonics, a slow swell in, vibrato, soft fade out.
  static List<double> _brass(
    double f0,
    double f1,
    double dur, {
    double vol = 0.5,
    double swell = 0.2,
  }) {
    final n = (dur * _rate).round();
    final out = List<double>.filled(n, 0);
    var phase = 0.0;
    for (var i = 0; i < n; i++) {
      final u = i / n;
      final t = i / _rate;
      final f =
          f0 + (f1 - f0) * u + 2.2 * sin(2 * pi * 5.5 * t) * min(1.0, t / 0.5);
      phase += 2 * pi * f / _rate;
      final v =
          sin(phase) +
          0.55 * sin(phase * 2) +
          0.38 * sin(phase * 3) +
          0.22 * sin(phase * 4) +
          0.12 * sin(phase * 5);
      final env = min(1.0, t / swell) * (u > 0.8 ? (1 - u) / 0.2 : 1.0);
      out[i] = v * env * vol * 0.22;
    }
    return out;
  }

  // Filtered noise: [lp] 0..1 softens it (higher = darker / rumblier), [hp]
  // 0..1 removes the low part (higher = thinner / sharper). Own seed so
  // every layer is different. Scaled to [vol] at its start, then fades.
  static List<double> _nz(
    double dur, {
    double decay = 6,
    double vol = 0.5,
    double lp = 0,
    double hp = 0,
    int seed = 1,
  }) {
    final rng = Random(seed);
    final n = (dur * _rate).round();
    final raw = List<double>.generate(n, (_) => rng.nextDouble() * 2 - 1);
    var y = 0.0;
    if (lp > 0) {
      for (var i = 0; i < n; i++) {
        y = y * lp + raw[i] * (1 - lp);
        raw[i] = y;
      }
    }
    if (hp > 0) {
      var low = 0.0;
      for (var i = 0; i < n; i++) {
        low = low * hp + raw[i] * (1 - hp);
        raw[i] = raw[i] - low;
      }
    }
    var m = 0.0;
    for (final v in raw) {
      if (v.abs() > m) m = v.abs();
    }
    if (m == 0) return raw;
    for (var i = 0; i < n; i++) {
      final u = i / n;
      raw[i] = raw[i] / m * exp(-decay * u) * vol;
    }
    return raw;
  }

  // A swish through the air: airy noise that swells and fades.
  static List<double> _swish(double dur, {double vol = 0.3, int seed = 1}) {
    final x = _nz(dur, decay: 0, vol: 1, lp: 0.45, hp: 0.85, seed: seed);
    for (var i = 0; i < x.length; i++) {
      final u = i / x.length;
      final w = sin(pi * pow(u, 0.7).toDouble());
      x[i] *= w * w * vol;
    }
    return x;
  }

  // An elephant's trumpet: pitch shoots up and holds, rough and airy, with
  // a growl underneath.
  static List<double> _elephant(double dur) {
    final rng = Random(5);
    final n = (dur * _rate).round();
    final out = List<double>.filled(n, 0);
    var phase = 0.0;
    var gPhase = 0.0;
    for (var i = 0; i < n; i++) {
      final u = i / n;
      final t = i / _rate;
      final base = u < 0.16
          ? 260 + (720 - 260) * (u / 0.16)
          : u < 0.68
          ? 720 + 35 * sin(2 * pi * 6 * t)
          : 720 - (u - 0.68) / 0.32 * 330;
      final f = base * (1 + 0.012 * (rng.nextDouble() * 2 - 1));
      phase += 2 * pi * f / _rate;
      var v = 0.0;
      for (var k = 1; k <= 9; k++) {
        v += sin(phase * k) / k;
      }
      v += 0.45 * sin(phase * 2) + 0.3 * sin(phase * 3); // brassy body
      final rough = 0.68 + 0.32 * sin(2 * pi * 27 * t); // throaty buzz
      final air = (rng.nextDouble() * 2 - 1) * 0.22;
      final env = min(1.0, t / 0.05) * (u > 0.72 ? (1 - u) / 0.28 : 1.0);
      gPhase += 2 * pi * (62 + 10 * sin(2 * pi * 4 * t)) / _rate;
      final growl = 0.3 * sin(gPhase) * (0.6 + 0.4 * sin(2 * pi * 19 * t));
      out[i] = ((v * rough + air) * 0.26 + growl) * env;
    }
    return out;
  }

  // A dog's howl: the pitch swoops up, hangs there with a slow, wavering
  // vibrato, then sinks away. Dark "ooo" vowel, a little breath, and the
  // pitch wanders a bit like a real animal.
  static List<double> _howl(
    double dur,
    double f0,
    double peak,
    double end, {
    double vol = 0.8,
    double vibRate = 5.0,
    int seed = 1,
  }) {
    final rng = Random(seed);
    final n = (dur * _rate).round();
    final out = List<double>.filled(n, 0);
    var phase = 0.0;
    var drift = 0.0;
    for (var i = 0; i < n; i++) {
      final u = i / n;
      final t = i / _rate;
      double base;
      if (u < 0.28) {
        final k = u / 0.28;
        base = f0 + (peak - f0) * (1 - (1 - k) * (1 - k)); // swoop up
      } else if (u < 0.65) {
        base = peak + 18 * (u - 0.28) / 0.37; // hang, creeping higher
      } else {
        final k = (u - 0.65) / 0.35;
        base = peak + 18 + (end - peak - 18) * k * k; // sink away
      }
      drift = drift * 0.995 + (rng.nextDouble() * 2 - 1) * 0.6;
      final vib =
          min(1.0, max(0.0, (u - 0.2) / 0.2)) * 7 * sin(2 * pi * vibRate * t);
      final f = base + vib + drift * 0.4;
      phase += 2 * pi * f / _rate;
      var v = 0.0;
      for (var k = 1; k <= 10; k++) {
        final d = (f * k - 750) / 500; // "ooo" formant
        v += (exp(-d * d) + 0.35 / k) * sin(phase * k);
      }
      final breath = (rng.nextDouble() * 2 - 1) * 0.05;
      final env =
          min(1.0, t / 0.18) *
          (u > 0.82 ? (1 - u) / 0.18 : 1.0) *
          (0.85 + 0.15 * sin(2 * pi * 0.9 * t));
      out[i] = (v * 0.2 + breath) * env * vol;
    }
    return out;
  }

  // One syllable of a rooster's crow: bright, buzzy, pitch glides f0 -> f1.
  static List<double> _crow(
    double dur,
    double f0,
    double f1, {
    double vol = 0.8,
    double vib = 0,
    int seed = 1,
  }) {
    final rng = Random(seed);
    final n = (dur * _rate).round();
    final out = List<double>.filled(n, 0);
    var phase = 0.0;
    for (var i = 0; i < n; i++) {
      final u = i / n;
      final t = i / _rate;
      final f =
          f0 +
          (f1 - f0) * u +
          vib * sin(2 * pi * 7 * t) * min(1.0, u * 3) +
          (rng.nextDouble() * 2 - 1) * 3;
      phase += 2 * pi * f / _rate;
      var v = 0.0;
      for (var k = 1; k <= 12; k++) {
        final fk = f * k;
        final a = (fk - 1400) / 700;
        final c = (fk - 3000) / 900;
        v += (exp(-a * a) + 0.5 * exp(-c * c) + 0.25 / k) * sin(phase * k);
      }
      final buzz = 0.72 + 0.28 * sin(2 * pi * 48 * t); // rough, throaty
      final env = min(1.0, t / 0.015) * (u > 0.7 ? (1 - u) / 0.3 : 1.0);
      out[i] =
          (v * 0.16 * buzz + (rng.nextDouble() * 2 - 1) * 0.05) * env * vol;
    }
    return out;
  }

  // "Cock-a-doodle-doooo": two short notes, a rising one, a long falling one.
  static List<double> _rooster(double pitch, int seed) {
    final b = _Buf();
    b.add(_crow(0.17, 620 * pitch, 820 * pitch, vol: 0.8, seed: seed));
    b.add(
      _crow(0.12, 760 * pitch, 860 * pitch, vol: 0.65, seed: seed + 1),
      0.22,
    );
    b.add(
      _crow(0.30, 820 * pitch, 1060 * pitch, vol: 0.85, seed: seed + 2),
      0.38,
    );
    b.add(
      _crow(0.85, 1000 * pitch, 680 * pitch, vol: 0.9, vib: 14, seed: seed + 3),
      0.74,
    );
    return b.data;
  }

  // A war drum: a deep thump that drops in pitch, with a tiny skin "slap".
  static List<double> _drum(double f, double dur, {double vol = 0.8}) {
    final thump = _tone(f, f * 0.45, dur, decay: 6, vol: vol);
    final slap = _noise(0.04, decay: 8, vol: vol * 0.3, smooth: 0.6);
    for (var i = 0; i < slap.length && i < thump.length; i++) {
      thump[i] += slap[i];
    }
    return thump;
  }

  // [wave] 0 = sine, 1 = soft square. [harm] adds an octave overtone.
  static List<double> _tone(
    double f0,
    double f1,
    double dur, {
    double decay = 5,
    double vol = 0.5,
    double harm = 0,
    int wave = 0,
  }) {
    final n = (dur * _rate).round();
    final out = List<double>.filled(n, 0);
    var phase = 0.0;
    for (var i = 0; i < n; i++) {
      final u = i / n;
      final f = f0 + (f1 - f0) * u;
      phase += 2 * pi * f / _rate;
      var v = sin(phase);
      if (wave == 1) v = (v * 3).clamp(-1.0, 1.0).toDouble() * 0.7;
      if (harm > 0) v += harm * sin(phase * 2);
      final attack = min(1.0, i / (_rate * 0.004));
      out[i] = v * exp(-decay * u) * attack * vol;
    }
    return out;
  }

  // A smooth, pleasant note: gentle fade in/out (no hard click) and vibrato.
  static List<double> _song(
    double f0,
    double f1,
    double dur, {
    double vol = 0.3,
    double vib = 0,
    double vibDepth = 0,
  }) {
    final n = (dur * _rate).round();
    final out = List<double>.filled(n, 0);
    var phase = 0.0;
    for (var i = 0; i < n; i++) {
      final u = i / n;
      final t = i / _rate;
      final f =
          f0 + (f1 - f0) * u + (vib > 0 ? vibDepth * sin(2 * pi * vib * t) : 0);
      phase += 2 * pi * f / _rate;
      final env = pow(sin(pi * u), 0.8).toDouble();
      final v = sin(phase) + 0.18 * sin(phase * 2) + 0.05 * sin(phase * 3);
      out[i] = v * env * vol;
    }
    return out;
  }

  // Soft echoes so birds sound far away in the open air.
  static List<double> _echo(List<double> x) {
    const taps = [
      [0.09, 0.34],
      [0.19, 0.22],
      [0.31, 0.14],
      [0.47, 0.08],
    ];
    final out = List<double>.filled(x.length + (0.5 * _rate).round(), 0);
    for (var i = 0; i < x.length; i++) {
      out[i] += x[i];
    }
    for (final t in taps) {
      final d = (t[0] * _rate).round();
      for (var i = 0; i < x.length; i++) {
        out[i + d] += x[i] * t[1];
      }
    }
    return out;
  }

  static void _norm(List<double> x, double peak) {
    var m = 0.0;
    for (final v in x) {
      if (v.abs() > m) m = v.abs();
    }
    if (m == 0) return;
    final k = peak / m;
    for (var i = 0; i < x.length; i++) {
      x[i] *= k;
    }
  }

  // Makes a sound loop with no click: the end fades into the start.
  static List<double> _loopify(List<double> x, double fadeSec) {
    final f = (fadeSec * _rate).round();
    final n = x.length - f;
    final out = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      out[i] = x[i];
    }
    for (var i = 0; i < f; i++) {
      final w = i / f;
      out[i] = x[i] * sin(w * pi / 2) + x[n + i] * cos(w * pi / 2);
    }
    return out;
  }

  // A babbling brook: lots of tiny water droplets (no low rumble, so it
  // never sounds like a crowd), plus a very light shimmer on top.
  static List<double> _riverBed(double dur) {
    final rng = Random(5);
    final n = (dur * _rate).round();
    final x = List<double>.filled(n, 0);
    final drops = (dur * 150).round();
    for (var k = 0; k < drops; k++) {
      final start = rng.nextInt(n);
      final f = 900 + rng.nextDouble() * 2600;
      final len = ((0.012 + rng.nextDouble() * 0.03) * _rate).round();
      final amp = 0.05 + rng.nextDouble() * 0.12;
      final rise = 0.5 + rng.nextDouble() * 1.2;
      var phase = 0.0;
      for (var i = 0; i < len; i++) {
        final u = i / len;
        phase += 2 * pi * f * (1 + u * rise) / _rate;
        x[(start + i) % n] += sin(phase) * exp(-4.5 * u) * amp;
      }
    }
    // faint high shimmer
    var r = 0.0, rp = 0.0;
    for (var i = 0; i < n; i++) {
      final w = rng.nextDouble() * 2 - 1;
      r = r * 0.3 + w * 0.7;
      final hi = r - rp;
      rp = r;
      final swell = 0.6 + 0.4 * sin(2 * pi * 3 * i / n);
      x[i] += hi * 0.05 * swell;
    }
    _norm(x, 0.5);
    return x;
  }

  // Wind in leaves: only a soft airy rustle, no deep rumble.
  static List<double> _windBed(double dur) {
    final rng = Random(9);
    final n = (dur * _rate).round() + (0.6 * _rate).round();
    final x = List<double>.filled(n, 0);
    var r = 0.0, rp = 0.0, sm = 0.0;
    for (var i = 0; i < n; i++) {
      final t = i / _rate;
      final w = rng.nextDouble() * 2 - 1;
      r = r * 0.45 + w * 0.55;
      final hi = r - rp;
      rp = r;
      sm = sm * 0.7 + hi * 0.3; // slightly softer than raw hiss
      final g = 0.5 + 0.5 * sin(2 * pi * 2 * t / dur + 0.6);
      final gust = 0.2 + 0.8 * g * g;
      x[i] = sm * gust;
    }
    _norm(x, 0.5);
    return _loopify(x, 0.6);
  }

  // A field of crickets: several chirping at slightly different pitches.
  static List<double> _cricketBed(double dur) {
    final rng = Random(3);
    final n = (dur * _rate).round();
    final x = List<double>.filled(n, 0);
    for (var c = 0; c < 7; c++) {
      final f = 3900 + rng.nextDouble() * 800;
      final chirps = 11 + rng.nextInt(6); // whole chirps per loop = no seam
      final period = dur / chirps;
      final offset = rng.nextDouble() * period;
      final amp = 0.07 + rng.nextDouble() * 0.05;
      for (var k = 0; k < chirps; k++) {
        for (var p = 0; p < 4; p++) {
          final start = ((k * period + offset + p * 0.026) * _rate).round();
          final len = (0.014 * _rate).round();
          for (var i = 0; i < len; i++) {
            final u = i / len;
            x[(start + i) % n] +=
                sin(2 * pi * f * i / _rate) * sin(pi * u) * amp;
          }
        }
      }
    }
    return x;
  }

  // [smooth] near 1 = dark rumble, near 0 = bright hiss.
  static List<double> _noise(
    double dur, {
    double decay = 6,
    double vol = 0.5,
    double smooth = 0.5,
  }) {
    final rng = Random(7);
    final n = (dur * _rate).round();
    final out = List<double>.filled(n, 0);
    var y = 0.0;
    for (var i = 0; i < n; i++) {
      final u = i / n;
      y = y * smooth + (rng.nextDouble() * 2 - 1) * (1 - smooth);
      out[i] = y * 3 * exp(-decay * u) * vol;
    }
    return out;
  }

  static Uint8List _wav(List<double> samples) {
    final n = samples.length;
    final data = ByteData(44 + n * 2);
    void str(int o, String s) {
      for (var i = 0; i < s.length; i++) {
        data.setUint8(o + i, s.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    data.setUint32(4, 36 + n * 2, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little); // PCM
    data.setUint16(22, 1, Endian.little); // mono
    data.setUint32(24, _rate, Endian.little);
    data.setUint32(28, _rate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    str(36, 'data');
    data.setUint32(40, n * 2, Endian.little);
    for (var i = 0; i < n; i++) {
      final v = samples[i].clamp(-1.0, 1.0).toDouble();
      data.setInt16(44 + i * 2, (v * 32767).round(), Endian.little);
    }
    return data.buffer.asUint8List();
  }
}

// a little mixing buffer: add sounds at a time offset (seconds)
class _Buf {
  final List<double> data = [];
  void add(List<double> s, [double at = 0]) {
    final start = (at * Sound._rate).round();
    while (data.length < start + s.length) {
      data.add(0);
    }
    for (var i = 0; i < s.length; i++) {
      data[start + i] += s[i];
    }
  }
}
