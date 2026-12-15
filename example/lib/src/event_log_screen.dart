import 'package:flutter/material.dart';

import 'ui.dart';
import 'upshot_setup.dart';

/// Every UpshotEvents event received since launch, newest first.
class EventLogScreen extends StatelessWidget {
  const EventLogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final log = UpshotEventLog.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Event Log'),
        actions: [IconButton(onPressed: log.clear, icon: const Icon(Icons.delete_outline))],
      ),
      body: ListenableBuilder(
        listenable: log,
        builder: (context, _) => log.entries.isEmpty
            ? const Center(child: Text('No events yet'))
            : ListView.separated(
                itemCount: log.entries.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final e = log.entries[index];
                  final time = TimeOfDay.fromDateTime(e.at).format(context);
                  return ListTile(
                    dense: true,
                    title: Text(e.name),
                    subtitle: Text('$time  ${prettyJson(e.body)}',
                        maxLines: 3, overflow: TextOverflow.ellipsis),
                    onTap: () => showResult(e.name, e.body),
                  );
                },
              ),
      ),
    );
  }
}
