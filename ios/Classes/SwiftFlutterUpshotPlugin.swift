import Flutter
import UIKit
import UserNotifications
import Upshot

/// Flutter bridge for the Upshot iOS SDK.
public class SwiftFlutterUpshotPlugin: NSObject, FlutterPlugin, FlutterStreamHandler, BrandKinesisDelegate {

    private static let errorCode = "E_UPSHOT"
    private static let technologyType = "flutter"
    private static let maxPendingPerEvent = 20

    private enum Event {
        static let authStatus = "UpshotAuthStatus"
        static let activityWillAppear = "UpshotActivityWillAppear"
        static let activityDidAppear = "UpshotActivityDidAppear"
        static let activityDidDismiss = "UpshotActivityDidDismiss"
        static let activitySkip = "UpshotActivitySkip"
        static let activityError = "UpshotActivityError"
        static let deepLink = "UpshotDeepLink"
        static let campaignDetailsLoaded = "UpshotCampaignDetailsLoaded"
        static let pushToken = "UpshotPushToken"
        static let pushPayload = "UpshotPushPayload"
        static let pushClickInfo = "UpshotOnPushClickInfo"
        static let webScreenDidAppear = "UpshotWebScreenDidAppear"
        static let webScreenDidDismiss = "UpshotWebScreenDidDismiss"
    }

    /// The registered instance; the SDK delegate and push callbacks are routed here.
    private static var shared: SwiftFlutterUpshotPlugin?
    /// Push taps reported before the plugin was registered.
    private static var pushPayloadsBeforeRegistration: [[AnyHashable: Any]] = []

    private let tutorialChannel: FlutterMethodChannel
    private var eventSink: FlutterEventSink?
    /// Events raised before Dart listened, delivered when it does.
    private var pendingEvents: [(name: String, body: Any)] = []
    private var lastPushClickPayload: [AnyHashable: Any]?
    /// Push taps waiting for the SDK's first auth result (see reportPushClickToSDK).
    private var pendingPushClicks: [[AnyHashable: Any]] = []
    /// The last tap handled, so a tap reported twice (notification center + sendPushDataToUpshot)
    /// is counted once.
    private var lastHandledTap: (payload: NSDictionary, at: Date)?
    private static let pushClickMaxWait: TimeInterval = 15
    private static let duplicateTapWindow: TimeInterval = 10

    private init(tutorialChannel: FlutterMethodChannel) {
        self.tutorialChannel = tutorialChannel
        super.init()
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let messenger = registrar.messenger()
        let channel = FlutterMethodChannel(name: "flutter_upshot_plugin", binaryMessenger: messenger)
        let tutorialChannel = FlutterMethodChannel(name: "flutter_upshot_plugin_internal", binaryMessenger: messenger)
        let instance = SwiftFlutterUpshotPlugin(tutorialChannel: tutorialChannel)
        registrar.addMethodCallDelegate(instance, channel: channel)
        registrar.addApplicationDelegate(instance)
        FlutterEventChannel(name: "flutter_upshot_plugin/events", binaryMessenger: messenger)
            .setStreamHandler(instance)

        shared = instance
        BrandKinesis.sharedInstance().delegate = instance

        // Registration runs inside application(_:didFinishLaunchingWithOptions:), which is the last
        // moment iOS accepts a notification-center delegate for the tap that launched the app.
        // FlutterAppDelegate forwards notification callbacks to plugins, so make it the delegate
        // unless the app (or another plugin) already set one.
        let center = UNUserNotificationCenter.current()
        if center.delegate == nil,
           let appDelegate = UIApplication.shared.delegate as? UNUserNotificationCenterDelegate {
            center.delegate = appDelegate
        }

        let early = pushPayloadsBeforeRegistration
        pushPayloadsBeforeRegistration.removeAll()
        early.forEach { instance.didReceivePush($0) }
    }

    /// Call from your AppDelegate when the user taps a notification if you do not report
    /// taps from Dart with `sendPushDataToUpshot`.
    @objc public static func didReceivePushNotification(_ userInfo: [AnyHashable: Any]) {
        DispatchQueue.main.async {
            if let shared = shared {
                shared.didReceivePush(userInfo)
            } else {
                pushPayloadsBeforeRegistration.append(userInfo)
            }
        }
    }

    // MARK: - FlutterStreamHandler

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        eventSink = events
        let pending = pendingEvents
        pendingEvents.removeAll()
        pending.forEach { events(["event": $0.name, "body": $0.body]) }
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        eventSink = nil
        return nil
    }

    private func emit(_ name: String, _ body: [String: Any]) {
        let safeBody = Self.flutterSafe(body)
        DispatchQueue.main.async {
            if let sink = self.eventSink {
                sink(["event": name, "body": safeBody])
                return
            }
            let queued = self.pendingEvents.filter { $0.name == name }.count
            if queued >= Self.maxPendingPerEvent,
               let oldest = self.pendingEvents.firstIndex(where: { $0.name == name }) {
                self.pendingEvents.remove(at: oldest)
            }
            self.pendingEvents.append((name, safeBody))
        }
    }

    // MARK: - Method calls

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let bk = BrandKinesis.sharedInstance()
        let args = call.arguments as? [String: Any] ?? [:]

        switch call.method {

        // Initialisation
        case "initializeUpshotUsingOptions":
            bk.initialize(options: initOptions(args), delegate: self)
            bk.setTechnologyType(Self.technologyType)
            result(nil)
        case "terminate":
            bk.terminate()
            result(nil)
        case "setDispatchInterval":
            bk.dispatchInterval = TimeInterval(Self.int(call.arguments) ?? 60)
            result(nil)
        case "setSessionTimeout":
            // Dart passes milliseconds (as on Android); the iOS SDK takes seconds.
            if let millis = (call.arguments as? NSNumber)?.doubleValue {
                bk.sessionTimeout = millis / 1000
            }
            result(nil)
        case "isAuthenticated":
            result(bk.isAuthenticated)
        case "resetData":
            bk.resetData()
            result(nil)

        // Events
        case "createPageViewEvent":
            guard let page = call.arguments as? String, !page.isEmpty else {
                result(nil)
                return
            }
            result(bk.createEvent(BKPageViewNative, params: [BKCurrentPage: page], isTimed: true))
        case "createCustomEvent":
            guard let name = args["eventName"] as? String, !name.isEmpty else {
                result(nil)
                return
            }
            result(bk.createEvent(name, params: args["payload"] as? [AnyHashable: Any],
                                  isTimed: args["isTimed"] as? Bool ?? false))
        case "setValueAndClose":
            if let eventId = args["eventId"] as? String, !eventId.isEmpty {
                bk.setValueAndClose(args["payload"] as? [AnyHashable: Any], forEvent: eventId)
            }
            result(nil)
        case "closeEventForId":
            if let eventId = call.arguments as? String, !eventId.isEmpty {
                bk.closeEvent(forID: eventId)
            }
            result(nil)
        case "dispatchEventsWithTimedEvents":
            bk.dispatchEvents(withTimedEvents: call.arguments as? Bool ?? false) { dispatched in
                Self.reply(result, dispatched)
            }
        case "createLocationEvent":
            bk.createLocationEvent(CGFloat(Self.double(args["latitude"]) ?? 0),
                                   longitude: CGFloat(Self.double(args["longitude"]) ?? 0))
            result(nil)
        case "setLocation":
            guard let latitude = Self.double(args["latitude"]),
                  let longitude = Self.double(args["longitude"]) else {
                result(FlutterError(code: Self.errorCode, message: "latitude and longitude are required", details: nil))
                return
            }
            bk.setLocationWithLatitude(latitude, longitude: longitude,
                                       city: Self.nonEmpty(args["city"]),
                                       state: Self.nonEmpty(args["state"]),
                                       country: Self.nonEmpty(args["country"]))
            result(nil)
        case "createAttributionEvent":
            guard !args.isEmpty else {
                result(nil)
                return
            }
            result(bk.createAttributionEvent(args))

        // User profile
        case "setUserProfile":
            guard !args.isEmpty else {
                result(false)
                return
            }
            var profile = args
            if let lat = Self.double(args["lat"]), let lng = Self.double(args["lng"]) {
                bk.setLocationWithLatitude(lat, longitude: lng, city: nil, state: nil, country: nil)
                profile["lat"] = nil
                profile["lng"] = nil
            }
            guard !profile.isEmpty else {
                result(true)
                return
            }
            userInfo(from: profile).build { success, _ in
                Self.reply(result, success)
            }
        case "getUserDetails":
            // Async in the SDK; the completion is called once, on the main queue.
            bk.getUserDetails(nil) { details in
                Self.reply(result, Self.flutterSafe(details))
            }
        case "getUserId":
            result(bk.getUserId())
        case "getSDKVersion":
            result(bk.version ?? "")
        case "disableUser":
            bk.disableUser { status, _ in
                Self.reply(result, status)
            }

        // Activities
        case "showActivityWithType":
            let type = BKActivityType(rawValue: Self.int(args["type"]) ?? -1) ?? .any
            bk.delegate = self
            bk.showActivity(with: type, andTag: args["tag"] as? String ?? "")
            result(nil)
        case "showActivityWithId":
            if let activityId = call.arguments as? String, !activityId.isEmpty {
                bk.delegate = self
                bk.showActivity(withActivityId: activityId)
            }
            result(nil)
        case "removeTutorials":
            // The tutorial is rendered (and removed) in Dart.
            result(nil)
        case "fetchInboxInfo":
            bk.fetchInboxInfo { inbox in
                Self.reply(result, Self.flutterSafe(inbox))
            }
        case "getUserBadges":
            bk.getUserBadges { badges, _ in
                Self.reply(result, Self.flutterSafe(badges ?? [:]))
            }

        // Web screens
        case "showUserBadgesScreen":
            bk.delegate = self
            bk.showUserBadgesScreen(webScreenAppeared("userBadges"), onDismiss: webScreenDismissed("userBadges"))
            result(nil)
        case "showNotificationListScreen":
            bk.delegate = self
            bk.showNotificationListScreen(webScreenAppeared("notificationList"),
                                          onDismiss: webScreenDismissed("notificationList"))
            result(nil)
        case "showFunzoneScreen":
            bk.delegate = self
            bk.showFunzoneScreen(webScreenAppeared("funzone"), onDismiss: webScreenDismissed("funzone"))
            result(nil)

        // Push
        case "registerForPush":
            registerForPush()
            result(nil)
        case "sendDeviceToken":
            updateDeviceToken(call.arguments as? String)
            result(nil)
        case "sendPushDataToUpshot":
            if !args.isEmpty {
                didReceivePush(args)
            }
            result(nil)
        case "displayNotification":
            // Android only. On iOS the system displays remote notifications.
            result(nil)
        case "getPushClickPayload":
            let payload = lastPushClickPayload
            lastPushClickPayload = nil
            result(payload.map { Self.flutterSafe($0) })

        // Notification list
        case "getNotificationList":
            let filter = args["filter"] as? String ?? ""
            let search = args["search"] as? String ?? ""
            bk.getNotificationsWith(Self.int(args["limit"]) ?? 10,
                                    loadmore: args["loadMore"] as? Bool ?? false,
                                    fromLastDays: Self.int(args["fromLastDays"]) ?? 0,
                                    filter: filter.isEmpty ? nil : filter,
                                    search: search.isEmpty ? nil : search) { response, errorMessage in
                if let errorMessage = errorMessage, !errorMessage.isEmpty {
                    Self.reply(result, FlutterError(code: Self.errorCode, message: errorMessage, details: nil))
                    return
                }
                let data = response?["data"] as? [Any] ?? []
                Self.reply(result, Self.flutterSafe(data))
            }
        case "getUnreadNotificationsCount":
            let inboxType = BKInboxMessageType(rawValue: Self.int(args["inboxType"]) ?? 3)
                ?? .OnlyPushNotifications
            bk.getUnreadNotificationsCount(with: inboxType, fromLastDays: Self.int(args["fromLastDays"]) ?? 0) { count in
                Self.reply(result, count)
            }
        case "updateNotificationReadStatus":
            // One id (String) or several ([String]).
            let ids: [String]
            if let list = call.arguments as? [Any] {
                ids = list.compactMap { $0 as? String }.filter { !$0.isEmpty }
            } else if let id = call.arguments as? String, !id.isEmpty {
                ids = [id]
            } else {
                ids = []
            }
            guard !ids.isEmpty else {
                result(["status": false, "error": "Invalid notification id"])
                return
            }
            bk.updatePushNotificationReadStatus(forIds: ids) { status, error in
                Self.reply(result, ["status": status, "error": error ?? ""])
            }

        // Streaks & rewards
        case "getStreaksData":
            bk.getStreaksData { response, errorMessage in
                if let errorMessage = errorMessage, !errorMessage.isEmpty {
                    Self.reply(result, FlutterError(code: Self.errorCode, message: errorMessage, details: nil))
                    return
                }
                Self.reply(result, ["streakData": Self.flutterSafe(response?["data"] ?? [])])
            }
        case "getRewardsList":
            bk.getRewardsStatus(completionBlock: rewardsBlock(result))
        case "getRewardHistoryForProgram":
            guard let programId = args["programId"] as? String, !programId.isEmpty else {
                result(FlutterError(code: Self.errorCode, message: "Invalid Program Id", details: nil))
                return
            }
            let historyType = BKRewardHistoryType(rawValue: Self.int(args["historyType"]) ?? 0) ?? .entireHistory
            bk.getRewardHistory(forProgramId: programId, with: historyType, withCompletionBlock: rewardsBlock(result))
        case "getRewardRulesForProgram":
            guard let programId = call.arguments as? String, !programId.isEmpty else {
                result(FlutterError(code: Self.errorCode, message: "Invalid Program Id", details: nil))
                return
            }
            bk.getRewardDetails(forProgramId: programId, withCompletionblock: rewardsBlock(result))
        case "redeemRewardsForProgram":
            guard let programId = args["programId"] as? String, !programId.isEmpty else {
                result(FlutterError(code: Self.errorCode, message: "Invalid Program Id", details: nil))
                return
            }
            bk.redeemRewards(withProgramId: programId,
                             transactionValue: Self.int(args["transactionValue"]) ?? 0,
                             redeemAmout: Self.int(args["redeemValue"]) ?? 0,
                             tag: args["tag"] as? String ?? "",
                             withCompletionblock: rewardsBlock(result))

        // Interactive tutorial (rendered in Dart) reporting back
        case "activityShown_Internal":
            bk.activityPresentedCallback(args)
            result(nil)
        case "activitySkiped_Internal":
            bk.activitySkipCallback(args)
            result(nil)
        case "activityDismiss_Internal":
            bk.activityRespondCallback(args)
            result(nil)
        case "activityRedirection_Internal":
            bk.activityRedirectionCallback(args)
            result(nil)

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Helpers

    private func initOptions(_ options: [String: Any]) -> [String: Any] {
        var initOptions: [String: Any] = [:]
        if let appId = options["bkApplicationID"] {
            initOptions[BKApplicationID] = appId
        }
        if let ownerId = options["bkApplicationOwnerID"] {
            initOptions[BKApplicationOwnerID] = ownerId
        }
        if let appuid = options["appuid"] {
            initOptions[BKAppuID] = appuid
        }
        // `bkFetchLocation` was removed in SDK 2.0 (the SDK no longer reads device location);
        // Dart warns and drops it. Report location with setLocation.
        if let exceptionHandler = options["bkExceptionHandler"] as? Bool {
            initOptions[BKExceptionHandler] = NSNumber(value: exceptionHandler)
        }
        if let debugLogs = options["bkEnableDebugLogs"] as? Bool {
            initOptions[BKEnableDebugLogs] = NSNumber(value: debugLogs)
        }
        return initOptions
    }

    private func rewardsBlock(_ result: @escaping FlutterResult) -> BrandKinesisRewardsCompletionBlock {
        return { response, errorMessage in
            if let errorMessage = errorMessage, !errorMessage.isEmpty {
                Self.reply(result, FlutterError(code: Self.errorCode, message: errorMessage, details: nil))
            } else {
                Self.reply(result, Self.flutterSafe(response ?? [:]))
            }
        }
    }

    private func webScreenAppeared(_ screen: String) -> BrandKinesisWebScreenDidAppearBlock {
        return { [weak self] in
            self?.emit(Event.webScreenDidAppear, ["screen": screen])
        }
    }

    private func webScreenDismissed(_ screen: String) -> BrandKinesisWebScreenDismissBlock {
        return { [weak self] in
            self?.emit(Event.webScreenDidDismiss, ["screen": screen])
        }
    }

    private func registerForPush() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            DispatchQueue.main.async {
                // Respect a delegate the app (or another plugin) already installed.
                if granted, center.delegate == nil,
                   let appDelegate = UIApplication.shared.delegate as? UNUserNotificationCenterDelegate {
                    center.delegate = appDelegate
                }
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    private func updateDeviceToken(_ token: String?) {
        guard let token = token, !token.isEmpty else {
            return
        }
        let userInfo = BKUserInfo()
        let externalId = BKExternalId()
        externalId.apnsID = token
        userInfo.externalId = externalId
        userInfo.build(completionBlock: nil)
    }

    /// A notification tap, from the notification center, the AppDelegate or Dart. Main thread.
    private func didReceivePush(_ userInfo: [AnyHashable: Any]) {
        let payload = userInfo as NSDictionary
        if let last = lastHandledTap, last.payload.isEqual(payload),
           Date().timeIntervalSince(last.at) < Self.duplicateTapWindow {
            return
        }
        lastHandledTap = (payload, Date())
        lastPushClickPayload = userInfo
        emit(Event.pushPayload, ["payload": userInfo])
        reportPushClickToSDK(userInfo)
    }

    /// The SDK records a tap ~2 s after handlePushNotification without waiting for authentication:
    /// before auth its requests fail, so the push-linked activity is not shown and the message is
    /// not marked read. On a cold start Dart has usually not initialised the SDK by then, so hold the
    /// tap until the auth result arrives (success or failure), or at most 15 s if the app never
    /// initialises.
    private func reportPushClickToSDK(_ userInfo: [AnyHashable: Any]) {
        if BrandKinesis.sharedInstance().isAuthenticated {
            handlePushClick(userInfo)
            return
        }
        pendingPushClicks.append(userInfo)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pushClickMaxWait) { [weak self] in
            self?.flushPendingPushClicks()
        }
    }

    private func flushPendingPushClicks() {
        let clicks = pendingPushClicks
        pendingPushClicks.removeAll()
        clicks.forEach { handlePushClick($0) }
    }

    private func handlePushClick(_ userInfo: [AnyHashable: Any]) {
        // brandKinesisOnPushClickInfo goes to the delegate at the time of this call.
        BrandKinesis.sharedInstance().delegate = self
        BrandKinesis.sharedInstance().handlePushNotification(withParams: userInfo, withCompletionBlock: nil)
    }

    /// Upshot pushes carry `bk_mdata`; anything else belongs to another plugin or the app.
    private static func isUpshotPush(_ userInfo: [AnyHashable: Any]) -> Bool {
        return userInfo["bk_mdata"] != nil
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        guard let string = value as? String, !string.isEmpty else {
            return nil
        }
        return string
    }

    private static let externalIdKeys: Set<String> = ["appuID", "facebookID", "twitterID", "foursquareID",
                                                      "linkedinID", "googleplusID", "enterpriseUID",
                                                      "advertisingID", "instagramID", "pinterest"]
    private static let dobKeys: Set<String> = ["year", "month", "day"]
    private static let userInfoKeys: Set<String> = ["lastName", "middleName", "firstName", "language",
                                                    "occupation", "qualification", "phone", "localeCode",
                                                    "userName", "email"]
    private static let numericUserInfoKeys: Set<String> = ["gender", "maritalStatus", "age"]
    private static let optKeys: [String: String] = ["email_opt": "emailOptout",
                                                    "sms_opt": "smsOptout",
                                                    "push_opt": "pushOptout",
                                                    "data_opt": "dataOptout",
                                                    "ip_opt": "ipOptout",
                                                    "processing_opt": "processingOptout",
                                                    "pushOptIn": "notificationStatus"]

    private func userInfo(from profile: [String: Any]) -> BKUserInfo {
        let userInfo = BKUserInfo()
        let dob = BKDob()
        let externalId = BKExternalId()
        var others: [String: Any] = [:]
        var remaining = profile

        if let token = profile["token"] as? String {
            externalId.apnsID = token
            remaining["token"] = nil
        }

        for (key, value) in remaining {
            if value is NSNull {
                continue
            }
            if let property = Self.optKeys[key] {
                if let number = value as? NSNumber {
                    userInfo.setValue(NSNumber(value: number.intValue), forKey: property)
                }
            } else if Self.dobKeys.contains(key) {
                if let number = value as? NSNumber {
                    dob.setValue(number, forKey: key)
                }
            } else if Self.externalIdKeys.contains(key) {
                externalId.setValue("\(value)", forKey: key)
            } else if Self.numericUserInfoKeys.contains(key) {
                if let number = value as? NSNumber {
                    userInfo.setValue(number, forKey: key)
                }
            } else if Self.userInfoKeys.contains(key) {
                userInfo.setValue("\(value)", forKey: key)
            } else {
                // Custom attributes keep their type (numbers, booleans, nested maps).
                others[key] = value
            }
        }
        userInfo.others = others
        userInfo.externalId = externalId
        userInfo.dateOfBirth = dob
        return userInfo
    }

    private static func reply(_ result: @escaping FlutterResult, _ value: Any?) {
        if Thread.isMainThread {
            result(value)
        } else {
            DispatchQueue.main.async { result(value) }
        }
    }

    private static func int(_ value: Any?) -> Int? {
        return (value as? NSNumber)?.intValue
    }

    private static func double(_ value: Any?) -> Double? {
        return (value as? NSNumber)?.doubleValue
    }

    /// Recursively converts a value into types the platform channel can send.
    /// Dates become epoch seconds.
    static func flutterSafe(_ value: Any?) -> Any {
        switch value {
        case nil, is NSNull:
            return NSNull()
        case let string as String:
            return string
        case let number as NSNumber:
            return number
        case let dictionary as [AnyHashable: Any]:
            var result: [String: Any] = [:]
            for (key, item) in dictionary {
                result["\(key)"] = flutterSafe(item)
            }
            return result
        case let array as [Any]:
            return array.map { flutterSafe($0) }
        case let set as Set<AnyHashable>:
            return set.map { flutterSafe($0) }
        case let date as Date:
            return Int64(date.timeIntervalSince1970)
        case let url as URL:
            return url.absoluteString
        case let error as Error:
            return error.localizedDescription
        case let data as Data:
            return FlutterStandardTypedData(bytes: data)
        default:
            return "\(value!)"
        }
    }

    // MARK: - Application delegate

    public func application(_ application: UIApplication,
                            didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        updateDeviceToken(token)
        emit(Event.pushToken, ["token": token])
    }

    // MARK: - UNUserNotificationCenterDelegate (forwarded by FlutterAppDelegate)

    // FlutterAppDelegate passes these to every plugin, so only Upshot pushes are handled here;
    // other plugins (firebase_messaging, flutter_local_notifications) handle their own.

    /// A tap on an Upshot push, in any app state, including the tap that launched the app.
    public func userNotificationCenter(_ center: UNUserNotificationCenter,
                                       didReceive response: UNNotificationResponse,
                                       withCompletionHandler completionHandler: @escaping () -> Void) {
        let userInfo = response.notification.request.content.userInfo
        guard Self.isUpshotPush(userInfo) else {
            return
        }
        didReceivePush(userInfo)
        completionHandler()
    }

    /// Shows Upshot pushes while the app is in the foreground.
    public func userNotificationCenter(_ center: UNUserNotificationCenter,
                                       willPresent notification: UNNotification,
                                       withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        guard Self.isUpshotPush(notification.request.content.userInfo) else {
            return
        }
        if #available(iOS 14.0, *) {
            completionHandler([.banner, .list, .sound, .badge])
        } else {
            completionHandler([.alert, .sound, .badge])
        }
    }

    // MARK: - BrandKinesisDelegate

    public func brandKinesisAuthentication(_ brandKinesis: BrandKinesis, withStatus status: Bool, error: Error?) {
        emit(Event.authStatus, ["status": status, "error": error?.localizedDescription ?? ""])
        // On failure too: the SDK still records what it can, rather than holding taps until the timeout.
        DispatchQueue.main.async {
            self.flushPendingPushClicks()
        }
    }

    public func brandKinesisActivity(_ activityType: BKActivityType, performedActionWithParams params: [AnyHashable: Any]) {
        guard !params.isEmpty else {
            return
        }
        var body: [String: Any] = [:]
        params.forEach { body["\($0.key)"] = $0.value }
        body["activityType"] = activityType.rawValue
        emit(Event.deepLink, body)
    }

    public func brandkinesisActivityWillAppear(_ brandKinesis: BrandKinesis, for activityType: BKActivityType) {
        emit(Event.activityWillAppear, ["activityType": activityType.rawValue])
    }

    public func brandKinesisActivityDidAppear(_ brandKinesis: BrandKinesis, for activityType: BKActivityType) {
        emit(Event.activityDidAppear, ["activityType": activityType.rawValue])
    }

    public func brandKinesisActivityDidDismiss(_ brandKinesis: BrandKinesis, for activityType: BKActivityType) {
        emit(Event.activityDidDismiss, ["activityType": activityType.rawValue])
    }

    public func brandKinesisActivitySkipped(_ brandKinesis: BrandKinesis, for activityType: BKActivityType) {
        emit(Event.activitySkip, ["activityType": activityType.rawValue])
    }

    // Implementing this replaces brandkinesisErrorLoadingActivity(_:withError:), which the SDK then
    // no longer calls. The explicit selector guards against a silent near-miss on an optional method.
    @objc(brandKinesisActivityError:forActivityType:withError:)
    public func brandKinesisActivityError(_ brandKinesis: BrandKinesis,
                                          for activityType: BKActivityType,
                                          withError error: Error) {
        let nsError = error as NSError
        var tag: Any = NSNull()
        if let value = nsError.userInfo[BKActivityErrorTagKey] as? String {
            tag = value
        }
        var activityId: Any = NSNull()
        if let value = nsError.userInfo[BKActivityErrorActivityIdKey] as? String {
            activityId = value
        }
        emit(Event.activityError, ["code": nsError.code,
                                   "error": nsError.localizedDescription,
                                   "activityType": activityType.rawValue,
                                   "tag": tag,
                                   "activityId": activityId])
    }

    public func brandKinesisOnPushClickInfo(_ payload: [AnyHashable: Any]) {
        emit(Event.pushClickInfo, ["payload": payload])
    }

    public func brandkinesisCampaignDetailsLoaded() {
        emit(Event.campaignDetailsLoaded, [:])
    }

    public func brandKinesisInteractiveTutorialInfo(forPlugin jsonData: String) {
        DispatchQueue.main.async {
            self.tutorialChannel.invokeMethod("upshot_interactive_tutoInfo", arguments: jsonData)
        }
    }
}
