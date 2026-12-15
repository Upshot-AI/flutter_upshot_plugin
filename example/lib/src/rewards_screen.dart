import 'package:flutter/material.dart';
import 'package:flutter_upshot_plugin/flutter_upshot_plugin.dart';

import 'ui.dart';

/// Reward programs (fetchRewards) with history, rules and redeem per program.
class RewardsScreen extends StatefulWidget {
  const RewardsScreen({super.key});

  @override
  State<RewardsScreen> createState() => _RewardsScreenState();
}

class _RewardsScreenState extends State<RewardsScreen> {
  List<Map<String, dynamic>>? _programs;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _programs = null;
      _error = null;
    });
    final response = await FlutterUpshotPlugin.fetchRewards();
    if (!mounted) return;
    final data = response?['data'];
    setState(() {
      _programs = data is List ? data.whereType<Map<String, dynamic>>().toList() : [];
      if (response == null) _error = 'Something went wrong';
    });
    debugPrint('fetchRewards response: ${prettyJson(response)}');
  }

  Future<void> _redeem(String programId) async {
    final input = await prompt(context, 'Redeem', ['Transaction value', 'Redeem amount', 'Tag'],
        numeric: {0, 1});
    if (input == null) return;
    final response = await FlutterUpshotPlugin.redeemRewards(
      programId,
      int.tryParse(input.values[1]) ?? 0,
      int.tryParse(input.values[0]) ?? 0,
      input.values[2].isEmpty ? 'Tag' : input.values[2],
    );
    showResult('Redeem Status', response, error: response == null ? 'failed' : null);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final programs = _programs;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rewards'),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: programs == null
          ? const Center(child: CircularProgressIndicator())
          : programs.isEmpty
              ? Center(child: Text(_error ?? 'No Records Found'))
              : ListView.builder(
                  itemCount: programs.length,
                  itemBuilder: (context, index) {
                    final program = programs[index];
                    final id = '${program['programId'] ?? program['program_id'] ?? ''}';
                    final name = '${program['display_name'] ?? program['program_name'] ?? id}';
                    return Card(
                      margin: const EdgeInsets.all(8),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: Theme.of(context).textTheme.titleMedium),
                            if (program['program_description'] != null)
                              Text('${program['program_description']}'),
                            const SizedBox(height: 6),
                            Text('Balance ${program['balance']} · earned ${program['rewards_earned']}'
                                ' · redeemed ${program['rewards_redeemed']}'
                                ' · expired ${program['rewards_expired']}'),
                            Wrap(spacing: 8, children: [
                              TextButton(
                                onPressed: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                        builder: (_) => RewardHistoryScreen(programId: id, programName: name))),
                                child: const Text('History'),
                              ),
                              TextButton(
                                onPressed: () async {
                                  final rules = await FlutterUpshotPlugin.fetchRewardRules(id);
                                  showResult('Reward Rules', rules, error: rules == null ? 'failed' : null);
                                },
                                child: const Text('Rules'),
                              ),
                              TextButton(onPressed: () => _redeem(id), child: const Text('Redeem')),
                            ]),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}

class RewardHistoryScreen extends StatefulWidget {
  const RewardHistoryScreen({super.key, required this.programId, required this.programName});

  final String programId;
  final String programName;

  @override
  State<RewardHistoryScreen> createState() => _RewardHistoryScreenState();
}

class _RewardHistoryScreenState extends State<RewardHistoryScreen> {
  static const _types = {
    UpshotRewardHistory.entire: 'All',
    UpshotRewardHistory.earn: 'Earn',
    UpshotRewardHistory.redeem: 'Redeem',
    UpshotRewardHistory.expiry: 'Expiry',
    UpshotRewardHistory.negative: 'Negative',
  };

  int _type = UpshotRewardHistory.entire;
  Map<String, dynamic>? _response;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final response = await FlutterUpshotPlugin.fetchRewardHistory(widget.programId, _type);
    if (!mounted) return;
    setState(() {
      _response = response;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = _response?['data'];
    final items = data is List ? data : const [];
    return Scaffold(
      appBar: AppBar(title: Text(widget.programName)),
      body: Column(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(8),
          child: SegmentedButton<int>(
            segments: [
              for (final e in _types.entries) ButtonSegment(value: e.key, label: Text(e.value)),
            ],
            selected: {_type},
            onSelectionChanged: (s) {
              setState(() => _type = s.first);
              _load();
            },
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _response == null
                  ? const Center(child: Text('Something went wrong'))
                  : items.isEmpty
                      ? const Center(child: Text('No Records Found'))
                      : ListView(
                          children: [
                            for (final item in items)
                              ListTile(
                                title: Text('${item is Map ? item['tag'] ?? '' : ''}'),
                                subtitle: Text(prettyJson(item),
                                    style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                              ),
                          ],
                        ),
        ),
      ]),
    );
  }
}
