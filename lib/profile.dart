import 'package:chhoy_clan/battle_sim.dart';
import 'package:flutter/material.dart';

import 'game_icons.dart';
import 'main.dart';

// The player's account: the name they typed and whether they rule as a
// King or a Queen. It is chosen on the start screen.
class Profile {
  static String name = 'Player';
  static bool isQueen = false;
  static int difficulty = 1; // 0 easy, 1 normal, 2 hard
  static bool seenGuide = false; // the how-to-play help shows once

  static String get difficultyName =>
      const ['Easy', 'Normal', 'Hard'][difficulty];
  // easy: raids come later and are weaker, hard: sooner and stronger
  static double get raidDelayMul => const [1.6, 1.0, 0.7][difficulty];
  static double get raidPowerMul => const [0.7, 1.0, 1.3][difficulty];

  // Hard = hardcore: if the ruler falls you lose everything. On Easy and
  // Normal you only lose the army and half of the treasure (see kingFell).
  static bool get hardcore => difficulty >= 2;

  static String get title => isQueen ? 'Queen' : 'King';
  static String get pronoun => isQueen ? 'she' : 'he';

  // You have ONE ruler: the King or the Queen you chose. They live in the Town
  // Hall and grow with the Town Hall level. If they fall in a real raid the
  // game is lost. The other royal does not exist in your village.
  static UType get ruler => isQueen ? UType.queen : UType.king;

  /// True for the one royal that belongs to the player (and for every
  /// ordinary unit). False for the royal the player did NOT choose.
  static bool owns(UType t) => !isRuler(t) || t == ruler;
}

/// Makes the ruler in the game (map, army list, messages) match the profile.
void applyProfile() {
  uinfos[UType.king] = UInfo(
    name: 'King',
    role: 'You rule the village. Titan Warhammer: crushing blows + shockwave',
    cost: 500,
    eat: 0.25,
    make: 0,
    limit: 1,
    icon: GIcon.king,
    color: const Color(0xFFFFA000),
  );
  uinfos[UType.queen] = UInfo(
    name: 'Queen',
    role: 'You rule the village. Starlight Glaive: long reach, heals allies',
    cost: 500,
    eat: 0.25,
    make: 0,
    limit: 1,
    icon: GIcon.queen,
    color: const Color(0xFFF06292),
  );
}
