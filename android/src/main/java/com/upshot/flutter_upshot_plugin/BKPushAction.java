package com.upshot.flutter_upshot_plugin;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.HashMap;
import java.util.Map;

/**
 * Handles Upshot push clicks: reports them to Dart (kept until Dart listens, so a cold
 * start does not lose them), relaunches the app and reports the click to Upshot.
 */
public class BKPushAction extends BroadcastReceiver {

    @Override
    public void onReceive(final Context context, Intent intent) {
        final Bundle bundle = intent.getExtras();
        if (bundle == null || !bundle.containsKey("bk")) {
            return;
        }

        FlutterUpshotPlugin.sendPushClickPayload(UpshotConverter.bundleToJsonString(bundle));
        String deeplinkInfo = clickInfoToJson(intent.getStringExtra("clickInfo"));
        if (!deeplinkInfo.isEmpty()) {
            FlutterUpshotPlugin.sendDeeplinkInfo(deeplinkInfo);
        }
        FlutterUpshotPlugin.sendLegacyPushClick(bundleToMap(bundle));

        // With <meta-data android:name="BkPushLaunchActivity"> the SDK starts the app from its
        // visible redirection Activity and sets bkLaunched. Starting it again from here would be a
        // background activity launch, which Android 10+ may block.
        if (!intent.getBooleanExtra("bkLaunched", false)) {
            Intent launchIntent = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
            if (launchIntent != null) {
                launchIntent.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP
                        | Intent.FLAG_ACTIVITY_SINGLE_TOP);
                launchIntent.putExtra("actionValue", bundle.getString("actionData"));
                launchIntent.putExtra("appData", intent.getStringExtra("appData"));
                try {
                    context.startActivity(launchIntent);
                } catch (RuntimeException e) {
                    FlutterUpshotPlugin.logException(e);
                }
            }
        }

        // Reported once the SDK is authenticated, so a cold start does not lose the
        // push-linked activity or the read status.
        FlutterUpshotPlugin.reportPushClick(context, bundle);
    }

    /** String extras, as the legacy {@code pushClick} stream delivered them. */
    public static Map<String, String> bundleToMap(Bundle extras) {
        Map<String, String> map = new HashMap<>();
        for (String key : extras.keySet()) {
            Object value = extras.get(key);
            map.put(key, value != null ? String.valueOf(value) : null);
        }
        return map;
    }

    /** Button / image deeplinks arrive as a JSON object or as [{key, android_value}]. */
    private static String clickInfoToJson(String clickInfo) {
        if (clickInfo == null || clickInfo.isEmpty()) {
            return "";
        }
        try {
            return new JSONObject(clickInfo).toString();
        } catch (Exception notAnObject) {
            try {
                JSONArray array = new JSONArray(clickInfo);
                JSONObject result = new JSONObject();
                for (int i = 0; i < array.length(); i++) {
                    JSONObject item = array.optJSONObject(i);
                    if (item != null) {
                        result.put(item.optString("key"), item.optString("android_value"));
                    }
                }
                return result.toString();
            } catch (Exception notAnArray) {
                return "";
            }
        }
    }
}
