import 'main.dart' show BType, UType;

// Milestone perks: some upgrades give something NEW, not just bigger numbers.
// Everything here is data + tiny helpers, so it is easy to tune or extend.

class Perk {
  const Perk(this.level, this.title, this.desc);
  final int level;
  final String title;
  final String desc;
}

const Map<BType, List<Perk>> perks = {
  BType.townHall: [
    Perk(3, 'Royal Vault', '+250 coin and food storage'),
    Perk(6, 'Royal Banquet', '+250 coin and food storage'),
    Perk(9, 'Treasure Chamber', '+250 coin and food storage'),
    Perk(12, 'Crown of Kings', '+250 coin and food storage'),
  ],
  BType.coinMine: [
    Perk(3, 'Rich Vein', '+15% coin production'),
    Perk(6, 'Gem Vein', '+15% coin production'),
    Perk(9, 'Deep Shaft', '+15% coin production'),
    Perk(12, 'Crystal Heart', '+15% coin production'),
  ],
  BType.foodFarm: [
    Perk(3, 'Fertile Soil', '+15% food production'),
    Perk(6, 'Windmill', '+15% food production'),
    Perk(9, 'Orchard', '+15% food production'),
    Perk(12, 'Golden Harvest', '+15% food production'),
  ],
  BType.armyHall: [
    Perk(3, 'Stables and Foundry', 'Unlocks Cavalry and Artillery'),
    Perk(6, 'War Elephants', 'Unlocks the Elephant'),
    Perk(9, 'Dragon Roost', 'Unlocks the Dragon'),
    Perk(12, 'Grand Barracks', '+10 housing'),
  ],
  BType.coinHall: [
    Perk(4, 'Vault Doors', '+25% storage'),
    Perk(8, 'Golden Vault', '+25% storage'),
    Perk(12, 'Royal Treasury', '+25% storage'),
  ],
  BType.foodHall: [
    Perk(4, 'Cold Cellar', '+25% storage'),
    Perk(8, 'Grand Granary', '+25% storage'),
    Perk(12, 'Royal Pantry', '+25% storage'),
  ],
  BType.cannon: [
    Perk(3, 'Heavy Shot', '+20% damage'),
    Perk(6, 'Explosive Shells', '+20% damage'),
    Perk(9, 'Gem Powder', '+20% damage'),
    Perk(12, 'Crystal Core', '+20% damage'),
  ],
  BType.archerTower: [
    Perk(3, 'Sharp Arrowheads', '+20% damage'),
    Perk(6, 'Eagle Eye', '+20% damage'),
    Perk(9, 'Gem Arrows', '+20% damage'),
    Perk(12, 'Crystal Bow', '+20% damage'),
  ],
};

/// Perks a building of this type has earned at [level].
int perkCount(BType t, int level) =>
    (perks[t] ?? const <Perk>[]).where((p) => p.level <= level).length;

/// The perk earned exactly at [level] (null if that level has none).
Perk? perkAt(BType t, int level) {
  for (final p in perks[t] ?? const <Perk>[]) {
    if (p.level == level) return p;
  }
  return null;
}

/// The next perk still to come after [level] (null when all are earned).
Perk? nextPerk(BType t, int level) {
  for (final p in perks[t] ?? const <Perk>[]) {
    if (p.level > level) return p;
  }
  return null;
}

/// Mines and farms: production multiplier on top of the level.
double prodMul(BType t, int level) => 1 + 0.15 * perkCount(t, level);

/// Coin / Food Halls: storage multiplier on top of the level.
double storageMul(BType t, int level) => 1 + 0.25 * perkCount(t, level);

/// Cannons and Archer Towers: damage multiplier on top of the level.
double defDmgMul(BType t, int level) => 1 + 0.20 * perkCount(t, level);

/// Army Hall: extra housing (only the last perk gives some).
int hallHousingBonus(int level) => level >= 12 ? 10 : 0;

/// Town Hall: extra coin and food storage for the whole village.
int townHallStorageBonus(int level) => 250 * perkCount(BType.townHall, level);

/// Army Hall level needed to buy a unit (1 = no special hall needed).
int hallLevelNeeded(UType t) {
  switch (t) {
    case UType.cavalry:
    case UType.artillery:
      return 3;
    case UType.elephant:
      return 6;
    case UType.dragon:
      return 9;
    default:
      return 1;
  }
}
