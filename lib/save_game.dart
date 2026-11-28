import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

// Saves the game on the device, so the player can come back later and go on.
//
// It needs the shared_preferences package:  flutter pub add shared_preferences
//
// What is saved: the player (name, King / Queen, difficulty), coin, food, the
// army, every building (place, level, upgrades, what the mines made), the
// villages you won and the best village you ever reached.
class SaveGame {
  static SharedPreferences? _p;
  static const _key = 'chhoy_clan_save_v1';
  static const _bestKey = 'chhoy_clan_best_village_v1';

  /// The save that was found when the app started (null = no save).
  static Map<String, dynamic>? data;

  /// Set by the "Continue" button: the game screen then loads [data].
  static bool resume = false;

  /// The best village the player ever reached (kept even if the King falls).
  static int best = 0;

  static Future<void> init() async {
    try {
      final p = await SharedPreferences.getInstance();
      _p = p;
      best = p.getInt(_bestKey) ?? 0;
      final s = p.getString(_key);
      if (s != null) {
        final m = jsonDecode(s);
        if (m is Map<String, dynamic>) data = m;
      }
    } catch (_) {
      data = null; // a broken save is ignored: the player starts a new game
    }
  }

  static bool get hasSave => data != null;

  /// How many villages the saved game has won.
  static int get savedVillages => (data?['frontier'] as num?)?.toInt() ?? 0;

  static void write(Map<String, dynamic> m) {
    data = m;
    _p?.setString(_key, jsonEncode(m));
  }

  static void clear() {
    data = null;
    _p?.remove(_key);
  }

  /// [villages] = number of villages won. Remembers the highest one.
  static void recordBest(int villages) {
    if (villages > best) {
      best = villages;
      _p?.setInt(_bestKey, best);
    }
  }
}
