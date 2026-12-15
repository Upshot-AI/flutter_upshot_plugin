import 'dart:convert';

import 'package:flutter/material.dart';

/// Root navigator, so SDK callbacks (deep links, push taps) can show dialogs
/// from wherever the app is.
final navigatorKey = GlobalKey<NavigatorState>();

String prettyJson(Object? value) {
  try {
    return const JsonEncoder.withIndent('  ').convert(value);
  } catch (_) {
    return '$value';
  }
}

/// Logs the full value and shows a summary plus the (truncated) JSON.
Future<void> showResult(String title, Object? response,
    {String? summary, String? error}) {
  final json = response == null ? '' : prettyJson(response);
  debugPrint('$title response: $json error: $error');
  final parts = <String>[
    if (error != null && error.isNotEmpty) 'Error: $error',
    if (summary != null) summary,
    if (json.isNotEmpty)
      json.length > 1500
          ? '${json.substring(0, 1500)}\n… (full response in console)'
          : json,
  ];
  return showMessage(title, parts.isEmpty ? 'No data' : parts.join('\n\n'));
}

Future<void> showMessage(String title, String message) async {
  final context = navigatorKey.currentContext;
  if (context == null) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
          child: SelectableText(message,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12))),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('OK')),
      ],
    ),
  );
}

void toast(String message) {
  final context = navigatorKey.currentContext;
  if (context == null) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// A text-field prompt. Returns the entered values (empty strings for blank
/// fields) for the button pressed, or null when cancelled.
Future<({String action, List<String> values})?> prompt(
  BuildContext context,
  String title,
  List<String> labels, {
  String? message,
  Set<int> numeric = const {},
  List<String> actions = const ['OK'],
}) {
  final controllers = [for (final _ in labels) TextEditingController()];
  return showDialog<({String action, List<String> values})>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (message != null) Text(message),
            for (var i = 0; i < labels.length; i++)
              TextField(
                controller: controllers[i],
                decoration: InputDecoration(labelText: labels[i]),
                keyboardType: numeric.contains(i)
                    ? const TextInputType.numberWithOptions(
                        decimal: true, signed: true)
                    : TextInputType.text,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        for (final action in actions)
          TextButton(
            onPressed: () => Navigator.pop(context, (
              action: action,
              values: [for (final c in controllers) c.text.trim()],
            )),
            child: Text(action),
          ),
      ],
    ),
  );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
      child: Text(title.toUpperCase(),
          style: Theme.of(context)
              .textTheme
              .labelMedium
              ?.copyWith(color: Theme.of(context).colorScheme.primary)),
    );
  }
}

/// A labelled text field bound to [controller].
class Field extends StatelessWidget {
  const Field(this.label, this.controller,
      {super.key, this.numeric = false});

  final String label;
  final TextEditingController controller;
  final bool numeric;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: TextField(
        controller: controller,
        keyboardType: numeric ? TextInputType.number : TextInputType.text,
        decoration: InputDecoration(
            labelText: label,
            isDense: true,
            border: const OutlineInputBorder()),
      ),
    );
  }
}

/// A full-width button with a little vertical spacing.
class ActionButton extends StatelessWidget {
  const ActionButton(this.label, this.onPressed, {super.key});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.tonal(onPressed: onPressed, child: Text(label)),
      ),
    );
  }
}

/// Keeps a set of controllers and disposes them with the widget.
mixin Controllers<T extends StatefulWidget> on State<T> {
  final _controllers = <TextEditingController>[];

  TextEditingController controller([String text = '']) {
    final c = TextEditingController(text: text);
    _controllers.add(c);
    return c;
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }
}
