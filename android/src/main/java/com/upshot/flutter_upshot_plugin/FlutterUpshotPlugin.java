package com.upshot.flutter_upshot_plugin;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.content.res.Resources;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.TextUtils;
import android.util.Log;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.core.app.ActivityCompat;

import com.brandkinesis.BKProperties;
import com.brandkinesis.BKUserInfo;
import com.brandkinesis.BrandKinesis;
import com.brandkinesis.activitymanager.BKActivityError;
import com.brandkinesis.activitymanager.BKActivityTypes;
import com.brandkinesis.callback.BKActivityCallback;
import com.brandkinesis.callback.BKMessageReadStatusListener;
import com.brandkinesis.pushnotifications.BKNotificationsResponseListener;
import com.brandkinesis.rewards.BKRewardsResponseListener;
import com.brandkinesis.webscreen.BKWebScreenActionListener;
import com.brandkinesis.webscreen.BKWebScreenDismissListener;
import com.brandkinesis.webscreen.BKWebScreenType;
import com.google.firebase.messaging.FirebaseMessaging;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicBoolean;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.MethodChannel.MethodCallHandler;
import io.flutter.plugin.common.MethodChannel.Result;
import io.flutter.plugin.common.PluginRegistry;

/**
 * Flutter bridge for the Upshot Android SDK. Static members are used by the push service,
 * the push-click receiver and the SDK's global callback, which can run before (or without)
 * a Flutter engine.
 */
public class FlutterUpshotPlugin implements FlutterPlugin, MethodCallHandler, ActivityAware,
        EventChannel.StreamHandler {

    private static final String TAG = "FlutterUpshotPlugin";
    private static final String ERROR_CODE = "E_UPSHOT";
    private static final int MAX_PENDING_PER_EVENT = 20;
    private static final long READ_STATUS_TIMEOUT_MS = 20000;

    static final String EVENT_AUTH_STATUS = "UpshotAuthStatus";
    static final String EVENT_ACTIVITY_DID_APPEAR = "UpshotActivityDidAppear";
    static final String EVENT_ACTIVITY_DID_DISMISS = "UpshotActivityDidDismiss";
    static final String EVENT_ACTIVITY_SKIP = "UpshotActivitySkip";
    static final String EVENT_ACTIVITY_ERROR = "UpshotActivityError";
    static final String EVENT_DEEP_LINK = "UpshotDeepLink";
    static final String EVENT_CAMPAIGN_DETAILS_LOADED = "UpshotCampaignDetailsLoaded";
    static final String EVENT_PUSH_TOKEN = "UpshotPushToken";
    static final String EVENT_PUSH_PAYLOAD = "UpshotPushPayload";
    static final String EVENT_PUSH_CLICK_INFO = "UpshotOnPushClickInfo";
    static final String EVENT_WEB_SCREEN_DID_APPEAR = "UpshotWebScreenDidAppear";
    static final String EVENT_WEB_SCREEN_DID_DISMISS = "UpshotWebScreenDidDismiss";
    static final String EVENT_WEB_SCREEN_ACTION = "UpshotWebScreenAction";

    private static final Handler MAIN = new Handler(Looper.getMainLooper());

    // Main-thread only.
    @Nullable
    private static EventChannel.EventSink eventSink;
    private static final List<Object[]> pendingEvents = new ArrayList<>();
    @Nullable
    private static MethodChannel tutorialChannel;

    @Nullable
    private static volatile Object pushClickPayload;

    /** Legacy Android-only streams kept for apps that listen to them directly. */
    @Nullable
    static EventChannel.EventSink pushClickSink;
    @Nullable
    static EventChannel.EventSink pushReceiveSink;
    @Nullable
    private static Map<String, String> pendingLegacyPushClick;

    private final ExecutorService background = Executors.newSingleThreadExecutor();
    private final List<Object[]> readStatusQueue = new ArrayList<>();

    private MethodChannel channel;
    private MethodChannel internalChannel;
    private EventChannel eventChannel;
    private EventChannel legacyPushClickChannel;
    private EventChannel legacyPushReceiveChannel;
    /** Whether the host app is debuggable (not the Flutter engine's build flag). */
    private static volatile boolean debuggable;
    private Context appContext;
    @Nullable
    private Activity activity;
    @Nullable
    private ActivityPluginBinding activityBinding;

    private final PluginRegistry.NewIntentListener newIntentListener = intent -> {
        forwardDeeplinkInfo(intent);
        return false;
    };

    /* FlutterPlugin */

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        appContext = binding.getApplicationContext();
        debuggable = (appContext.getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0;

        channel = new MethodChannel(binding.getBinaryMessenger(), "flutter_upshot_plugin");
        channel.setMethodCallHandler(this);

        internalChannel = new MethodChannel(binding.getBinaryMessenger(), "flutter_upshot_plugin_internal");
        tutorialChannel = internalChannel;

        eventChannel = new EventChannel(binding.getBinaryMessenger(), "flutter_upshot_plugin/events");
        eventChannel.setStreamHandler(this);

        legacyPushClickChannel = new EventChannel(binding.getBinaryMessenger(), "flutter_upshot_plugin/pushClick");
        legacyPushClickChannel.setStreamHandler(new EventChannel.StreamHandler() {
            @Override
            public void onListen(Object arguments, EventChannel.EventSink events) {
                pushClickSink = events;
                Map<String, String> pending = pendingLegacyPushClick;
                pendingLegacyPushClick = null;
                if (pending != null) {
                    events.success(pending);
                }
            }

            @Override
            public void onCancel(Object arguments) {
                pushClickSink = null;
            }
        });

        legacyPushReceiveChannel = new EventChannel(binding.getBinaryMessenger(), "flutter_upshot_plugin/onPushReceive");
        legacyPushReceiveChannel.setStreamHandler(new EventChannel.StreamHandler() {
            @Override
            public void onListen(Object arguments, EventChannel.EventSink events) {
                pushReceiveSink = events;
            }

            @Override
            public void onCancel(Object arguments) {
                pushReceiveSink = null;
            }
        });
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        eventChannel.setStreamHandler(null);
        legacyPushClickChannel.setStreamHandler(null);
        legacyPushReceiveChannel.setStreamHandler(null);
        if (tutorialChannel == internalChannel) {
            tutorialChannel = null;
        }
        background.shutdown();
    }

    /* ActivityAware */

    @Override
    public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
        attachActivity(binding);
        forwardDeeplinkInfo(binding.getActivity().getIntent());
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        detachActivity();
    }

    @Override
    public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
        attachActivity(binding);
    }

    @Override
    public void onDetachedFromActivity() {
        detachActivity();
    }

    private void attachActivity(ActivityPluginBinding binding) {
        activityBinding = binding;
        activity = binding.getActivity();
        binding.addOnNewIntentListener(newIntentListener);
    }

    private void detachActivity() {
        if (activityBinding != null) {
            activityBinding.removeOnNewIntentListener(newIntentListener);
        }
        activityBinding = null;
        activity = null;
    }

    /** Push-click deeplink info delivered through the launch intent. */
    private static void forwardDeeplinkInfo(@Nullable Intent intent) {
        if (intent == null) {
            return;
        }
        String deeplinkInfo = intent.getStringExtra("deeplinkInfo");
        if (!TextUtils.isEmpty(deeplinkInfo)) {
            intent.removeExtra("deeplinkInfo");
            sendDeeplinkInfo(deeplinkInfo);
        }
    }

    /* EventChannel.StreamHandler (main thread) */

    @Override
    public void onListen(Object arguments, EventChannel.EventSink events) {
        eventSink = events;
        List<Object[]> pending = new ArrayList<>(pendingEvents);
        pendingEvents.clear();
        for (Object[] event : pending) {
            events.success(message((String) event[0], event[1]));
        }
    }

    @Override
    public void onCancel(Object arguments) {
        eventSink = null;
    }

    /* MethodCallHandler */

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull Result rawResult) {
        final Result result = new MainThreadResult(rawResult);
        try {
            handle(call, result);
        } catch (Exception e) {
            logException(e);
            result.error(ERROR_CODE, e.getMessage(), null);
        }
    }

    private void handle(MethodCall call, final Result result) {
        final BrandKinesis bk = BrandKinesis.getBKInstance();
        switch (call.method) {
            /* Initialisation */
            case "initializeUpshotUsingOptions": {
                Map<?, ?> options = call.arguments();
                UpshotLifecycle.get().initUsingOptions(appContext, activity, initBundle(options));
                fetchTokenFromFirebaseSdk();
                result.success(null);
                break;
            }
            case "terminate":
                UpshotLifecycle.get().register(appContext);
                UpshotLifecycle.get().terminate();
                result.success(null);
                break;
            case "setDispatchInterval":
                bk.setDispatchEventTime(number(call.arguments, 0).longValue() * 1000L);
                result.success(null);
                break;
            case "setSessionTimeout":
                bk.setSessionTimeout(number(call.arguments, 0).longValue());
                result.success(null);
                break;
            case "isAuthenticated":
                result.success(bk.isBkAuthenticated());
                break;
            case "resetData":
                bk.resetBrandKinesisData(appContext);
                result.success(null);
                break;

            /* Events */
            case "createPageViewEvent": {
                String page = call.arguments();
                if (TextUtils.isEmpty(page)) {
                    result.success(null);
                    break;
                }
                HashMap<String, Object> pageData = new HashMap<>();
                pageData.put(BrandKinesis.BK_CURRENT_PAGE, page);
                result.success(bk.createEvent(BKProperties.BKPageViewEvent.NATIVE, pageData, true));
                break;
            }
            case "createCustomEvent": {
                String name = call.argument("eventName");
                Boolean timed = call.argument("isTimed");
                if (TextUtils.isEmpty(name)) {
                    result.success(null);
                    break;
                }
                result.success(bk.createEvent(name, UpshotConverter.toHashMap(call.<Map<?, ?>>argument("payload")),
                        timed != null && timed));
                break;
            }
            case "setValueAndClose": {
                String eventId = call.argument("eventId");
                if (!TextUtils.isEmpty(eventId)) {
                    bk.closeEvent(eventId, UpshotConverter.toHashMap(call.<Map<?, ?>>argument("payload")));
                }
                result.success(null);
                break;
            }
            case "closeEventForId": {
                String eventId = call.arguments();
                if (!TextUtils.isEmpty(eventId)) {
                    bk.closeEvent(eventId);
                }
                result.success(null);
                break;
            }
            case "dispatchEventsWithTimedEvents": {
                Boolean timed = call.arguments();
                bk.dispatchNow(appContext, timed != null && timed, result::success);
                break;
            }
            case "createLocationEvent":
                bk.createLocationEvent(number(call.argument("latitude"), 0).doubleValue(),
                        number(call.argument("longitude"), 0).doubleValue());
                result.success(null);
                break;
            case "setLocation": {
                Object latitude = call.argument("latitude");
                Object longitude = call.argument("longitude");
                if (!(latitude instanceof Number) || !(longitude instanceof Number)) {
                    result.error(ERROR_CODE, "latitude and longitude are required", null);
                    break;
                }
                bk.setLocation(((Number) latitude).doubleValue(), ((Number) longitude).doubleValue(),
                        nonEmpty(call.argument("city")), nonEmpty(call.argument("state")),
                        nonEmpty(call.argument("country")));
                result.success(null);
                break;
            }
            case "createAttributionEvent":
                result.success(bk.createAttributionEvent(UpshotConverter.toStringHashMap(call.arguments())));
                break;

            /* User profile */
            case "setUserProfile":
                setUserProfile(call.arguments(), result);
                break;
            case "getUserDetails":
                background.execute(() -> {
                    try {
                        result.success(UpshotConverter.toFlutterMap(bk.getUserDetails(new HashSet<>())));
                    } catch (Exception e) {
                        logException(e);
                        result.success(new HashMap<String, Object>());
                    }
                });
                break;
            case "getUserId": {
                String userId = bk.getUserId(appContext);
                result.success(userId != null ? userId : "");
                break;
            }
            case "getSDKVersion": {
                String version = bk.getSdkVersion();
                result.success(version != null ? version : "");
                break;
            }
            case "disableUser":
                // Before authentication the SDK ignores the call and never calls back, which
                // would leave the Dart future pending forever.
                if (bk.isBkAuthenticated()) {
                    bk.disableUser(appContext, result::success);
                } else {
                    result.success(false);
                }
                break;

            /* Activities */
            case "showActivityWithType": {
                final int type = number(call.argument("type"), -1).intValue();
                final String tag = stringOrEmpty(call.argument("tag"));
                MAIN.post(() -> {
                    BKActivityTypes activityType = BKActivityTypes.parse(type);
                    if (activityType == null || activityType == BKActivityTypes.ACTIVITY_GENERIC) {
                        // Types this SDK has no constant for are requested by tag.
                        activityType = BKActivityTypes.ACTIVITY_ANY;
                    }
                    bk.getActivity(currentContext(), activityType, tag, activityCallback);
                });
                result.success(null);
                break;
            }
            case "showActivityWithId": {
                final String activityId = call.arguments();
                if (!TextUtils.isEmpty(activityId)) {
                    MAIN.post(() -> bk.getActivity(activityId, activityCallback));
                }
                result.success(null);
                break;
            }
            case "removeTutorials":
                MAIN.post(() -> bk.removeTutorial(currentContext()));
                result.success(null);
                break;
            case "fetchInboxInfo":
                bk.fetchInboxInfo(response -> result.success(UpshotConverter.toFlutterMap(response)));
                break;
            case "getUserBadges":
                bk.getBadges(response -> result.success(UpshotConverter.toFlutterMap(response)));
                break;

            /* Web screens */
            case "showUserBadgesScreen":
                MAIN.post(() -> bk.showUserBadgesScreen(currentContext(), webScreenActionListener,
                        webScreenDismissListener));
                result.success(null);
                break;
            case "showNotificationListScreen":
                MAIN.post(() -> bk.showNotificationListScreen(currentContext(), webScreenActionListener,
                        webScreenDismissListener));
                result.success(null);
                break;
            case "showFunzoneScreen":
                MAIN.post(() -> bk.showFunzoneScreen(currentContext(), webScreenActionListener,
                        webScreenDismissListener));
                result.success(null);
                break;

            /* Push */
            case "registerForPush":
                registerForPush();
                result.success(null);
                break;
            case "sendDeviceToken":
                sendDeviceTokenToUpshot(call.arguments());
                result.success(null);
                break;
            case "sendPushDataToUpshot":
                reportPushClick(appContext, UpshotConverter.toBundle(call.arguments()));
                result.success(null);
                break;
            case "displayNotification":
                showUpshotPush(appContext, UpshotConverter.toBundle(call.arguments()));
                result.success(null);
                break;
            case "getPushClickPayload": {
                Object payload = pushClickPayload;
                pushClickPayload = null;
                result.success(payload == null ? null : UpshotConverter.toFlutterMap(payload));
                break;
            }

            /* Notification list */
            case "getNotificationList":
                getNotificationList(call, result);
                break;
            case "getUnreadNotificationsCount":
                bk.getUnreadNotificationsCount(appContext, number(call.argument("inboxType"), 3).intValue(),
                        number(call.argument("fromLastDays"), 0).intValue(), result::success);
                break;
            case "updateNotificationReadStatus":
                synchronized (readStatusQueue) {
                    readStatusQueue.add(new Object[]{call.arguments(), result});
                    if (readStatusQueue.size() == 1) {
                        sendNextReadStatus();
                    }
                }
                break;

            /* Streaks & rewards */
            case "getStreaksData":
                background.execute(() -> {
                    Map<String, Object> streaks = new HashMap<>();
                    try {
                        // The SDK returns the rules engine's raw payload,
                        // {"type", "subtype", "streakData": [...]}; iOS returns the list only.
                        String data = bk.getStreakData();
                        Object parsed = UpshotConverter.parseJson(TextUtils.isEmpty(data) ? "[]" : data);
                        if (parsed instanceof JSONObject) {
                            parsed = ((JSONObject) parsed).opt("streakData");
                        }
                        streaks.put("streakData", UpshotConverter.toFlutterList(parsed));
                    } catch (Exception e) {
                        logException(e);
                        streaks.put("streakData", new ArrayList<>());
                    }
                    result.success(streaks);
                });
                break;
            case "getRewardsList":
                bk.getRewardsStatusWithCompletionBlock(appContext, rewardsListener(result));
                break;
            case "getRewardHistoryForProgram": {
                String programId = call.argument("programId");
                if (TextUtils.isEmpty(programId)) {
                    result.error(ERROR_CODE, "Invalid Program Id", null);
                    break;
                }
                bk.getRewardHistoryForProgramId(appContext, programId,
                        number(call.argument("historyType"), 0).intValue(), rewardsListener(result));
                break;
            }
            case "getRewardRulesForProgram": {
                String programId = call.arguments();
                if (TextUtils.isEmpty(programId)) {
                    result.error(ERROR_CODE, "Invalid Program Id", null);
                    break;
                }
                bk.getRewardDetailsForProgramId(appContext, programId, rewardsListener(result));
                break;
            }
            case "redeemRewardsForProgram": {
                String programId = call.argument("programId");
                if (TextUtils.isEmpty(programId)) {
                    result.error(ERROR_CODE, "Invalid Program Id", null);
                    break;
                }
                bk.redeemRewardsWithProgramId(appContext, programId,
                        number(call.argument("transactionValue"), 0).intValue(),
                        number(call.argument("redeemValue"), 0).intValue(),
                        stringOrEmpty(call.argument("tag")), rewardsListener(result));
                break;
            }

            /* Interactive tutorial (rendered in Dart) reporting back */
            case "activityShown_Internal":
                bk.activityPresentedCallback(UpshotConverter.toHashMap(call.arguments()));
                result.success(null);
                break;
            case "activitySkiped_Internal":
                bk.activitySkipCallback(UpshotConverter.toHashMap(call.arguments()));
                result.success(null);
                break;
            case "activityDismiss_Internal":
                bk.activityRespondCallback(UpshotConverter.toHashMap(call.arguments()));
                result.success(null);
                break;
            case "activityRedirection_Internal":
                bk.activityRedirectionCallback(UpshotConverter.toHashMap(call.arguments()));
                result.success(null);
                break;

            default:
                result.notImplemented();
        }
    }

    /* Init and profile */

    private static Bundle initBundle(@Nullable Map<?, ?> options) {
        Bundle bundle = new Bundle();
        if (options == null) {
            return bundle;
        }
        putString(bundle, BKProperties.BK_APPLICATION_ID, options.get("bkApplicationID"));
        putString(bundle, BKProperties.BK_APPLICATION_OWNER_ID, options.get("bkApplicationOwnerID"));
        putString(bundle, "appuid", options.get("appuid"));
        // `bkFetchLocation` was removed in SDK 2.0 (the SDK no longer reads device location);
        // Dart warns and drops it. Report location with setLocation.
        putBoolean(bundle, BKProperties.BK_EXCEPTION_HANDLER, options.get("bkExceptionHandler"));
        putBoolean(bundle, BKProperties.BK_ENABLE_DEBUG_LOGS, options.get("bkEnableDebugLogs"));
        putBoolean(bundle, BKProperties.BK_USE_EXTERNAL_STORAGE, options.get("bkStorageAppMemory"));
        return bundle;
    }

    private static void putString(Bundle bundle, String key, @Nullable Object value) {
        if (value != null) {
            bundle.putString(key, String.valueOf(value));
        }
    }

    private static void putBoolean(Bundle bundle, String key, @Nullable Object value) {
        if (value instanceof Boolean) {
            bundle.putBoolean(key, (Boolean) value);
        }
    }

    private static final Map<String, String> PROFILE_KEYS = new HashMap<>();
    private static final Set<String> INT_PROFILE_KEYS = new HashSet<>();

    static {
        PROFILE_KEYS.put("lastName", BKUserInfo.BKUserData.LAST_NAME);
        PROFILE_KEYS.put("middleName", BKUserInfo.BKUserData.MIDDLE_NAME);
        PROFILE_KEYS.put("firstName", BKUserInfo.BKUserData.FIRST_NAME);
        PROFILE_KEYS.put("language", BKUserInfo.BKUserData.LANGUAGE);
        PROFILE_KEYS.put("occupation", BKUserInfo.BKUserData.OCCUPATION);
        PROFILE_KEYS.put("qualification", BKUserInfo.BKUserData.QUALIFICATION);
        PROFILE_KEYS.put("phone", BKUserInfo.BKUserData.PHONE);
        PROFILE_KEYS.put("localeCode", BKUserInfo.BKUserData.LOCALE_CODE);
        PROFILE_KEYS.put("userName", BKUserInfo.BKUserData.USER_NAME);
        PROFILE_KEYS.put("email", BKUserInfo.BKUserData.EMAIL);
        PROFILE_KEYS.put("appuID", BKUserInfo.BKExternalIds.APPUID);
        PROFILE_KEYS.put("facebookID", BKUserInfo.BKExternalIds.FACEBOOK);
        PROFILE_KEYS.put("twitterID", BKUserInfo.BKExternalIds.TWITTER);
        PROFILE_KEYS.put("foursquareID", BKUserInfo.BKExternalIds.FOURSQUARE);
        PROFILE_KEYS.put("linkedinID", BKUserInfo.BKExternalIds.LINKEDIN);
        PROFILE_KEYS.put("googleplusID", BKUserInfo.BKExternalIds.GOOGLEPLUS);
        PROFILE_KEYS.put("enterpriseUID", BKUserInfo.BKExternalIds.ENTERPRISE_UID);
        PROFILE_KEYS.put("advertisingID", BKUserInfo.BKExternalIds.ADVERTISING_ID);
        PROFILE_KEYS.put("instagramID", BKUserInfo.BKExternalIds.INSTAGRAM);
        PROFILE_KEYS.put("pinterest", BKUserInfo.BKExternalIds.PINTEREST);
        PROFILE_KEYS.put("token", BKUserInfo.BKExternalIds.GCM);
        PROFILE_KEYS.put("gender", BKUserInfo.BKUserData.GENDER);
        PROFILE_KEYS.put("maritalStatus", BKUserInfo.BKUserData.MARITAL_STATUS);
        PROFILE_KEYS.put("year", BKUserInfo.BKUserDOBdata.YEAR);
        PROFILE_KEYS.put("month", BKUserInfo.BKUserDOBdata.MONTH);
        PROFILE_KEYS.put("day", BKUserInfo.BKUserDOBdata.DAY);
        PROFILE_KEYS.put("age", BKUserInfo.BKUserData.AGE);
        PROFILE_KEYS.put("email_opt", BKUserInfo.BKUserData.EMAIL_OPT_OUT);
        PROFILE_KEYS.put("push_opt", BKUserInfo.BKUserData.PUSH_OPT_OUT);
        PROFILE_KEYS.put("sms_opt", BKUserInfo.BKUserData.SMS_OPT_OUT);
        PROFILE_KEYS.put("data_opt", BKUserInfo.BKUserData.DATA_OPT_OUT);
        PROFILE_KEYS.put("ip_opt", BKUserInfo.BKUserData.IP_OPT_OUT);
        PROFILE_KEYS.put("processing_opt", BKUserInfo.BKUserData.BK_PROCESSING_OPT);
        PROFILE_KEYS.put("pushOptIn", BKUserInfo.BKUserData.PUSH_OPT_IN);

        INT_PROFILE_KEYS.add(BKUserInfo.BKUserData.GENDER);
        INT_PROFILE_KEYS.add(BKUserInfo.BKUserData.MARITAL_STATUS);
        INT_PROFILE_KEYS.add(BKUserInfo.BKUserDOBdata.YEAR);
        INT_PROFILE_KEYS.add(BKUserInfo.BKUserDOBdata.MONTH);
        INT_PROFILE_KEYS.add(BKUserInfo.BKUserDOBdata.DAY);
        INT_PROFILE_KEYS.add(BKUserInfo.BKUserData.AGE);
        INT_PROFILE_KEYS.add(BKUserInfo.BKUserData.EMAIL_OPT_OUT);
        INT_PROFILE_KEYS.add(BKUserInfo.BKUserData.PUSH_OPT_OUT);
        INT_PROFILE_KEYS.add(BKUserInfo.BKUserData.SMS_OPT_OUT);
        INT_PROFILE_KEYS.add(BKUserInfo.BKUserData.DATA_OPT_OUT);
        INT_PROFILE_KEYS.add(BKUserInfo.BKUserData.IP_OPT_OUT);
        INT_PROFILE_KEYS.add(BKUserInfo.BKUserData.BK_PROCESSING_OPT);
        INT_PROFILE_KEYS.add(BKUserInfo.BKUserData.PUSH_OPT_IN);
    }

    // Dart uses the iOS values for "reset" (gender 4, marital status 6); Android uses 0.
    private static final int DART_GENDER_RESET = 4;
    private static final int DART_MARITAL_STATUS_RESET = 6;

    private void setUserProfile(@Nullable Map<?, ?> profile, Result result) {
        if (profile == null || profile.isEmpty()) {
            result.success(false);
            return;
        }
        BrandKinesis bk = BrandKinesis.getBKInstance();
        Map<String, Object> remaining = new HashMap<>();
        for (Map.Entry<?, ?> entry : profile.entrySet()) {
            remaining.put(String.valueOf(entry.getKey()), entry.getValue());
        }
        if (remaining.get("lat") instanceof Number && remaining.get("lng") instanceof Number) {
            bk.setLocation(((Number) remaining.get("lat")).doubleValue(), ((Number) remaining.get("lng")).doubleValue(),
                    null, null, null);
            remaining.remove("lat");
            remaining.remove("lng");
            if (remaining.isEmpty()) {
                result.success(true);
                return;
            }
        }

        Bundle bundle = new Bundle();
        Map<String, Object> others = new HashMap<>();
        for (Map.Entry<String, Object> entry : remaining.entrySet()) {
            Object value = entry.getValue();
            if (value == null) {
                continue;
            }
            String bkKey = PROFILE_KEYS.get(entry.getKey());
            if (bkKey == null) {
                others.put(entry.getKey(), value);
            } else if (INT_PROFILE_KEYS.contains(bkKey)) {
                int intValue;
                if (value instanceof Boolean) {
                    intValue = (Boolean) value ? 1 : 0;
                } else if (value instanceof Number) {
                    intValue = ((Number) value).intValue();
                } else {
                    try {
                        intValue = Integer.parseInt(String.valueOf(value));
                    } catch (NumberFormatException e) {
                        continue;
                    }
                }
                if (BKUserInfo.BKUserData.GENDER.equals(bkKey) && intValue == DART_GENDER_RESET) {
                    intValue = BKUserInfo.BKGender.RESET_GENDER;
                } else if (BKUserInfo.BKUserData.MARITAL_STATUS.equals(bkKey)
                        && intValue == DART_MARITAL_STATUS_RESET) {
                    intValue = BKUserInfo.BKMaritalStatus.RESET_MARITAL_STATUS;
                }
                bundle.putInt(bkKey, intValue);
            } else {
                bundle.putString(bkKey, String.valueOf(value));
            }
        }
        if (!others.isEmpty()) {
            bundle.putSerializable(BKUserInfo.BKUserData.OTHERS, UpshotConverter.toHashMap(others));
        }
        bk.setUserInfoBundle(bundle, result::success);
    }

    /* Notifications */

    private void getNotificationList(MethodCall call, final Result result) {
        int limit = number(call.argument("limit"), 10).intValue();
        Boolean loadMore = call.argument("loadMore");
        int fromLastDays = number(call.argument("fromLastDays"), 0).intValue();
        String filter = call.argument("filter");
        String search = call.argument("search");

        BKNotificationsResponseListener listener = new BKNotificationsResponseListener() {
            @Override
            public void notificationsResponse(Object response) {
                result.success(UpshotConverter.toFlutterList(response));
            }

            @Override
            public void onErrorReceived(Object error) {
                result.error(ERROR_CODE, String.valueOf(error), null);
            }
        };
        // The SDK's flag means "fetch from the start", the inverse of loadMore.
        BrandKinesis.getBKInstance().getNotifications(appContext, loadMore == null || !loadMore, limit,
                fromLastDays, TextUtils.isEmpty(filter) ? null : filter,
                TextUtils.isEmpty(search) ? null : search, listener);
    }

    /** The SDK only offers a global read-status listener, so the calls are serialised. */
    private void sendNextReadStatus() {
        final Object[] next;
        synchronized (readStatusQueue) {
            if (readStatusQueue.isEmpty()) {
                return;
            }
            next = readStatusQueue.get(0);
        }
        final Result result = (Result) next[1];
        final AtomicBoolean settled = new AtomicBoolean(false);
        final BKMessageReadStatusListener listener = (status, message) -> {
            if (!settled.compareAndSet(false, true)) {
                return;
            }
            Map<String, Object> response = new HashMap<>();
            response.put("status", status);
            response.put("error", message != null ? message : "");
            result.success(response);
            synchronized (readStatusQueue) {
                if (!readStatusQueue.isEmpty()) {
                    readStatusQueue.remove(0);
                }
            }
            sendNextReadStatus();
        };
        BrandKinesis.getBKInstance().setBrandkinesisMessageReadStatusCallback(listener);
        MAIN.postDelayed(() -> listener.onMessageStatus(false, "Request timed out"), READ_STATUS_TIMEOUT_MS);
        BrandKinesis.getBKInstance().updatePushNotificationReadStatus(appContext, stringOrEmpty(next[0]));
    }

    private static BKRewardsResponseListener rewardsListener(final Result result) {
        return new BKRewardsResponseListener() {
            @Override
            public void rewardsResponse(Object response) {
                result.success(UpshotConverter.toFlutterMap(response));
            }

            @Override
            public void onErrorReceived(Object error) {
                result.error(ERROR_CODE, String.valueOf(error), null);
            }
        };
    }

    /* Push */

    private void registerForPush() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || activity == null) {
            return;
        }
        if (ActivityCompat.checkSelfPermission(activity, Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED) {
            ActivityCompat.requestPermissions(activity, new String[]{Manifest.permission.POST_NOTIFICATIONS}, 1);
        }
    }

    /**
     * Renders an Upshot push. Use it from your own FirebaseMessagingService if you do not
     * declare {@link UpshotFirebaseMessagingService}. Returns false when the payload is not
     * an Upshot push.
     */
    public static boolean showUpshotPush(Context context, Bundle bundle) {
        if (context == null || bundle == null || !bundle.containsKey("bk")) {
            return false;
        }
        boolean allowForeground = true;
        try {
            String packageName = context.getPackageName();
            ApplicationInfo applicationInfo = context.getPackageManager()
                    .getApplicationInfo(packageName, PackageManager.GET_META_DATA);
            Bundle metaData = applicationInfo.metaData;
            if (metaData != null) {
                String smallIcon = metaData.getString("UpshotPushSmallIcon");
                if (!TextUtils.isEmpty(smallIcon)) {
                    Resources resources = context.getResources();
                    int resourceId = resources.getIdentifier(smallIcon, "drawable", packageName);
                    if (resourceId > 0) {
                        bundle.putInt(BrandKinesis.BK_LOLLIPOP_NOTIFICATION_ICON, resourceId);
                    }
                }
                if (metaData.containsKey("UpshotPushSmallIconColor")) {
                    bundle.putInt(BrandKinesis.BK_LOLLIPOP_NOTIFICATION_ICON_BG_COLOR,
                            metaData.getInt("UpshotPushSmallIconColor"));
                }
                allowForeground = metaData.getBoolean("UpshotAllowForegroundPush", true);
            }
        } catch (PackageManager.NameNotFoundException e) {
            logException(e);
        }
        BrandKinesis.getBKInstance().buildEnhancedPushNotification(context, bundle, allowForeground);
        return true;
    }

    /** Sends an FCM token to Upshot and reports it as {@code UpshotPushToken}. */
    public static void sendRegistrationToServer(@Nullable String token) {
        if (TextUtils.isEmpty(token)) {
            return;
        }
        sendDeviceTokenToUpshot(token);
        Map<String, Object> body = new HashMap<>();
        body.put("token", token);
        emit(EVENT_PUSH_TOKEN, body);
    }

    /** @param pushPayload the tapped push's extras as a JSON string */
    static void sendPushClickPayload(String pushPayload) {
        Object payload = UpshotConverter.parseJson(pushPayload);
        pushClickPayload = payload;
        Map<String, Object> body = new HashMap<>();
        body.put("payload", payload);
        emit(EVENT_PUSH_PAYLOAD, body);
    }

    /** @param deeplinkInfo the button / image deeplink as a JSON string */
    static void sendDeeplinkInfo(String deeplinkInfo) {
        Map<String, Object> body = new HashMap<>();
        body.put("payload", UpshotConverter.parseJson(deeplinkInfo));
        emit(EVENT_PUSH_CLICK_INFO, body);
    }

    /** Legacy {@code flutter_upshot_plugin/pushClick} stream. */
    static void sendLegacyPushClick(final Map<String, String> extras) {
        MAIN.post(() -> {
            if (pushClickSink != null) {
                pushClickSink.success(extras);
            } else {
                pendingLegacyPushClick = extras;
            }
        });
    }

    /** Legacy {@code flutter_upshot_plugin/onPushReceive} stream. */
    static void sendLegacyPushReceived(final Map<String, String> data) {
        MAIN.post(() -> {
            if (pushReceiveSink != null) {
                pushReceiveSink.success(data);
            }
        });
    }

    private static void sendDeviceTokenToUpshot(@Nullable String token) {
        if (TextUtils.isEmpty(token)) {
            return;
        }
        try {
            Bundle userInfo = new Bundle();
            userInfo.putString(BKUserInfo.BKExternalIds.GCM, token);
            BrandKinesis.getBKInstance().setUserInfoBundle(userInfo, uploadSuccess -> {
            });
        } catch (Exception e) {
            logException(e);
        }
    }

    private static void fetchTokenFromFirebaseSdk() {
        try {
            FirebaseMessaging.getInstance().getToken().addOnCompleteListener(task -> {
                if (task.isSuccessful()) {
                    sendRegistrationToServer(task.getResult());
                }
            });
        } catch (Exception e) {
            // Firebase is not set up in this app.
            logException(e);
        }
    }

    /* Callbacks from the SDK */

    private final BKActivityCallback activityCallback = new BKActivityCallback() {
        // Overriding this replaces the deprecated onActivityError(int), which the SDK then no longer calls.
        @Override
        public void onActivityError(BKActivityError error) {
            FlutterUpshotPlugin.onActivityError(error);
        }

        @Override
        public void onActivityCreated(BKActivityTypes type) {
            FlutterUpshotPlugin.onActivityCreated(type);
        }

        @Override
        public void onActivityDestroyed(BKActivityTypes type) {
            FlutterUpshotPlugin.onActivityDestroyed(type);
        }

        @Override
        public void onActivitySkipped(BKActivityTypes type) {
            FlutterUpshotPlugin.onActivitySkipped(type);
        }

        @Override
        public void brandKinesisActivityPerformedActionWithParams(BKActivityTypes type, Map<String, Object> params) {
            FlutterUpshotPlugin.onDeepLink(type, params);
        }
    };

    private final BKWebScreenActionListener webScreenActionListener = (type, action, payload) -> {
        Map<String, Object> body = new HashMap<>();
        body.put("screen", webScreenName(type));
        body.put("action", action);
        body.put("payload", payload);
        emit(EVENT_WEB_SCREEN_ACTION, body);
    };

    private final BKWebScreenDismissListener webScreenDismissListener = type -> {
        Map<String, Object> body = new HashMap<>();
        body.put("screen", webScreenName(type));
        emit(EVENT_WEB_SCREEN_DID_DISMISS, body);
    };

    static void onAuthStatus(boolean status, @Nullable String error) {
        Map<String, Object> body = new HashMap<>();
        body.put("status", status);
        body.put("error", error != null ? error : "");
        emit(EVENT_AUTH_STATUS, body);
        if (status) {
            synchronized (pendingPushClicks) {
                authenticatedInProcess = true;
            }
            fetchTokenFromFirebaseSdk();
        }
        // On failure too: the SDK still records what it can, rather than holding the click forever.
        flushPendingPushClicks();
    }

    /* Push clicks reported to the SDK */

    // BrandKinesis.isBkAuthenticated() can read true from a previous session's state before this
    // process has authenticated, so track it here.
    private static boolean authenticatedInProcess;
    private static final List<Bundle> pendingPushClicks = new ArrayList<>();
    @Nullable
    private static Context pushClickContext;
    private static final long PUSH_CLICK_MAX_WAIT_MS = 15000;

    /**
     * Reports a push tap to the SDK. The SDK processes it after a fixed delay without waiting for
     * authentication, so on a cold start (Dart not running yet, SDK not initialised) the
     * push-linked activity fetch and the read-status call would fail. Until this process has seen
     * an auth result the click is held, then reported; it is reported anyway after
     * {@link #PUSH_CLICK_MAX_WAIT_MS} in case the app never initialises the SDK.
     */
    public static void reportPushClick(@Nullable Context context, @Nullable Bundle bundle) {
        if (context == null || bundle == null || bundle.isEmpty()) {
            return;
        }
        synchronized (pendingPushClicks) {
            if (!authenticatedInProcess) {
                pushClickContext = context.getApplicationContext();
                pendingPushClicks.add(new Bundle(bundle));
                MAIN.postDelayed(FlutterUpshotPlugin::flushPendingPushClicks, PUSH_CLICK_MAX_WAIT_MS);
                return;
            }
        }
        handlePushClick(context.getApplicationContext(), bundle);
    }

    private static void flushPendingPushClicks() {
        List<Bundle> clicks;
        Context context;
        synchronized (pendingPushClicks) {
            if (pendingPushClicks.isEmpty()) {
                return;
            }
            clicks = new ArrayList<>(pendingPushClicks);
            pendingPushClicks.clear();
            context = pushClickContext;
        }
        for (Bundle click : clicks) {
            handlePushClick(context, click);
        }
    }

    private static void handlePushClick(@Nullable Context context, Bundle bundle) {
        if (context == null) {
            return;
        }
        try {
            BrandKinesis.getBKInstance().handlePushNotification(context, bundle);
        } catch (Exception e) {
            logException(e);
        }
    }

    static void onCampaignDetailsLoaded() {
        emit(EVENT_CAMPAIGN_DETAILS_LOADED, new HashMap<String, Object>());
    }

    static void onActivityCreated(@Nullable BKActivityTypes type) {
        emit(EVENT_ACTIVITY_DID_APPEAR, activityBody(type));
    }

    static void onActivityDestroyed(@Nullable BKActivityTypes type) {
        emit(EVENT_ACTIVITY_DID_DISMISS, activityBody(type));
    }

    static void onActivitySkipped(@Nullable BKActivityTypes type) {
        emit(EVENT_ACTIVITY_SKIP, activityBody(type));
    }

    static void onActivityError(@Nullable BKActivityError error) {
        if (error == null) {
            return;
        }
        BKActivityTypes type = error.getActivityType();
        Map<String, Object> body = new HashMap<>();
        body.put("code", error.getCode());
        body.put("error", error.getMessage());
        // Null when nothing matched a request by id; iOS reports "any" (-1) in that case.
        body.put("activityType", type != null ? type.getValue() : BKActivityTypes.ACTIVITY_ANY.getValue());
        body.put("tag", error.getTag());
        body.put("activityId", error.getActivityId());
        emit(EVENT_ACTIVITY_ERROR, body);
    }

    static void onDeepLink(@Nullable BKActivityTypes type, @Nullable Map<String, Object> params) {
        if (params == null || params.isEmpty()) {
            return;
        }
        Map<String, Object> body = new HashMap<>(params);
        if (type != null) {
            body.put("activityType", type.getValue());
        }
        emit(EVENT_DEEP_LINK, body);
    }

    static void onWebScreenDidAppear(@Nullable BKWebScreenType type) {
        Map<String, Object> body = new HashMap<>();
        body.put("screen", webScreenName(type));
        emit(EVENT_WEB_SCREEN_DID_APPEAR, body);
    }

    /** Interactive tutorials are rendered by the plugin's Dart side. */
    static void onInteractiveTutorial(@Nullable final String jsonData) {
        if (jsonData == null) {
            return;
        }
        MAIN.post(() -> {
            if (tutorialChannel != null) {
                tutorialChannel.invokeMethod("upshot_interactive_tutoInfo", jsonData);
            } else if (debuggable) {
                Log.w(TAG, "Interactive tutorial dropped: no Flutter engine attached");
            }
        });
    }

    /**
     * Sends an event to Dart. Events raised before Dart listens (for example a push click
     * that cold-starts the app) are kept and delivered when it does.
     */
    static void emit(final String eventName, @Nullable Object body) {
        final Object flutterBody = UpshotConverter.toFlutterMap(body);
        MAIN.post(() -> {
            if (eventSink != null) {
                eventSink.success(message(eventName, flutterBody));
                return;
            }
            int count = 0;
            int oldest = -1;
            for (int i = 0; i < pendingEvents.size(); i++) {
                if (eventName.equals(pendingEvents.get(i)[0])) {
                    if (oldest == -1) {
                        oldest = i;
                    }
                    count++;
                }
            }
            if (count >= MAX_PENDING_PER_EVENT) {
                pendingEvents.remove(oldest);
            }
            pendingEvents.add(new Object[]{eventName, flutterBody});
        });
    }

    private static Map<String, Object> message(String eventName, Object body) {
        Map<String, Object> message = new HashMap<>();
        message.put("event", eventName);
        message.put("body", body);
        return message;
    }

    /* Helpers */

    private Context currentContext() {
        return activity != null ? activity : appContext;
    }

    private static Map<String, Object> activityBody(@Nullable BKActivityTypes type) {
        Map<String, Object> body = new HashMap<>();
        body.put("activityType", type != null ? type.getValue() : BKActivityTypes.ACTIVITY_GENERIC.getValue());
        return body;
    }

    private static String webScreenName(@Nullable BKWebScreenType type) {
        if (type == null) {
            return "";
        }
        switch (type) {
            case USER_BADGES:
                return "userBadges";
            case NOTIFICATION_LIST:
                return "notificationList";
            case FUNZONE:
                return "funzone";
            default:
                return type.name();
        }
    }

    private static Number number(@Nullable Object value, Number fallback) {
        return value instanceof Number ? (Number) value : fallback;
    }

    private static String stringOrEmpty(@Nullable Object value) {
        return value != null ? String.valueOf(value) : "";
    }

    @Nullable
    private static String nonEmpty(@Nullable Object value) {
        return value instanceof String && !((String) value).isEmpty() ? (String) value : null;
    }

    static void logException(Exception e) {
        if (debuggable) {
            Log.w(TAG, e);
        }
    }

    /** Replies on the main thread, once; SDK callbacks may arrive on any thread, or twice. */
    private static final class MainThreadResult implements Result {
        private final Result result;
        private final AtomicBoolean replied = new AtomicBoolean(false);

        MainThreadResult(Result result) {
            this.result = result;
        }

        @Override
        public void success(@Nullable Object value) {
            if (replied.compareAndSet(false, true)) {
                run(() -> result.success(value));
            }
        }

        @Override
        public void error(@NonNull String code, @Nullable String message, @Nullable Object details) {
            if (replied.compareAndSet(false, true)) {
                run(() -> result.error(code, message, details));
            }
        }

        @Override
        public void notImplemented() {
            if (replied.compareAndSet(false, true)) {
                run(result::notImplemented);
            }
        }

        private static void run(Runnable runnable) {
            if (Looper.myLooper() == Looper.getMainLooper()) {
                runnable.run();
            } else {
                MAIN.post(runnable);
            }
        }
    }
}
