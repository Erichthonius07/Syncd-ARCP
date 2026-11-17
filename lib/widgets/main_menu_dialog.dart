import '../services/socket_service.dart';
import '../config/app_config.dart';
import '../screens/api_check_screen.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/friend_service.dart';
import '../services/session.dart';
import '../theme.dart';
import 'neo_card.dart';
import '../screens/settings_screen.dart';
import '../screens/feedback_screen.dart';
import '../screens/report_bug_screen.dart';

class MainMenuDialog extends StatelessWidget {
  const MainMenuDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final friendService = Provider.of<FriendService>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor, // Dynamic Background
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(width: 3, color: isDark ? Colors.white : Colors.black)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40, height: 6,
            decoration: BoxDecoration(color: isDark ? Colors.white : Colors.black, borderRadius: BorderRadius.circular(3)),
          ),
          const SizedBox(height: 30),

          // Profile Header
          Row(
            children: [
              GestureDetector(
                onTap: () => _showEditProfileDialog(context, friendService),
                child: Stack(
                  children: [
                    Container(
                      width: 60, height: 60,
                      decoration: BoxDecoration(
                        color: AppTheme.electricBlue,
                        shape: BoxShape.circle,
                        border: Border.all(width: 3, color: isDark ? Colors.white : Colors.black),
                      ),
                      child: Center(
                          child: Text(
                              friendService.currentUserAvatar,
                              style: const TextStyle(fontFamily: 'Pixer', fontSize: 24, color: Colors.black)
                          )
                      ),
                    ),
                    Positioned(
                      right: 0, bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(width: 2),
                        ),
                        child: const Icon(Icons.edit, size: 10, color: Colors.black),
                      ),
                    )
                  ],
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            friendService.currentUserName,
                            style: Theme.of(context).textTheme.displayMedium!.copyWith(fontSize: 20),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () => _showEditProfileDialog(context, friendService),
                          child: const Icon(Icons.edit, size: 18, color: Colors.grey),
                        ),
                      ],
                    ),
                    Text(
                      Provider.of<SocketService>(context).isConnected
                          ? "Online · ${AppConfig.serverHost}"
                          : "Offline · ${AppConfig.serverHost}",
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 30),

          _buildMenuOption(context, "SETTINGS", Icons.settings, AppTheme.electricBlue, () {
            Navigator.pop(context);
            Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
          }),
          _buildMenuOption(context, "FEEDBACK", Icons.comment, AppTheme.cyberYellow, () {
            Navigator.pop(context);
            Navigator.push(context, MaterialPageRoute(builder: (_) => const FeedbackScreen()));
          }),
          _buildMenuOption(context, "REPORT BUG", Icons.bug_report, Theme.of(context).cardColor, () {
            Navigator.pop(context);
            Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportBugScreen()));
          }),
          _buildMenuOption(context, "API CHECK", Icons.network_check, AppTheme.matrixGreen, () {
            Navigator.pop(context);
            Navigator.push(context, MaterialPageRoute(builder: (_) => const ApiCheckScreen()));
          }),
          _buildMenuOption(context, "LOGOUT", Icons.exit_to_app, AppTheme.hotPink, () async {
            final navigator = Navigator.of(context);
            await endSession(context); // closes the socket, clears the token
            navigator.pop();
            navigator.pushNamedAndRemoveUntil('/login', (route) => false);
          }),

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildMenuOption(BuildContext context, String text, IconData icon, Color color, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: NeoCard(
        onTap: onTap,
        color: color,
        isButton: true,
        child: Row(
          children: [
            Icon(icon, color: Colors.black), // Icons on buttons always black for contrast on Pop colors
            const SizedBox(width: 16),
            Text(text, style: const TextStyle(fontFamily: 'Pixer', fontSize: 18, color: Colors.black)),
          ],
        ),
      ),
    );
  }

  void _showEditProfileDialog(BuildContext context, FriendService service) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          child: Consumer<FriendService>(
            builder: (ctx, service, _) => NeoCard(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text("EDIT PROFILE", style: Theme.of(context).textTheme.displayMedium!.copyWith(fontSize: 24)),
                    const SizedBox(height: 12),
                    // The username is your login, so it can't be changed here.
                    Text(service.currentUserName, style: Theme.of(context).textTheme.bodyLarge),
                    const SizedBox(height: 20),
                    Align(alignment: Alignment.centerLeft, child: Text("CHOOSE ICON", style: Theme.of(context).textTheme.labelSmall)),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 160,
                      child: GridView.builder(
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 5, mainAxisSpacing: 8, crossAxisSpacing: 8),
                        itemCount: service.availableAvatars.length,
                        itemBuilder: (_, index) {
                          final avatar = service.availableAvatars[index];
                          final isSelected = service.currentUserAvatar == avatar;
                          return GestureDetector(
                            onTap: () async {
                              final error = await service.updateAvatar(avatar);
                              if (error != null && ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                    SnackBar(backgroundColor: Colors.red, content: Text(error)));
                              }
                            },
                            child: Container(
                              decoration: BoxDecoration(
                                color: isSelected ? AppTheme.cyberYellow : Theme.of(context).cardColor,
                                border: Border.all(width: 2, color: isDark ? Colors.white : Colors.black),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Center(child: Text(avatar, style: const TextStyle(fontSize: 20))),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                    NeoCard(
                      color: AppTheme.matrixGreen,
                      isButton: true,
                      onTap: () => Navigator.pop(ctx),
                      child: const Center(
                          child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text("DONE", style: TextStyle(fontFamily: 'Pixer', fontSize: 18, color: Colors.black)),
                      )),
                    )
                  ],
                ),
              ),
            ),
          ),
        )
    );
  }
}