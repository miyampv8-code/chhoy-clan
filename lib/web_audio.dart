// Plays raw samples with the browser's Web Audio API (Chrome / web only).
import 'dart:js_interop';
import 'dart:typed_data';

@JS('AudioContext')
extension type _Ctx._(JSObject _) implements JSObject {
  external _Ctx();
  external String get state;
  external JSObject get destination;
  external JSPromise<JSAny?> resume();
  external _Buf createBuffer(int channels, int length, num sampleRate);
  external _Src createBufferSource();
  external _Gain createGain();
}

extension type _Buf._(JSObject _) implements JSObject {
  external void copyToChannel(JSFloat32Array source, int channel);
}

extension type _Param._(JSObject _) implements JSObject {
  external set value(num v);
}

extension type _Gain._(JSObject _) implements JSObject {
  external _Param get gain;
  external void connect(JSObject dest);
}

extension type _Src._(JSObject _) implements JSObject {
  external set buffer(_Buf b);
  external set loop(bool v);
  external void stop([num when]);
  external void connect(JSObject dest);
  external void start([num when]);
}

_Ctx? _ctx;

@JS('window.addEventListener')
external void _addListener(String type, JSFunction cb, JSAny? capture);

bool _unlockInstalled = false;

/// Chrome only allows sound after a real click / tap / key press. This
/// listens for all of them on the whole page (before Flutter sees them),
/// resumes the audio engine and plays one silent blip to finish the unlock.
void installUnlock() {
  if (_unlockInstalled) return;
  _unlockInstalled = true;
  void go(JSAny? e) {
    final ctx = _ctx ??= _Ctx();
    if (ctx.state != 'running') {
      ctx.resume().toDart.then((_) {}, onError: (_) {});
    }
    try {
      final blip = ctx.createBufferSource();
      blip.buffer = ctx.createBuffer(1, 1, 22050);
      blip.connect(ctx.destination);
      blip.start();
    } catch (_) {}
  }

  final cb = go.toJS;
  for (final t in const [
    'pointerdown',
    'pointerup',
    'mousedown',
    'touchend',
    'keydown',
    'click',
  ]) {
    _addListener(t, cb, true.toJS);
  }
}

/// Call from a tap / click so the browser allows sound.
void playSamples(Float32List samples, int rate, double volume) {
  final ctx = _ctx ??= _Ctx();

  void start() {
    final buf = ctx.createBuffer(1, samples.length, rate);
    buf.copyToChannel(samples.toJS, 0);
    final src = ctx.createBufferSource();
    src.buffer = buf;
    final gain = ctx.createGain();
    gain.gain.value = volume;
    src.connect(gain);
    gain.connect(ctx.destination);
    src.start();
  }

  if (ctx.state == 'running') {
    start();
  } else {
    ctx.resume().toDart.then((_) => start(), onError: (_) {});
  }
}

/// "running", "suspended" (blocked until a click), "closed" or "none".
String audioState() => _ctx?.state ?? 'none';

// ---- endless loops (river, wind, crickets) ----
class _Loop {
  _Src? src;
  _Gain? gain;
  bool stopped = false;
  double vol = 0;
}

int _nextLoop = 1;
final Map<int, _Loop> _loops = {};

/// Starts an endless loop; returns an id for setLoopVolume / stopLoop.
int startLoop(Float32List samples, int rate, double volume) {
  final ctx = _ctx ??= _Ctx();
  final id = _nextLoop++;
  final lp = _Loop()..vol = volume;
  _loops[id] = lp;

  void start() {
    if (lp.stopped) return;
    final buf = ctx.createBuffer(1, samples.length, rate);
    buf.copyToChannel(samples.toJS, 0);
    final src = ctx.createBufferSource();
    src.buffer = buf;
    src.loop = true;
    final gain = ctx.createGain();
    gain.gain.value = lp.vol;
    src.connect(gain);
    gain.connect(ctx.destination);
    src.start();
    lp.src = src;
    lp.gain = gain;
  }

  if (ctx.state == 'running') {
    start();
  } else {
    ctx.resume().toDart.then((_) => start(), onError: (_) {});
  }
  return id;
}

void setLoopVolume(int id, double v) {
  final lp = _loops[id];
  if (lp == null) return;
  lp.vol = v;
  lp.gain?.gain.value = v;
}

void stopLoop(int id) {
  final lp = _loops.remove(id);
  if (lp == null) return;
  lp.stopped = true;
  try {
    lp.src?.stop();
  } catch (_) {}
}

/// Creates the audio context and asks the browser to start it.
void wakeAudio() {
  final ctx = _ctx ??= _Ctx();
  if (ctx.state != 'running') {
    ctx.resume().toDart.then((_) {}, onError: (_) {});
  }
}
