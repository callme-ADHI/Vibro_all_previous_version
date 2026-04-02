// lib/listening_service.dart
import 'dart:async';
import 'dart:developer' as developer;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:vibration/vibration.dart';
import 'storage_helper.dart';
import 'notification_helper.dart';

Future<void> initializeService() async {
  final service = FlutterBackgroundService();

  await service.configure(
    androidConfiguration: AndroidConfiguration(
      onStart: onStart,
      autoStart: false,
      isForegroundMode: true,
      notificationChannelId: 'voice_service_channel',
      initialNotificationTitle: 'Voice Detection Service',
      initialNotificationContent: 'Listening for your voice...',
      foregroundServiceNotificationId: 888,
    ),
    iosConfiguration: IosConfiguration(
      autoStart: false,
      onForeground: onStart,
      onBackground: onIosBackground,
    ),
  );
}

@pragma('vm:entry-point')
Future<bool> onIosBackground(ServiceInstance service) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  return true;
}

@pragma('vm:entry-point')
void onStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();

  final speech = stt.SpeechToText();
  bool speechInitialized = false;
  bool isListening = false;
  String? targetName;
  Timer? restartTimer;

  // Declare startListening function at the beginning
  void Function(stt.SpeechToText, String?, ServiceInstance)?
      startListeningFunction;

  // Define the startListening function
  startListeningFunction = (stt.SpeechToText speechInstance, String? name,
      ServiceInstance serviceInstance) async {
    if (!isListening || name == null) return;

    try {
      await speechInstance.listen(
        onResult: (result) async {
          if (!isListening) return;

          final recognizedText = result.recognizedWords.toLowerCase();
          final targetNameLower = name.toLowerCase();

          // Check if the target name is detected
          final words = recognizedText.split(' ');
          bool nameDetected = words.any((word) =>
              word.contains(targetNameLower) || targetNameLower.contains(word));

          if (nameDetected && recognizedText.isNotEmpty) {
            developer.log('Name detected: $recognizedText',
                name: 'VoiceService');

            // Trigger vibration
            try {
              if (await Vibration.hasVibrator()) {
                Vibration.vibrate(duration: 1000);
              }
            } catch (e) {
              developer.log('Vibration error: $e',
                  name: 'VoiceService', level: 1000);
            }

            // Show notification
            try {
              await NotificationHelper.showNotification(
                'Voice Detected!',
                'Someone called "$name"',
              );
            } catch (e) {
              developer.log('Notification error: $e',
                  name: 'VoiceService', level: 1000);
            }

            // Brief pause before continuing to listen
            await Future.delayed(const Duration(seconds: 2));
          }
        },
        // Fix deprecated parameters by using SpeechListenOptions
        listenOptions: stt.SpeechListenOptions(
          listenMode: stt.ListenMode.confirmation,
          cancelOnError: false,
          partialResults: false,
        ),
        listenFor: const Duration(seconds: 30),
      );
    } catch (e) {
      developer.log('Listen error: $e', name: 'VoiceService', level: 1000);
      // Restart after error
      if (isListening) {
        restartTimer?.cancel();
        restartTimer = Timer(const Duration(seconds: 3), () {
          startListeningFunction!(speechInstance, name, serviceInstance);
        });
      }
    }
  };

  // Initialize speech recognition
  try {
    speechInitialized = await speech.initialize(
      onError: (error) {
        developer.log('Speech recognition error: $error',
            name: 'VoiceService', level: 1000);
        // Restart listening after error
        if (isListening) {
          restartTimer?.cancel();
          restartTimer = Timer(const Duration(seconds: 2), () {
            startListeningFunction!(speech, targetName, service);
          });
        }
      },
      onStatus: (status) {
        developer.log('Speech recognition status: $status',
            name: 'VoiceService');
        if (status == 'done' && isListening) {
          // Restart listening when recognition is done
          restartTimer?.cancel();
          restartTimer = Timer(const Duration(milliseconds: 500), () {
            startListeningFunction!(speech, targetName, service);
          });
        }
      },
    );
  } catch (e) {
    developer.log('Failed to initialize speech recognition: $e',
        name: 'VoiceService', level: 1000);
  }

  // Load target name
  targetName = await StorageHelper.getName();

  service.on('start').listen((event) async {
    developer.log('Service start command received', name: 'VoiceService');
    if (speechInitialized && targetName != null) {
      isListening = true;
      startListeningFunction!(speech, targetName, service);

      // Fix: Use setForegroundNotificationInfo instead of setNotificationInfo
      if (service is AndroidServiceInstance) {
        service.setForegroundNotificationInfo(
          title: 'Voice Detection Active',
          content: 'Listening for "$targetName"...',
        );
      }
    }
  });

  service.on('stop').listen((event) {
    developer.log('Service stop command received', name: 'VoiceService');
    isListening = false;
    restartTimer?.cancel();
    speech.stop();

    // Fix: Use setForegroundNotificationInfo instead of setNotificationInfo
    if (service is AndroidServiceInstance) {
      service.setForegroundNotificationInfo(
        title: 'Voice Detection Stopped',
        content: 'Not listening',
      );
    }
  });

  // Keep service running - Fix: Make the timer callback async
  Timer.periodic(const Duration(seconds: 10), (timer) async {
    if (service is AndroidServiceInstance) {
      if (await service.isForegroundService()) {
        service.setForegroundNotificationInfo(
          title: isListening
              ? 'Voice Detection Active'
              : 'Voice Detection Stopped',
          content: isListening && targetName != null
              ? 'Listening for "$targetName"...'
              : 'Not listening',
        );
      }
    }
  });
}
