import 'package:flutter/material.dart';
import '../models/game_model.dart';

/// The game's real launcher icon, or a controller icon if we don't have it.
class GameIcon extends StatelessWidget {
  final Game game;
  final double size;

  const GameIcon({super.key, required this.game, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final icon = game.icon;
    final image = icon == null
        ? Icon(Icons.videogame_asset, size: size * 0.8, color: Theme.of(context).iconTheme.color)
        : Image.memory(icon, width: size, height: size, gaplessPlayback: true, filterQuality: FilterQuality.medium);
    return SizedBox(
      width: size,
      height: size,
      child: Opacity(opacity: game.installed ? 1 : 0.4, child: Center(child: image)),
    );
  }
}
