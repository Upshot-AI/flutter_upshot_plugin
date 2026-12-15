/// Activity types understood by the native SDKs. The server may deliver types
/// newer than this list; request those with [any] and a tag. Android reports
/// types it has no constant for as [generic] (-2), iOS reports the raw value.
class UpshotActivityType {
  static const int any = -1;
  static const int generic = -2;
  static const int survey = 0;
  static const int rating = 1;
  static const int opinionPoll = 5;
  static const int tutorials = 7;
  static const int inAppMessage = 8;
  static const int badges = 9;
  static const int screenTips = 10;
  static const int trivia = 11;
  static const int webComponent = 12;
  static const int miniGame = 13;
  static const int scratchCard = 19;
}

/// Use [UpshotActivityType].
class ActivityTypes {
  static const int any = UpshotActivityType.any;
  static const int survey = UpshotActivityType.survey;
  static const int rating = UpshotActivityType.rating;
  @Deprecated('Ads were removed in 2.0.')
  static const int fullScreenAd = 3;
  static const int poll = UpshotActivityType.opinionPoll;
  static const int tutorials = UpshotActivityType.tutorials;
  static const int inAppMessage = UpshotActivityType.inAppMessage;
  static const int badges = UpshotActivityType.badges;
  static const int screenTips = UpshotActivityType.screenTips;
  static const int trivia = UpshotActivityType.trivia;
  static const int customActions = UpshotActivityType.webComponent;
  static const int miniGames = UpshotActivityType.miniGame;
  static const int scratchCard = UpshotActivityType.scratchCard;
}

/// Keys accepted by `initializeUpshotUsingOptions`. The 2.0 keys
/// (`bkApplicationID`, …) are accepted as well.
class UpshotInitOptions {
  static const String appId = "appId";
  static const String ownerId = "ownerId";
  static const String appuId = "appuid";
  @Deprecated('The SDK no longer reads device location; ignored. '
      'Report it with FlutterUpshotPlugin.setLocation().')
  static const String enableLocation = "enableLocation";
  static const String enableDebuglogs = "enableDebuglogs";

  /// Android only.
  static const String enableExternalStorage = "enableExternalStorage";
  static const String enableCrashlogs = "enableCrashlogs";
}

class UpshotAttribution {
  static const String attributionSource = "attributionSource";
  static const String utmSource = "utm_source";
  static const String utmMedium = "utm_medium";
  static const String utmCampaign = "utm_campaign";
}

/// Predefined profile keys for `setUserProfile`. Any other key is sent as a
/// custom attribute; nested maps and lists are supported.
class UpshotProfileAttributes {
  static const String lastName = "lastName";
  static const String middleName = "middleName";
  static const String firstName = "firstName";
  static const String language = "language";
  static const String occupation = "occupation";
  static const String qualification = "qualification";
  static const String maritalStatus = "maritalStatus";
  static const String phone = "phone";
  static const String localeCode = "localeCode";
  static const String userName = "userName";
  static const String email = "email";
  static const String age = "age";
  static const String gender = "gender";
  static const String emailOpt = "email_opt";
  static const String smsOpt = "sms_opt";
  static const String pushOpt = "push_opt";
  static const String dataOpt = "data_opt";
  static const String ipOpt = "ip_opt";
  static const String processingOpt = "processing_opt";
  static const String pushOptIn = "pushOptIn";
  static const String appuID = "appuID";
  static const String facebookID = "facebookID";
  static const String twitterID = "twitterID";
  static const String foursquareID = "foursquareID";
  static const String linkedinID = "linkedinID";
  static const String googleplusID = "googleplusID";
  static const String enterpriseUID = "enterpriseUID";
  static const String advertisingID = "advertisingID";
  static const String instagramID = "instagramID";
  static const String pinterest = "pinterest";
  static const String day = "day";
  static const String month = "month";
  static const String year = "year";
  static const String latitude = "lat";
  static const String longitude = "lng";
}

class UpshotGender {
  static const int male = 1;
  static const int female = 2;
  static const int other = 3;
  static const int others = other;
  static const int reset = 4;
}

class UpshotMaritalStatus {
  static const int single = 1;
  static const int engaged = 2;
  static const int married = 3;
  static const int widow = 4;
  static const int widower = 4;
  static const int divorced = 5;
  static const int reset = 6;
}

/// `inboxType` for `getUnreadNotificationsCount`.
class UpshotInboxType {
  static const int onlyInAppNudges = 1;
  static const int onlyPush = 2;
  static const int both = 3;
}

class UpshotRewardHistory {
  static const int entire = 0;
  static const int earn = 1;
  static const int expiry = 2;
  static const int redeem = 3;
  static const int negative = 4;
}

class UpshotWebScreen {
  static const String userBadges = 'userBadges';
  static const String notificationList = 'notificationList';
  static const String funzone = 'funzone';
}

/// Every event delivered through `FlutterUpshotPlugin.addListener`.
class UpshotEvents {
  /// `{status: bool, error: String}`
  static const String authStatus = 'UpshotAuthStatus';

  /// `{activityType: int}` (iOS only)
  static const String activityWillAppear = 'UpshotActivityWillAppear';

  /// `{activityType: int}`
  static const String activityDidAppear = 'UpshotActivityDidAppear';

  /// `{activityType: int}`
  static const String activityDidDismiss = 'UpshotActivityDidDismiss';

  /// `{activityType: int}`
  static const String activitySkip = 'UpshotActivitySkip';

  /// `{code: int, error: String, activityType: int, tag: String?,
  /// activityId: String?}`. `code` is one of [UpshotActivityErrorCode];
  /// `activityType` is the requested type (-1 for a request by id when
  /// nothing matched).
  static const String activityError = 'UpshotActivityError';

  /// `{deepLink}` or `{deepLink_keyValue: {...}}`, or the campaign's callback
  /// data; plus `activityType`.
  static const String deepLink = 'UpshotDeepLink';

  /// `{}`
  static const String campaignDetailsLoaded = 'UpshotCampaignDetailsLoaded';

  /// `{token: String}`
  static const String pushToken = 'UpshotPushToken';

  /// `{payload: {...}}`
  static const String pushPayload = 'UpshotPushPayload';

  /// `{payload: {...}}`
  static const String onPushClickInfo = 'UpshotOnPushClickInfo';

  /// `{screen: String}`, one of [UpshotWebScreen].
  static const String webScreenDidAppear = 'UpshotWebScreenDidAppear';

  /// `{screen: String}`
  static const String webScreenDidDismiss = 'UpshotWebScreenDidDismiss';

  /// `{screen, action: String, payload: Map?}` (Android only)
  static const String webScreenAction = 'UpshotWebScreenAction';
}

class UpshotDelistingType {
  static const int campaign = 1;
  static const int variable = 2;
}

/// `code` values of [UpshotEvents.activityError]. Each platform reports only
/// the codes noted for it.
class UpshotActivityErrorCode {
  /// No activity matched the request.
  static const int notFound = -1;

  /// The user already responded to this activity.
  static const int alreadyResponded = -2;

  /// The user already skipped this activity (Android).
  static const int alreadySkipped = -3;

  /// Another activity is on screen.
  static const int alreadyShowing = -4;

  /// Already shown in this session.
  static const int shownThisSession = -5;

  /// The activity has expired (Android).
  static const int expired = -6;

  /// The user is not in the activity's audience (Android).
  static const int targetingNotMatched = -7;

  /// The activity's content failed to load.
  static const int loadFailed = -8;

  /// The app was in the background (Android).
  static const int appInBackground = -9;

  /// The SDK is not authenticated yet (iOS).
  static const int notAuthenticated = -10;
}
