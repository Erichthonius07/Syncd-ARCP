import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import '../config/build_info.dart';
import '../services/api_client.dart';
import '../services/api_log.dart';
import '../services/auth_service.dart';
import '../services/game_service.dart';
import '../services/notification_center.dart';
import '../services/socket_service.dart';
import '../widgets/dot_grid_background.dart';
import '../widgets/neo_card.dart';
import '../theme.dart';

/// API CHECK: tells "backend problem" from "app problem".
///
/// * RUN CHECKS calls every backend endpoint the app uses and shows the
///   status code, time and error for each.
/// * The log below lists every real call the app made (HTTP + socket),
///   newest first, so you can see what happened when a screen misbehaved.
class ApiCheckScreen extends StatefulWidget {
  const ApiCheckScreen({super.key});

  @override
  State<ApiCheckScreen> createState() => _ApiCheckScreenState();
}

class _CheckResult {
  final String name;
  final bool ok;
  final String detail;
  final int? ms;
  _CheckResult(this.name, this.ok, this.detail, [this.ms]);
}

class _ApiCheckScreenState extends State<ApiCheckScreen> {
  final List<_CheckResult> _results = [];
  bool _running = false;
  bool _failuresOnly = false;

  Future<void> _run() async {
    setState(() {
      _running = true;
      _results.clear();
    });
    final user = context.read<AuthService>().username;
    final socket = context.read<SocketService>();
    final games = context.read<GameService>();
    final loggedIn = ApiClient.token != null && user != null;

    Future<void> http(String name, String path, [Map<String, dynamic>? query]) async {
      final watch = Stopwatch()..start();
      try {
        final r = await ApiClient.get(path, query);
        final ok = r.statusCode >= 200 && r.statusCode < 300;
        final body = ApiLog.preview(r.body, 120);
        _add(_CheckResult(name, ok, 'HTTP ${r.statusCode}  $body', watch.elapsedMilliseconds));
      } catch (e) {
        _add(_CheckResult(name, false, '$e', watch.elapsedMilliseconds));
      }
    }

    await http('Server + database', '/api/health');
    if (!loggedIn) {
      _add(_CheckResult('Logged in', false, 'Log in to test the rest'));
    } else {
      await http('My profile', '/api/users/me');
      await http('Friends', '/api/friends', {'username': user});
      await http('Friend requests', '/api/friends/requests', {'username': user});
      await http('Online status', '/api/presence', {'usernames': user});
      await http('Squads', '/api/squads');
      await http('Game library', '/api/games');
      await http('Game invites', '/api/invites');
      await http('Activity log', '/api/activity', {'username': user});
      await http('Feedback sent', '/api/feedback');
      _add(_CheckResult(
        'Live socket (chat, invites, games)',
        socket.isConnected,
        socket.isConnected ? 'Connected to ${AppConfig.wsUrl}' : (socket.lastError ?? 'Not connected'),
      ));
    }

    await games.scanPhone();
    _add(_CheckResult(
      'Phone app scan',
      games.phoneApps.isNotEmpty,
      games.phoneApps.isEmpty
          ? 'No apps read (only works on an Android phone)'
          : '${games.phoneApps.length} apps, ${games.phoneApps.where((a) => a.isGame).length} marked as games',
    ));
    final notif = await NotificationCenter.notificationsEnabled();
    _add(_CheckResult('Phone notifications allowed', notif,
        notif ? 'Allowed' : 'Blocked: allow notifications for Sync\'d in Android settings'));

    if (mounted) setState(() => _running = false);
  }

  void _add(_CheckResult r) {
    if (mounted) setState(() => _results.add(r));
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppTheme.c(context);
    final log = context.watch<ApiLog>();
    final socket = context.watch<SocketService>();
    final entries = _failuresOnly ? log.entries.where((e) => !e.ok).toList() : log.entries;

    return Scaffold(
      body: DotGridBackground(
        child: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(20),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    Row(children: [
                      GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: Icon(Icons.arrow_back, size: 32, color: colors.textMain),
                      ),
                      const SizedBox(width: 16),
                      Text("API CHECK", style: Theme.of(context).textTheme.displayLarge),
                    ]),
                    const SizedBox(height: 12),
                    Text("Server: ${AppConfig.httpBase}", style: Theme.of(context).textTheme.bodyMedium),
                    Text(
                      "Socket: ${socket.isConnected ? 'CONNECTED' : 'NOT CONNECTED${socket.lastError == null ? '' : ' (${socket.lastError})'}'}",
                      style: TextStyle(
                          color: socket.isConnected ? AppTheme.matrixGreen : Colors.red, fontWeight: FontWeight.bold),
                    ),
                    Text(buildTag, style: Theme.of(context).textTheme.labelSmall),
                    const SizedBox(height: 16),
                    NeoCard(
                      color: AppTheme.cyberYellow,
                      isButton: true,
                      onTap: _running ? null : _run,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Center(
                          child: Text(_running ? "CHECKING..." : "RUN CHECKS",
                              style: const TextStyle(fontFamily: 'Pixer', fontSize: 20, color: Colors.black)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ..._results.map((r) => _row(
                          ok: r.ok,
                          title: r.name + (r.ms == null ? '' : '  (${r.ms} ms)'),
                          detail: r.detail,
                        )),
                    const SizedBox(height: 20),
                    Row(children: [
                      Expanded(
                        child: Text("CALL LOG (${log.entries.length}, ${log.failures} failed)",
                            style: const TextStyle(fontFamily: 'Pixer', fontSize: 16)),
                      ),
                      FilterChip(
                        label: const Text("Failed only"),
                        selected: _failuresOnly,
                        onSelected: (v) => setState(() => _failuresOnly = v),
                      ),
                      IconButton(onPressed: log.clear, icon: const Icon(Icons.delete_outline), tooltip: 'Clear'),
                    ]),
                    if (entries.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text("Nothing yet. Use the app, then come back here."),
                      ),
                  ]),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    childCount: entries.length,
                    (context, i) {
                      final e = entries[i];
                      final t = e.time;
                      final time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:'
                          '${t.second.toString().padLeft(2, '0')}';
                      final status = e.status == null ? '' : ' ${e.status}';
                      final ms = e.ms == null ? '' : ' ${e.ms}ms';
                      return _row(
                        ok: e.ok,
                        title: '$time ${e.kind} ${e.label}$status$ms',
                        detail: e.detail,
                        dense: true,
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row({required bool ok, required String title, String? detail, bool dense = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: dense ? 6 : 8),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: ok ? AppTheme.matrixGreen : Colors.red, width: 2),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ok ? Icons.check_circle : Icons.error, color: ok ? AppTheme.matrixGreen : Colors.red, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontSize: dense ? 11 : 13, fontWeight: FontWeight.bold)),
              if (detail != null && detail.isNotEmpty)
                SelectableText(detail, style: TextStyle(fontSize: dense ? 10 : 12)),
            ]),
          ),
        ]),
      ),
    );
  }
}
