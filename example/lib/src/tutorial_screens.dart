import 'package:flutter/material.dart';
import 'package:flutter_upshot_plugin/flutter_upshot_plugin.dart';

import 'ui.dart';

/// Widgets an interactive tutorial or screen tip can point at. The keys match
/// the targets configured for the test app on the dashboard; keep them stable.
class TutorialTargetsScreen extends StatelessWidget {
  const TutorialTargetsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final big = Theme.of(context).textTheme.headlineMedium;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, key: UpshotGlobalKey('target_5')),
          onPressed: () => Navigator.pop(context),
        ),
        centerTitle: true,
        title: const Text('Tutorial Targets', key: Key('target_6')),
      ),
      floatingActionButton: const _ShowActivityButton(),
      bottomNavigationBar: BottomNavigationBar(
        key: const Key('main_drawer'),
        type: BottomNavigationBarType.fixed,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home, key: Key('tabbar_home')), label: 'drawer1'),
          BottomNavigationBarItem(icon: Icon(Icons.map, key: Key('tabbar_maps')), label: 'drawer2'),
          BottomNavigationBarItem(icon: Icon(Icons.local_post_office, key: Key('drawer3')), label: 'drawer3'),
          BottomNavigationBarItem(icon: Icon(Icons.person, key: Key('drawer4')), label: 'drawer4'),
          BottomNavigationBarItem(icon: Icon(Icons.settings, key: Key('drawer5')), label: 'drawer5'),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Targets: target_1…6, Button2, element_2, element_3, tabbar_*, drawer*.',
                key: ValueKey('demoValue')),
            Text('14', key: const ValueKey('target_4'), style: big),
            const SizedBox(height: 12),
            TextButton(
              key: UpshotLabeledGlobalKey('Button2'),
              onPressed: () {},
              child: const Text('Button2', style: TextStyle(fontSize: 24)),
            ),
            ElevatedButton(
              key: const ValueKey('0'),
              onPressed: () {},
              child: const Text('Button3', style: TextStyle(fontSize: 24)),
            ),
            const SizedBox(height: 12),
            Container(
              key: UpshotLabeledGlobalKey('element_3'),
              color: Colors.red,
              width: 200,
              height: 400,
              alignment: Alignment.center,
              child: const Text('element_3', style: TextStyle(color: Colors.white)),
            ),
            // Filler so some targets are off-screen and need scrolling to.
            for (var i = 0; i < 12; i++) Text('filler $i', style: big),
            Text('target_1', key: const ValueKey('target_1'), style: big),
            Text('target_2', key: const ValueKey('target_2'), style: big),
            Text('target_3', key: const ValueKey('target_3'), style: big),
            for (var i = 12; i < 24; i++) Text('filler $i', style: big),
            Text('element_2', key: UpshotLabeledGlobalKey('element_2'), style: const TextStyle(fontSize: 30)),
            const SizedBox(height: 12),
            Row(children: [
              for (final key in ['sdsa', 'tabbar_map', 'sd', '1', 'drawer3', 'drawer4'])
                Container(
                  key: ValueKey(key),
                  margin: const EdgeInsets.only(right: 8),
                  color: Colors.black,
                  width: 30,
                  height: 30,
                ),
            ]),
            const SizedBox(height: 80),
          ],
        ),
      ),
    );
  }
}

/// Targets inside nested scroll views and tabs: target_0…29 in each tab.
class ScrollTestScreen extends StatelessWidget {
  const ScrollTestScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const tabs = ['Tab 1', 'Tab 2', 'Tab 3'];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        floatingActionButton: const _ShowActivityButton(),
        body: NestedScrollView(
          headerSliverBuilder: (context, innerBoxIsScrolled) => [
            SliverOverlapAbsorber(
              handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
              sliver: SliverAppBar(
                title: const Text('Scroll Test'),
                forceElevated: innerBoxIsScrolled,
                bottom: TabBar(tabs: [for (final name in tabs) Tab(text: name)]),
              ),
            ),
          ],
          body: TabBarView(
            children: [
              for (final name in tabs)
                Builder(
                  builder: (context) => CustomScrollView(
                    key: PageStorageKey<String>(name),
                    slivers: [
                      SliverOverlapInjector(
                          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context)),
                      SliverPadding(
                        padding: const EdgeInsets.all(8),
                        sliver: SliverFixedExtentList(
                          itemExtent: 48,
                          delegate: SliverChildBuilderDelegate(
                            (context, index) => ListTile(
                              key: ValueKey('target_$index'),
                              title: Text('target_$index'),
                              tileColor: Colors.primaries[index % Colors.primaries.length].shade100,
                            ),
                            childCount: 30,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Requests a tutorial or screen tip on this screen. Passing this screen's
/// context lets an interactive tutorial find the keyed widgets.
class _ShowActivityButton extends StatelessWidget {
  const _ShowActivityButton();

  Future<void> _choose(BuildContext context) async {
    final choice = await showModalBottomSheet<(int, bool)>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (label, type) in const [
            ('Tutorial', UpshotActivityType.tutorials),
            ('Screen Tip', UpshotActivityType.screenTips),
            ('Any', UpshotActivityType.any),
          ]) ...[
            ListTile(title: Text(label), onTap: () => Navigator.pop(sheet, (type, false))),
            ListTile(
                title: Text('$label with tag…'), onTap: () => Navigator.pop(sheet, (type, true))),
          ],
        ]),
      ),
    );
    if (choice == null || !context.mounted) return;
    var tag = '';
    if (choice.$2) {
      final input = await prompt(context, 'Tag', ['Tag']);
      if (input == null || !context.mounted) return;
      tag = input.values.first;
    }
    FlutterUpshotPlugin.showActivity(choice.$1, tag, context);
  }

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton.extended(
      onPressed: () => _choose(context),
      icon: const Icon(Icons.school_outlined),
      label: const Text('Show'),
    );
  }
}
