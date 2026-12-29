import 'package:flutter/material.dart';
import 'package:flutter_upshot_plugin/flutter_upshot_plugin.dart';

import 'src/event_log_screen.dart';
import 'src/events_screen.dart';
import 'src/notifications_screen.dart';
import 'src/push_screen.dart';
import 'src/rewards_screen.dart';
import 'src/session_screen.dart';
import 'src/smoke_test.dart';
import 'src/smoke_test_screen.dart';
import 'src/tutorial_screens.dart';
import 'src/ui.dart';
import 'src/upshot_setup.dart';
import 'src/user_details_screen.dart';
import 'src/user_info_screen.dart';

void main() => runApp(const UpshotSampleApp());

class UpshotSampleApp extends StatelessWidget {
  const UpshotSampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Upshot Sample',
      navigatorKey: navigatorKey,
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: const HomeScreen(),
    );
  }
}

/// The feature list of the native iOS / Android sample apps.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _activities = [
    ('Survey', UpshotActivityType.survey),
    ('Ratings', UpshotActivityType.rating),
    ('Opinion Poll', UpshotActivityType.opinionPoll),
    ('Tutorial', UpshotActivityType.tutorials),
    ('IAM', UpshotActivityType.inAppMessage),
    ('Badge', UpshotActivityType.badges),
    ('Screen Tip', UpshotActivityType.screenTips),
    ('Trivia', UpshotActivityType.trivia),
    ('CustomActions', UpshotActivityType.webComponent),
    ('Mini Games', UpshotActivityType.miniGame),
    ('Scratch Card', UpshotActivityType.scratchCard),
    ('Random', UpshotActivityType.any),
  ];

  final _tag = TextEditingController();
  String _sdkVersion = '';

  @override
  void initState() {
    super.initState();
    startUpshot(unattended: smokeTestUnattended);
    if (smokeTestUnattended) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(const SmokeTestScreen()));
    }
    FlutterUpshotPlugin.upshotSDKVersion().then((v) {
      if (mounted) setState(() => _sdkVersion = v ?? '');
    });
  }

  @override
  void dispose() {
    _tag.dispose();
    super.dispose();
  }

  void _open(Widget screen) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  void _showActivity(int type) =>
      FlutterUpshotPlugin.showActivity(type, _tag.text.trim(), context);

  Future<void> _showActivityWithId() async {
    final input = await prompt(context, 'showActivityWithId', ['Activity id']);
    if (input == null || input.values.first.isEmpty || !mounted) return;
    FlutterUpshotPlugin.showActivityWithId(input.values.first, context);
  }

  Future<void> _fetchUserBadges() async {
    final badges = await FlutterUpshotPlugin.fetchUserBadges();
    final data = badges?['data'];
    showResult('fetchUserBadges', badges,
        summary: data is Map
            ? 'active: ${(data['active_list'] as List?)?.length ?? 0}, '
                'inactive: ${(data['inactive_list'] as List?)?.length ?? 0}'
            : null,
        error: badges == null ? 'failed' : null);
  }

  Future<void> _fetchInboxDetails() async {
    final inbox = await FlutterUpshotPlugin.fetchInboxDetails();
    final data = inbox?['data'];
    showResult('fetchInboxDetails', inbox,
        summary: 'campaigns: ${data is List ? data.length : 0}',
        error: inbox == null ? 'failed' : null);
  }

  Future<void> _fetchStreaks() async {
    final streaks = await FlutterUpshotPlugin.fetchStreaks();
    final data = streaks?['streakData'];
    showResult('fetchStreaks', streaks,
        summary: 'streaks: ${data is List ? data.length : 0}',
        error: streaks == null ? 'failed' : null);
  }

  Widget _tile(String title, VoidCallback onTap, {String? subtitle}) => ListTile(
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_sdkVersion.isEmpty ? 'Upshot' : 'SDK = $_sdkVersion'),
        actions: [
          IconButton(
            tooltip: 'Event log',
            onPressed: () => _open(const EventLogScreen()),
            icon: const Icon(Icons.receipt_long_outlined),
          ),
        ],
      ),
      body: ListView(
        children: [
          _tile('Smoke Test', () => _open(const SmokeTestScreen()),
              subtitle: 'Every plugin method, plus background/foreground sessions'),
          const SectionHeader('Actions'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Field('Tag (empty = any tag)', _tag),
          ),
          for (final (title, type) in _activities)
            _tile(title, () => _showActivity(type)),
          _tile('Show Activity With Id', _showActivityWithId),
          _tile('Remove Tutorial', FlutterUpshotPlugin.removeTutorial),
          const SectionHeader('Screens'),
          _tile('Funzone Screen', FlutterUpshotPlugin.showFunzoneScreen),
          _tile('User Badges Screen', FlutterUpshotPlugin.showUserBadgesScreen),
          _tile('Notification List Screen', FlutterUpshotPlugin.showNotificationListScreen),
          const SectionHeader('Analytics & user'),
          _tile('Events', () => _open(const EventsScreen()),
              subtitle: 'Page view, custom, timed, attribution, dispatch'),
          _tile('UserInfo', () => _open(const UserInfoScreen()),
              subtitle: 'Profile, external ids, custom attributes, logout'),
          _tile('User Details', () => _open(const UserDetailsScreen()),
              subtitle: 'Stored profile, opt-outs, disable user'),
          _tile('Session & SDK', () => _open(const SessionScreen()),
              subtitle: 'Init, terminate, dispatch interval, timeout, location, reset'),
          const SectionHeader('Engagement data'),
          _tile('Rewards', () => _open(const RewardsScreen()),
              subtitle: 'Programs, history, rules, redeem'),
          _tile('Streaks', _fetchStreaks),
          _tile('getNotifications (filter/search)', () => _open(const NotificationsScreen()),
              subtitle: 'Paging, unread count, mark read'),
          _tile('fetchUserBadges', _fetchUserBadges),
          _tile('fetchInboxDetails', _fetchInboxDetails),
          const SectionHeader('Push'),
          _tile('Push', () => _open(const PushScreen()),
              subtitle: 'Permission, token, tapped payload, push events'),
          const SectionHeader('Tutorial testing'),
          _tile('Tutorial Targets', () => _open(const TutorialTargetsScreen())),
          _tile('Scroll Test', () => _open(const ScrollTestScreen())),
          _tile('Event Log', () => _open(const EventLogScreen())),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
