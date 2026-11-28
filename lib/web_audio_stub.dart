import 'dart:typed_data';

// Not on the web: nothing to do (audioplayers is used instead).
void playSamples(Float32List samples, int rate, double volume) {}

String audioState() => 'n/a';

int startLoop(Float32List samples, int rate, double volume) => 0;

void setLoopVolume(int id, double v) {}

void stopLoop(int id) {}

void wakeAudio() {}

void installUnlock() {}
