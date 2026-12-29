import 'package:flutter/material.dart';

import 'smoke_test.dart';

/// Runs [SmokeTest] and lists its results.
class SmokeTestScreen extends StatefulWidget {
  const SmokeTestScreen({super.key});

  @override
  State<SmokeTestScreen> createState() => _SmokeTestScreenState();
}

class _SmokeTestScreenState extends State<SmokeTestScreen> {
  // Outlives the screen: a run continues if the tester leaves and comes back.
  static final _test = SmokeTest();
  bool _backgroundTests = true;

  @override
  void initState() {
    super.initState();
    if (smokeTestUnattended) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _run());
    }
  }

  void _run() => _test.run(context, backgroundTests: _backgroundTests);

  Widget _icon(SmokeStatus status) => switch (status) {
        SmokeStatus.passed => const Icon(Icons.check_circle, color: Colors.green),
        SmokeStatus.failed => const Icon(Icons.cancel, color: Colors.red),
        SmokeStatus.skipped => const Icon(Icons.remove_circle, color: Colors.grey),
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Smoke Test')),
      body: ListenableBuilder(
        listenable: _test,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Use a test user. This sends real events, overwrites the current profile, '
                'and ends by resetting all Upshot data on this device.'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Background/foreground tests'),
              subtitle: const Text('You leave the app three times, about 2 minutes in total'),
              value: _backgroundTests,
              onChanged: _test.running ? null : (v) => setState(() => _backgroundTests = v),
            ),
            FilledButton(
              onPressed: _test.running ? null : _run,
              child: Text(_test.running ? 'Running…' : 'Run'),
            ),
            if (_test.instruction case final instruction?)
              Card(
                color: Theme.of(context).colorScheme.tertiaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(instruction, style: Theme.of(context).textTheme.titleMedium),
                ),
              ),
            if (_test.results.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(_test.summary, style: Theme.of(context).textTheme.titleMedium),
              ),
            for (final result in _test.results.reversed)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: _icon(result.status),
                title: Text(result.name),
                subtitle: Text('${result.group}: ${result.detail}'),
              ),
          ],
        ),
      ),
    );
  }
}
