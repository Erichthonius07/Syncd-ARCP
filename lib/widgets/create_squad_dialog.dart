import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/friend_service.dart';
import '../theme.dart';
import 'neo_card.dart';

/// Name a squad and pick up to 3 friends. Saved on the server.
class CreateSquadDialog extends StatefulWidget {
  const CreateSquadDialog({super.key});

  @override
  State<CreateSquadDialog> createState() => _CreateSquadDialogState();
}

class _CreateSquadDialogState extends State<CreateSquadDialog> {
  final TextEditingController _nameController = TextEditingController();
  final Set<String> _picked = {};
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _create(FriendService service) async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = "Give your squad a name");
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await service.createSquad(name, _picked.toList());
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error;
      });
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<FriendService>();
    final friends = service.friends;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: SingleChildScrollView(
       child: NeoCard(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text("NEW SQUAD", style: Theme.of(context).textTheme.displayMedium),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: Theme.of(context).cardColor,
                  border: Border.all(width: 2, color: Theme.of(context).dividerColor),
                ),
                child: TextField(
                  controller: _nameController,
                  maxLength: 40,
                  style: Theme.of(context).textTheme.bodyLarge,
                  decoration: const InputDecoration(
                    hintText: "Squad Name (e.g. The Boys)",
                    border: InputBorder.none,
                    counterText: "",
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(Icons.info_outline, size: 16),
                  const SizedBox(width: 8),
                  Text("You + up to 3 friends (${_picked.length}/3)", style: Theme.of(context).textTheme.labelSmall),
                ],
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: friends.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text("Add friends first, then build a squad with them."),
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: friends.map((f) {
                          final selected = _picked.contains(f.name);
                          final full = _picked.length >= 3 && !selected;
                          return CheckboxListTile(
                            dense: true,
                            value: selected,
                            onChanged: full
                                ? null
                                : (v) => setState(() => v == true ? _picked.add(f.name) : _picked.remove(f.name)),
                            secondary: Text(f.avatar, style: const TextStyle(fontSize: 20)),
                            title: Text(f.name),
                          );
                        }).toList(),
                      ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: const TextStyle(color: Colors.red)),
                ),
              const SizedBox(height: 20),
              NeoCard(
                isButton: true,
                color: AppTheme.matrixGreen,
                onTap: _saving ? null : () => _create(service),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(_saving ? "SAVING..." : "ASSEMBLE",
                        style: const TextStyle(fontFamily: 'Pixer', fontSize: 18, color: Colors.black)),
                  ),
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
