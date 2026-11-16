import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/game_model.dart';
import '../services/game_service.dart';
import '../widgets/dot_grid_background.dart';
import '../widgets/game_icon.dart';
import '../widgets/neo_card.dart';
import '../theme.dart';

/// LIBRARY: the games you added (saved on the server) + the apps installed on
/// this phone, scanned live. Tap + to add a phone app to your library.
class MyGamesScreen extends StatefulWidget {
  const MyGamesScreen({super.key});

  @override
  State<MyGamesScreen> createState() => _MyGamesScreenState();
}

class _MyGamesScreenState extends State<MyGamesScreen> {
  bool _showAllApps = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final s = context.read<GameService>();
      if (!s.scanned) s.scanPhone();
      s.loadLibrary();
    });
  }

  Future<void> _toggle(GameService service, Game game) async {
    final adding = !service.inLibrary(game.packageName);
    final error = adding ? await service.add(game) : await service.remove(game.packageName);
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: error == null ? null : Colors.red,
      content: Text(error ?? (adding ? 'Added ${game.name}' : 'Removed ${game.name}')),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppTheme.c(context);
    final service = context.watch<GameService>();

    final detectedGames = service.phoneApps.where((a) => a.isGame).toList();
    // If Android doesn't flag any app as a game, show everything.
    final showAll = _showAllApps || (service.scanned && detectedGames.isEmpty);
    final q = _query.trim().toLowerCase();
    final phoneList = (showAll ? service.phoneApps : detectedGames)
        .where((a) => !service.inLibrary(a.packageName))
        .where((a) => q.isEmpty || a.name.toLowerCase().contains(q) || a.packageName.contains(q))
        .toList();

    return Scaffold(
      body: DotGridBackground(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: service.refresh,
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text("LIBRARY", style: TextStyle(fontFamily: 'Pixer', fontSize: 32)),
                        Row(children: [
                          IconButton(
                            tooltip: 'Scan again',
                            onPressed: service.scanning ? null : service.refresh,
                            icon: const Icon(Icons.refresh, size: 28),
                          ),
                          GestureDetector(
                            onTap: () => Navigator.pop(context),
                            child: const Icon(Icons.close, size: 32),
                          ),
                        ]),
                      ],
                    ),
                  ),
                ),

                _header("MY GAMES (${service.library.length})"),
                if (service.loading && service.library.isEmpty)
                  _message("Loading your library...")
                else if (service.library.isEmpty)
                  _message(service.lastError != null
                      ? "Couldn't reach the server: ${service.lastError}"
                      : "No games yet. Add one from your phone below.")
                else
                  _grid(service.library, service, colors, inLibrary: true),

                _header(showAll ? "ON THIS PHONE: ALL APPS" : "ON THIS PHONE: GAMES"),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  sliver: SliverToBoxAdapter(
                    child: Column(children: [
                      NeoCard(
                        color: colors.surface,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: TextField(
                            onChanged: (v) => setState(() => _query = v),
                            decoration: const InputDecoration(
                              hintText: "Search apps",
                              border: InputBorder.none,
                              icon: Icon(Icons.search),
                            ),
                          ),
                        ),
                      ),
                      if (detectedGames.isNotEmpty)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text("Show all apps"),
                          subtitle: const Text("Some games aren't marked as games by Android"),
                          value: _showAllApps,
                          onChanged: (v) => setState(() => _showAllApps = v),
                        ),
                      const SizedBox(height: 12),
                    ]),
                  ),
                ),
                if (service.scanning)
                  _message("Scanning your phone...")
                else if (service.scanned && service.phoneApps.isEmpty)
                  _message("Couldn't read the apps on this device. Game scanning works on Android only.")
                else if (phoneList.isEmpty)
                  _message(q.isEmpty ? "Everything here is already in your library." : "No apps match \"$_query\".")
                else
                  _grid(phoneList, service, colors, inLibrary: false),
                const SliverToBoxAdapter(child: SizedBox(height: 40)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(String text) => SliverPadding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
        sliver: SliverToBoxAdapter(
          child: Text(text, style: const TextStyle(fontFamily: 'Pixer', fontSize: 20)),
        ),
      );

  Widget _message(String text) => SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        sliver: SliverToBoxAdapter(
          child: NeoCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(text, textAlign: TextAlign.center),
            ),
          ),
        ),
      );

  Widget _grid(List<Game> games, GameService service, SyncPalette colors, {required bool inLibrary}) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.72,
        ),
        delegate: SliverChildBuilderDelegate(
          childCount: games.length,
          (context, index) {
            final game = games[index];
            return NeoCard(
              onTap: inLibrary && game.installed ? () => GameService.launch(game.packageName) : null,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(height: 6),
                  GameIcon(game: game, size: 36),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3.0),
                    child: Text(
                      game.name,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: colors.textMain),
                    ),
                  ),
                  if (inLibrary && !game.installed)
                    const Text("not on this phone", style: TextStyle(fontSize: 8, color: Colors.grey)),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => _toggle(service, game),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: inLibrary ? AppTheme.hotPink : AppTheme.matrixGreen,
                        shape: BoxShape.circle,
                        border: Border.all(width: 1.5),
                      ),
                      child: Icon(inLibrary ? Icons.remove : Icons.add, size: 14, color: Colors.white),
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
