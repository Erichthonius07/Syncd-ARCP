import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/game_model.dart';
import '../services/game_service.dart';
import '../widgets/dot_grid_background.dart';
import '../widgets/game_icon.dart';
import '../widgets/neo_card.dart';
import '../theme.dart';
import 'host_screen.dart';
import 'my_games_screen.dart';

/// PICK GAME (host flow): games from your library that are installed here.
/// The chosen game opens automatically once the stream starts.
class GameSelectionScreen extends StatefulWidget {
  /// Friends to invite as soon as the room is open (e.g. "play with squad").
  final List<String>? invite;

  const GameSelectionScreen({super.key, this.invite});

  @override
  State<GameSelectionScreen> createState() => _GameSelectionScreenState();
}

class _GameSelectionScreenState extends State<GameSelectionScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final s = context.read<GameService>();
      if (!s.scanned) s.scanPhone();
      if (s.library.isEmpty) s.loadLibrary();
    });
  }

  void _host(Game? game) {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
          builder: (_) => HostScreen(
              initialPlayers: widget.invite, gamePackage: game?.packageName, gameName: game?.name)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<GameService>();
    final games = service.library.where((g) => g.installed).toList();
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: DotGridBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text("PICK GAME", style: textTheme.displayLarge),
                  GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Icon(Icons.close, size: 32, color: Theme.of(context).iconTheme.color)),
                ]),
                const SizedBox(height: 20),
                Expanded(
                  child: (service.scanning || service.loading) && games.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : games.isEmpty
                          ? Center(
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                Text("No games in your library on this phone yet.",
                                    textAlign: TextAlign.center, style: textTheme.bodyLarge),
                                const SizedBox(height: 20),
                                NeoCard(
                                  color: AppTheme.cyberYellow,
                                  isButton: true,
                                  onTap: () => Navigator.push(
                                      context, MaterialPageRoute(builder: (_) => const MyGamesScreen())),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                    child: Text("ADD GAMES",
                                        style: TextStyle(fontFamily: 'Pixer', fontSize: 18, color: Colors.black)),
                                  ),
                                ),
                              ]),
                            )
                          : GridView.builder(
                              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2, mainAxisSpacing: 16, crossAxisSpacing: 16, childAspectRatio: 0.9),
                              itemCount: games.length,
                              itemBuilder: (context, index) {
                                final game = games[index];
                                return NeoCard(
                                  color: Theme.of(context).cardColor,
                                  isButton: true,
                                  onTap: () => _host(game),
                                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                    Container(
                                      height: 80,
                                      width: double.infinity,
                                      decoration: BoxDecoration(
                                          color: index % 2 == 0 ? AppTheme.electricBlue : AppTheme.cyberYellow,
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(width: 2, color: Colors.black)),
                                      child: Center(child: GameIcon(game: game, size: 56)),
                                    ),
                                    const SizedBox(height: 12),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6),
                                      child: Text(game.name,
                                          style: textTheme.bodyLarge,
                                          textAlign: TextAlign.center,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis),
                                    ),
                                  ]),
                                );
                              },
                            ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: TextButton(
                    onPressed: () => _host(null),
                    child: const Text("Host without picking a game"),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
