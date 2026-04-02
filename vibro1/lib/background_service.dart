// lib/background_service.dart
import 'dart:async';
import 'dart:developer' as developer;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:vibration/vibration.dart';
import 'storage_helper.dart';
import 'notification_helper.dart';

class BackgroundVoiceService {
  static Future<void> initializeService() async {
    final service = FlutterBackgroundService();

    await service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onStart,
        autoStart: true, // Auto start on device boot
        isForegroundMode: true,
        notificationChannelId: 'voice_service_channel',
        initialNotificationTitle: 'Voice Detection Service',
        initialNotificationContent: 'Initializing voice detection...',
        foregroundServiceNotificationId: 888,
      ),
      iosConfiguration: IosConfiguration(
        autoStart: true,
        onForeground: onStart,
        onBackground: onIosBackground,
      ),
    );
  }

  static Future<void> startService() async {
    final service = FlutterBackgroundService();
    bool isRunning = await service.isRunning();

    if (!isRunning) {
      await service.startService();
    }

    // Send start command to the service
    service.invoke('start_listening');
  }

  static Future<void> stopService() async {
    final service = FlutterBackgroundService();
    service.invoke('stop_listening');
  }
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

  final voiceDetector = ContinuousVoiceDetector(service);
  await voiceDetector.initialize();

  // Handle service commands
  service.on('start_listening').listen((event) async {
    developer.log('Start listening command received', name: 'VoiceService');
    await voiceDetector.startListening();
  });

  service.on('stop_listening').listen((event) async {
    developer.log('Stop listening command received', name: 'VoiceService');
    await voiceDetector.stopListening();
  });

  service.on('stopService').listen((event) {
    developer.log('Stop service command received', name: 'VoiceService');
    voiceDetector.dispose();
    service.stopSelf();
  });

  // Keep service alive
  Timer.periodic(const Duration(seconds: 10), (timer) async {
    if (service is AndroidServiceInstance) {
      final isListening = voiceDetector.isListening;
      final targetName = voiceDetector.targetName;

      service.setForegroundNotificationInfo(
        title: isListening ? 'Voice Detection Active' : 'Voice Detection Ready',
        content: isListening && targetName != null
            ? 'Continuously listening for "$targetName"...'
            : 'Voice detection service running',
      );
    }
  });
}

class ContinuousVoiceDetector {
  final ServiceInstance _service;
  final stt.SpeechToText _speechToText = stt.SpeechToText();

  bool _isInitialized = false;
  bool _isListening = false;
  String? _targetName;
  Timer? _restartTimer;
  Timer? _keepAliveTimer;

  // Configuration for continuous listening
  static const Duration _listeningDuration = Duration(seconds: 30);
  static const Duration _restartDelay = Duration(milliseconds: 500);
  static const Duration _errorRetryDelay = Duration(seconds: 3);

  ContinuousVoiceDetector(this._service);

  bool get isListening => _isListening;
  String? get targetName => _targetName;

  Future<void> initialize() async {
    try {
      // Load target name from storage
      _targetName = await StorageHelper.getName();

      if (_targetName == null) {
        developer.log('No target name found, service waiting...',
            name: 'VoiceService');
        _updateNotification(
            'No name configured', 'Please open app to set up voice detection');
        return;
      }

      // Initialize speech recognition
      _isInitialized = await _speechToText.initialize(
        onError: _handleSpeechError,
        onStatus: _handleSpeechStatus,
      );

      if (_isInitialized) {
        developer.log('Speech recognition initialized successfully',
            name: 'VoiceService');
        _updateNotification(
            'Voice Detection Ready', 'Ready to listen for "$_targetName"');
      } else {
        developer.log('Failed to initialize speech recognition',
            name: 'VoiceService');
        _updateNotification(
            'Voice Detection Error', 'Failed to initialize speech recognition');
      }
    } catch (e) {
      developer.log('Error initializing voice detector: $e',
          name: 'VoiceService', level: 1000);
      _updateNotification('Voice Detection Error', 'Initialization failed');
    }
  }

  Future<void> startListening() async {
    if (!_isInitialized || _targetName == null) {
      developer.log('Cannot start listening: not initialized or no target name',
          name: 'VoiceService');
      return;
    }

    if (_isListening) {
      developer.log('Already listening, ignoring start request',
          name: 'VoiceService');
      return;
    }

    _isListening = true;
    _startContinuousListening();

    // Start keep-alive timer to ensure continuous operation
    _keepAliveTimer?.cancel();
    _keepAliveTimer = Timer.periodic(const Duration(minutes: 1), (timer) {
      if (_isListening && !_speechToText.isListening) {
        developer.log('Keep-alive: Restarting listening session',
            name: 'VoiceService');
        _startListeningSession();
      }
    });

    _updateNotification('Voice Detection Active',
        'Continuously listening for "$_targetName"...');
    developer.log('Started continuous listening for: $_targetName',
        name: 'VoiceService');
  }

  Future<void> stopListening() async {
    _isListening = false;
    _restartTimer?.cancel();
    _keepAliveTimer?.cancel();

    if (_speechToText.isListening) {
      await _speechToText.stop();
    }

    _updateNotification('Voice Detection Stopped', 'Not listening');
    developer.log('Stopped listening', name: 'VoiceService');
  }

  void _startContinuousListening() {
    if (!_isListening) return;

    _startListeningSession();
  }

  void _startListeningSession() {
    if (!_isListening || !_isInitialized) return;

    try {
      _speechToText.listen(
        onResult: _handleSpeechResult,
        listenFor: _listeningDuration,
        pauseFor: const Duration(seconds: 2),
        partialResults: true,
        localeId: "en_US",
        listenOptions: stt.SpeechListenOptions(
          listenMode: stt.ListenMode.confirmation,
          cancelOnError: false,
          partialResults: true,
        ),
      );

      developer.log('Started listening session', name: 'VoiceService');
    } catch (e) {
      developer.log('Error starting listening session: $e',
          name: 'VoiceService', level: 1000);
      _scheduleRestart(_errorRetryDelay);
    }
  }

  void _handleSpeechResult(result) {
    if (!_isListening || _targetName == null) return;

    try {
      final recognizedText = result.recognizedWords.toLowerCase();
      final targetNameLower = _targetName!.toLowerCase();

      if (recognizedText.isNotEmpty) {
        developer.log('Speech result: "$recognizedText"', name: 'VoiceService');

        // Check if the target name is detected with improved matching
        final isMatch = _isNameDetected(recognizedText, targetNameLower);

        if (isMatch) {
          developer.log('Target name detected: $recognizedText',
              name: 'VoiceService');
          _handleNameDetected(recognizedText);
        }
      }

      // If this is a final result, we don't automatically restart here
      // The status handler will take care of restarting
    } catch (e) {
      developer.log('Error handling speech result: $e',
          name: 'VoiceService', level: 1000);
    }
  }

  bool _isNameDetected(String recognizedText, String targetName) {
    // Multiple matching strategies for better detection

    // Direct substring match
    if (recognizedText.contains(targetName) ||
        targetName.contains(recognizedText)) {
      return true;
    }

    // Word-by-word matching
    final recognizedWords = recognizedText.split(' ');
    final targetWords = targetName.split(' ');

    for (String targetWord in targetWords) {
      for (String recognizedWord in recognizedWords) {
        if (recognizedWord.contains(targetWord) ||
            targetWord.contains(recognizedWord)) {
          return true;
        }
      }
    }

    // Fuzzy matching (simple Levenshtein-like approach)
    if (targetName.length >= 3 && recognizedText.length >= 3) {
      return _calculateSimilarity(recognizedText, targetName) > 0.7;
    }

    return false;
  }

  double _calculateSimilarity(String a, String b) {
    if (a == b) return 1.0;

    final shorter = a.length < b.length ? a : b;
    final longer = a.length < b.length ? b : a;

    if (longer.isEmpty) return 1.0;

    final editDistance = _levenshteinDistance(shorter, longer);
    return (longer.length - editDistance) / longer.length;
  }

  int _levenshteinDistance(String s1, String s2) {
    final matrix = List.generate(
      s1.length + 1,
      (i) => List.filled(s2.length + 1, 0),
    );

    for (int i = 0; i <= s1.length; i++) {
      matrix[i][0] = i;
    }

    for (int j = 0; j <= s2.length; j++) {
      matrix[0][j] = j;
    }

    for (int i = 1; i <= s1.length; i++) {
      for (int j = 1; j <= s2.length; j++) {
        final cost = s1[i - 1] == s2[j - 1] ? 0 : 1;
        matrix[i][j] = [
          matrix[i - 1][j] + 1,
          matrix[i][j - 1] + 1,
          matrix[i - 1][j - 1] + cost,
        ].reduce((a, b) => a < b ? a : b);
      }
    }

    return matrix[s1.length][s2.length];
  }

  Future<void> _handleNameDetected(String recognizedText) async {
    try {
      // Trigger vibration
      if (await Vibration.hasVibrator()) {
        Vibration.vibrate(duration: 1000);
      }

      // Show notification
      await NotificationHelper.showNotification(
        'Voice Detected! 🎯',
        'Someone called "$_targetName" - heard: "$recognizedText"',
      );

      // Log the detection
      developer.log(
          'Voice detection triggered - Name: $_targetName, Heard: $recognizedText',
          name: 'VoiceService');

      // Send event to app if it's running
      _service.invoke('name_detected', {
        'target_name': _targetName,
        'recognized_text': recognizedText,
        'timestamp': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      developer.log('Error handling name detection: $e',
          name: 'VoiceService', level: 1000);
    }
  }

  void _handleSpeechError(error) {
    developer.log('Speech recognition error: $error',
        name: 'VoiceService', level: 1000);

    if (_isListening) {
      _scheduleRestart(_errorRetryDelay);
    }
  }

  void _handleSpeechStatus(String status) {
    developer.log('Speech recognition status: $status', name: 'VoiceService');

    // Restart listening when the session ends
    if (status == 'done' || status == 'notListening') {
      if (_isListening) {
        _scheduleRestart(_restartDelay);
      }
    }
  }

  void _scheduleRestart(Duration delay) {
    _restartTimer?.cancel();
    _restartTimer = Timer(delay, () {
      if (_isListening) {
        developer.log('Restarting listening session after delay',
            name: 'VoiceService');
        _startListeningSession();
      }
    });
  }

  void _updateNotification(String title, String content) {
    if (_service is AndroidServiceInstance) {
      (_service as AndroidServiceInstance).setForegroundNotificationInfo(
        title: title,
        content: content,
      );
    }
  }

  void dispose() {
    _isListening = false;
    _restartTimer?.cancel();
    _keepAliveTimer?.cancel();
    _speechToText.stop();
    developer.log('Voice detector disposed', name: 'VoiceService');
  }
}
