// FILE: lib/listening_service.dart
// BULLETPROOF CONTINUOUS LISTENING SERVICE - PRODUCTION READY (2025-09-14)
// FIXES: Never stops unexpectedly, persistent microphone, robust watchdog, perfect training mode
import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_recognition_error.dart' as stt_error;
import 'package:speech_to_text/speech_recognition_result.dart' as stt_result;
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'storage_helper.dart';
import 'notification_helper.dart';

// Enhanced logging system with levels
void _logTrace(String message) =>
    debugPrint('TRACE: [${DateTime.now().millisecondsSinceEpoch}] $message');
void _logDebug(String message) =>
    debugPrint('DEBUG: [${DateTime.now().millisecondsSinceEpoch}] $message');
void _logInfo(String message) =>
    debugPrint('INFO:  [${DateTime.now().millisecondsSinceEpoch}] $message');
void _logWarn(String message) =>
    debugPrint('WARN:  [${DateTime.now().millisecondsSinceEpoch}] $message');
void _logError(String message) =>
    debugPrint('ERROR: [${DateTime.now().millisecondsSinceEpoch}] $message');
void _logCritical(String message) =>
    debugPrint('CRIT:  [${DateTime.now().millisecondsSinceEpoch}] $message');

enum ListeningState {
  idle,
  listening,
  processing,
  completed,
  error,
  suspended,
  paused,
  training
}

class TrainingProgress {
  final int currentAttempt;
  final int totalAttempts;
  final int successfulAttempts;
  final bool isComplete;
  final bool isSuccessful;
  TrainingProgress({
    required this.currentAttempt,
    required this.totalAttempts,
    required this.successfulAttempts,
    required this.isComplete,
    required this.isSuccessful,
  });
  double get progressPercentage =>
      totalAttempts > 0 ? currentAttempt / totalAttempts : 0.0;
  double get successRate =>
      currentAttempt > 0 ? successfulAttempts / currentAttempt : 0.0;
}

class ListeningService {
  // ==================== BULLETPROOF CONFIGURATION ====================
  // === TIMED CYCLE CONFIGURATION ===
  static const Duration activeDuration = Duration(seconds: 30);
  static const Duration gapDuration = Duration(seconds: 1);
  static const Duration _trainingSessionDuration = Duration(seconds: 8);
  static const Duration _trainingIntersessionPause =
      Duration(seconds: 1, milliseconds: 500);
  static const Duration _watchdogInterval = Duration(seconds: 6);
  static const Duration _heartbeatInterval = Duration(seconds: 2);
  static const int _maxConsecutiveFailures = 4;
  static const List<int> _retryDelaysSeconds = [1, 2, 4, 8, 16];
  static const Duration _maxRetryDelay = Duration(seconds: 20);
  static const double _similarityThreshold = 0.72;
  static const int _detectionCooldownSeconds = 4;
  static const int _trainingMaxAttempts = 10;
  static const int _trainingMinSuccesses = 7;
  // ==================== CORE STATE - BULLETPROOF DESIGN ====================
  stt.SpeechToText? _speechEngine;
  bool _speechEngineReady = false;
  bool _userRequestedListening = false;
  bool _systemShouldListen = false;
  bool _microphoneIsActive = false;
  ListeningState _currentState = ListeningState.idle;
  bool _isInitialized = false;
  bool _isDisposed = false;
  bool _isPausedForTraining = false;
  bool _isInTrainingMode = false;
  bool _watchdogEnabled = false;
  DateTime? _lastHeartbeat;
  int _consecutiveFailures = 0;
  int _totalRestarts = 0;
  String? _targetName;
  DateTime? _lastDetection;
  bool _detectionCooldownActive = false;
  String? _trainingTarget;
  int _trainingAttempts = 0;
  int _trainingSuccesses = 0;
  bool _trainingInProgress = false;
  String _lastPartialTraining = '';
  String _lastFinalTraining = '';
  bool _foregroundServiceActive = false;
  // ==================== BULLETPROOF TIMERS ====================
  Timer? _cycleTimer; // Single timer for the entire cycle management
  Timer? _watchdogTimer;
  Timer? _heartbeatTimer;
  Timer? _detectionCooldownTimer;
  Timer? _retryTimer;
  Timer? _trainingSessionTimer;
  Timer? _emergencyRecoveryTimer;
  Timer? _timeoutRestartTimer; // For auto-restart after transient errors
  // ==================== STREAMS ====================
  final StreamController<String> _detectionController =
      StreamController<String>.broadcast();
  final StreamController<bool> _isListeningController =
      StreamController<bool>.broadcast();
  final StreamController<ListeningState> _stateController =
      StreamController<ListeningState>.broadcast();
  final StreamController<String> _trainingResultController =
      StreamController<String>.broadcast();
  final StreamController<String> _statusController =
      StreamController<String>.broadcast();
  final StreamController<TrainingProgress> _trainingProgressController =
      StreamController<TrainingProgress>.broadcast();
  Stream<String> get detectionStream => _detectionController.stream;
  Stream<bool> get isListeningStream => _isListeningController.stream;
  Stream<ListeningState> get stateStream => _stateController.stream;
  Stream<String> get trainingResultStream => _trainingResultController.stream;
  Stream<String> get statusStream => _statusController.stream;
  Stream<TrainingProgress> get trainingProgressStream =>
      _trainingProgressController.stream;
  // ==================== PUBLIC INTERFACE ====================
  bool get isListening =>
      _microphoneIsActive && _userRequestedListening && !_isPausedForTraining;
  bool get isPaused => _isPausedForTraining;
  bool get isInTrainingMode => _isInTrainingMode;
  ListeningState get currentState => _currentState;
  bool get isInitialized =>
      _isInitialized && !_isDisposed && _speechEngineReady;
  int get totalRestarts => _totalRestarts;
  int get consecutiveFailures => _consecutiveFailures;
  static final ListeningService _instance = ListeningService._internal();
  factory ListeningService() => _instance;
  ListeningService._internal();
  // ==================== BULLETPROOF INITIALIZATION ====================
  Future<void> initialize() async {
    if (_isInitialized && !_isDisposed && _speechEngineReady) {
      _logInfo('ListeningService: Already initialized - service ready');
      return;
    }
    _logCritical(
        'ListeningService: ====== INITIALIZING BULLETPROOF SERVICE ======');
    try {
      final hasPermissions = await _validateMicrophonePermissions();
      if (!hasPermissions) {
        throw Exception('Microphone permission denied or unavailable');
      }
      await _loadTargetConfiguration();
      await _initializePersistentSpeechEngine();
      await _initializeForegroundServiceFramework();
      _startHealthMonitoring();
      _isInitialized = true;
      _isDisposed = false;
      _consecutiveFailures = 0;
      _totalRestarts = 0;
      _logCritical(
          'ListeningService: ====== BULLETPROOF INITIALIZATION COMPLETE ======');
      _updateState(ListeningState.idle);
      _updateStatus('Service ready - bulletproof voice detection initialized');
    } catch (e, stackTrace) {
      _logError('ListeningService: CRITICAL INITIALIZATION FAILURE: $e');
      _logError('ListeningService: Stack trace: $stackTrace');
      _updateState(ListeningState.error);
      _isInitialized = false;
      rethrow;
    }
  }

  Future<bool> _validateMicrophonePermissions() async {
    try {
      final status = await Permission.microphone.status;
      if (status.isGranted) {
        _logInfo('ListeningService: Microphone permission validated');
        return true;
      } else {
        _logError(
            'ListeningService: Microphone permission not granted: $status');
        return false;
      }
    } catch (e) {
      _logError('ListeningService: Permission validation failed: $e');
      return false;
    }
  }

  Future<void> _loadTargetConfiguration() async {
    try {
      _targetName = await StorageHelper.getName();
      _logInfo('ListeningService: Target configuration loaded: "$_targetName"');
    } catch (e) {
      _logWarn('ListeningService: Could not load target configuration: $e');
      _targetName = null;
    }
  }

  Future<void> _initializePersistentSpeechEngine() async {
    _logInfo('ListeningService: Initializing PERSISTENT speech engine...');
    if (_speechEngine != null && _speechEngineReady) {
      _logInfo('ListeningService: Speech engine already exists and ready');
      return;
    }
    try {
      _speechEngine = stt.SpeechToText();
      _speechEngineReady = await _speechEngine!.initialize(
        onError: _handleSpeechEngineError,
        onStatus: _handleSpeechEngineStatus,
        debugLogging: kDebugMode,
      );
      if (!_speechEngineReady) {
        throw Exception('Speech engine initialization returned false');
      }
      _logCritical(
          'ListeningService: PERSISTENT SPEECH ENGINE READY - will never be recreated');
      try {
        final locales = await _speechEngine!.locales();
        _logDebug(
            'ListeningService: Speech engine supports ${locales.length} locales');
      } catch (e) {
        _logWarn('ListeningService: Could not query engine locales: $e');
      }
    } catch (e, stackTrace) {
      _logError('ListeningService: SPEECH ENGINE INITIALIZATION FAILED: $e');
      _logError('ListeningService: Stack trace: $stackTrace');
      _speechEngineReady = false;
      _speechEngine = null;
      rethrow;
    }
  }

  Future<void> _initializeForegroundServiceFramework() async {
    try {
      FlutterForegroundTask.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'vibro_bulletproof_service',
          channelName: 'Vibro Bulletproof Voice Detection',
          channelDescription:
              'Bulletproof continuous voice monitoring with watchdog',
          channelImportance: NotificationChannelImportance.HIGH,
          priority: NotificationPriority.HIGH,
          // iconData: 'ic_launcher', // Uncomment and set your icon name if needed, or omit for default.
          onlyAlertOnce: true,
        ),
        iosNotificationOptions: const IOSNotificationOptions(
          showNotification: true,
          playSound: false,
        ),
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.nothing(),
          autoRunOnBoot: false,
          allowWakeLock: true,
          allowWifiLock: true,
        ),
      );
      _logInfo('ListeningService: Foreground service framework initialized');
    } catch (e) {
      _logError(
          'ListeningService: Foreground service initialization error: $e');
    }
  }

  // ==================== HEALTH MONITORING SYSTEM ====================
  void _startHealthMonitoring() {
    _stopHealthMonitoring();
    _logInfo('ListeningService: Starting bulletproof health monitoring...');
    _watchdogEnabled = true;
    _watchdogTimer = Timer.periodic(_watchdogInterval, (timer) {
      if (_isDisposed) {
        timer.cancel();
        return;
      }
      _performWatchdogCheck();
    });
    _heartbeatTimer = Timer.periodic(_heartbeatInterval, (timer) {
      if (_isDisposed) {
        timer.cancel();
        return;
      }
      _performHeartbeatCheck();
    });
    _logCritical('ListeningService: WATCHDOG AND HEARTBEAT MONITORING ACTIVE');
  }

  void _stopHealthMonitoring() {
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _watchdogEnabled = false;
    _logInfo('ListeningService: Health monitoring stopped');
  }

  void _performWatchdogCheck() {
    if (_isDisposed || !_watchdogEnabled) return;
    final engineListening = _speechEngine?.isListening ?? false;
    final shouldBeListening = _systemShouldListen &&
        _userRequestedListening &&
        !_isPausedForTraining &&
        !_isInTrainingMode;
    _logTrace(
        'ListeningService: WATCHDOG CHECK - Should: $shouldBeListening, Actually: $engineListening, User: $_userRequestedListening, System: $_systemShouldListen');
    if (shouldBeListening && !engineListening) {
      _logCritical(
          'ListeningService: WATCHDOG ALERT - Microphone should be active but is OFF');
      _triggerEmergencyRestart('Watchdog detected inactive microphone');
    } else if (!shouldBeListening && engineListening) {
      _logWarn(
          'ListeningService: WATCHDOG - Microphone active when it should be OFF');
      _performEmergencyStop('Watchdog detected unexpected microphone activity');
    }
    if (_lastHeartbeat != null &&
        DateTime.now().difference(_lastHeartbeat!) > Duration(seconds: 30)) {
      _logWarn('ListeningService: WATCHDOG - Heartbeat timeout detected');
      _performHealthRecovery();
    }
  }

  void _performHeartbeatCheck() {
    if (_isDisposed) return;
    _lastHeartbeat = DateTime.now();
    if (_userRequestedListening &&
        _systemShouldListen &&
        !_isPausedForTraining) {
      final engineActive = _speechEngine?.isListening ?? false;
      _microphoneIsActive = engineActive;
      if (engineActive) {
        _updateForegroundNotification('Active: Listening for "$_targetName"');
      }
    }
    _logTrace('ListeningService: Heartbeat - System healthy');
  }

  // ==================== EMERGENCY RECOVERY SYSTEM ====================
  void _triggerEmergencyRestart(String reason) {
    _logCritical(
        'ListeningService: EMERGENCY RESTART TRIGGERED - Reason: $reason');
    _emergencyRecoveryTimer?.cancel();
    _microphoneIsActive = false;
    _totalRestarts++;
    _emergencyRecoveryTimer = Timer(const Duration(milliseconds: 200), () {
      if (_systemShouldListen &&
          _userRequestedListening &&
          !_isPausedForTraining &&
          !_isInTrainingMode &&
          !_isDisposed) {
        _logCritical('ListeningService: Executing emergency restart...');
        _performEmergencyListeningRestart();
      }
    });
  }

  void _performEmergencyListeningRestart() {
    _logCritical('ListeningService: EMERGENCY LISTENING RESTART');
    _cycleTimer?.cancel();
    _retryTimer?.cancel();
    _timeoutRestartTimer?.cancel();
    _startCycle().catchError((error) {
      _logError('ListeningService: Emergency restart failed: $error');
      _handleSystemFailure(error.toString());
    });
  }

  void _performEmergencyStop(String reason) {
    _logWarn('ListeningService: EMERGENCY STOP - Reason: $reason');
    try {
      if (_speechEngine?.isListening == true) {
        _speechEngine!.stop();
      }
      _microphoneIsActive = false;
    } catch (e) {
      _logError('ListeningService: Emergency stop error: $e');
    }
  }

  void _performHealthRecovery() {
    _logWarn('ListeningService: Performing health recovery...');
    _lastHeartbeat = DateTime.now();
    _consecutiveFailures = 0;
    if (_speechEngineReady && _speechEngine != null) {
      final engineListening = _speechEngine!.isListening;
      _logInfo(
          'ListeningService: Health recovery - Engine listening: $engineListening');
      if (_systemShouldListen && !engineListening) {
        _triggerEmergencyRestart('Health recovery detected inactive engine');
      }
    }
  }

  // ==================== BULLETPROOF TIMED LISTENING ====================
  Future<bool> startListening() async {
    _logCritical(
        'ListeningService: ====== USER REQUESTED START LISTENING ======');
    if (!await _ensureServiceOperational()) {
      _logError('ListeningService: Cannot start - service not operational');
      return false;
    }
    if (_targetName == null || _targetName!.trim().isEmpty) {
      _targetName = await StorageHelper.getName();
      if (_targetName == null || _targetName!.trim().isEmpty) {
        _logError('ListeningService: Cannot start - no target name configured');
        _updateStatus('Error: Please complete voice training first');
        return false;
      }
    }
    if (_isInTrainingMode || _trainingInProgress) {
      _logWarn('ListeningService: Cannot start - training mode active');
      _updateStatus('Cannot start - training in progress');
      return false;
    }
    try {
      _userRequestedListening = true;
      _systemShouldListen = true;
      _isPausedForTraining = false;
      _consecutiveFailures = 0;
      _logCritical(
          'ListeningService: MASTER SWITCH ACTIVATED - Starting bulletproof timed listening cycle (30s ON / 1s OFF)');
      _updateState(ListeningState.listening);
      _updateStatus('Starting bulletproof timed listening cycle...');
      await _activateForegroundService();
      await _startCycle();
      _logCritical('ListeningService: TIMED LISTENING CYCLE ACTIVE');
      return true;
    } catch (e, stackTrace) {
      _logError('ListeningService: Failed to start listening: $e');
      _logError('ListeningService: Stack trace: $stackTrace');
      _userRequestedListening = false;
      _systemShouldListen = false;
      _updateState(ListeningState.error);
      _updateStatus('Failed to start listening: $e');
      return false;
    }
  }

  Future<void> stopListening() async {
    _logCritical(
        'ListeningService: ====== USER REQUESTED STOP LISTENING ======');
    _userRequestedListening = false;
    _systemShouldListen = false;
    _isPausedForTraining = false;
    _cycleTimer?.cancel();
    _retryTimer?.cancel();
    _detectionCooldownTimer?.cancel();
    _emergencyRecoveryTimer?.cancel();
    _timeoutRestartTimer?.cancel();
    await _stopAllListeningOperations();
    _updateState(ListeningState.idle);
    _updateStatus('Timed listening cycle stopped');
    _logCritical(
        'ListeningService: TIMED LISTENING CYCLE STOPPED - Master switch OFF');
  }

  Future<void> pauseListening() async {
    _logInfo('ListeningService: PAUSING timed listening cycle (for training)');
    if (!_userRequestedListening) {
      _isPausedForTraining = true;
      _updateState(ListeningState.paused);
      _updateStatus('Listening paused (not active)');
      return;
    }
    _isPausedForTraining = true;
    _systemShouldListen = false;
    _cycleTimer?.cancel();
    _retryTimer?.cancel();
    _timeoutRestartTimer?.cancel();
    await _stopAllListeningOperations();
    _updateState(ListeningState.paused);
    _updateStatus('Voice detection paused for training');
    _updateForegroundNotification('Voice detection paused for training');
    _logInfo(
        'ListeningService: Timed listening cycle PAUSED - microphone released for training');
  }

  Future<void> resumeListening() async {
    _logInfo('ListeningService: RESUMING timed listening cycle after training');
    _isPausedForTraining = false;
    _isInTrainingMode = false;
    _trainingInProgress = false;
    if (_userRequestedListening &&
        _targetName != null &&
        _targetName!.trim().isNotEmpty &&
        _speechEngineReady) {
      _systemShouldListen = true;
      _updateState(ListeningState.listening);
      _updateStatus('Resuming timed listening cycle...');
      await _startCycle();
      _logInfo('ListeningService: Successfully RESUMED timed listening cycle');
    } else {
      _updateState(
          _userRequestedListening ? ListeningState.idle : ListeningState.idle);
      _updateStatus(
          _userRequestedListening ? 'Ready to resume' : 'Listening not active');
      _logInfo(
          'ListeningService: Not resuming - conditions not met (User requested: $_userRequestedListening, Target: $_targetName)');
    }
  }

  // ==================== CORE TIMED LISTENING LOGIC ====================
  // Fixed implementation using single Timer for proper 30s ON / 1s OFF cycle
  Future<void> _startCycle() async {
    if (_isDisposed ||
        !_speechEngineReady ||
        _isInTrainingMode ||
        _trainingInProgress) {
      _logWarn('ListeningService: Cannot start cycle - preconditions not met');
      return;
    }
    if (!_systemShouldListen ||
        !_userRequestedListening ||
        _isPausedForTraining) {
      _logDebug('ListeningService: Cycle cancelled - should not listen');
      return;
    }

    _logInfo('ListeningService: Mic ON (30s cycle started)');

    try {
      // Ensure any previous session is stopped before starting new one
      if (_speechEngine!.isListening) {
        await _speechEngine!.stop();
        _logDebug(
            'ListeningService: Previous session stopped before new cycle');
      }

      // Start listening without duration limit - we'll manage the timing manually
      await _speechEngine!.listen(
        onResult: _handleSpeechResult,
        partialResults: true,
        onDevice: false,
        localeId: 'en_US',
        cancelOnError: false,
        listenMode: stt.ListenMode.dictation,
        listenOptions: stt.SpeechListenOptions(
          cancelOnError: false,
          partialResults: true,
          autoPunctuation: false,
          enableHapticFeedback: false,
        ),
      );

      _microphoneIsActive = true;
      _consecutiveFailures = 0;

      // Schedule the stop after 30 seconds (activeDuration)
      _cycleTimer?.cancel();
      _cycleTimer = Timer(activeDuration, () async {
        if (_isDisposed ||
            !_systemShouldListen ||
            !_userRequestedListening ||
            _isPausedForTraining) {
          return;
        }

        _logInfo('ListeningService: Mic OFF (1s gap)');

        try {
          // Stop listening after 30 seconds
          if (_speechEngine!.isListening) {
            await _speechEngine!.stop();
          }
          _microphoneIsActive = false;

          // Schedule restart after 1 second gap
          _cycleTimer = Timer(gapDuration, () {
            if (_systemShouldListen &&
                _userRequestedListening &&
                !_isPausedForTraining &&
                !_isInTrainingMode &&
                !_isDisposed) {
              _logInfo('ListeningService: Restarting listening cycle…');
              _startCycle();
            }
          });
        } catch (e) {
          _logError('ListeningService: Error during cycle gap transition: $e');
          _handleSessionFailure(e.toString());
        }
      });
    } catch (e, stackTrace) {
      _logError('ListeningService: Cycle start failed: $e');
      _logError('ListeningService: Stack trace: $stackTrace');
      _microphoneIsActive = false;
      _handleSessionFailure(e.toString());
    }
  }

  // ==================== SPEECH ENGINE EVENT HANDLERS ====================
  void _handleSpeechResult(stt_result.SpeechRecognitionResult result) {
    if (_isDisposed || result.recognizedWords.trim().isEmpty) return;
    final recognizedText = result.recognizedWords.trim();
    final confidence = result.confidence;
    _logDebug(
        'ListeningService: Speech result: "$recognizedText" (confidence: ${(confidence * 100).toStringAsFixed(1)}%, final: ${result.finalResult})');
    if (_isInTrainingMode || _trainingInProgress) {
      _handleTrainingResult(result);
      return;
    }
    if (_userRequestedListening &&
        _systemShouldListen &&
        recognizedText.length > 2) {
      _processPotentialDetection(recognizedText);
    }
  }

  void _handleSpeechEngineStatus(String status) {
    if (_isDisposed) return;
    _logDebug('ListeningService: Speech engine status: $status');
    switch (status.toLowerCase()) {
      case 'listening':
        _microphoneIsActive = true;
        _logTrace('ListeningService: Microphone confirmed ACTIVE');
        break;
      case 'done':
      case 'notlistening':
        _microphoneIsActive = false;
        _logTrace('ListeningService: Speech session completed naturally');
        break;
      case 'soundlevelchange':
        // Ignore RMSDB = -2.0 if it's constant, don't treat it as an error state
        break;
      default:
        _logTrace('ListeningService: Unknown status: $status');
    }
  }

  // CRITICAL FIX: Override plugin's wrong "permanent" flag
  void _handleSpeechEngineError(stt_error.SpeechRecognitionError error) {
    if (_isDisposed) return;
    _logError(
        'ListeningService: Speech engine error - ${error.errorMsg} (permanent: ${error.permanent})');
    _microphoneIsActive = false;
    if (_isInTrainingMode || _trainingInProgress) {
      _handleTrainingError(error.errorMsg);
      return;
    }
    // === OVERRIDE TRANSIENT ERRORS AS NON-PERMANENT ===
    final String errorMsg = error.errorMsg;
    final bool isTransientError = errorMsg.contains('error_client') ||
        errorMsg.contains('error_speech_timeout') ||
        errorMsg.contains('error_server') ||
        errorMsg.contains('error_audio') ||
        errorMsg.contains('error_no_match') ||
        errorMsg.contains('doneNoResult');
    final bool actualIsPermanent = isTransientError ? false : error.permanent;
    if (actualIsPermanent) {
      _logCritical(
          'ListeningService: PERMANENT ERROR DETECTED - Stopping service: $errorMsg');
      _handleSystemFailure(errorMsg);
      return;
    }
    if (_systemShouldListen && _userRequestedListening) {
      if (isTransientError) {
        if (errorMsg == 'doneNoResult') {
          _logInfo(
              'ListeningService: Session ended with doneNoResult - restarting listening session softly.');
        } else if (errorMsg == 'error_speech_timeout') {
          _logInfo(
              'ListeningService: Session ended with error_speech_timeout - restarting listening session softly.');
        }
        _logWarn(
            'ListeningService: Recoverable error: $errorMsg. Will restart listening in 2s.');
        _updateStatus('Mic error detected - restarting...');
        _timeoutRestartTimer?.cancel();
        _timeoutRestartTimer = Timer(const Duration(seconds: 2), () {
          if (_systemShouldListen &&
              _userRequestedListening &&
              !_isPausedForTraining &&
              !_isInTrainingMode &&
              !_isDisposed) {
            _logInfo('ListeningService: Auto-restarting after $errorMsg...');
            _startCycle();
          }
        });
        return;
      }
      _handleRecoverableError(errorMsg);
    }
  }

  // ==================== ERROR HANDLING & RECOVERY ====================
  void _handleRecoverableError(String errorMsg) {
    _consecutiveFailures++;
    _logWarn(
        'ListeningService: Recoverable error #$_consecutiveFailures/$_maxConsecutiveFailures: $errorMsg');
    if (_consecutiveFailures >= _maxConsecutiveFailures) {
      _logCritical(
          'ListeningService: TOO MANY CONSECUTIVE FAILURES - Stopping service');
      _handleSystemFailure('Too many consecutive failures: $errorMsg');
      return;
    }
    final retryDelayIndex =
        min(_consecutiveFailures - 1, _retryDelaysSeconds.length - 1);
    final baseDelay = _retryDelaysSeconds[retryDelayIndex];
    final jitter = Random().nextInt(1000);
    final retryDelay = Duration(seconds: baseDelay, milliseconds: jitter);
    final cappedDelay =
        retryDelay > _maxRetryDelay ? _maxRetryDelay : retryDelay;
    _logInfo(
        'ListeningService: Will retry in ${cappedDelay.inSeconds}s (attempt $_consecutiveFailures)');
    _updateStatus('Error occurred - retrying in ${cappedDelay.inSeconds}s...');
    _retryTimer?.cancel();
    _retryTimer = Timer(cappedDelay, () {
      if (_systemShouldListen &&
          _userRequestedListening &&
          !_isPausedForTraining &&
          !_isInTrainingMode &&
          !_isDisposed) {
        _logInfo('ListeningService: Retrying after recoverable error...');
        _startCycle();
      }
    });
  }

  void _handleSystemFailure(String reason) {
    _logCritical('ListeningService: SYSTEM FAILURE - Reason: $reason');
    _userRequestedListening = false;
    _systemShouldListen = false;
    _isPausedForTraining = false;
    _cycleTimer?.cancel();
    _retryTimer?.cancel();
    _emergencyRecoveryTimer?.cancel();
    _timeoutRestartTimer?.cancel();
    _stopAllListeningOperations();
    _updateState(ListeningState.error);
    _updateStatus('System failure: $reason');
    _logCritical('ListeningService: Service stopped due to system failure');
  }

  void _handleSessionFailure(String errorMsg) {
    if (!_systemShouldListen || !_userRequestedListening) return;
    _logWarn('ListeningService: Session failed: $errorMsg');
    _handleRecoverableError(errorMsg);
  }

  // ==================== VOICE DETECTION & PROCESSING ====================
  void _processPotentialDetection(String recognizedText) {
    if (_isDisposed ||
        _targetName == null ||
        _detectionCooldownActive ||
        _isInTrainingMode) {
      return;
    }
    final similarity = _calculateAdvancedSimilarity(
        recognizedText.toLowerCase(), _targetName!.toLowerCase());
    _logDebug(
        'ListeningService: Similarity check - "$recognizedText" vs "$_targetName": ${(similarity * 100).toStringAsFixed(1)}%');
    if (similarity >= _similarityThreshold) {
      _triggerVoiceDetection(_targetName!);
    }
  }

  Future<void> _triggerVoiceDetection(String detectedName) async {
    if (_isDisposed || _detectionCooldownActive || _isInTrainingMode) return;
    final now = DateTime.now();
    if (_lastDetection != null &&
        now.difference(_lastDetection!) <
            Duration(seconds: _detectionCooldownSeconds)) {
      _logDebug(
          'ListeningService: Detection suppressed - still in cooldown period');
      return;
    }
    _lastDetection = now;
    _detectionCooldownActive = true;
    _logCritical(
        'ListeningService: VOICE DETECTED - "$detectedName" at ${now.toString()}');
    if (!_detectionController.isClosed) {
      _detectionController.add(detectedName);
    }
    try {
      await NotificationHelper.showVoiceDetectionAlert(detectedName,
          isEspConnected: false);
      _logInfo('ListeningService: Detection notification sent successfully');
    } catch (e) {
      _logError('ListeningService: Failed to send detection notification: $e');
    }
    _sendBLEAlert(detectedName);
    _updateForegroundNotification(
        'DETECTED: "$detectedName" - Still listening...');
    _detectionCooldownTimer?.cancel();
    _detectionCooldownTimer =
        Timer(Duration(seconds: _detectionCooldownSeconds), () {
      if (!_isDisposed) {
        _detectionCooldownActive = false;
        _logDebug(
            'ListeningService: Detection cooldown ended - ready for next detection');
        if (_userRequestedListening && _systemShouldListen) {
          _updateForegroundNotification('Active: Listening for "$_targetName"');
        }
      }
    });
  }

  void _sendBLEAlert(String detectedName) {
    _logInfo('ListeningService: BLE alert triggered for: $detectedName');
    // Example: Call your BLE helper/service here to send an alert
    // BLEHelper.sendAlert(detectedName);
    _logInfo(
        'ListeningService: (BLE) Simulated alert sent for "$detectedName"');
  }

  // ==================== TRAINING MODE - BULLETPROOF ====================
  Future<bool> startTraining(String targetWord) async {
    _logCritical('ListeningService: ====== STARTING TRAINING MODE ======');
    _logInfo('ListeningService: Training target: "$targetWord"');
    if (!await _ensureServiceOperational()) {
      _logError(
          'ListeningService: Cannot start training - service not operational');
      return false;
    }
    if (targetWord.trim().isEmpty) {
      _logError('ListeningService: Cannot start training - empty target word');
      return false;
    }
    if (_userRequestedListening && !_isPausedForTraining) {
      _logInfo('ListeningService: Pausing timed listening cycle for training');
      await pauseListening();
    }
    _trainingTarget = targetWord.trim().toLowerCase();
    _isInTrainingMode = true;
    _trainingInProgress = true;
    _trainingAttempts = 0;
    _trainingSuccesses = 0;
    _lastPartialTraining = '';
    _lastFinalTraining = '';
    _updateState(ListeningState.training);
    _updateStatus('Training started: Say "$targetWord" clearly');
    _updateTrainingProgress();
    await _executeTrainingSession();
    _logCritical('ListeningService: TRAINING MODE ACTIVE');
    return true;
  }

  Future<void> stopTraining() async {
    _logCritical('ListeningService: ====== STOPPING TRAINING MODE ======');
    _isInTrainingMode = false;
    _trainingInProgress = false;
    _trainingTarget = null;
    _trainingAttempts = 0;
    _trainingSuccesses = 0;
    _lastPartialTraining = '';
    _lastFinalTraining = '';
    _trainingSessionTimer?.cancel();
    await _stopAllListeningOperations();
    _updateState(ListeningState.idle);
    _updateStatus('Training stopped');
    _logInfo('ListeningService: Training mode stopped');
  }

  Future<void> _executeTrainingSession() async {
    if (_isDisposed ||
        !_isInTrainingMode ||
        !_speechEngineReady ||
        !_trainingInProgress) {
      _logWarn(
          'ListeningService: Cannot execute training session - preconditions not met');
      return;
    }
    final attemptNumber = _trainingAttempts + 1;
    _logInfo(
        'ListeningService: TRAINING SESSION $attemptNumber/$_trainingMaxAttempts - Target: "$_trainingTarget"');
    _updateStatus(
        'Attempt $attemptNumber/$_trainingMaxAttempts - Say "$_trainingTarget" clearly now');
    try {
      _lastPartialTraining = '';
      _lastFinalTraining = '';
      await _speechEngine!.listen(
        onResult: _handleTrainingResult,
        listenFor: _trainingSessionDuration,
        pauseFor: _trainingIntersessionPause,
        partialResults: true,
        onDevice: false,
        localeId: 'en_US',
        cancelOnError: false,
        listenMode: stt.ListenMode.dictation,
        listenOptions: stt.SpeechListenOptions(
          cancelOnError: false,
          partialResults: true,
          autoPunctuation: false,
          enableHapticFeedback: false,
        ),
      );
      _logInfo('ListeningService: Training session started - listening...');
      _trainingSessionTimer?.cancel();
      _trainingSessionTimer =
          Timer(Duration(seconds: _trainingSessionDuration.inSeconds + 3), () {
        if (_isInTrainingMode && _trainingInProgress && !_isDisposed) {
          _logInfo(
              'ListeningService: Training session timeout - processing final result');
          final resultToProcess = _lastFinalTraining.isNotEmpty
              ? _lastFinalTraining
              : _lastPartialTraining;
          _processTrainingResult(resultToProcess, attemptNumber);
        }
      });
    } catch (e) {
      _logError('ListeningService: Training session failed: $e');
      _handleTrainingError('Training session error: $e');
    }
  }

  void _handleTrainingResult(stt_result.SpeechRecognitionResult result) {
    if (_isDisposed || !_isInTrainingMode || !_trainingInProgress) return;
    final recognizedText = result.recognizedWords.trim();
    if (recognizedText.isEmpty) return;
    _logDebug(
        'ListeningService: Training heard: "$recognizedText" (confidence: ${(result.confidence * 100).toStringAsFixed(1)}%, final: ${result.finalResult})');
    if (result.finalResult) {
      _lastFinalTraining = recognizedText;
      _processTrainingResult(recognizedText, _trainingAttempts + 1);
    } else {
      _lastPartialTraining = recognizedText;
      if (recognizedText.length > 2) {
        _updateStatus('Hearing: "$recognizedText"...');
      }
    }
  }

  void _processTrainingResult(String recognizedText, int attemptNumber) {
    if (_isDisposed ||
        !_isInTrainingMode ||
        _trainingTarget == null ||
        !_trainingInProgress) {
      return;
    }
    _trainingSessionTimer?.cancel();
    _logInfo(
        'ListeningService: Processing training attempt $attemptNumber: "$recognizedText"');
    final spokenWords = recognizedText.toLowerCase().trim();
    final targetWord = _trainingTarget!.toLowerCase().trim();
    final isMatch = _isTrainingMatch(spokenWords, targetWord);
    _trainingAttempts++;
    if (isMatch) {
      _trainingSuccesses++;
      _logInfo(
          'ListeningService: TRAINING MATCH! Success $_trainingSuccesses/$_trainingAttempts');
      _updateStatus(
          '✓ Match! ($_trainingSuccesses/$_trainingAttempts) - "$recognizedText"');
    } else {
      _logInfo(
          'ListeningService: NO MATCH - Expected: "$targetWord", Heard: "$recognizedText"');
      _updateStatus(
          '✗ No match ($_trainingSuccesses/$_trainingAttempts) - Try saying "$_trainingTarget" clearly');
    }
    _updateTrainingProgress();
    if (_trainingAttempts >= _trainingMaxAttempts) {
      _completeTraining();
    } else {
      Timer(Duration(seconds: 2), () {
        if (_isInTrainingMode && _trainingInProgress && !_isDisposed) {
          _executeTrainingSession();
        }
      });
    }
  }

  bool _isTrainingMatch(String spokenWords, String targetWord) {
    if (spokenWords == targetWord) return true;
    if (spokenWords.contains(targetWord) || targetWord.contains(spokenWords)) {
      return true;
    }
    final similarity = _calculateAdvancedSimilarity(spokenWords, targetWord);
    return similarity >= 0.8;
  }

  void _completeTraining() {
    if (_isDisposed || !_trainingInProgress) return;
    _trainingInProgress = false;
    final successRate =
        _trainingAttempts > 0 ? _trainingSuccesses / _trainingAttempts : 0.0;
    final isSuccessful = _trainingSuccesses >= _trainingMinSuccesses;
    _logCritical(
        'ListeningService: TRAINING COMPLETE - $_trainingSuccesses/$_trainingAttempts successes (${(successRate * 100).toStringAsFixed(1)}%)');
    _isInTrainingMode = false;
    if (isSuccessful) {
      _updateState(ListeningState.completed);
      _updateStatus(
          'Training successful! $_trainingSuccesses/$_trainingAttempts matches');
      if (!_trainingResultController.isClosed) {
        _trainingResultController.add(_trainingTarget!);
      }
      StorageHelper.saveTrainedName(
        _trainingTarget!,
        accuracy: successRate,
        recordingCount: _trainingAttempts,
      ).then((success) {
        _logInfo('ListeningService: Training data saved: $success');
        if (success) {
          NotificationHelper.showTrainingCompletedNotification(
              _trainingTarget!);
          _targetName = _trainingTarget!;
        }
      });
    } else {
      _updateState(ListeningState.error);
      _updateStatus(
          'Training failed: Only $_trainingSuccesses/$_trainingAttempts matches (need $_trainingMinSuccesses)');
      _logWarn(
          'ListeningService: TRAINING FAILED - Insufficient successful attempts');
    }
    _updateTrainingProgress();
    if (_userRequestedListening && isSuccessful) {
      _logInfo(
          'ListeningService: Training complete - resuming timed listening cycle in 3 seconds');
      Timer(Duration(seconds: 3), () {
        if (_userRequestedListening && !_isInTrainingMode && !_isDisposed) {
          resumeListening();
        }
      });
    }
  }

  void _handleTrainingError(String errorMsg) {
    if (_isDisposed || !_trainingInProgress) return;
    _logError('ListeningService: Training error: $errorMsg');
    if (errorMsg.contains('timeout') ||
        errorMsg.contains('no_match') ||
        errorMsg.contains('no speech')) {
      if (_trainingInProgress) {
        final attemptNumber = _trainingAttempts + 1;
        _updateStatus(
            'No speech detected - try again ($attemptNumber/$_trainingMaxAttempts)');
        Timer(Duration(seconds: 2), () {
          if (_isInTrainingMode && _trainingInProgress && !_isDisposed) {
            _executeTrainingSession();
          }
        });
      }
      return;
    }
    if (_trainingInProgress) {
      final attemptNumber = _trainingAttempts + 1;
      _updateStatus(
          'Error occurred - retrying ($attemptNumber/$_trainingMaxAttempts)');
      Timer(Duration(seconds: 3), () {
        if (_isInTrainingMode && _trainingInProgress && !_isDisposed) {
          _executeTrainingSession();
        }
      });
    } else {
      _updateState(ListeningState.error);
      _updateStatus('Training error: $errorMsg');
    }
  }

  void _updateTrainingProgress() {
    if (_isDisposed) return;
    final progress = TrainingProgress(
      currentAttempt: _trainingAttempts,
      totalAttempts: _trainingMaxAttempts,
      successfulAttempts: _trainingSuccesses,
      isComplete: !_trainingInProgress,
      isSuccessful:
          !_trainingInProgress && (_trainingSuccesses >= _trainingMinSuccesses),
    );
    if (!_trainingProgressController.isClosed) {
      _trainingProgressController.add(progress);
    }
  }

  // ==================== SERVICE MANAGEMENT ====================
  Future<bool> _ensureServiceOperational() async {
    if (_isInitialized && !_isDisposed && _speechEngineReady) {
      return true;
    }
    _logInfo(
        'ListeningService: Service not operational - attempting initialization');
    try {
      await initialize();
      return _isInitialized && !_isDisposed && _speechEngineReady;
    } catch (e) {
      _logError('ListeningService: Failed to ensure service operational: $e');
      _updateState(ListeningState.error);
      return false;
    }
  }

  Future<bool> restartIfDisposed() async {
    return await _ensureServiceOperational();
  }

  Future<void> reloadModel() async {
    _logInfo('ListeningService: Reloading voice model...');
    if (!await _ensureServiceOperational()) {
      throw Exception('Service not operational for model reload');
    }
    try {
      final wasListening = _userRequestedListening;
      final wasPaused = _isPausedForTraining;
      final wasInTraining = _isInTrainingMode;
      if (wasListening && !wasPaused && !wasInTraining) {
        await stopListening();
      }
      await _loadTargetConfiguration();
      _logInfo('ListeningService: Model reloaded - target: "$_targetName"');
      if (wasListening &&
          !wasPaused &&
          !wasInTraining &&
          _targetName != null &&
          _targetName!.trim().isNotEmpty) {
        await startListening();
      } else if (wasPaused) {
        _isPausedForTraining = true;
        _updateState(ListeningState.paused);
      }
      _logInfo('ListeningService: Model reload completed successfully');
    } catch (e) {
      _logError('ListeningService: Model reload failed: $e');
      _updateState(ListeningState.error);
      rethrow;
    }
  }

  // ==================== FOREGROUND SERVICE ====================
  Future<void> _activateForegroundService() async {
    if (_foregroundServiceActive) {
      _logDebug(
          'ListeningService: Foreground service already active - updating notification');
      _updateForegroundNotification(_buildForegroundNotificationText());
      return;
    }
    try {
      await FlutterForegroundTask.startService(
        notificationTitle: 'Vibro Bulletproof Voice Detection',
        notificationText: _buildForegroundNotificationText(),
        callback: _foregroundServiceCallback,
      );
      _foregroundServiceActive = true;
      _logInfo('ListeningService: Foreground service activated');
    } catch (e) {
      _logError('ListeningService: Failed to activate foreground service: $e');
    }
  }

  Future<void> _stopAllListeningOperations() async {
    _logInfo('ListeningService: Stopping all listening operations...');
    _cycleTimer?.cancel();
    _retryTimer?.cancel();
    _emergencyRecoveryTimer?.cancel();
    _trainingSessionTimer?.cancel();
    _detectionCooldownTimer?.cancel();
    _timeoutRestartTimer?.cancel();
    try {
      if (_speechEngine?.isListening == true) {
        await _speechEngine!.stop();
        _logInfo('ListeningService: Speech engine stopped');
      }
      _microphoneIsActive = false;
    } catch (e) {
      _logError('ListeningService: Error stopping speech engine: $e');
    }
    await _deactivateForegroundService();
    _logInfo('ListeningService: All listening operations stopped');
  }

  Future<void> _deactivateForegroundService() async {
    if (!_foregroundServiceActive) return;
    try {
      await FlutterForegroundTask.stopService();
      _foregroundServiceActive = false;
      _logInfo('ListeningService: Foreground service deactivated');
    } catch (e) {
      _logError('ListeningService: Error deactivating foreground service: $e');
    }
  }

  @pragma('vm:entry-point')
  static void _foregroundServiceCallback() {
    FlutterForegroundTask.setTaskHandler(ListeningTaskHandler());
  }

  String _buildForegroundNotificationText() {
    if (_isInTrainingMode && _trainingTarget != null) {
      return 'Training: $_trainingAttempts/$_trainingMaxAttempts attempts ($_trainingSuccesses successful) - "$_trainingTarget"';
    } else if (_currentState == ListeningState.listening &&
        _targetName != null &&
        _userRequestedListening) {
      final statusText = _microphoneIsActive ? 'ACTIVE' : 'STARTING';
      return '$statusText: Bulletproof timed listening cycle ($_totalRestarts restarts)';
    } else if (_isPausedForTraining) {
      return 'Voice detection paused for training';
    } else {
      return 'Bulletproof voice detection service ready';
    }
  }

  void _updateForegroundNotification(String text) {
    if (!_foregroundServiceActive) return;
    try {
      FlutterForegroundTask.updateService(
        notificationTitle: 'Vibro Bulletproof Voice Detection',
        notificationText: text,
      );
    } catch (e) {
      _logError('ListeningService: Notification update failed: $e');
    }
  }

  // ==================== UTILITY METHODS ====================
  double _calculateAdvancedSimilarity(String text1, String text2) {
    if (text1.isEmpty && text2.isEmpty) return 1.0;
    if (text1.isEmpty || text2.isEmpty) return 0.0;
    final clean1 =
        text1.trim().replaceAll(RegExp(r'[^\w\s]'), '').toLowerCase();
    final clean2 =
        text2.trim().replaceAll(RegExp(r'[^\w\s]'), '').toLowerCase();
    if (clean1 == clean2) return 1.0;
    if (clean1.contains(clean2) || clean2.contains(clean1)) {
      final maxLen = max(clean1.length, clean2.length);
      final minLen = min(clean1.length, clean2.length);
      return 0.85 + (0.1 * (minLen / maxLen));
    }
    final distance = _calculateLevenshteinDistance(clean1, clean2);
    final maxLength = max(clean1.length, clean2.length);
    if (maxLength == 0) return 1.0;
    double similarity = 1.0 - (distance / maxLength);
    if (similarity >= 0.6 && _checkPhoneticSimilarity(clean1, clean2)) {
      similarity = min(1.0, similarity * 1.15);
    }
    return similarity;
  }

  bool _checkPhoneticSimilarity(String text1, String text2) {
    const phoneticMappings = [
      ['f', 'v'],
      ['b', 'p'],
      ['d', 't'],
      ['g', 'k'],
      ['z', 's'],
      ['th', 'd'],
      ['th', 't'],
      ['sh', 's'],
      ['ch', 't'],
      ['j', 'd']
    ];
    String phonetic1 = text1.toLowerCase();
    String phonetic2 = text2.toLowerCase();
    for (final mapping in phoneticMappings) {
      phonetic1 = phonetic1.replaceAll(mapping[0], mapping[1]);
      phonetic2 = phonetic2.replaceAll(mapping[0], mapping[1]);
    }
    return phonetic1 == phonetic2;
  }

  int _calculateLevenshteinDistance(String s1, String s2) {
    if (s1 == s2) return 0;
    if (s1.isEmpty) return s2.length;
    if (s2.isEmpty) return s1.length;
    final matrix = List.generate(
        s1.length + 1, (i) => List.generate(s2.length + 1, (j) => 0));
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
          matrix[i - 1][j - 1] + cost
        ].reduce((a, b) => a < b ? a : b);
      }
    }
    return matrix[s1.length][s2.length];
  }

  // ==================== STATE MANAGEMENT ====================
  void _updateState(ListeningState newState) {
    if (_isDisposed || _currentState == newState) return;
    final previousState = _currentState;
    _currentState = newState;
    if (!_stateController.isClosed) {
      _stateController.add(newState);
    }
    if (!_isListeningController.isClosed) {
      _isListeningController.add(isListening);
    }
    _logDebug('ListeningService: State transition: $previousState → $newState');
    if (_foregroundServiceActive) {
      _updateForegroundNotification(_buildForegroundNotificationText());
    }
  }

  void _updateStatus(String status) {
    if (_isDisposed) return;
    _logDebug('ListeningService: Status update: $status');
    if (!_statusController.isClosed) {
      _statusController.add(status);
    }
  }

  // ==================== DISPOSAL (STRONGLY DISCOURAGED) ====================
  void dispose() {
    _logCritical(
        'ListeningService: ⚠️ WARNING - dispose() called on global service! This should only happen during app shutdown.');
    if (_isDisposed) return;
    _isDisposed = true;
    _userRequestedListening = false;
    _systemShouldListen = false;
    _stopHealthMonitoring();
    _cycleTimer?.cancel();
    _retryTimer?.cancel();
    _detectionCooldownTimer?.cancel();
    _emergencyRecoveryTimer?.cancel();
    _trainingSessionTimer?.cancel();
    _timeoutRestartTimer?.cancel();
    _stopAllListeningOperations();
    _detectionController.close();
    _isListeningController.close();
    _stateController.close();
    _trainingResultController.close();
    _statusController.close();
    _trainingProgressController.close();
    _isInitialized = false;
    _logCritical('ListeningService: Service disposed');
  }
}

// ==================== FOREGROUND TASK HANDLER ====================
class ListeningTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter taskStarter) async {
    _logInfo(
        'ListeningTaskHandler: Foreground service started at ${timestamp.toString()}');
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    try {
      final timeStr = timestamp.toString().substring(11, 19);
      FlutterForegroundTask.updateService(
        notificationTitle: 'Vibro Bulletproof Voice Detection',
        notificationText: 'Bulletproof monitoring active - $timeStr',
      );
    } catch (e) {
      _logError('ListeningTaskHandler: Repeat event error: $e');
    }
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool killProcess) async {
    _logInfo(
        'ListeningTaskHandler: Foreground service destroyed at ${timestamp.toString()}');
  }

  @override
  void onNotificationPressed() {
    _logInfo('ListeningTaskHandler: Notification pressed - launching app');
    try {
      FlutterForegroundTask.launchApp('/');
    } catch (e) {
      _logError('ListeningTaskHandler: Error launching app: $e');
    }
  }

  @override
  void onNotificationButtonPressed(String id) {
    _logInfo('ListeningTaskHandler: Notification button pressed: $id');
  }
}
