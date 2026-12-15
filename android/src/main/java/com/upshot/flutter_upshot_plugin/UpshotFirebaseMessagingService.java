package com.upshot.flutter_upshot_plugin;

import android.os.Bundle;

import androidx.annotation.NonNull;

import com.google.firebase.messaging.FirebaseMessagingService;
import com.google.firebase.messaging.RemoteMessage;

import java.util.Map;

/**
 * Renders Upshot pushes and forwards FCM tokens to Upshot. Declare it in the app's
 * AndroidManifest.xml, or call {@link FlutterUpshotPlugin#showUpshotPush} and
 * {@link FlutterUpshotPlugin#sendRegistrationToServer} from your own service.
 */
public class UpshotFirebaseMessagingService extends FirebaseMessagingService {

    @Override
    public void onNewToken(@NonNull String token) {
        super.onNewToken(token);
        FlutterUpshotPlugin.sendRegistrationToServer(token);
    }

    @Override
    public void onMessageReceived(@NonNull RemoteMessage remoteMessage) {
        super.onMessageReceived(remoteMessage);
        try {
            Map<String, String> data = remoteMessage.getData();
            Bundle bundle = new Bundle();
            for (Map.Entry<String, String> entry : data.entrySet()) {
                bundle.putString(entry.getKey(), entry.getValue());
            }
            FlutterUpshotPlugin.showUpshotPush(getApplicationContext(), bundle);
            FlutterUpshotPlugin.sendLegacyPushReceived(data);
        } catch (Exception e) {
            FlutterUpshotPlugin.logException(e);
        }
    }
}
