import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/friend_service.dart';
import '../theme.dart';
import 'neo_card.dart';

class AddFriendDialog extends StatefulWidget {
  const AddFriendDialog({super.key});

  @override
  State<AddFriendDialog> createState() => _AddFriendDialogState();
}

class _AddFriendDialogState extends State<AddFriendDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      child: SingleChildScrollView(
       child: NeoCard(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text("ADD FRIEND", style: Theme.of(context).textTheme.displayMedium!.copyWith(fontSize: 24)),
            const SizedBox(height: 20),

            NeoCard(
              color: Theme.of(context).cardColor,
              child: TextField(
                controller: _controller,
                style: Theme.of(context).textTheme.bodyLarge,
                decoration: const InputDecoration(
                  hintText: "Enter username...",
                  border: InputBorder.none,
                ),
              ),
            ),

            const SizedBox(height: 20),

            NeoCard(
              isButton: true,
              color: AppTheme.electricBlue,
              onTap: () async {
                final name = _controller.text.trim();
                if (name.isEmpty) return;
                final messenger = ScaffoldMessenger.of(context);
                final navigator = Navigator.of(context);
                final error = await Provider.of<FriendService>(context, listen: false).sendFriendRequest(name);
                navigator.pop();
                messenger.showSnackBar(SnackBar(
                  backgroundColor: error == null ? null : Colors.red,
                  content: Text(error ?? "Request sent to $name"),
                ));
              },
              child: const Center(
                child: Text("SEND REQUEST", style: TextStyle(fontFamily: 'Pixer', fontSize: 18, color: Colors.black)),
              ),
            )
          ],
        ),
      ),
      ),
    );
  }
}