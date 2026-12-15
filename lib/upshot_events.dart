import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Routes native events to per-event listeners. Events raised before anything
/// listens to them (an auth result, a push tap that cold-started the app) are
/// kept, up to [_maxPendingPerEvent] each, and delivered to the first listener.
class UpshotEventHub {
  UpshotEventHub._();

  static final UpshotEventHub instance = UpshotEventHub._();

  static const _channel = EventChannel('flutter_upshot_plugin/events');
  static const _maxPendingPerEvent = 20;

  final _controllers = <String, StreamController<Map<String, dynamic>>>{};
  final _pending = <String, List<Map<String, dynamic>>>{};
  StreamSubscription<dynamic>? _nativeSubscription;

  /// Starts receiving native events; until then the native side queues them.
  void ensureListening() {
    if (_nativeSubscription != null) {
      return;
    }
    _nativeSubscription = _channel.receiveBroadcastStream().listen(
      _onNativeEvent,
      onError: (Object error) => debugPrint('[Upshot] event error: $error'),
    );
  }

  Stream<Map<String, dynamic>> stream(String eventName) {
    ensureListening();
    return _controllerFor(eventName).stream;
  }

  /// Closes the stream for [eventName], ending every subscription to it.
  void removeAll(String eventName) {
    _controllers.remove(eventName)?.close();
  }

  StreamController<Map<String, dynamic>> _controllerFor(String eventName) {
    return _controllers.putIfAbsent(eventName, () {
      late final StreamController<Map<String, dynamic>> controller;
      controller = StreamController<Map<String, dynamic>>.broadcast(
        onListen: () {
          final queued = _pending.remove(eventName);
          if (queued != null) {
            queued.forEach(controller.add);
          }
        },
      );
      return controller;
    });
  }

  void _onNativeEvent(dynamic message) {
    if (message is! Map) {
      return;
    }
    final eventName = message['event'];
    if (eventName is! String) {
      return;
    }
    final body = upshotStringKeyedMap(message['body']) ?? <String, dynamic>{};
    final controller = _controllers[eventName];
    if (controller != null && controller.hasListener) {
      controller.add(body);
      return;
    }
    final queue = _pending.putIfAbsent(eventName, () => []);
    if (queue.length >= _maxPendingPerEvent) {
      queue.removeAt(0);
    }
    queue.add(body);
  }
}

/// Converts a platform-channel map (keys/values typed `Object?`) into a
/// `Map<String, dynamic>`, recursively.
Map<String, dynamic>? upshotStringKeyedMap(Object? value) {
  if (value is! Map) {
    return null;
  }
  return value.map((key, item) => MapEntry(key.toString(), upshotDeepCast(item)));
}

/// Recursively converts platform-channel maps and lists to
/// `Map<String, dynamic>` and `List<dynamic>`.
dynamic upshotDeepCast(Object? value) {
  if (value is Map) {
    return upshotStringKeyedMap(value);
  }
  if (value is List) {
    return value.map(upshotDeepCast).toList();
  }
  return value;
}
