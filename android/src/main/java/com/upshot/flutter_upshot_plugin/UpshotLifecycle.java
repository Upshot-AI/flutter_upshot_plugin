package com.upshot.flutter_upshot_plugin;

import android.app.Activity;
import android.app.Application;
import android.content.Context;
import android.os.Bundle;

import androidx.annotation.Nullable;

import com.brandkinesis.BrandKinesis;
import com.brandkinesis.activitymanager.BKActivityError;
import com.brandkinesis.activitymanager.BKActivityTypes;
import com.brandkinesis.callback.BrandKinesisCallback;
import com.brandkinesis.utils.BKAppStatusUtil;
import com.brandkinesis.webscreen.BKWebScreenType;

import java.util.HashMap;
import java.util.Map;

/**
 * Owns SDK initialisation and the app foreground/background cycle.
 *
 * The Upshot SDK expects to be terminated when the app goes to the background and
 * re-initialised when it comes back (its session-timeout logic runs on re-init).
 * It is registered the first time Dart initialises the SDK; no Application subclass is needed.
 */
final class UpshotLifecycle implements BKAppStatusUtil.BKAppStatusListener {

    private static final String INIT_OPTIONS = "Options";
    static final String TECHNOLOGY_TYPE = "Flutter";

    private static final UpshotLifecycle INSTANCE = new UpshotLifecycle();

    @Nullable
    private Application application;
    private boolean registered;
    @Nullable
    private String initType;
    @Nullable
    private Bundle options;

    private UpshotLifecycle() {
    }

    static UpshotLifecycle get() {
        return INSTANCE;
    }

    synchronized void register(Context context) {
        if (application == null) {
            application = (Application) context.getApplicationContext();
        }
        if (!registered && application != null) {
            registered = true;
            BKAppStatusUtil.getInstance().register(application, this);
        }
    }

    @Nullable
    Application getApplication() {
        return application;
    }

    synchronized void initUsingOptions(Context context, Bundle initOptions) {
        register(context);
        initType = INIT_OPTIONS;
        options = initOptions;
        startUsingOptions();
    }

    void terminate() {
        if (application != null) {
            BrandKinesis.getBKInstance().terminate(application);
        }
    }

    private void startUsingOptions() {
        if (application == null || options == null) {
            return;
        }
        try {
            setGlobalCallback();
            BrandKinesis.initialiseBrandKinesis(application, new Bundle(options), null);
            BrandKinesis.getBKInstance().setTechnologyType(application, TECHNOLOGY_TYPE);
        } catch (Exception e) {
            FlutterUpshotPlugin.logException(e);
        }
    }

    /* BKAppStatusListener */

    @Override
    public synchronized void onAppComesForeground(Activity activity) {
        if (INIT_OPTIONS.equals(initType)) {
            startUsingOptions();
        }
    }

    @Override
    public void onAppGoesBackground() {
        terminate();
    }

    @Override
    public void onAppRemovedFromRecentsList() {
    }

    private static void setGlobalCallback() {
        BrandKinesis.getBKInstance().setBrandkinesisCallback(new BrandKinesisCallback() {
            @Override
            public void onAuthenticationError(String errorMsg) {
                FlutterUpshotPlugin.onAuthStatus(false, errorMsg);
            }

            @Override
            public void onAuthenticationSuccess() {
                FlutterUpshotPlugin.onAuthStatus(true, "");
            }

            @Override
            public void brandkinesisCampaignDetailsLoaded() {
                FlutterUpshotPlugin.onCampaignDetailsLoaded();
            }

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

            @Override
            public void brandKinesisWebScreenWillPresent(BKWebScreenType type) {
                FlutterUpshotPlugin.onWebScreenDidAppear(type);
            }

            @Override
            public void brandKinesisWebScreenDidDismiss(BKWebScreenType type) {
                // Dismissal is reported by the per-call listener in FlutterUpshotPlugin.
            }

            @Override
            public void brandKinesisInteractiveTutorialInfoForPlugin(String jsonData) {
                FlutterUpshotPlugin.onInteractiveTutorial(jsonData);
            }

            @Override
            public void onBadgesAvailable(HashMap<String, Object> response) {
            }

            @Override
            public void onMessagesAvailable(HashMap<String, Object> response) {
            }

            @Override
            public void notificationsResponse(Object response) {
            }

            @Override
            public void onErrorReceived(Object response) {
            }

            @Override
            public void notificationsCount(int count) {
            }

            @Override
            public void onUserInfoUploaded(boolean uploadSuccess) {
            }

            @Override
            public void userStateCompletion(boolean status) {
            }
        });
    }
}
