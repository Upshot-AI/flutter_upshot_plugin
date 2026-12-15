import 'package:flutter/material.dart';
import 'package:flutter_upshot_plugin/flutter_upshot_plugin.dart';

import 'ui.dart';

/// getNotifications (limit, days, filter, search, load more),
/// getUnreadNotificationsCount and updateNotificationReadStatus.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> with Controllers {
  late final _limit = controller('10');
  late final _days = controller('30');
  late final _search = controller();
  String _filter = 'all';
  int _inboxType = UpshotInboxType.both;
  final _items = <Map<String, dynamic>>[];
  int? _unread;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _unreadCount();
  }

  Future<void> _fetch({required bool loadMore}) async {
    setState(() => _loading = true);
    final page = await FlutterUpshotPlugin.getNotifications(
      loadMore,
      int.tryParse(_limit.text) ?? 10,
      int.tryParse(_days.text) ?? 30,
      filter: _filter,
      search: _search.text.trim().isEmpty ? null : _search.text.trim(),
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (page == null) return;
      if (!loadMore) _items.clear();
      _items.addAll(page);
    });
    if (page == null) {
      toast('getNotifications failed');
    } else {
      toast('getNotifications: ${page.length} item(s)');
    }
  }

  Future<void> _unreadCount() async {
    final count = await FlutterUpshotPlugin.getUnreadNotificationsCount(
        _inboxType, int.tryParse(_days.text) ?? 30);
    if (mounted) setState(() => _unread = count);
  }

  Future<void> _markRead(Map<String, dynamic> item) async {
    final result = await FlutterUpshotPlugin.updateNotificationReadStatus('${item['msg_id']}');
    showResult('updateNotificationReadStatus', result);
    _unreadCount();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications API'),
        actions: [
          IconButton(
            tooltip: 'Notification List Screen',
            onPressed: FlutterUpshotPlugin.showNotificationListScreen,
            icon: const Icon(Icons.open_in_new),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            Expanded(child: Field('limit', _limit, numeric: true)),
            const SizedBox(width: 8),
            Expanded(child: Field('fromLastDays', _days, numeric: true)),
          ]),
          Field('search', _search),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'all', label: Text('all')),
              ButtonSegment(value: 'read', label: Text('read')),
              ButtonSegment(value: 'unread', label: Text('unread')),
            ],
            selected: {_filter},
            onSelectionChanged: (s) => setState(() => _filter = s.first),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: ActionButton('Fetch', () => _fetch(loadMore: false))),
            const SizedBox(width: 8),
            Expanded(child: ActionButton('Load More', () => _fetch(loadMore: true))),
          ]),
          const SectionHeader('Unread count'),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: UpshotInboxType.onlyInAppNudges, label: Text('In-app')),
              ButtonSegment(value: UpshotInboxType.onlyPush, label: Text('Push')),
              ButtonSegment(value: UpshotInboxType.both, label: Text('Both')),
            ],
            selected: {_inboxType},
            onSelectionChanged: (s) {
              setState(() => _inboxType = s.first);
              _unreadCount();
            },
          ),
          ListTile(
            title: Text('Unread: ${_unread ?? '…'}'),
            trailing: IconButton(onPressed: _unreadCount, icon: const Icon(Icons.refresh)),
          ),
          SectionHeader('Notifications (${_items.length}) — tap to mark read, long-press for JSON'),
          if (_loading) const LinearProgressIndicator(),
          for (final item in _items)
            ListTile(
              title: Text('${item['title'] ?? item['msg_id']}'),
              subtitle: Text('${item['message'] ?? item['body'] ?? ''}', maxLines: 2),
              trailing: Icon(item['isRead'] == true || item['is_read'] == true
                  ? Icons.drafts_outlined
                  : Icons.mark_email_unread_outlined),
              onTap: () => _markRead(item),
              onLongPress: () => showResult('Notification', item),
            ),
        ],
      ),
    );
  }
}
