import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/friend_service.dart';
import '../widgets/dot_grid_background.dart';
import '../widgets/neo_card.dart';
import '../theme.dart';
import 'game_selection_screen.dart';

class SquadDetailScreen extends StatelessWidget {
  final Squad initialSquad;

  const SquadDetailScreen({super.key, required Squad squad}) : initialSquad = squad;

  static void _report(BuildContext context, String? error, String ok) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: error == null ? null : Colors.red,
      content: Text(error ?? ok),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final friendService = Provider.of<FriendService>(context);
    // Always show the server's latest copy (after add / kick).
    final squad = friendService.squadById(initialSquad.id) ?? initialSquad;
    final isCreator = squad.creatorName == friendService.currentUserName;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // We need context to pop the dialog
    void confirmLeave() {
      showDialog(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          child: NeoCard(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Warning Icon
                const Icon(Icons.warning_amber_rounded, size: 48, color: AppTheme.cyberYellow),
                const SizedBox(height: 16),

                Text(
                    isCreator ? "DISBAND SQUAD?" : "LEAVE SQUAD?",
                    style: Theme.of(context).textTheme.displaySmall!.copyWith(color: Colors.red)
                ),
                const SizedBox(height: 8),

                Text(
                  isCreator
                      ? "This will remove all members and delete the group."
                      : "You will need an invite to join back.",
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),

                const SizedBox(height: 24),

                Row(
                  children: [
                    // Cancel
                    Expanded(
                      child: NeoCard(
                        color: Theme.of(context).cardColor,
                        onTap: () => Navigator.pop(ctx),
                        child: Center(child: Text("CANCEL", style: Theme.of(context).textTheme.bodyLarge)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Confirm
                    Expanded(
                      child: NeoCard(
                        color: AppTheme.hotPink,
                        isButton: true,
                        onTap: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          final navigator = Navigator.of(context);
                          Navigator.pop(ctx);
                          final error = isCreator
                              ? await friendService.disbandSquad(squad.id)
                              : await friendService.leaveSquad(squad.id);
                          messenger.showSnackBar(SnackBar(
                            backgroundColor: error == null ? null : Colors.red,
                            content: Text(error ?? (isCreator ? "Squad disbanded." : "You left the squad.")),
                          ));
                          if (error == null) navigator.pop();
                        },
                        child: const Center(
                            child: Text("CONFIRM", style: TextStyle(fontFamily: 'Pixer', fontSize: 18, color: Colors.white))
                        ),
                      ),
                    ),
                  ],
                )
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: DotGridBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("MANAGE", style: Theme.of(context).textTheme.labelSmall),
                        Text(squad.name.toUpperCase(), style: Theme.of(context).textTheme.displayMedium),
                      ],
                    ),
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: const Icon(Icons.close, size: 32),
                    ),
                  ],
                ),
                const SizedBox(height: 30),

                // Play: pick a game, host it, invite everyone in the squad
                NeoCard(
                  color: AppTheme.cyberYellow,
                  isButton: true,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => GameSelectionScreen(
                        invite: squad.memberNames.where((m) => m != friendService.currentUserName).toList(),
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.play_arrow, color: Colors.black),
                      const SizedBox(width: 12),
                      Text("PLAY WITH SQUAD", style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: Colors.black)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Add Member Button (creator only, hidden if full)
                if (isCreator && squad.memberNames.length < 4)
                  NeoCard(
                    color: AppTheme.matrixGreen,
                    isButton: true,
                    onTap: () => _showAddMemberDialog(context, friendService, squad),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.person_add_alt_1, color: Colors.black),
                        const SizedBox(width: 12),
                        Text("RECRUIT MEMBER", style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: Colors.black)),
                      ],
                    ),
                  ),

                const SizedBox(height: 20),
                Text("ROSTER (${squad.memberNames.length}/4)", style: TextStyle(fontFamily: 'Pixer', fontSize: 18, color: Theme.of(context).textTheme.bodyLarge!.color)),
                const SizedBox(height: 10),

                // Roster List
                Expanded(
                  child: ListView.builder(
                    itemCount: squad.memberNames.length,
                    itemBuilder: (context, index) {
                      final member = squad.memberNames[index];
                      final isMe = member == friendService.currentUserName;
                      final isMemberCreator = member == squad.creatorName;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12.0),
                        child: NeoCard(
                          child: Row(
                            children: [
                              Container(
                                width: 40, height: 40,
                                decoration: BoxDecoration(
                                  color: isMemberCreator ? AppTheme.cyberYellow : AppTheme.electricBlue,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(width: 2, color: isDark ? Colors.white : Colors.black),
                                ),
                                child: Center(child: Text(member[0], style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black, fontSize: 20))),
                              ),
                              const SizedBox(width: 16),
                              Expanded(child: Text(member, style: Theme.of(context).textTheme.bodyLarge)),

                              // Kick Button
                              if (isCreator && !isMe)
                                GestureDetector(
                                  onTap: () async {
                                    final error = await friendService.removeMember(squad.id, member);
                                    if (context.mounted) _report(context, error, "Kicked $member");
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: AppTheme.hotPink,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(width: 2, color: isDark ? Colors.white : Colors.black),
                                    ),
                                    child: const Icon(Icons.gavel, size: 18, color: Colors.white),
                                  ),
                                )
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),

                // Leave Button (Triggers Dialog)
                Center(
                  child: TextButton(
                    onPressed: confirmLeave, // Call the dialog function
                    child: Text(
                        isCreator ? "DISBAND SQUAD" : "LEAVE SQUAD",
                        style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 16)
                    ),
                  ),
                )
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showAddMemberDialog(BuildContext context, FriendService service, Squad squad) {
    final candidates = service.friends.where((f) => !squad.memberNames.contains(f.name)).toList();
    showDialog(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text("ADD FRIEND", style: TextStyle(fontFamily: 'Pixer')),
        children: [
          if (candidates.isEmpty)
            const Padding(padding: EdgeInsets.all(16), child: Text("All your friends are already in this squad.")),
          ...candidates.map((f) => SimpleDialogOption(
                child: Text("${f.avatar}  ${f.name}"),
                onPressed: () async {
                  Navigator.pop(dialogContext);
                  final error = await service.addMemberToSquad(squad.id, f.name);
                  if (context.mounted) _report(context, error, "Added ${f.name}");
                },
              )),
        ],
      ),
    );
  }
}