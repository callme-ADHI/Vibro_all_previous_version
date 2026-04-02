// FILE: lib/home_screen.dart
// FIXED: Replaced print() with proper logging framework (2025-09-14)

import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'storage_helper.dart';
import 'voice_training_screen.dart';
import 'listening_service.dart';
import 'notification_helper.dart';
import 'helpers/bluetooth_helper.dart';
import 'helpers/esp32_protocol.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  // Logger instance
  static const String _logTag = 'HomeScreen';

  // FIXED: Clear state management
  bool _isListening = false;
  bool _isToggling = false; // Prevent rapid toggles
  String _trainedName = '';
  String _lastDetection = '';
  String _currentStatus = 'Voice detection is off';
  DateTime? _lastButtonPress;

  // Service and stream management
  late ListeningService _listeningService;
  StreamSubscription<bool>? _listeningSubscription;
  StreamSubscription<ListeningState>? _stateSubscription;
  StreamSubscription<String>? _detectionSubscription;
  StreamSubscription<String>? _statusSubscription;

  // Logging helper methods
  void _logDebug(String message) {
    if (kDebugMode) {
      developer.log(message, name: _logTag, level: 500); // Debug level
    }
  }

  void _logInfo(String message) {
    developer.log(message, name: _logTag, level: 800); // Info level
  }

  void _logError(String message, [Object? error]) {
    developer.log(
      message,
      name: _logTag,
      level: 1000, // Error level
      error: error,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeHomeScreen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _listeningSubscription?.cancel();
    _stateSubscription?.cancel();
    _detectionSubscription?.cancel();
    _statusSubscription?.cancel();
    // Don't dispose the service - it's global
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      _logDebug('App resumed - refreshing state');
      _refreshServiceState();
    }
  }

  Future<void> _initializeHomeScreen() async {
    _logInfo('=== INITIALIZING HOME SCREEN ===');

    try {
      // Get the global service instance
      _listeningService = ListeningService();

      // Ensure service is ready
      await _listeningService.restartIfDisposed();

      // Load data
      await _loadTrainedName();

      // Setup listeners
      _setupServiceListeners();

      // Refresh current state
      _refreshServiceState();

      _logInfo('✓ Home screen initialization complete');
    } catch (e) {
      _logError('Initialization error', e);
      _showErrorSnackBar('Failed to initialize: $e');
    }
  }

  Future<void> _loadTrainedName() async {
    try {
      final name = await StorageHelper.getName();
      if (mounted) {
        setState(() {
          _trainedName = name ?? 'Not trained yet';
        });
      }
      _logDebug('Loaded trained name: $_trainedName');
    } catch (e) {
      _logError('Error loading trained name', e);
      if (mounted) {
        setState(() {
          _trainedName = 'Error loading name';
        });
      }
    }
  }

  void _setupServiceListeners() {
    _logDebug('Setting up service listeners...');

    // Listen to listening state changes
    _listeningSubscription = _listeningService.isListeningStream.listen(
      (isListening) {
        _logDebug('Service listening state changed: $isListening');
        if (mounted) {
          setState(() {
            _isListening = isListening;
            _currentStatus = isListening
                ? 'Listening for "$_trainedName"...'
                : 'Voice detection is off';
          });
        }
      },
      onError: (error) => _logError('Listening stream error', error),
    );

    // Listen to overall state changes
    _stateSubscription = _listeningService.stateStream.listen(
      (state) {
        _logDebug('Service state changed: $state');
        if (mounted) {
          _updateStatusFromState(state);
        }
      },
      onError: (error) => _logError('State stream error', error),
    );

    // Listen to voice detections
    _detectionSubscription = _listeningService.detectionStream.listen(
      (detection) {
        _logInfo('Voice detected: $detection');
        if (mounted) {
          setState(() {
            _lastDetection =
                'Detected at ${_formatTime(DateTime.now())}: $detection';
          });
          _showLocalNotification(detection);
          _sendBLEAlert(detection);
        }
      },
      onError: (error) => _logError('Detection stream error', error),
    );

    // Listen to status updates
    _statusSubscription = _listeningService.statusStream.listen(
      (status) {
        _logDebug('Status update: $status');
        if (mounted) {
          setState(() {
            _currentStatus = status;
          });
        }
      },
      onError: (error) => _logError('Status stream error', error),
    );

    _logDebug('✓ Service listeners set up');
  }

  void _refreshServiceState() {
    if (mounted) {
      setState(() {
        _isListening = _listeningService.isListening;
        _updateStatusFromState(_listeningService.currentState);
      });
      _logDebug(
          'State refreshed - Listening: $_isListening, Status: $_currentStatus');
    }
  }

  void _updateStatusFromState(ListeningState state) {
    String status;
    switch (state) {
      case ListeningState.listening:
        status = _trainedName.isNotEmpty && _trainedName != 'Not trained yet'
            ? 'Listening for "$_trainedName"...'
            : 'Listening for voice...';
        break;
      case ListeningState.idle:
        status = 'Voice detection is off';
        break;
      case ListeningState.error:
        status = 'Voice detection error - tap to retry';
        break;
      case ListeningState.paused:
        status = 'Voice detection paused';
        break;
      case ListeningState.training:
        status = 'Training mode active';
        break;
      default:
        status = 'Voice detection ready';
    }

    if (mounted) {
      setState(() {
        _currentStatus = status;
      });
    }
  }

  String _formatTime(DateTime dateTime) {
    return '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }

  // FIXED: Main toggle logic - Simple and reliable
  Future<void> _toggleVoiceDetection() async {
    // Prevent rapid toggles
    final now = DateTime.now();
    if (_lastButtonPress != null &&
        now.difference(_lastButtonPress!).inMilliseconds < 1000) {
      _logDebug(
          'Ignoring rapid toggle (${now.difference(_lastButtonPress!).inMilliseconds}ms)');
      return;
    }
    _lastButtonPress = now;

    if (_isToggling) {
      _logDebug('Toggle already in progress - ignoring');
      return;
    }

    setState(() {
      _isToggling = true;
    });

    try {
      if (_isListening) {
        // TURN OFF
        _logInfo('=== TURNING OFF VOICE DETECTION ===');
        await _listeningService.stopListening();
        _showInfoSnackBar('Voice detection stopped');
        _logInfo('✓ Voice detection turned OFF');
      } else {
        // TURN ON
        _logInfo('=== TURNING ON VOICE DETECTION ===');

        // Check if we have a trained name
        if (_trainedName == 'Not trained yet' || _trainedName.isEmpty) {
          _showErrorSnackBar('Please complete voice training first');
          return;
        }

        final success = await _listeningService.startListening();
        if (success) {
          _showSuccessSnackBar(
              'Voice detection started - listening for "$_trainedName"');
          _logInfo(
              '✓ Voice detection turned ON - will stay on until manually stopped');
        } else {
          _showErrorSnackBar('Failed to start voice detection');
          _logError('Failed to start voice detection');
        }
      }
    } catch (e) {
      _logError('Toggle error', e);
      _showErrorSnackBar('Error toggling voice detection: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isToggling = false;
        });
      }
    }
  }

  Future<void> _showLocalNotification(String detectedText) async {
    try {
      final bluetoothHelper = context.read<BluetoothHelper>();
      final isEspConnected =
          bluetoothHelper.connectionState == BLEConnectionState.connected;

      await NotificationHelper.showVoiceDetectionAlert(detectedText,
          isEspConnected: isEspConnected);
      _showSuccessSnackBar('Voice detected: "$detectedText"');

      _logInfo(
          'Local notification shown for "$detectedText", ESP connected: $isEspConnected');
    } catch (e) {
      _logError('Error showing local notification', e);
      _showSuccessSnackBar(
          'Voice detected: "$detectedText" (notification failed)');
    }
  }

  void _sendBLEAlert(String detectedText) {
    try {
      final bluetoothHelper = context.read<BluetoothHelper>();
      if (bluetoothHelper.connectionState == BLEConnectionState.connected) {
        bluetoothHelper.sendAlert(AlertCode.short, _trainedName);
        _logInfo('BLE alert sent to ESP32');
      } else {
        _logDebug('ESP32 not connected, local notification only');
      }
    } catch (e) {
      _logError('Error sending BLE alert', e);
    }
  }

  Future<void> _testBLEAlert() async {
    final bluetoothHelper = context.read<BluetoothHelper>();

    if (bluetoothHelper.connectionState != BLEConnectionState.connected) {
      await NotificationHelper.testNotification();
      _showInfoSnackBar('Test alert sent (local phone notification only)');
      return;
    }

    try {
      await bluetoothHelper.sendAlert(AlertCode.fiveQuick, 'TEST');
      await NotificationHelper.showVoiceDetectionAlert('TEST',
          isEspConnected: true);
      _showSuccessSnackBar('Test alert sent to ESP32 + local notification');
    } catch (e) {
      await NotificationHelper.testNotification();
      _showErrorSnackBar('ESP32 alert failed, but local notification sent: $e');
    }
  }

  Future<void> _retrainName() async {
    final confirmed = await _showConfirmDialog(
      'Retrain Voice',
      'This will reset your current training and you\'ll need to train a new name. Continue?',
    );

    if (confirmed) {
      // Stop listening if active
      if (_isListening) {
        await _listeningService.stopListening();
      }

      await StorageHelper.clearTraining();

      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (context) => const VoiceTrainingScreen()),
        );
      }
    }
  }

  Future<bool> _showConfirmDialog(String title, String content) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(content),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: const Text('Continue'),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  void _showSuccessSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _showInfoSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.blue,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _showDeviceSelector(BuildContext context, BluetoothHelper bluetooth) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Select ESP32 Device'),
        content: const Text('Scanning for nearby ESP32 devices...'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    try {
      bluetooth.startScan();
    } catch (e) {
      _showErrorSnackBar('Failed to start scanning: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Vibro2'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        actions: [
          // BLE Connection Status Chip
          Consumer<BluetoothHelper>(
            builder: (context, bluetooth, child) {
              return Container(
                margin: const EdgeInsets.only(right: 16),
                child: _ConnectionStatusChip(bluetooth: bluetooth),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            children: [
              // Status Section
              _StatusSection(
                status: _currentStatus,
                isListening: _isListening,
              ),

              const SizedBox(height: 32),

              // Main Microphone Control
              _MicrophoneControl(
                isListening: _isListening,
                isToggling: _isToggling,
                onToggle: _toggleVoiceDetection,
              ),

              const SizedBox(height: 32),

              // Trained Name Card
              _TrainedNameCard(
                name: _trainedName,
                lastDetection: _lastDetection,
              ),

              const SizedBox(height: 24),

              // Control Buttons Row
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _retrainName,
                      icon: const Icon(Icons.edit),
                      label: const Text('Retrain'),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 50),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _testBLEAlert,
                      icon: const Icon(Icons.send),
                      label: const Text('Test Alert'),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 50),
                        backgroundColor: Colors.orange,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // BLE Connection Section
              _BLEConnectionSection(onShowDeviceSelector: _showDeviceSelector),

              const Spacer(),

              // Debug Info
              _DebugInfo(
                isListening: _isListening,
                currentStatus: _currentStatus,
                trainedName: _trainedName,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// FIXED: Status section with clear visual feedback
class _StatusSection extends StatelessWidget {
  final String status;
  final bool isListening;

  const _StatusSection({
    required this.status,
    required this.isListening,
  });

  @override
  Widget build(BuildContext context) {
    final statusColor = isListening ? Colors.green : Colors.grey;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: statusColor.withOpacity(0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: statusColor.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Icon(
            isListening ? Icons.mic : Icons.mic_off,
            size: 32,
            color: statusColor,
          ),
          const SizedBox(height: 12),
          Text(
            status,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: statusColor,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

// FIXED: Microphone control with clear toggle behavior
class _MicrophoneControl extends StatelessWidget {
  final bool isListening;
  final bool isToggling;
  final VoidCallback onToggle;

  const _MicrophoneControl({
    required this.isListening,
    required this.isToggling,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 120,
      child: ElevatedButton(
        onPressed: isToggling ? null : onToggle,
        style: ElevatedButton.styleFrom(
          backgroundColor: isListening ? Colors.red : const Color(0xFF2196F3),
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.grey.shade300,
          elevation: isListening ? 8 : 4,
          shadowColor: isListening
              ? Colors.red.withOpacity(0.4)
              : Colors.blue.withOpacity(0.4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isToggling) ...[
              const SizedBox(
                width: 32,
                height: 32,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 3,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Please wait...',
                style: TextStyle(fontSize: 16),
              ),
            ] else ...[
              Icon(
                isListening ? Icons.mic_off : Icons.mic,
                size: 40,
              ),
              const SizedBox(height: 8),
              Text(
                isListening ? 'STOP LISTENING' : 'START LISTENING',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TrainedNameCard extends StatelessWidget {
  final String name;
  final String lastDetection;

  const _TrainedNameCard({
    required this.name,
    required this.lastDetection,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          children: [
            Text(
              'Listening for',
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              name,
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                color: Color(0xFF2196F3),
              ),
            ),
            if (lastDetection.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.green.shade200),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_circle,
                        size: 16, color: Colors.green.shade600),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        lastDetection,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.green.shade700,
                          fontWeight: FontWeight.w500,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ConnectionStatusChip extends StatelessWidget {
  final BluetoothHelper bluetooth;

  const _ConnectionStatusChip({required this.bluetooth});

  @override
  Widget build(BuildContext context) {
    final state = bluetooth.connectionState;
    final color = state == BLEConnectionState.connected
        ? Colors.green
        : state == BLEConnectionState.connecting
            ? Colors.orange
            : Colors.red;

    final text = state == BLEConnectionState.connected
        ? 'ESP32'
        : state == BLEConnectionState.connecting
            ? 'Connecting...'
            : 'Disconnected';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _BLEConnectionSection extends StatelessWidget {
  final void Function(BuildContext, BluetoothHelper) onShowDeviceSelector;

  const _BLEConnectionSection({required this.onShowDeviceSelector});

  @override
  Widget build(BuildContext context) {
    return Consumer<BluetoothHelper>(
      builder: (context, bluetooth, child) {
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.bluetooth, color: Colors.blue.shade600),
                    const SizedBox(width: 8),
                    const Text(
                      'ESP32 Connection',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Phone notifications always work, regardless of ESP32 status',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                    fontStyle: FontStyle.italic,
                  ),
                ),
                const SizedBox(height: 16),
                if (bluetooth.connectionState ==
                    BLEConnectionState.disconnected) ...[
                  ElevatedButton.icon(
                    onPressed: () => onShowDeviceSelector(context, bluetooth),
                    icon: const Icon(Icons.search),
                    label: const Text('Scan & Connect'),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 50),
                    ),
                  ),
                ] else if (bluetooth.connectionState ==
                    BLEConnectionState.connected) ...[
                  Text(
                    'Connected to ${bluetooth.connectedDeviceName ?? "ESP32"}',
                    style: TextStyle(color: Colors.green.shade700),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: bluetooth.disconnect,
                    icon: const Icon(Icons.bluetooth_disabled),
                    label: const Text('Disconnect'),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 50),
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ] else ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  const Text('Connecting to ESP32...'),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

// FIXED: Debug info section to help troubleshoot
class _DebugInfo extends StatelessWidget {
  final bool isListening;
  final String currentStatus;
  final String trainedName;

  const _DebugInfo({
    required this.isListening,
    required this.currentStatus,
    required this.trainedName,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.grey.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bug_report, size: 18, color: Colors.grey.shade600),
                const SizedBox(width: 6),
                Text(
                  'Debug Info',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: Colors.grey.shade600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Listening: $isListening\n'
              'Status: $currentStatus\n'
              'Trained Name: $trainedName',
              style: const TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
