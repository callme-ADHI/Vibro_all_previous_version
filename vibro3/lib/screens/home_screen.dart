// lib/home_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import '../helpers/storage_helper.dart';
import 'voice_training_screen.dart';
import '../services/background_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _trainedName = '';
  bool _isServiceRunning = false;
  bool _isLoading = false;
  String _lastDetection = '';

  @override
  void initState() {
    super.initState();
    _loadData();
    _listenToServiceEvents();
  }

  void _listenToServiceEvents() {
    final service = FlutterBackgroundService();

    // Listen for name detection events from the background service
    service.on('name_detected').listen((event) {
      if (mounted && event != null) {
        final data = Map<String, dynamic>.from(event);
        setState(() {
          _lastDetection =
              'Detected at ${_formatTime(data['timestamp'] ?? '')}';
        });

        // Show in-app notification
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Voice detected: "${data['recognized_text']}"'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    });
  }

  String _formatTime(String isoString) {
    try {
      final dateTime = DateTime.parse(isoString);
      return '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
    } catch (e) {
      return 'Recently';
    }
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final name = await StorageHelper.getName();
      final serviceRunning = await StorageHelper.isServiceRunning();

      setState(() {
        _trainedName = name ?? 'Unknown';
        _isServiceRunning = serviceRunning;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error loading data: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _toggleService() async {
    setState(() {
      _isLoading = true;
    });

    try {
      if (_isServiceRunning) {
        // Stop the service
        await BackgroundVoiceService.stopService();
        await StorageHelper.saveServiceRunning(false);

        setState(() {
          _isServiceRunning = false;
          _lastDetection = '';
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('🔇 Voice detection stopped'),
              backgroundColor: Colors.red,
              duration: Duration(seconds: 2),
            ),
          );
        }
      } else {
        // Start the service
        await BackgroundVoiceService.startService();
        await StorageHelper.saveServiceRunning(true);

        setState(() {
          _isServiceRunning = true;
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  '🎤 Voice detection started - Now listening continuously!'),
              backgroundColor: Colors.green,
              duration: Duration(seconds: 3),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error toggling service: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _changeName() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Change Name'),
          content: const Text(
              'This will stop the current voice detection and reset your training. '
              'You will need to train the new name. Are you sure?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('Continue'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      setState(() {
        _isLoading = true;
      });

      try {
        // Stop service if running
        if (_isServiceRunning) {
          await BackgroundVoiceService.stopService();
        }

        // Clear all training data
        await StorageHelper.clearTraining();

        if (mounted) {
          // Navigate to training screen
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
                builder: (context) => const VoiceTrainingScreen()),
          );
        }
      } catch (e) {
        setState(() {
          _isLoading = false;
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error resetting training: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Voice Detection'),
          backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        ),
        body: const Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Voice Detection'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          children: [
            // Status Icon
            Container(
              padding: const EdgeInsets.all(30),
              decoration: BoxDecoration(
                color: _isServiceRunning
                    ? Colors.green.withOpacity(0.1)
                    : Colors.grey.withOpacity(0.1),
                shape: BoxShape.circle,
                border: Border.all(
                  color: _isServiceRunning ? Colors.green : Colors.grey,
                  width: 3,
                ),
              ),
              child: Icon(
                _isServiceRunning ? Icons.hearing : Icons.hearing_disabled,
                size: 60,
                color: _isServiceRunning ? Colors.green : Colors.grey,
              ),
            ),

            const SizedBox(height: 30),

            // Trained Name Card
            Card(
              elevation: 4,
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  children: [
                    const Text(
                      'Trained Name',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _trainedName,
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        color: Colors.blue,
                      ),
                    ),
                    if (_lastDetection.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Last detection: $_lastDetection',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.green.shade600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(height: 30),

            // Service Status Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: _isServiceRunning
                    ? Colors.green.shade50
                    : Colors.red.shade50,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _isServiceRunning ? Colors.green : Colors.red,
                  width: 2,
                ),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Continuous Voice Detection',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: _isServiceRunning
                                    ? Colors.green.shade700
                                    : Colors.red.shade700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _isServiceRunning
                                  ? 'Always listening for "$_trainedName"'
                                  : 'Not active',
                              style: TextStyle(
                                fontSize: 14,
                                color: _isServiceRunning
                                    ? Colors.green.shade600
                                    : Colors.red.shade600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: _isServiceRunning,
                        onChanged: (_) => _toggleService(),
                        activeThumbColor: Colors.green,
                      ),
                    ],
                  ),
                  if (_isServiceRunning) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.blue.shade200),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.info_outline,
                              color: Colors.blue, size: 20),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Service runs in background even when app is closed. You\'ll get notifications when your name is detected.',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 30),

            // Change Name Button
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _changeName,
                icon: const Icon(Icons.edit),
                label: const Text('Change Name'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(0, 50),
                  textStyle: const TextStyle(fontSize: 16),
                ),
              ),
            ),

            const Spacer(),

            // Info Section
            if (!_isServiceRunning) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.amber.shade200),
                ),
                child: const Column(
                  children: [
                    Icon(Icons.warning_amber_outlined,
                        color: Colors.amber, size: 24),
                    SizedBox(height: 8),
                    Text(
                      'Voice detection is currently OFF. Enable it to receive notifications when someone calls your name.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14),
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
