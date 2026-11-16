import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/game_model.dart';
import 'api_client.dart';

/// Game library.
///
/// * [phoneApps]: what is installed on this phone (scanned by AppScanner.kt).
/// * [library]: the games the user added, saved on the backend (/api/games),
///   merged with the scan so each entry has its real icon.
class GameService with ChangeNotifier {
  static const _channel = MethodChannel('com.syncd/accessibility');

  List<Game> _phoneApps = [];
  List<Game> _library = [];
  bool scanning = false;
  bool loading = false;
  bool scanned = false;
  String? lastError;
  String? _username;

  List<Game> get phoneApps => _phoneApps;
  List<Game> get library => _library;

  /// Kept for older callers.
  List<Game> get games => _library;

  bool inLibrary(String packageName) => _library.any((g) => g.packageName == packageName);

  /// Called after login.
  void attach(String username) {
    _username = username;
    _library = [];
    refresh();
  }

  void detach() {
    _username = null;
    _library = [];
    notifyListeners();
  }

  Future<void> refresh() async {
    await Future.wait([scanPhone(), loadLibrary()]);
  }

  Future<void> loadLibrary() async {
    if (_username == null) return;
    loading = true;
    notifyListeners();
    try {
      final data = ApiClient.decode(await ApiClient.get('/api/games')) as List<dynamic>;
      _library = data
          .map((g) => Game(packageName: '${g['packageName']}', name: '${g['name']}', installed: false))
          .toList();
      lastError = null;
    } catch (e) {
      lastError = '$e';
      debugPrint('Library load failed: $e');
    }
    loading = false;
    _mergeLibraryWithScan();
    notifyListeners();
  }

  Future<void> scanPhone() async {
    if (scanning) return;
    scanning = true;
    notifyListeners();
    try {
      final raw = await _channel.invokeListMethod<dynamic>('listApps') ?? const [];
      _phoneApps = raw.map((a) {
        final m = Map<String, dynamic>.from(a as Map);
        return Game(
          packageName: '${m['packageName']}',
          name: '${m['name']}',
          icon: m['icon'] is Uint8List ? m['icon'] as Uint8List : null,
          isGame: m['isGame'] == true,
        );
      }).toList();
    } on MissingPluginException {
      _phoneApps = []; // not on Android (tests, desktop)
    } catch (e) {
      debugPrint('App scan failed: $e');
      _phoneApps = [];
    }
    scanning = false;
    scanned = true;
    _mergeLibraryWithScan();
    notifyListeners();
  }

  void _mergeLibraryWithScan() {
    final byPkg = {for (final a in _phoneApps) a.packageName: a};
    _library = _library.map((g) {
      final local = byPkg[g.packageName];
      return local == null
          ? g.copyWith(installed: false)
          : g.copyWith(icon: local.icon, isGame: local.isGame, installed: true);
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// Returns null on success, or an error message.
  Future<String?> add(Game game) async {
    if (inLibrary(game.packageName)) return null;
    _library = [..._library, game.copyWith(installed: true)];
    _mergeLibraryWithScan();
    notifyListeners();
    try {
      ApiClient.decode(await ApiClient.post('/api/games',
          json: {'packageName': game.packageName, 'name': game.name}));
      return null;
    } catch (e) {
      _library = _library.where((g) => g.packageName != game.packageName).toList();
      notifyListeners();
      return 'Could not save: $e';
    }
  }

  Future<String?> remove(String packageName) async {
    final before = _library;
    _library = _library.where((g) => g.packageName != packageName).toList();
    notifyListeners();
    try {
      ApiClient.decode(await ApiClient.delete('/api/games', {'packageName': packageName}));
      return null;
    } catch (e) {
      _library = before;
      notifyListeners();
      return 'Could not remove: $e';
    }
  }

  /// Opens the game on this phone. False if it is not installed.
  static Future<bool> launch(String packageName) async {
    try {
      return await _channel.invokeMethod<bool>('launchApp', {'packageName': packageName}) ?? false;
    } catch (e) {
      debugPrint('Launch failed: $e');
      return false;
    }
  }
}
