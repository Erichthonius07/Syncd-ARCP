import 'dart:typed_data';

/// An Android app that can be played over Sync'd.
class Game {
  final String packageName;
  final String name;

  /// PNG of the launcher icon (from the phone scan); null if unknown.
  final Uint8List? icon;

  /// Android marks this app as a game.
  final bool isGame;

  /// Installed on THIS phone (library entries can come from another phone).
  final bool installed;

  const Game({
    required this.packageName,
    required this.name,
    this.icon,
    this.isGame = false,
    this.installed = true,
  });

  Game copyWith({String? name, Uint8List? icon, bool? isGame, bool? installed}) => Game(
        packageName: packageName,
        name: name ?? this.name,
        icon: icon ?? this.icon,
        isGame: isGame ?? this.isGame,
        installed: installed ?? this.installed,
      );
}
