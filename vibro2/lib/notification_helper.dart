// FILE: lib/notification_helper.dart
// FIXED: Clean notification system with proper channel management and crash prevention (2025-09-13)

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tz;

class NotificationHelper {
  static final FlutterLocalNotificationsPlugin
      _flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();

  static bool _isInitialized = false;
  static int _notificationId = 1000;

  // Clean notification channels - no groups to prevent crashes
  static const String _voiceDetectionChannel = 'vibro_alerts';
  static const String _serviceChannel = 'vibro_service';
  static const String _generalChannel = 'vibro_general';

  static Future<void> initialize() async {
    if (_isInitialized) {
      debugPrint('NotificationHelper: Already initialized');
      return;
    }

    try {
      // Initialize timezone data
      tz.initializeTimeZones();

      // Android initialization settings
      const AndroidInitializationSettings initializationSettingsAndroid =
          AndroidInitializationSettings('@mipmap/ic_launcher');

      // iOS initialization settings
      const DarwinInitializationSettings initializationSettingsDarwin =
          DarwinInitializationSettings(
        requestSoundPermission: true,
        requestBadgePermission: true,
        requestAlertPermission: true,
        requestCriticalPermission: true,
        defaultPresentAlert: true,
        defaultPresentBadge: true,
        defaultPresentSound: true,
      );

      const InitializationSettings initializationSettings =
          InitializationSettings(
        android: initializationSettingsAndroid,
        iOS: initializationSettingsDarwin,
      );

      await _flutterLocalNotificationsPlugin.initialize(
        initializationSettings,
        onDidReceiveNotificationResponse: _onDidReceiveNotificationResponse,
        onDidReceiveBackgroundNotificationResponse:
            _onDidReceiveBackgroundNotificationResponse,
      );

      // Create notification channels for Android
      await _createNotificationChannels();

      // Request permissions
      await _requestPermissions();

      _isInitialized = true;
      debugPrint('NotificationHelper: Initialized successfully');
    } catch (e) {
      debugPrint('NotificationHelper: Initialization failed: $e');
      rethrow;
    }
  }

  static Future<void> _createNotificationChannels() async {
    final androidPlugin =
        _flutterLocalNotificationsPlugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin == null) return;

    try {
      // Voice detection alerts channel (HIGH PRIORITY)
      const AndroidNotificationChannel voiceChannel =
          AndroidNotificationChannel(
        _voiceDetectionChannel,
        'Voice Detection Alerts',
        description: 'Critical alerts when your trained name is detected',
        importance: Importance.max,
        enableVibration: true,
        enableLights: true,
        ledColor: Color(0xFF2196F3),
        playSound: true,
        showBadge: true,
      );

      // Foreground service channel (LOW PRIORITY)
      const AndroidNotificationChannel serviceChannel =
          AndroidNotificationChannel(
        _serviceChannel,
        'Voice Detection Service',
        description: 'Shows when voice detection is running in background',
        importance: Importance.low,
        enableVibration: false,
        enableLights: false,
        playSound: false,
        showBadge: false,
      );

      // General notifications channel (NORMAL PRIORITY)
      const AndroidNotificationChannel generalChannel =
          AndroidNotificationChannel(
        _generalChannel,
        'General Notifications',
        description: 'App updates and general information',
        importance: Importance.defaultImportance,
        enableVibration: true,
        playSound: true,
        showBadge: true,
      );

      // Create all channels
      await androidPlugin.createNotificationChannel(voiceChannel);
      await androidPlugin.createNotificationChannel(serviceChannel);
      await androidPlugin.createNotificationChannel(generalChannel);

      debugPrint(
          'NotificationHelper: All notification channels created successfully');
    } catch (e) {
      debugPrint('NotificationHelper: Channel creation error: $e');
      // Don't rethrow - continue with basic functionality
    }
  }

  static Future<void> _requestPermissions() async {
    try {
      // Request general notification permission
      final status = await Permission.notification.status;
      if (!status.isGranted) {
        await Permission.notification.request();
      }

      // Request iOS permissions
      final iosPlugin = _flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>();

      if (iosPlugin != null) {
        await iosPlugin.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
          critical: true,
        );
      }

      // Request Android 13+ exact alarm permission for scheduled notifications
      final androidPlugin = _flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();

      if (androidPlugin != null) {
        try {
          await androidPlugin.requestExactAlarmsPermission();
        } catch (e) {
          debugPrint(
              'NotificationHelper: Exact alarms permission not available: $e');
        }
      }

      debugPrint('NotificationHelper: Permissions requested');
    } catch (e) {
      debugPrint('NotificationHelper: Permission request error: $e');
    }
  }

  static void _onDidReceiveNotificationResponse(NotificationResponse response) {
    debugPrint('NotificationHelper: Notification tapped - ${response.payload}');
    _handleNotificationAction(response);
  }

  @pragma('vm:entry-point')
  static void _onDidReceiveBackgroundNotificationResponse(
      NotificationResponse response) {
    debugPrint(
        'NotificationHelper: Background notification tapped - ${response.payload}');
    _handleNotificationAction(response);
  }

  static void _handleNotificationAction(NotificationResponse response) {
    // Handle different notification actions
    switch (response.actionId) {
      case 'open_app':
        // Open main app - implement navigation logic here
        break;
      case 'stop_listening':
        // Stop listening service - implement service control here
        break;
      case 'snooze':
        // Snooze alerts for a period - implement snooze logic here
        break;
      default:
        // Default tap action - open app
        break;
    }
  }

  /// Show an immediate high-priority alert for voice detection
  static Future<void> showVoiceDetectionAlert(String detectedName,
      {bool isEspConnected = false}) async {
    if (!_isInitialized) await initialize();

    try {
      final notificationId = _getNextNotificationId();
      final timestamp = DateTime.now();
      final timeStr =
          '${timestamp.hour.toString().padLeft(2, '0')}:${timestamp.minute.toString().padLeft(2, '0')}';

      // Enhanced notification for voice detection
      final AndroidNotificationDetails androidDetails =
          AndroidNotificationDetails(
        _voiceDetectionChannel,
        'Voice Detection Alerts',
        channelDescription:
            'Critical alerts when your trained name is detected',
        importance: Importance.max,
        priority: Priority.max,
        enableVibration: true,
        enableLights: true,
        ledColor: const Color(0xFF2196F3),
        playSound: true,
        icon: '@mipmap/ic_launcher',
        showWhen: true,
        autoCancel: true,
        ongoing: false,
        category: AndroidNotificationCategory.message,
        fullScreenIntent: true,
        ticker: 'Vibro Alert: Your name was detected!',
        timeoutAfter: 30000, // Keep visible for 30 seconds
        actions: const <AndroidNotificationAction>[
          AndroidNotificationAction(
            'open_app',
            'Open Vibro2',
            showsUserInterface: true,
          ),
          AndroidNotificationAction(
            'snooze',
            'Snooze 5min',
            showsUserInterface: false,
          ),
        ],
        styleInformation: BigTextStyleInformation(
          'Your name "$detectedName" was detected at $timeStr${isEspConnected ? " - ESP32 notified" : " - Local alert only"}',
          contentTitle: 'Vibro Alert',
          summaryText: isEspConnected ? 'ESP32 + Phone Alert' : 'Phone Alert',
        ),
      );

      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        sound: 'default',
        interruptionLevel: InterruptionLevel.critical,
        subtitle: 'Voice Detection Alert',
        threadIdentifier: 'voice_detection_thread',
      );

      final NotificationDetails notificationDetails = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await _flutterLocalNotificationsPlugin.show(
        notificationId,
        'Vibro Alert',
        'Your name was detected',
        notificationDetails,
        payload:
            'voice_detected:$detectedName:${timestamp.millisecondsSinceEpoch}:esp_${isEspConnected ? 'connected' : 'disconnected'}',
      );

      debugPrint(
          'NotificationHelper: Voice detection alert shown for "$detectedName"');
    } catch (e) {
      debugPrint(
          'NotificationHelper: Failed to show voice detection alert: $e');

      // Fallback: Try a basic notification if the enhanced one fails
      try {
        await _showBasicNotification(
          'Vibro Alert',
          'Your name was detected',
          _voiceDetectionChannel,
        );
        debugPrint('NotificationHelper: Fallback voice detection alert shown');
      } catch (fallbackError) {
        debugPrint(
            'NotificationHelper: Even fallback notification failed: $fallbackError');
      }
    }
  }

  /// Legacy method for backward compatibility
  static Future<void> showNotification(String title, String body,
      {bool isEspConnected = false}) async {
    // Check if this is a voice detection notification
    if (title.toLowerCase().contains('voice') ||
        title.toLowerCase().contains('detected') ||
        title.toLowerCase().contains('alert') ||
        body.toLowerCase().contains('detected')) {
      // Extract name from body if possible
      final nameMatch = RegExp(r'"([^"]*)"').firstMatch(body);
      final detectedName = nameMatch?.group(1) ?? 'Unknown';
      await showVoiceDetectionAlert(detectedName,
          isEspConnected: isEspConnected);
    } else {
      await showGeneralNotification(title, body);
    }
  }

  /// Show a general notification
  static Future<void> showGeneralNotification(String title, String body) async {
    if (!_isInitialized) await initialize();

    try {
      await _showBasicNotification(title, body, _generalChannel);
      debugPrint('NotificationHelper: General notification shown - $title');
    } catch (e) {
      debugPrint('NotificationHelper: Failed to show general notification: $e');
    }
  }

  /// Show a persistent foreground service notification
  static Future<void> showServiceNotification(
    String title,
    String body, {
    bool isListening = false,
  }) async {
    if (!_isInitialized) await initialize();

    try {
      final AndroidNotificationDetails androidDetails =
          AndroidNotificationDetails(
        _serviceChannel,
        'Voice Detection Service',
        channelDescription:
            'Shows when voice detection is running in background',
        importance: Importance.low,
        enableVibration: false,
        enableLights: false,
        playSound: false,
        icon: '@mipmap/ic_launcher',
        ongoing: true,
        autoCancel: false,
        showWhen: false,
        showProgress: isListening,
        indeterminate: isListening,
        actions: <AndroidNotificationAction>[
          AndroidNotificationAction(
            isListening ? 'stop_listening' : 'start_listening',
            isListening ? 'Stop' : 'Start',
            showsUserInterface: false,
          ),
          AndroidNotificationAction(
            'open_app',
            'Open App',
            showsUserInterface: true,
          ),
        ],
      );

      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: false,
        presentBadge: false,
        presentSound: false,
        interruptionLevel: InterruptionLevel.passive,
      );

      final NotificationDetails notificationDetails = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await _flutterLocalNotificationsPlugin.show(
        9999, // Fixed ID for service notification
        title,
        body,
        notificationDetails,
        payload: 'service:${isListening ? 'listening' : 'idle'}',
      );

      debugPrint('NotificationHelper: Service notification shown');
    } catch (e) {
      debugPrint('NotificationHelper: Failed to show service notification: $e');
    }
  }

  /// Basic notification method with error handling
  static Future<void> _showBasicNotification(
      String title, String body, String channelId) async {
    try {
      final notificationId = _getNextNotificationId();

      final AndroidNotificationDetails androidDetails =
          AndroidNotificationDetails(
        channelId,
        channelId == _voiceDetectionChannel
            ? 'Voice Detection Alerts'
            : channelId == _serviceChannel
                ? 'Voice Detection Service'
                : 'General Notifications',
        importance: channelId == _voiceDetectionChannel
            ? Importance.max
            : channelId == _serviceChannel
                ? Importance.low
                : Importance.defaultImportance,
        enableVibration: channelId != _serviceChannel,
        playSound: channelId != _serviceChannel,
        icon: '@mipmap/ic_launcher',
        showWhen: true,
        autoCancel: channelId != _serviceChannel,
      );

      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.active,
      );

      final NotificationDetails notificationDetails = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await _flutterLocalNotificationsPlugin.show(
        notificationId,
        title,
        body,
        notificationDetails,
        payload: 'basic:${DateTime.now().millisecondsSinceEpoch}',
      );
    } catch (e) {
      debugPrint('NotificationHelper: Basic notification error: $e');
    }
  }

  /// Schedule a notification for later
  static Future<void> scheduleNotification(
    int id,
    String title,
    String body,
    DateTime scheduledTime,
  ) async {
    if (!_isInitialized) await initialize();

    try {
      await _flutterLocalNotificationsPlugin.zonedSchedule(
        id,
        title,
        body,
        tz.TZDateTime.from(scheduledTime, tz.local),
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _generalChannel,
            'General Notifications',
            importance: Importance.defaultImportance,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: 'scheduled:${scheduledTime.millisecondsSinceEpoch}',
      );

      debugPrint(
          'NotificationHelper: Notification scheduled for $scheduledTime');
    } catch (e) {
      debugPrint('NotificationHelper: Failed to schedule notification: $e');
    }
  }

  /// Cancel all notifications
  static Future<void> cancelAllNotifications() async {
    try {
      await _flutterLocalNotificationsPlugin.cancelAll();
      debugPrint('NotificationHelper: All notifications cancelled');
    } catch (e) {
      debugPrint('NotificationHelper: Failed to cancel notifications: $e');
    }
  }

  /// Cancel specific notification by ID
  static Future<void> cancelNotification(int id) async {
    try {
      await _flutterLocalNotificationsPlugin.cancel(id);
      debugPrint('NotificationHelper: Cancelled notification $id');
    } catch (e) {
      debugPrint('NotificationHelper: Failed to cancel notification $id: $e');
    }
  }

  /// Cancel service notification
  static Future<void> cancelServiceNotification() async {
    await cancelNotification(9999);
  }

  /// Get pending notifications
  static Future<List<PendingNotificationRequest>>
      getPendingNotifications() async {
    try {
      return await _flutterLocalNotificationsPlugin
          .pendingNotificationRequests();
    } catch (e) {
      debugPrint('NotificationHelper: Failed to get pending notifications: $e');
      return [];
    }
  }

  /// Get active notifications (Android only)
  static Future<List<ActiveNotification>> getActiveNotifications() async {
    try {
      final androidPlugin = _flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();

      if (androidPlugin != null) {
        return await androidPlugin.getActiveNotifications();
      }
      return [];
    } catch (e) {
      debugPrint('NotificationHelper: Failed to get active notifications: $e');
      return [];
    }
  }

  /// Check if notifications are enabled
  static Future<bool> areNotificationsEnabled() async {
    try {
      final status = await Permission.notification.status;
      return status.isGranted;
    } catch (e) {
      debugPrint('NotificationHelper: Failed to check notification status: $e');
      return false;
    }
  }

  /// Test notification system
  static Future<void> testNotification() async {
    await showVoiceDetectionAlert('Test Name', isEspConnected: false);
    debugPrint('NotificationHelper: Test notification sent');
  }

  static int _getNextNotificationId() {
    _notificationId++;
    if (_notificationId > 9998) {
      _notificationId =
          1000; // Reset to avoid conflict with service notification (9999)
    }
    return _notificationId;
  }

  /// Show training completion notification
  static Future<void> showTrainingCompletedNotification(
      String trainedName) async {
    await showGeneralNotification(
      'Training Complete!',
      'Voice training for "$trainedName" is now complete. Vibro2 is ready to detect your name.',
    );
  }

  /// Show connection status notification
  static Future<void> showConnectionNotification(
      String deviceName, bool isConnected) async {
    await showGeneralNotification(
      isConnected ? 'Device Connected' : 'Device Disconnected',
      isConnected
          ? 'Successfully connected to $deviceName'
          : 'Disconnected from $deviceName',
    );
  }

  /// Show low battery notification for connected device
  static Future<void> showLowBatteryNotification(
      String deviceName, int batteryLevel) async {
    await showGeneralNotification(
      'Low Battery Warning',
      '$deviceName battery is at $batteryLevel%. Please charge your device.',
    );
  }

  /// Show listening status notification
  static Future<void> showListeningStatusNotification(
      bool isListening, String? trainedName,
      {bool isEspConnected = false}) async {
    if (isListening && trainedName != null) {
      await showServiceNotification(
        'Voice Detection Active',
        'Listening for "$trainedName"... ${isEspConnected ? "ESP32 + " : ""}Phone alerts ready',
        isListening: true,
      );
    } else {
      await showServiceNotification(
        'Voice Detection Paused',
        'Tap to resume listening',
        isListening: false,
      );
    }
  }
}
