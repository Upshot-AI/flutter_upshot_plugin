// Upshot Web SDK 2.0 - service worker for web push.
//
// Shows Upshot push notifications and reports their clicks to the page.
// Download it from the Upshot docs (Push notifications > Web) and serve it
// from your own site - a service worker must come from the same origin as
// the page:
//   - default: at the site root, /upshot-service-worker.js (scope "/");
//   - another path or scope: pass UpshotServiceWorkerUrl /
//     UpshotServiceWorkerScope in the init params;
//   - your site already has a service worker for that scope: add
//     importScripts("/upshot-service-worker.js") at the top of it instead.
// The SDK registers it when init is called with subscribePush: true.
// Do not edit it: replace it with the copy for your SDK version.
//
// Message contract with push.js (onMessageFromSW / requestPendingPushClick):
//   - On a push event: postMessage({type: "UpshotEventPushReceived", msg: "<JSON string>"})
//     to every open client, so push.js can fire the UpshotEventPushReceived event.
//   - On notificationclick: postMessage({message: <payload>, action}) to a client
//     (see the notificationclick handler below), which push.js forwards into
//     pushClickEvent(payload) - payload.bk_mdata (object or JSON string) with
//     msgId/cid - and answers {type: "UpshotPushClickHandled"}.
//   - A page asks {type: "UpshotGetPendingPushClick"} once the SDK has
//     initialised and gets {message: <payload>, action} for a click still
//     pending. action: the notification action button clicked ("" for the
//     notification itself).

// skipWaiting: a new version of this worker replaces the old one right away
// (push-handling fixes ship promptly). No clients.claim() (PUSH-01): this
// worker only handles push and notification clicks - it has no fetch handler,
// so it never needs to control pages, and claiming took over every open tab
// of a host PWA whose worker it replaced. The SDK no longer registers over a
// different worker at all (see api.js registerUpshotServiceWorker).
self.addEventListener("install", (event) => {
  self.skipWaiting();
});

function parsePushPayload(event) {
  if (!event.data) {
    return {};
  }
  try {
    return event.data.json();
  } catch (e) {
    try {
      return { title: "Upshot", body: event.data.text() };
    } catch (e2) {
      return {};
    }
  }
}

function isOn(value) {
  return value === true || value === "true" || value === 1;
}

// The payload's action buttons. Entries without an action or title are
// dropped: the browser rejects the whole notification for one of them.
function payloadActions(payload) {
  var actions = payload && payload.actions;
  if (typeof actions === "string") {
    try {
      actions = JSON.parse(actions);
    } catch (e) {
      return [];
    }
  }
  if (!Array.isArray(actions)) {
    return [];
  }
  return actions.filter((a) => a && a.action && a.title);
}

// Only what the payload has is set, and only in the types showNotification
// accepts - it throws on a bad one, and no notification would be shown.
function notificationOptions(payload) {
  var options = {
    body: payload.body || payload.message || "",
    data: payload,
    requireInteraction: isOn(payload.requireInteraction),
    silent: isOn(payload.silent),
  };
  ["icon", "badge", "image", "tag"].forEach((key) => {
    if (payload[key]) {
      options[key] = String(payload[key]);
    }
  });
  // vibrate together with silent is a TypeError.
  if (Array.isArray(payload.vibrate) && !options.silent) {
    options.vibrate = payload.vibrate;
  }
  var actions = payloadActions(payload);
  if (actions.length > 0) {
    options.actions = actions.map((a) => {
      var button = { action: String(a.action), title: String(a.title) };
      if (a.icon) {
        button.icon = String(a.icon);
      }
      return button;
    });
  }
  return options;
}

self.addEventListener("push", (event) => {
  var payload = parsePushPayload(event);

  var title = payload.title || "Upshot";
  var options = notificationOptions(payload);

  event.waitUntil(
    Promise.all([
      self.registration.showNotification(title, options),
      self.clients.matchAll({ type: "window" }).then((clients) => {
        clients.forEach((client) => {
          client.postMessage({
            type: "UpshotEventPushReceived",
            msg: JSON.stringify(payload),
          });
        });
      }),
    ]),
  );
});

// PUSH-08: a notification click reaches a page with the SDK.
// - The click is kept as "pending" (Cache Storage, so it survives the worker
//   being stopped) until a page reports it handled.
// - An action button's own link, else the payload URL (url / link /
//   click_action), http(s) only, opens in a new window; otherwise an open window of the site is focused - the focused
//   one, else a visible one, else the first (it used to be clients[0], any
//   tab) - and gets the click; with none open, "/" is opened.
// - A page that wasn't listening yet (one this worker just opened, or one
//   without the SDK) gets it by asking once the SDK has initialised:
//   {type: "UpshotGetPendingPushClick"} → {message: payload}. Pages answer
//   {type: "UpshotPushClickHandled"} after handling one.
var PENDING_CACHE = "upshot-push-click";
var PENDING_KEY = "/__upshot_pending_push_click__";
var PENDING_MAX_AGE_MS = 5 * 60 * 1000;
var pendingInMemory = null;

function savePendingClick(payload, action) {
  var record = { payload: payload, action: action || "", at: Date.now() };
  pendingInMemory = record;
  if (!self.caches) {
    return Promise.resolve();
  }
  return self.caches
    .open(PENDING_CACHE)
    .then((cache) => cache.put(PENDING_KEY, new Response(JSON.stringify(record))))
    .catch(() => {});
}

function readPendingClick() {
  var fromCache = self.caches
    ? self.caches
        .open(PENDING_CACHE)
        .then((cache) => cache.match(PENDING_KEY))
        .then((response) => (response ? response.json() : null))
        .catch(() => null)
    : Promise.resolve(null);
  return fromCache.then((record) => {
    record = record || pendingInMemory;
    if (!record || Date.now() - record.at > PENDING_MAX_AGE_MS) {
      return null;
    }
    return { payload: record.payload, action: record.action || "" };
  });
}

function clearPendingClick() {
  pendingInMemory = null;
  if (!self.caches) {
    return Promise.resolve();
  }
  return self.caches
    .open(PENDING_CACHE)
    .then((cache) => cache.delete(PENDING_KEY))
    .catch(() => {});
}

// The clicked button's link: its url / link, or its action when that is
// itself a link ("https://..." or "/path"). A plain id ("buy") has none.
function actionUrl(payload, action) {
  if (!action) {
    return null;
  }
  var button = payloadActions(payload).filter((a) => String(a.action) === action)[0];
  var own = button && httpUrl(button.url || button.link);
  if (own) {
    return own;
  }
  return /^(https?:\/\/|\/)/i.test(action) ? httpUrl(action) : null;
}

function clickUrl(payload, action) {
  return (
    actionUrl(payload, action) ||
    httpUrl(payload && (payload.url || payload.link || payload.click_action))
  );
}

function httpUrl(raw) {
  if (typeof raw !== "string" || raw === "") {
    return null;
  }
  try {
    var url = new URL(raw, self.location.origin);
    return url.protocol === "https:" || url.protocol === "http:" ? url.href : null;
  } catch (e) {
    return null;
  }
}

function pickClient(clients) {
  var focused = clients.filter((c) => c.focused)[0];
  if (focused) return focused;
  var visible = clients.filter((c) => c.visibilityState === "visible")[0];
  return visible || clients[0] || null;
}

self.addEventListener("notificationclick", (event) => {
  event.notification.close();

  var payload = event.notification.data || {};
  // Which action button was clicked ("" for the notification itself) -
  // reported as button_Id, as on iOS.
  var action = event.action || "";
  var url = clickUrl(payload, action);

  event.waitUntil(
    savePendingClick(payload, action).then(() =>
      self.clients
        .matchAll({ type: "window", includeUncontrolled: true })
        .then((clients) => {
          if (url) {
            // The new page asks for the pending click once the SDK is up.
            return self.clients.openWindow(url);
          }
          var client = pickClient(clients);
          if (client) {
            client.postMessage({ message: payload, action: action });
            return client.focus();
          }
          return self.clients.openWindow("/");
        }),
    ),
  );
});

self.addEventListener("message", (event) => {
  var data = event.data;
  if (!data || typeof data !== "object") {
    return;
  }
  if (data.type === "UpshotPushClickHandled") {
    event.waitUntil(clearPendingClick());
    return;
  }
  if (data.type === "UpshotGetPendingPushClick" && event.source) {
    event.waitUntil(
      readPendingClick().then((pending) => {
        if (pending) {
          event.source.postMessage({ message: pending.payload, action: pending.action });
        }
      }),
    );
  }
});
