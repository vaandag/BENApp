# BEN push notifications (FCM + APNs)

BEN sends operating-system push notifications through Firebase Cloud Messaging.
Android receives FCM directly. iOS receives FCM messages through APNs.

## 1. Firebase project setup

1. Create or select a Firebase project for BEN.
2. Register the Android application using the final Android application ID `com.ben.app`.
3. Register the iOS application using the exact final iOS Bundle ID. The current Xcode project still contains the placeholder `com.example.mobile`; change that to BEN's reserved identifier before production and register the same identifier in Firebase.
4. In Firebase Project Settings, download the client configuration values for each app.
5. In Firebase Console → Project Settings → Cloud Messaging, upload the Apple Push Notification authentication key (.p8), its Key ID and Apple Team ID. The Apple Developer account must have Push Notifications enabled for the app identifier.

The Firebase client values are configuration, not service-account secrets. Supply them at Flutter build time:

```text
BEN_FIREBASE_API_KEY
BEN_FIREBASE_PROJECT_ID
BEN_FIREBASE_MESSAGING_SENDER_ID
BEN_FIREBASE_ANDROID_APP_ID
BEN_FIREBASE_IOS_APP_ID
BEN_FIREBASE_IOS_BUNDLE_ID
```

Example build flags (use the actual values from the Firebase project; do not commit them to source):

```bash
--dart-define=BEN_FIREBASE_API_KEY=...
--dart-define=BEN_FIREBASE_PROJECT_ID=...
--dart-define=BEN_FIREBASE_MESSAGING_SENDER_ID=...
--dart-define=BEN_FIREBASE_ANDROID_APP_ID=...
--dart-define=BEN_FIREBASE_IOS_APP_ID=...
--dart-define=BEN_FIREBASE_IOS_BUNDLE_ID=...
```

When these values are not supplied, the app leaves push registration disabled and continues to show its in-app notification history. A device must grant notification permission and obtain an FCM token before it can receive remote alerts.

## 2. Server credentials

Enable the Firebase Cloud Messaging API for the project. Create a dedicated service account with permission to send Firebase Cloud Messaging messages. Download its JSON key and base64-encode the complete JSON file. Keep the private key on the PHP server only.

Store the following environment variable in the root-owned server environment file (for example `/etc/benapp/benapp.env`):

```ini
BEN_FCM_SERVICE_ACCOUNT_JSON_BASE64=BASE64_ENCODED_SERVICE_ACCOUNT_JSON
```

Never place the service-account JSON, private key or base64 value in Flutter, Git, a build define, a support ticket or client logs. Ensure the environment variable is passed through PHP-FPM and only available to the BEN API process. Restart/reload PHP-FPM after changing the environment.

## 3. Push worker

The database registers an outbox row whenever a new notification is created for an account with an active push token. Successful API responses attempt to dispatch one due item. A scheduled worker retries any transient failures.

Add a cron entry (adjust the path and PHP executable to the deployed host):

```cron
* * * * * /usr/bin/php /var/www/benapp/backend/tools/dispatch_notification_pushes.php --limit=50 >/dev/null 2>&1
```

The outbox tracks pending, delivered, skipped (no active device) and permanently failed notifications. Invalid/unregistered FCM tokens are cleared automatically. The notification record itself remains in BEN's in-app history.

## 4. Acceptance test

- Install the Android build on a physical device, grant notification permission and sign in.
- Install the iOS build on a physical iPhone, grant notification permission and sign in. Confirm its APNs token is available and Firebase returns an FCM token.
- Confirm both devices appear in `notification_devices` with their platform and a non-empty push token (do not print token values in shared logs).
- From a separate account, create a direct message, follow, like, comment or reply. Confirm the other account receives the OS notification while the app is backgrounded and after it is terminated.
- Tap each notification and verify that it opens the intended memory/comment, message conversation or profile.
- Send a notification while the app is foregrounded. Android should show the local OS notification and iOS should show its foreground notification presentation.
- Verify logout unregisters the active installation token.

A passing code test cannot prove APNs credentials, FCM project settings, physical device permissions, network delivery or store signing. These must be tested with the real Firebase project and physical devices.
