import 'package:flutter/material.dart';
import '../services/feedback_service.dart';
import '../widgets/dot_grid_background.dart';
import '../widgets/neo_card.dart';
import '../theme.dart';

class ReportBugScreen extends StatefulWidget {
  const ReportBugScreen({super.key});

  @override
  State<ReportBugScreen> createState() => _ReportBugScreenState();
}

class _ReportBugScreenState extends State<ReportBugScreen> {
  final _subject = TextEditingController();
  final _details = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _subject.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_subject.text.trim().isEmpty && _details.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Describe the bug first")));
      return;
    }
    setState(() => _sending = true);
    final error = await FeedbackService.send(
        kind: 'BUG', subject: _subject.text.trim(), message: _details.text.trim());
    if (!mounted) return;
    setState(() => _sending = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: error == null ? null : Colors.red,
      content: Text(error ?? "Report sent! Thanks for helping."),
    ));
    if (error == null) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DotGridBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text("BUG REPORT", style: TextStyle(fontFamily: 'Pixer', fontSize: 32)),
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: const Icon(Icons.close, size: 32),
                    ),
                  ],
                ),
                const SizedBox(height: 30),
                const Text("SUBJECT", style: TextStyle(fontFamily: 'Pixer', fontSize: 18)),
                const SizedBox(height: 8),
                NeoCard(
                  color: Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: TextField(
                      controller: _subject,
                      maxLength: 200,
                      style: const TextStyle(color: Colors.black),
                      decoration: const InputDecoration(
                        hintText: "e.g. Game crashed on load",
                        border: InputBorder.none,
                        counterText: "",
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Text("DETAILS", style: TextStyle(fontFamily: 'Pixer', fontSize: 18)),
                const SizedBox(height: 8),
                Expanded(
                  child: NeoCard(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: TextField(
                        controller: _details,
                        maxLines: null,
                        maxLength: 4000,
                        style: const TextStyle(color: Colors.black),
                        decoration: const InputDecoration(
                          hintText: "Describe what happened...",
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                NeoCard(
                  color: AppTheme.hotPink,
                  isButton: true,
                  onTap: _sending ? null : _submit,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(_sending ? "SENDING..." : "SEND REPORT",
                          style: const TextStyle(fontFamily: 'Pixer', fontSize: 24, color: Colors.white)),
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
