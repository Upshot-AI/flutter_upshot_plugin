// Service Worker for Upshot Web Push Notifications
// This file handles background notifications and click events

"use strict";

// Import Firebase Messaging SW script if using Firebase Cloud Messaging
// importScripts('https://www.gstatic.com/firebasejs/9.x.x/firebase-app-compat.js');
// importScripts('https://www.gstatic.com/firebasejs/9.x.x/firebase-messaging-compat.js');

// TODO: Initialize Firebase if using FCM for web push
// firebase.initializeApp({
//   apiKey: 'YOUR_API_KEY',
//   authDomain: 'YOUR_AUTH_DOMAIN',
//   projectId: 'YOUR_PROJECT_ID',
//   storageBucket: 'YOUR_STORAGE_BUCKET',
//   messagingSenderId: 'YOUR_MESSAGING_SENDER_ID',
//   appId: 'YOUR_APP_ID'
// });

// const messaging = firebase.messaging();

// Handle background messages
self.addEventListener("push", function (event) {
  console.log("[Service Worker] Push Received.");

  let notificationData = {};

  try {
    if (event.data) {
      notificationData = event.data.json();
    }
  } catch (e) {
    console.error("[Service Worker] Error parsing push data:", e);
  }

  const title = notificationData.title || "Upshot Notification";
  const options = {
    body: notificationData.body || "You have a new notification",
    icon: notificationData.icon || "/icons/Icon-192.png",
    badge: notificationData.badge || "/icons/Icon-192.png",
    data: notificationData.data || {},
    tag: notificationData.tag || "upshot-notification",
    requireInteraction: notificationData.requireInteraction || false,
    actions: notificationData.actions || [],
  };

  event.waitUntil(self.registration.showNotification(title, options));
});

// Handle notification clicks
self.addEventListener("notificationclick", function (event) {
  console.log("[Service Worker] Notification clicked:", event);

  event.notification.close();

  // Get the notification data
  const notificationData = event.notification.data || {};

  // Determine the URL to open
  let urlToOpen = "/";
  if (notificationData.url) {
    urlToOpen = notificationData.url;
  } else if (notificationData.deepLink) {
    urlToOpen = notificationData.deepLink;
  }

  // Handle action button clicks
  if (event.action) {
    console.log("[Service Worker] Action clicked:", event.action);
    const action = event.notification.actions.find(
      (a) => a.action === event.action,
    );
    if (action && action.url) {
      urlToOpen = action.url;
    }
  }

  // Open or focus the app window
  event.waitUntil(
    clients
      .matchAll({ type: "window", includeUncontrolled: true })
      .then(function (clientList) {
        // Check if there's already a window open
        for (let i = 0; i < clientList.length; i++) {
          const client = clientList[i];
          if (client.url === urlToOpen && "focus" in client) {
            return client.focus();
          }
        }

        // If no window is open, open a new one
        if (clients.openWindow) {
          return clients.openWindow(urlToOpen);
        }
      })
      .then(function (windowClient) {
        // Send notification click data to the client
        if (windowClient) {
          windowClient.postMessage({
            type: "UPSHOT_NOTIFICATION_CLICK",
            data: notificationData,
            action: event.action,
          });
        }
      }),
  );
});

// Handle notification close
self.addEventListener("notificationclose", function (event) {
  console.log("[Service Worker] Notification closed:", event);

  // Track notification dismissal with Upshot if needed
  const notificationData = event.notification.data || {};

  // You can send analytics about notification dismissals here
  // Example: send to Upshot backend
  if (notificationData.notificationId) {
    // Track dismissal
    console.log(
      "[Service Worker] Notification dismissed:",
      notificationData.notificationId,
    );
  }
});

// Service Worker installation
self.addEventListener("install", function (event) {
  console.log("[Service Worker] Installing service worker...");
  self.skipWaiting();
});

// Service Worker activation
self.addEventListener("activate", function (event) {
  console.log("[Service Worker] Activating service worker...");
  event.waitUntil(self.clients.claim());
});

// Handle messages from the main app
self.addEventListener("message", function (event) {
  console.log("[Service Worker] Message received:", event.data);

  if (event.data && event.data.type === "UPSHOT_CONFIG") {
    // Store Upshot configuration if needed
    console.log("[Service Worker] Upshot config received:", event.data.config);
  }
});
