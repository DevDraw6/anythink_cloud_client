import 'package:flutter/material.dart';

import 'break_it.dart';
import 'demo_server.dart';

/// Lets a reviewer act out payment failures and watch what happens.
class BreakItScreen extends StatelessWidget {
  const BreakItScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Try to break it')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text(
            'Each test runs the app’s real payment code against a demo server '
            'that fails at the worst moment.',
          ),
        ),
        for (final scenario in scenarios) _ScenarioCard(scenario),
      ],
    ),
  );
}

class _ScenarioCard extends StatefulWidget {
  const _ScenarioCard(this.scenario);

  final Scenario scenario;

  @override
  State<_ScenarioCard> createState() => _ScenarioCardState();
}

class _ScenarioCardState extends State<_ScenarioCard> {
  final _steps = <String>[];
  bool _running = false;
  bool? _passed;

  Future<void> _run() async {
    setState(() {
      _running = true;
      _passed = null;
      _steps.clear();
    });
    var passed = false;
    try {
      passed = await widget.scenario.run(
        DemoServer(latency: const Duration(milliseconds: 200)),
        (step) {
          if (mounted) setState(() => _steps.add(step));
        },
      );
    } on Exception catch (e) {
      _steps.add('Unexpected error: $e');
    }
    if (!mounted) return;
    setState(() {
      _running = false;
      _passed = passed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.scenario.title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(widget.scenario.question),
            for (final (i, step) in _steps.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('${i + 1}. $step'),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                FilledButton(
                  onPressed: _running ? null : _run,
                  child: Text(_passed == null ? 'Run' : 'Run again'),
                ),
                const SizedBox(width: 16),
                if (_running)
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                if (_passed case final passed?)
                  Expanded(
                    child: Text(
                      passed ? '✓ The player is safe' : '✗ Something broke',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: passed
                            ? theme.colorScheme.primary
                            : theme.colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
