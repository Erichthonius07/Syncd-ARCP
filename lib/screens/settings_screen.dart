import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import '../config/app_settings.dart';
import '../config/build_info.dart';
import '../services/friend_service.dart';
import '../widgets/dot_grid_background.dart';
import '../widgets/neo_card.dart';
import '../theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _invites = AppSettings.inviteAlerts;
  bool _haptics = AppSettings.haptics;

  @override
  Widget build(BuildContext context) {
    final colors = AppTheme.c(context);

    return Scaffold(
      body: DotGridBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Icon(Icons.arrow_back, size: 32, color: colors.textMain),
                    ),
                    const SizedBox(width: 16),
                    Text("SETTINGS", style: Theme.of(context).textTheme.displayLarge),
                  ],
                ),
                const SizedBox(height: 30),

                _buildToggle("GAME INVITE ALERTS", _invites, (v) {
                  setState(() => _invites = v);
                  AppSettings.setInviteAlerts(v);
                }, colors),
                const SizedBox(height: 16),
                _buildToggle("VIBRATION", _haptics, (v) {
                  setState(() => _haptics = v);
                  AppSettings.setHaptics(v);
                }, colors),

                const SizedBox(height: 40),
                Text("ACCOUNT", style: Theme.of(context).textTheme.displaySmall),
                const SizedBox(height: 16),

                NeoCard(
                  color: colors.surface,
                  onTap: () => _changePassword(context),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text("Change Password", style: Theme.of(context).textTheme.bodyLarge),
                      Icon(Icons.lock_outline, color: colors.accentIcon),
                    ]),
                  ),
                ),
                const SizedBox(height: 16),
                NeoCard(
                  color: colors.surface,
                  onTap: () => _privacy(context),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text("Privacy Policy", style: Theme.of(context).textTheme.bodyLarge),
                      Icon(Icons.privacy_tip_outlined, color: colors.accentIcon),
                    ]),
                  ),
                ),
                const SizedBox(height: 24),
                Text("Server: ${AppConfig.displayServer}", style: Theme.of(context).textTheme.labelSmall),
                Text(buildTag, style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _changePassword(BuildContext context) async {
    final current = TextEditingController();
    final next = TextEditingController();
    final confirm = TextEditingController();
    final service = context.read<FriendService>();
    String? error;
    bool saving = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text("CHANGE PASSWORD", style: TextStyle(fontFamily: 'Pixer')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: current, obscureText: true, decoration: const InputDecoration(labelText: "Current password")),
            TextField(controller: next, obscureText: true, decoration: const InputDecoration(labelText: "New password (6+ characters)")),
            TextField(controller: confirm, obscureText: true, decoration: const InputDecoration(labelText: "Repeat new password")),
            if (error != null)
              Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("CANCEL")),
            TextButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (next.text != confirm.text) {
                        setDialogState(() => error = "New passwords don't match");
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        error = null;
                      });
                      final e = await service.changePassword(current.text, next.text);
                      if (!ctx.mounted) return;
                      if (e != null) {
                        setDialogState(() {
                          saving = false;
                          error = e;
                        });
                        return;
                      }
                      Navigator.pop(ctx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(const SnackBar(content: Text("Password changed")));
                      }
                    },
              child: Text(saving ? "SAVING..." : "SAVE"),
            ),
          ],
        ),
      ),
    );
    current.dispose();
    next.dispose();
    confirm.dispose();
  }

  void _privacy(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("PRIVACY", style: TextStyle(fontFamily: 'Pixer')),
        content: const SingleChildScrollView(
          child: Text(
            "Sync'd stores your username, email, password (hashed), friends, squads, chat messages, "
            "activity log, game library and any feedback you send on the Sync'd server you log in to.\n\n"
            "The list of apps on your phone is read on the device to build your library. Only the games "
            "you add are sent to the server.\n\n"
            "When you host, your screen is streamed directly to the players in your room, and their taps "
            "are replayed on your phone through the Accessibility Service. Nothing is recorded.\n\n"
            "Ask your server admin to delete your account and data.",
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("OK"))],
      ),
    );
  }

  Widget _buildToggle(String title, bool value, Function(bool) onChanged, SyncPalette colors) {
    return NeoCard(
      color: value ? colors.success : colors.surface,
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(title,
                  style: TextStyle(fontWeight: FontWeight.bold, color: colors.textMain, fontFamily: 'Pixer', fontSize: 18)),
            ),
            Icon(value ? Icons.toggle_on : Icons.toggle_off, size: 32, color: colors.accentIcon),
          ],
        ),
      ),
    );
  }
}
