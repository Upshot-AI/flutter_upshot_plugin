package com.upshot.flutter_upshot_plugin_example

import android.view.View
import android.view.ViewGroup
import android.webkit.WebView
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Smoke test only: the session id the SDK stores in its own preferences, and closing an
        // Upshot web screen the way its own back button does (the SDK has no method for it).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "upshot_example/session")
            .setMethodCallHandler { call, result ->
                if (call.method == "closeWebScreen") {
                    val webViews = webViews(window.decorView)
                    webViews.forEach {
                        it.evaluateJavascript("AndroidHandler.performAction('{\"a\":\"dismiss\"}')", null)
                    }
                    result.success(webViews.isNotEmpty())
                } else if (call.method == "sessionId") {
                    val prefs = getSharedPreferences("com.brandkinesis.prefs", MODE_PRIVATE)
                    result.success(prefs.getString("Session_Event_ID", null))
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun webViews(view: View): List<WebView> = when (view) {
        is WebView -> listOf(view)
        is ViewGroup -> (0 until view.childCount).flatMap { webViews(view.getChildAt(it)) }
        else -> emptyList()
    }
}
