// FILE: lib/voice_training_screen.dart
// ENHANCED: Reliable continuous training with improved microphone handling and partial results (2025-09-13)

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:async';
import 'storage_helper.dart';
import 'home_screen.dart';
import 'listening_service.dart';

class VoiceTrainingScreen extends StatefulWidget {
  const VoiceTrainingScreen({super.key});

  @override
  State<VoiceTrainingScreen> createState() => _VoiceTrainingScreenState();
}

class _VoiceTrainingScreenState extends State<VoiceTrainingScreen>
    with TickerProviderStateMixin {
  final TextEditingController _nameController = TextEditingController();
  final ListeningService _listeningService = ListeningService();

  late AnimationController _pulseController;
  late AnimationController _progressController;
  late Animation<double> _pulseAnimation;
  late Animation<double> _progressAnimation;

  bool _hasPermission = false;
  bool _isServiceInitialized = false;
  bool _listeningServiceWasPaused = false;
  bool _isDisposed = false;
  int _currentStep = 0; // 0: Name entry, 1: Training active, 2: Results

  ListeningState _currentState = ListeningState.idle;
  String _statusMessage = 'Enter a word to train';
  String? _targetWord;

  // Enhanced training tracking with real-time updates
  final List<String> _attemptLogs = [];
  int _currentAttempt = 0;
  int _successfulAttempts = 0;
  final int _totalAttempts = 10;
  bool _trainingInProgress = false;
  bool _trainingCompleted = false;
  String _currentPartialResult = '';

  StreamSubscription<ListeningState>? _stateSubscription;
  StreamSubscription<String>? _statusSubscription;
  StreamSubscription<TrainingProgress>? _trainingProgressSubscription;
  StreamSubscription<String>? _trainingResultSubscription;

  @override
  void initState() {
    super.initState();
    _initializeAnimations();
    _initializeService();
    _loadExistingData();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _nameController.dispose();
    _pulseController.dispose();
    _progressController.dispose();
    _stateSubscription?.cancel();
    _statusSubscription?.cancel();
    _trainingProgressSubscription?.cancel();
    _trainingResultSubscription?.cancel();
    _resumeListeningServiceIfNeeded();
    super.dispose();
  }

  void _initializeAnimations() {
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    );

    _progressController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );

    _pulseAnimation = Tween<double>(
      begin: 1.0,
      end: 1.3,
    ).animate(CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOut,
    ));

    _progressAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _progressController,
      curve: Curves.easeOutCubic,
    ));
  }

  Future<void> _initializeService() async {
    if (_isDisposed) return;

    // Check and request microphone permission
    await _checkAndRequestPermissions();

    if (!_hasPermission) {
      if (mounted && !_isDisposed) {
        setState(() => _statusMessage = 'Microphone permission required');
      }
      return;
    }

    // Initialize listening service
    try {
      if (!_listeningService.isInitialized) {
        debugPrint('VoiceTrainingScreen: Initializing listening service...');
        await _listeningService.initialize();
      }

      if (mounted && !_isDisposed) {
        setState(() {
          _isServiceInitialized = true;
          _statusMessage = 'Enter a word to train';
        });

        // Set up stream listeners for real-time updates
        _setupStreamListeners();

        debugPrint('VoiceTrainingScreen: Service initialization complete');
      }
    } catch (e) {
      debugPrint('VoiceTrainingScreen: Service initialization error: $e');
      if (mounted && !_isDisposed) {
        setState(() {
          _isServiceInitialized = false;
          _statusMessage = 'Service initialization failed';
        });
        _showErrorSnackBar('Failed to initialize voice training service: $e');
      }
    }
  }

  Future<void> _checkAndRequestPermissions() async {
    try {
      final micStatus = await Permission.microphone.status;

      if (micStatus.isGranted) {
        debugPrint(
            'VoiceTrainingScreen: Microphone permission already granted');
        if (mounted && !_isDisposed) {
          setState(() => _hasPermission = true);
        }
        return;
      }

      debugPrint('VoiceTrainingScreen: Requesting microphone permission...');
      final result = await Permission.microphone.request();

      if (mounted && !_isDisposed) {
        setState(() => _hasPermission = result.isGranted);
      }

      if (!result.isGranted) {
        debugPrint(
            'VoiceTrainingScreen: Microphone permission denied: $result');
        _showErrorSnackBar(
            'Microphone permission is required for voice training. Please enable it in settings.');
      } else {
        debugPrint('VoiceTrainingScreen: Microphone permission granted');
      }
    } catch (e) {
      debugPrint('VoiceTrainingScreen: Permission request error: $e');
      _showErrorSnackBar('Failed to request microphone permission');
    }
  }

  void _setupStreamListeners() {
    // Listen to service state changes
    _stateSubscription = _listeningService.stateStream.listen((state) {
      if (mounted && !_isDisposed) {
        setState(() => _currentState = state);

        if (state == ListeningState.training) {
          _pulseController.repeat(reverse: true);
        } else {
          _pulseController.stop();
        }
      }
    });

    // Listen to status updates
    _statusSubscription = _listeningService.statusStream.listen((status) {
      if (mounted && !_isDisposed) {
        setState(() {
          _statusMessage = status;
          // Extract partial results from status for real-time display
          if (status.contains('Hearing:')) {
            _currentPartialResult =
                status.replaceFirst('Hearing: "', '').replaceFirst('"...', '');
          }
        });
      }
    });

    // Listen to training progress
    _trainingProgressSubscription =
        _listeningService.trainingProgressStream.listen((progress) {
      if (mounted && !_isDisposed) {
        setState(() {
          _currentAttempt = progress.currentAttempt;
          _successfulAttempts = progress.successfulAttempts;
          _trainingCompleted = progress.isComplete;
        });

        // Update progress animation
        _progressController.animateTo(progress.progressPercentage);

        if (progress.isComplete) {
          _completeTrainingDisplay(progress.isSuccessful);
        }
      }
    });

    // Listen to training results
    _trainingResultSubscription =
        _listeningService.trainingResultStream.listen((result) {
      if (mounted && !_isDisposed) {
        debugPrint('VoiceTrainingScreen: Training result received: $result');
        // Training completed successfully
        _completeTrainingDisplay(true);
      }
    });
  }

  Future<void> _loadExistingData() async {
    if (_isDisposed) return;

    try {
      final existingName = await StorageHelper.getName();
      if (existingName != null &&
          existingName.isNotEmpty &&
          mounted &&
          !_isDisposed) {
        _nameController.text = existingName;
      }
    } catch (e) {
      debugPrint('VoiceTrainingScreen: Error loading existing data: $e');
    }
  }

  Future<void> _pauseListeningServiceForTraining() async {
    try {
      if (_listeningService.isListening &&
          !_listeningService.isInTrainingMode) {
        debugPrint(
            'VoiceTrainingScreen: Pausing ListeningService for training');
        await _listeningService.pauseListening();
        _listeningServiceWasPaused = true;
      } else {
        debugPrint('VoiceTrainingScreen: ListeningService was not active');
        _listeningServiceWasPaused = false;
      }
    } catch (e) {
      debugPrint('VoiceTrainingScreen: Error pausing listening service: $e');
      _listeningServiceWasPaused = false;
    }
  }

  Future<void> _resumeListeningServiceIfNeeded() async {
    if (_isDisposed) return;

    try {
      if (_listeningServiceWasPaused) {
        debugPrint(
            'VoiceTrainingScreen: Resuming ListeningService after training');
        await _listeningService.resumeListening();
        _listeningServiceWasPaused = false;
      }
    } catch (e) {
      debugPrint('VoiceTrainingScreen: Error resuming listening service: $e');
    }
  }

  Future<void> _startEnhancedTraining() async {
    if (_isDisposed) return;

    final targetWord = _nameController.text.trim();

    if (targetWord.isEmpty) {
      _showErrorSnackBar('Please enter a word to train');
      return;
    }

    if (targetWord.length < 2) {
      _showErrorSnackBar('Word must be at least 2 characters long');
      return;
    }

    if (!_hasPermission) {
      await _checkAndRequestPermissions();
      if (!_hasPermission) {
        _showErrorSnackBar('Microphone permission required');
        return;
      }
    }

    if (!_isServiceInitialized) {
      _showErrorSnackBar('Voice training service not available');
      return;
    }

    // Pause any existing listening service
    await _pauseListeningServiceForTraining();

    // Initialize training state
    _targetWord = targetWord.toLowerCase();
    _currentAttempt = 0;
    _successfulAttempts = 0;
    _attemptLogs.clear();
    _trainingInProgress = true;
    _trainingCompleted = false;
    _currentPartialResult = '';

    if (mounted && !_isDisposed) {
      setState(() {
        _currentStep = 1;
        _statusMessage = 'Starting enhanced training...';
      });
    }

    debugPrint(
        'VoiceTrainingScreen: Starting ENHANCED training for "$targetWord" - 10 attempts, 7+ needed');

    // Start the training using the ListeningService
    try {
      final success = await _listeningService.startTraining(_targetWord!);

      if (!success) {
        _showErrorSnackBar('Failed to start training - service not ready');
        _stopTraining();
      } else {
        debugPrint('VoiceTrainingScreen: Training started successfully');
      }
    } catch (e) {
      debugPrint('VoiceTrainingScreen: Error starting training: $e');
      _showErrorSnackBar('Training error: $e');
      _stopTraining();
    }
  }

  void _completeTrainingDisplay(bool isSuccessful) {
    if (_isDisposed || _currentStep == 2) return;

    debugPrint(
        'VoiceTrainingScreen: Completing training display - success: $isSuccessful');

    if (mounted && !_isDisposed) {
      setState(() {
        _currentStep = 2;
        _trainingInProgress = false;
        _trainingCompleted = true;
      });
    }

    _pulseController.stop();

    if (isSuccessful) {
      _showSuccessSnackBar('Training completed successfully!');
    }
  }

  Future<void> _stopTraining() async {
    if (_isDisposed) return;

    debugPrint('VoiceTrainingScreen: Stopping training');

    _trainingInProgress = false;

    try {
      await _listeningService.stopTraining();
    } catch (e) {
      debugPrint('VoiceTrainingScreen: Error stopping training: $e');
    }

    if (mounted && !_isDisposed) {
      setState(() {
        _currentStep = 0;
        _statusMessage = 'Training stopped';
        _currentState = ListeningState.idle;
      });
    }

    _pulseController.stop();
    _progressController.reset();
    await _resumeListeningServiceIfNeeded();
  }

  Future<void> _retryTraining() async {
    if (mounted && !_isDisposed) {
      setState(() {
        _currentStep = 0;
        _statusMessage = 'Enter a word to train';
        _currentState = ListeningState.idle;
      });
    }

    _pulseController.stop();
    _progressController.reset();
    _attemptLogs.clear();
    _currentAttempt = 0;
    _successfulAttempts = 0;
    _trainingCompleted = false;
    _currentPartialResult = '';

    await _resumeListeningServiceIfNeeded();
  }

  Future<void> _completeSuccessfulTraining() async {
    _showSuccessSnackBar('Voice training completed successfully!');
    await _resumeListeningServiceIfNeeded();

    await Future.delayed(const Duration(milliseconds: 1500));

    if (mounted && !_isDisposed) {
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          pageBuilder: (context, animation, secondaryAnimation) =>
              const HomeScreen(),
          transitionDuration: const Duration(milliseconds: 400),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(1.0, 0.0),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
        ),
      );
    }
  }

  void _showErrorSnackBar(String message) {
    if (!mounted || _isDisposed) return;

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
    if (!mounted || _isDisposed) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // Helper method to get current state description for UI
  String _getStateDescription() {
    switch (_currentState) {
      case ListeningState.idle:
        return 'Ready';
      case ListeningState.listening:
        return 'Listening...';
      case ListeningState.training:
        return 'Training in progress';
      case ListeningState.processing:
        return 'Processing...';
      case ListeningState.error:
        return 'Error occurred';
      default:
        return 'Unknown';
    }
  }

  // Helper method to check if training is actually complete
  bool _isTrainingActuallyComplete() {
    return _trainingCompleted &&
        (_currentAttempt >= _totalAttempts || _successfulAttempts >= 7);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_trainingInProgress,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop && mounted && !_isDisposed) {
          if (_trainingInProgress) {
            _showErrorSnackBar(
                'Please wait for training to complete or stop it first');
            return;
          }
          await _resumeListeningServiceIfNeeded();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Enhanced Voice Training'),
          backgroundColor: Theme.of(context).colorScheme.inversePrimary,
          actions: [
            if (_trainingInProgress)
              TextButton(
                onPressed: _stopTraining,
                child: const Text('Stop', style: TextStyle(color: Colors.red)),
              ),
            // Show current state in app bar for debugging
            if (_currentState != ListeningState.idle)
              Padding(
                padding: const EdgeInsets.only(right: 8.0),
                child: Chip(
                  label: Text(
                    _getStateDescription(),
                    style: const TextStyle(fontSize: 12),
                  ),
                  backgroundColor: _currentState == ListeningState.error
                      ? Colors.red.shade100
                      : Colors.blue.shade100,
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: _buildCurrentStep(),
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentStep() {
    switch (_currentStep) {
      case 0:
        return _buildNameEntryStep();
      case 1:
        return _buildTrainingStep();
      case 2:
        return _buildResultStep();
      default:
        return _buildNameEntryStep();
    }
  }

  Widget _buildNameEntryStep() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(
          Icons.mic_external_on,
          size: 80,
          color: Color(0xFF2196F3),
        ),
        const SizedBox(height: 32),
        const Text(
          'Enhanced Voice Training',
          style: TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.bold,
            color: Color(0xFF2196F3),
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        const Text(
          'Continuous microphone with partial results\n10 automatic attempts • 7+ successes needed',
          style: TextStyle(
            fontSize: 16,
            color: Colors.grey,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 48),
        TextField(
          controller: _nameController,
          decoration: const InputDecoration(
            labelText: 'Word to Train',
            hintText: 'Enter your name or any word',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.text_fields),
            helperText: 'Use your real name or preferred word',
          ),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20),
          textCapitalization: TextCapitalization.words,
          onSubmitted: (_) => _startEnhancedTraining(),
        ),
        const SizedBox(height: 48),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed:
                _hasPermission && _isServiceInitialized && !_trainingInProgress
                    ? _startEnhancedTraining
                    : null,
            icon: const Icon(Icons.mic),
            label: Text(
              _trainingInProgress
                  ? 'Training in Progress...'
                  : _hasPermission && _isServiceInitialized
                      ? 'Start Enhanced Training'
                      : 'Initializing...',
              style: const TextStyle(fontSize: 18),
            ),
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, 56),
              backgroundColor: const Color(0xFF2196F3),
              foregroundColor: Colors.white,
            ),
          ),
        ),
        if (!_hasPermission || !_isServiceInitialized) ...[
          const SizedBox(height: 16),
          Text(
            !_hasPermission
                ? 'Please grant microphone permission'
                : 'Setting up voice training service...',
            style: const TextStyle(color: Colors.orange),
            textAlign: TextAlign.center,
          ),
          if (!_hasPermission) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: _checkAndRequestPermissions,
              child: const Text('Request Permission'),
            ),
          ],
        ],
        const SizedBox(height: 32),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.blue.shade50,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.blue.shade200),
          ),
          child: const Text(
            'Enhanced Training Features:\n'
            '• Continuous microphone listening (no sudden stops)\n'
            '• Real-time partial result display\n'
            '• Automatic restart on errors\n'
            '• Extended 5-minute listening cycles\n'
            '• Shows exactly what it hears as you speak\n'
            '• More reliable than previous versions',
            style: TextStyle(
              fontSize: 14,
              color: Color(0xFF1976D2),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTrainingStep() {
    return Column(
      children: [
        // Progress header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Training "$_targetWord"',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFF2196F3),
              ),
            ),
            Text(
              '$_currentAttempt/10',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.grey,
              ),
            ),
          ],
        ),

        const SizedBox(height: 16),

        // Progress bar
        AnimatedBuilder(
          animation: _progressAnimation,
          builder: (context, child) {
            return Column(
              children: [
                LinearProgressIndicator(
                  value: _progressAnimation.value,
                  backgroundColor: Colors.grey.shade300,
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(Color(0xFF2196F3)),
                ),
                const SizedBox(height: 8),
                Text(
                  '$_successfulAttempts successful attempts • ${_successfulAttempts > 0 ? ((_successfulAttempts / (_currentAttempt > 0 ? _currentAttempt : 1)) * 100).toStringAsFixed(0) : '0'}% success rate',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey.shade600,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            );
          },
        ),

        const SizedBox(height: 32),

        // Microphone visualization with enhanced state feedback
        AnimatedBuilder(
          animation: _pulseAnimation,
          builder: (context, child) {
            return Transform.scale(
              scale: _trainingInProgress ? _pulseAnimation.value : 1.0,
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: _currentState == ListeningState.training
                        ? [Colors.orange.shade400, Colors.orange.shade600]
                        : _currentState == ListeningState.error
                            ? [Colors.red.shade400, Colors.red.shade600]
                            : [Colors.grey.shade400, Colors.grey.shade600],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (_currentState == ListeningState.training
                              ? Colors.orange.shade400
                              : _currentState == ListeningState.error
                                  ? Colors.red.shade400
                                  : Colors.grey.shade400)
                          .withOpacity(0.4),
                      blurRadius: _trainingInProgress ? 30 : 20,
                      spreadRadius: _trainingInProgress ? 8 : 4,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.mic,
                  size: 70,
                  color: Colors.white,
                ),
              ),
            );
          },
        ),

        const SizedBox(height: 32),

        // Status display with partial results and state information
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _currentState == ListeningState.error
                ? Colors.red.shade50
                : Colors.orange.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _currentState == ListeningState.error
                  ? Colors.red.shade300
                  : Colors.orange.shade300,
            ),
          ),
          child: Column(
            children: [
              Text(
                _statusMessage,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: _currentState == ListeningState.error
                      ? Colors.red.shade700
                      : const Color(0xFFE65100),
                ),
                textAlign: TextAlign.center,
              ),
              if (_currentPartialResult.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.orange.shade200),
                  ),
                  child: Text(
                    'Hearing: "$_currentPartialResult"',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.green.shade700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                'State: ${_getStateDescription()} ${_isTrainingActuallyComplete() ? "(Complete)" : ""}',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade600,
                  fontStyle: FontStyle.italic,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),

        // Training progress indicators
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _buildProgressIndicator(
                'Attempts', '$_currentAttempt/10', Icons.mic),
            _buildProgressIndicator(
                'Matches', '$_successfulAttempts', Icons.check_circle,
                color: _successfulAttempts >= 7 ? Colors.green : Colors.orange),
            _buildProgressIndicator('Required', '7', Icons.flag),
          ],
        ),

        const SizedBox(height: 24),

        // Control button
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _trainingInProgress ? _stopTraining : null,
            icon: const Icon(Icons.stop),
            label: const Text(
              'Stop Training',
              style: TextStyle(fontSize: 18),
            ),
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, 56),
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
          ),
        ),

        const SizedBox(height: 16),

        // Training tips
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.blue.shade50,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.blue.shade200),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Training Tips:',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1976D2),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '• Speak clearly and at normal volume\n'
                '• Watch for partial results in real-time\n'
                '• Microphone stays active throughout\n'
                '• Each attempt lasts up to 10 seconds',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.blue.shade700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProgressIndicator(String label, String value, IconData icon,
      {Color? color}) {
    return Column(
      children: [
        Icon(icon, size: 24, color: color ?? Colors.grey.shade600),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: color ?? Colors.grey.shade800,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: Colors.grey.shade600,
          ),
        ),
      ],
    );
  }

  Widget _buildResultStep() {
    final isSuccessful = _successfulAttempts >= 7;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 120,
          height: 120,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isSuccessful ? Colors.green.shade50 : Colors.red.shade50,
            border: Border.all(
              color: isSuccessful ? Colors.green : Colors.red,
              width: 3,
            ),
          ),
          child: Icon(
            isSuccessful ? Icons.check_circle : Icons.error,
            size: 80,
            color: isSuccessful ? Colors.green : Colors.red,
          ),
        ),

        const SizedBox(height: 32),

        Text(
          isSuccessful ? 'Training Successful!' : 'Training Failed',
          style: TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.bold,
            color: isSuccessful ? Colors.green : Colors.red,
          ),
          textAlign: TextAlign.center,
        ),

        const SizedBox(height: 16),

        Text(
          '$_successfulAttempts out of $_totalAttempts attempts successful',
          style: TextStyle(
            fontSize: 18,
            color: Colors.grey.shade600,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          '${((_successfulAttempts / _totalAttempts) * 100).toStringAsFixed(1)}% success rate (need 70%+)',
          style: TextStyle(
            fontSize: 16,
            color: Colors.grey.shade600,
          ),
          textAlign: TextAlign.center,
        ),

        const SizedBox(height: 16),
        // Show training completion status
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _isTrainingActuallyComplete()
                ? Colors.green.shade100
                : Colors.orange.shade100,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: _isTrainingActuallyComplete()
                  ? Colors.green.shade300
                  : Colors.orange.shade300,
            ),
          ),
          child: Text(
            _isTrainingActuallyComplete()
                ? 'Training Complete • Final State: ${_getStateDescription()}'
                : 'Training Status: ${_getStateDescription()}',
            style: TextStyle(
              fontSize: 12,
              color: _isTrainingActuallyComplete()
                  ? Colors.green.shade700
                  : Colors.orange.shade700,
              fontWeight: FontWeight.w500,
            ),
            textAlign: TextAlign.center,
          ),
        ),

        const SizedBox(height: 32),

        // Result summary stats
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isSuccessful ? Colors.green.shade50 : Colors.red.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSuccessful ? Colors.green.shade300 : Colors.red.shade300,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildSummaryItem('Attempts', '$_totalAttempts', Icons.mic),
              _buildSummaryItem(
                  'Successful', '$_successfulAttempts', Icons.check_circle),
              _buildSummaryItem('Required', '7', Icons.flag),
            ],
          ),
        ),

        const SizedBox(height: 32),

        // Enhanced training info
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.blue.shade50,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.blue.shade200),
          ),
          child: Text(
            isSuccessful
                ? 'Training completed with enhanced microphone handling!\n'
                    'Continuous listening, partial results, and auto-restart worked perfectly.'
                : 'Training used enhanced features but needs more practice.\n'
                    'Try speaking more clearly or in a quieter environment.',
            style: TextStyle(
              fontSize: 14,
              color: Colors.blue.shade700,
            ),
            textAlign: TextAlign.center,
          ),
        ),

        const SizedBox(height: 48),

        if (isSuccessful) ...[
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _completeSuccessfulTraining,
              icon: const Icon(Icons.home),
              label: const Text(
                'Continue to Home',
                style: TextStyle(fontSize: 18),
              ),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(0, 56),
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
              ),
            ),
          ),
        ] else ...[
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _retryTraining,
              icon: const Icon(Icons.refresh),
              label: const Text(
                'Try Again (Enhanced Mode)',
                style: TextStyle(fontSize: 18),
              ),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(0, 56),
                backgroundColor: Colors.orange,
                foregroundColor: Colors.white,
              ),
            ),
          ),
        ],

        const SizedBox(height: 16),

        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              if (mounted && !_isDisposed) {
                setState(() {
                  _currentStep = 0;
                  _targetWord = null;
                  _attemptLogs.clear();
                  _currentAttempt = 0;
                  _successfulAttempts = 0;
                  _trainingCompleted = false;
                  _currentPartialResult = '';
                });
              }
            },
            icon: const Icon(Icons.edit),
            label: const Text(
              'Train Different Word',
              style: TextStyle(fontSize: 16),
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 48),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryItem(String label, String value, IconData icon) {
    return Column(
      children: [
        Icon(icon, size: 24, color: Colors.grey.shade600),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Colors.grey.shade800,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: Colors.grey.shade600,
          ),
        ),
      ],
    );
  }
}
