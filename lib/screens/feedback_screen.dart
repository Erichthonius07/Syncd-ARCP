import 'package:flutter/material.dart';
import '../services/feedback_service.dart';
import '../widgets/dot_grid_background.dart';
import '../widgets/neo_card.dart';
import '../theme.dart';

class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({super.key});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  int _rating = 0;
  bool _sending = false;
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_rating == 0 && _text.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Tap the stars or write something first")));
      return;
    }
    setState(() => _sending = true);
    final error = await FeedbackService.send(
        kind: 'FEEDBACK', rating: _rating == 0 ? null : _rating, message: _text.text.trim());
    if (!mounted) return;
    setState(() => _sending = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: error == null ? null : Colors.red,
      content: Text(error ?? "Feedback received. Thank you!"),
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
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: const Icon(Icons.arrow_back, size: 32),
                    ),
                    const SizedBox(width: 16),
                    const Text("FEEDBACK", style: TextStyle(fontFamily: 'Pixer', fontSize: 32)),
                  ],
                ),
                const SizedBox(height: 40),
                Center(
                  child: NeoCard(
                    color: AppTheme.cyberYellow,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: List.generate(5, (i) {
                        final star = i + 1;
                        return IconButton(
                          iconSize: 40,
                          onPressed: () => setState(() => _rating = star),
                          icon: Icon(star <= _rating ? Icons.star : Icons.star_border, color: Colors.black),
                        );
                      }),
                    ),
                  ),
                ),
                const SizedBox(height: 30),
                const Text("YOUR THOUGHTS?", style: TextStyle(fontFamily: 'Pixer', fontSize: 18)),
                const SizedBox(height: 8),
                Expanded(
                  child: NeoCard(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: TextField(
                        controller: _text,
                        maxLines: null,
                        maxLength: 4000,
                        style: const TextStyle(color: Colors.black),
                        decoration: const InputDecoration(
                          hintText: "We love hearing from you...",
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                NeoCard(
                  color: AppTheme.electricBlue,
                  isButton: true,
                  onTap: _sending ? null : _submit,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(_sending ? "SENDING..." : "SUBMIT",
                          style: const TextStyle(fontFamily: 'Pixer', fontSize: 24)),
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
