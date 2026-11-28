import 'package:flutter/material.dart';

import 'game_icons.dart';
import 'battle_sim.dart' show raidFails, ShipUpgrade, UnitTraining;
import 'quests.dart';
import 'main.dart';
import 'profile.dart';
import 'save_game.dart';

// First screen: type your name and choose to be a King or a Queen.
class StartScreen extends StatefulWidget {
  const StartScreen({super.key});
  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  final TextEditingController nameCtl = TextEditingController();
  bool queen = false;
  final int difficulty = 1; // one level only: Normal

  bool get ready => nameCtl.text.trim().isNotEmpty;

  @override
  void dispose() {
    nameCtl.dispose();
    super.dispose();
  }

  /// Go on with the saved game.
  void continueGame() {
    final d = SaveGame.data;
    if (d == null) return;
    Profile.name = (d['name'] as String?) ?? 'Player';
    Profile.isQueen = (d['queen'] as bool?) ?? false;
    Profile.difficulty = 1; // one level only: Normal
    Profile.seenGuide = true;
    applyProfile();
    SaveGame.resume = true;
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: (_) => const GameScreen()));
  }

  void start() {
    if (!ready) return;
    SaveGame.resume = false;
    SaveGame.clear(); // a new game replaces the old save (the record stays)
    raidFails.clear();
    ShipUpgrade.level = 0; // a new game starts with a plain ship
    UnitTraining.reset(); // ... and untrained recruits
    DailyQuests.reset(); // ... and a fresh daily reward
    Profile.name = nameCtl.text.trim();
    Profile.isQueen = queen;
    Profile.difficulty = difficulty;
    applyProfile();
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: (_) => const GameScreen()));
  }

  Widget roleCard(String label, GIcon icon, bool isQueen) {
    final sel = queen == isQueen;
    return GestureDetector(
      onTap: () => setState(() => queen = isQueen),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 120,
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        decoration: BoxDecoration(
          color: sel ? const Color(0xFFFFF8E1) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: sel ? const Color(0xFFFFA000) : Colors.black12,
            width: sel ? 3 : 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(sel ? 60 : 25),
              blurRadius: sel ? 10 : 4,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedUnit(icon, size: 64),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: sel ? const Color(0xFFE65100) : Colors.black87,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF81D4FA), Color(0xFFAED581), Color(0xFF558B2F)],
            stops: [0.0, 0.55, 1.0],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Card(
                  elevation: 8,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const GameIcon(GIcon.townHall, size: 56),
                              const SizedBox(height: 8),
                              const Text(
                                'Welcome, ruler!',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF33691E),
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Create your account to build your village',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.black54),
                              ),
                              if (SaveGame.hasSave) ...[
                                const SizedBox(height: 14),
                                SizedBox(
                                  width: double.infinity,
                                  height: 54,
                                  child: FilledButton(
                                    onPressed: continueGame,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF2E7D32),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(27),
                                      ),
                                    ),
                                    child: Text(
                                      'Continue: ${SaveGame.data!['name']}  -  '
                                      '${SaveGame.savedVillages} villages won',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                const Text(
                                  'Or start a new game (it replaces the saved one):',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.black54,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                              if (SaveGame.best > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    'Best ever: village ${SaveGame.best}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFE65100),
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 8),
                              const Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Choose who you are',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 14,
                                runSpacing: 10,
                                children: [
                                  roleCard('King', GIcon.king, false),
                                  roleCard('Queen', GIcon.queen, true),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Your royal partner always fights at your side. The '
                                'King swings a Titan Warhammer, the Queen a Starlight '
                                'Glaive - and both level up with your Town Hall.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.black54,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          flex: 4,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextField(
                                controller: nameCtl,
                                maxLength: 14,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.done,
                                onChanged: (_) => setState(() {}),
                                // Enter only closes the keyboard: the player must press the button
                                onSubmitted: (_) => FocusManager
                                    .instance
                                    .primaryFocus
                                    ?.unfocus(),
                                decoration: InputDecoration(
                                  counterText: '',
                                  isDense: true,
                                  labelText: 'Your name',
                                  prefixIcon: const Icon(Icons.person_rounded),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: FilledButton(
                                  onPressed: ready ? start : null,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFFFFA000),
                                    foregroundColor: const Color(0xFF3E2723),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(25),
                                    ),
                                  ),
                                  child: Text(
                                    ready
                                        ? 'Start as ${queen ? 'Queen' : 'King'} '
                                              '${nameCtl.text.trim()}'
                                        : 'Type your name to start',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
