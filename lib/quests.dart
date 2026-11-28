import 'dart:math';

// Daily reward + daily quests: a reason to open the game every day.
//
//  * Daily reward: one gift per calendar day. Come back on consecutive days
//    and the streak grows (7-day cycle, day 7 is the big one). Miss a day and
//    the streak starts again at day 1.
//  * Quests: three short goals every day ("win 3 raids"). Each one pays coins
//    when it is done. They reset at midnight (device time).
//
// This file only holds data and rules. The screen (main.dart) shows it, calls
// DailyQuests.record(...) when something happens, and pays the rewards.

enum QuestKind { winRaids, recruit, upgrade, defend, train }

class Quest {
  Quest(this.kind, this.target, this.coin, this.food);
  final QuestKind kind;
  final int target;
  final int coin;
  final int food;
  int progress = 0;
  bool claimed = false;

  bool get done => progress >= target;
  bool get claimable => done && !claimed;

  String get title {
    switch (kind) {
      case QuestKind.winRaids:
        return target == 1 ? 'Win 1 raid' : 'Win $target raids';
      case QuestKind.recruit:
        return target == 1 ? 'Recruit 1 soldier' : 'Recruit $target soldiers';
      case QuestKind.upgrade:
        return target == 1
            ? 'Start 1 building upgrade'
            : 'Start $target building upgrades';
      case QuestKind.defend:
        return target == 1
            ? 'Defend your village once'
            : 'Defend your village $target times';
      case QuestKind.train:
        return target == 1
            ? 'Train 1 unit in the Laboratory'
            : 'Train $target units in the Laboratory';
    }
  }

  Map<String, dynamic> toJson() => {
    'k': kind.name,
    't': target,
    'c': coin,
    'f': food,
    'p': progress,
    'd': claimed,
  };

  static Quest? fromJson(Object? m) {
    if (m is! Map) return null;
    final k = QuestKind.values.asNameMap()[m['k']];
    if (k == null) return null;
    final q = Quest(
      k,
      ((m['t'] as num?) ?? 1).toInt(),
      ((m['c'] as num?) ?? 0).toInt(),
      ((m['f'] as num?) ?? 0).toInt(),
    );
    q.progress = ((m['p'] as num?) ?? 0).toInt();
    q.claimed = m['d'] == true;
    return q;
  }
}

class DailyQuests {
  // Coin for day 1..7 of the streak (food is half of it). Day 7 is the jackpot.
  static const List<int> streakCoin = [100, 150, 200, 250, 300, 400, 800];
  static const int questsPerDay = 3;

  static String day = ''; // the date the quests below belong to
  static String lastClaim = ''; // the date the daily reward was last taken
  static int streak = 0; // consecutive days claimed
  static List<Quest> quests = [];

  // ----------------------------------------------------------- dates

  static String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String get today => _fmt(DateTime.now());

  static String get _yesterday =>
      _fmt(DateTime.now().subtract(const Duration(days: 1)));

  // ----------------------------------------------------------- daily reward

  static bool get canClaimDaily => lastClaim != today;

  /// The streak day (1..7) the NEXT claim will be.
  static int get nextStreakDay {
    final s = (lastClaim == today || lastClaim == _yesterday) ? streak : 0;
    final n = lastClaim == today ? s : s + 1;
    return ((n - 1) % 7) + 1;
  }

  /// Streak days already earned in the current 7-day cycle (0..7).
  static int get cycleDone {
    if (lastClaim != today && lastClaim != _yesterday) return 0;
    if (streak <= 0) return 0;
    final d = ((streak - 1) % 7) + 1;
    // today not claimed yet and the cycle just ended: a new cycle starts
    if (lastClaim != today && d == 7) return 0;
    return d;
  }

  static double _scale(int townHallLevel) => 1 + 0.2 * (townHallLevel - 1);

  static int dailyCoin(int day, int townHallLevel) =>
      (streakCoin[(day - 1).clamp(0, 6).toInt()] * _scale(townHallLevel))
          .round();

  static int dailyFood(int day, int townHallLevel) =>
      (dailyCoin(day, townHallLevel) / 2).round();

  /// Marks today's reward as taken and returns the streak day (1..7) that was
  /// claimed, or 0 if it was already taken today.
  static int claimDaily() {
    if (!canClaimDaily) return 0;
    streak = lastClaim == _yesterday ? streak + 1 : 1;
    lastClaim = today;
    return ((streak - 1) % 7) + 1;
  }

  // ------------------------------------------------------------- quests

  /// Call often (it is cheap): builds new quests when the date has changed.
  /// [hasLab] lets the Laboratory quest appear once the player owns one.
  static bool ensureToday({required bool hasLab, required int townHallLevel}) {
    final t = today;
    if (day == t && quests.isNotEmpty) return false;
    day = t;
    final rng = Random(int.parse(t.replaceAll('-', '')));
    final th = max(1, townHallLevel);
    final pool = <Quest>[
      Quest(QuestKind.winRaids, 3, 150 + 25 * th, 0),
      Quest(QuestKind.recruit, 3, 100 + 20 * th, 0),
      Quest(QuestKind.upgrade, 1, 120 + 20 * th, 0),
      Quest(QuestKind.defend, 1, 150 + 25 * th, 50),
      if (hasLab) Quest(QuestKind.train, 1, 200 + 30 * th, 0),
    ]..shuffle(rng);
    quests = pool.take(questsPerDay).toList();
    return true;
  }

  /// Something happened in the game: move the matching quests forward.
  static void record(QuestKind kind, [int n = 1]) {
    for (final q in quests) {
      if (q.kind == kind && !q.claimed) {
        q.progress = min(q.target, q.progress + n);
      }
    }
  }

  /// A quest card or the daily gift is waiting to be taken (red dot).
  static bool get attention => canClaimDaily || quests.any((q) => q.claimable);

  static int get claimableCount =>
      (canClaimDaily ? 1 : 0) + quests.where((q) => q.claimable).length;

  // ------------------------------------------------------------- saving

  static Map<String, dynamic> toJson() => {
    'day': day,
    'last': lastClaim,
    'streak': streak,
    'quests': [for (final q in quests) q.toJson()],
  };

  static void fromJson(Object? m) {
    if (m is! Map) return;
    day = (m['day'] as String?) ?? '';
    lastClaim = (m['last'] as String?) ?? '';
    streak = ((m['streak'] as num?) ?? 0).toInt();
    quests = [
      for (final e in (m['quests'] as List? ?? const []))
        if (Quest.fromJson(e) != null) Quest.fromJson(e)!,
    ];
  }

  static void reset() {
    day = '';
    lastClaim = '';
    streak = 0;
    quests = [];
  }
}
