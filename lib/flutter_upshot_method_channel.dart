import 'dart:async';
import 'dart:developer';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'show_tutorial/services/custom_transaparent_route.dart';
import 'show_tutorial/show_tutorial_view.dart';
import 'show_tutorial/show_tutorials_viewmodel.dart';

/// Receives interactive tutorials from the native SDKs (which hand them to the
/// plugin instead of rendering them) and shows them over the app.
class UpshotMethodChannelInternal {
  static const _channel = MethodChannel('flutter_upshot_plugin_internal');
  static BuildContext? _context;
  static Route<void>? _route;
  static bool _attached = false;

  /// Kept for apps that created it directly; prefer [attach].
  UpshotMethodChannelInternal({BuildContext? context}) {
    attach(context: context);
  }

  /// Starts listening for tutorials. [context] (the latest one wins) is where
  /// tutorials are shown, including ones triggered by campaign rules.
  static void attach({BuildContext? context}) {
    if (context != null) {
      _context = context;
    }
    if (!_attached) {
      _attached = true;
      _channel.setMethodCallHandler(_methodCallHandler);
    }
  }

  /// Closes the tutorial if one is showing.
  static void dismissTutorial() {
    final route = _route;
    _route = null;
    if (route != null && route.isActive) {
      route.navigator?.removeRoute(route);
    }
  }

  static Future<void> _methodCallHandler(MethodCall call) async {
    if (call.method != "upshot_interactive_tutoInfo") {
      return;
    }
    final model = ShowTutorialsModel.instance;
    if (model.isTutorialProcessing || model.isTutorialPresent) {
      return;
    }
    final data = call.arguments as String?;
    final tutorialContext = _context;
    if (tutorialContext == null || data == null) {
      log('No Tutorials to show: pass a BuildContext to showActivity '
          'or setCurrentBuildContext');
      return;
    }

    model.isTutorialProcessing = true;
    Timer(const Duration(milliseconds: 400), () {
      // Release the lock whenever nothing gets shown; otherwise the tutorial
      // view's dispose releases it.
      if (!tutorialContext.mounted || !_show(tutorialContext, data)) {
        model.disposeViewModel();
      }
    });
  }

  /// Pushes the tutorial overlay; returns false when there is nothing to show.
  static bool _show(BuildContext context, String data) {
    ShowTutorialsModel.instance.getData(data);
    if (ShowTutorialsModel.instance.tutorialList.isEmpty) {
      log('No Elements found');
      return false;
    }
    ShowTutorialsModel.instance.isTutorialPresent = true;
    ShowTutorialsModel.context = context;
    ShowTutorials.of(context);
    ShowTutorialsModel.instance.orientation =
        MediaQuery.of(context).orientation;
    final route =
        TransparentRoute(widgetBuilder: (context) => const ShowTutorials());
    _route = route;
    Navigator.push(context, route).whenComplete(() {
      if (identical(_route, route)) {
        _route = null;
      }
    });
    return true;
  }

  /// Shows [data] (the SDK's tutorial JSON) over [context].
  bool showTutorials(BuildContext context, String data) => _show(context, data);
}
