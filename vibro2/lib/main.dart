// FILE: lib/main.dart
// FIXED: Stable app initialization with proper service setup and continuous microphone toggle (2025-09-13)

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'notification_helper.dart';
import 'storage_helper.dart';
import 'listening_service.dart';
import 'helpers/bluetooth_helper.dart';
import 'voice_training_screen.dart';

// Global ListeningService instance that persists across the entire app
late ListeningService globalListeningService;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Set system UI overlay style
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.white,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  // Initialize core services
  await _initializeServices();

  // Request all necessary permissions
  await _requestPermissions();

  runApp(const Vibro2App());
}

Future<void> _initializeServices() async {
  try {
    // Initialize storage first
    await StorageHelper.initialize();
    debugPrint('Main: ✓ Storage initialized');

    // Initialize notification system FIRST - this creates all channels
    await NotificationHelper.initialize();
    debugPrint('Main: ✓ Notifications initialized with proper channels');

    // Initialize foreground task service with matching channel
    await _initializeForegroundService();
    debugPrint('Main: ✓ Foreground service initialized');

    // Initialize GLOBAL listening service (singleton) - this persists throughout app lifetime
    globalListeningService = ListeningService();
    await globalListeningService.initialize();
    debugPrint(
        'Main: ✓ Global ListeningService initialized and will persist across all screens');
  } catch (e) {
    debugPrint('Main: Service initialization error: $e');
    // Don't rethrow - let app continue with limited functionality
    // Service will auto-reinitialize when needed
  }
}

Future<void> _initializeForegroundService() async {
  try {
    // Use consistent channel ID that matches NotificationHelper
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId:
            'vibro_service', // Matches NotificationHelper._serviceChannel
        channelName: 'Voice Detection Service',
        channelDescription:
            'Shows when voice detection is running in background',
        channelImportance:
            NotificationChannelImportance.LOW, // Low importance for service
        priority: NotificationPriority.LOW,
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: true,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction:
            ForegroundTaskEventAction.repeat(5000), // Check every 5 seconds
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
    debugPrint(
        'Main: ✓ Foreground service configuration matches notification channels');
  } catch (e) {
    debugPrint('Main: Foreground service init error: $e');
  }
}

Future<void> _requestPermissions() async {
  final permissions = <Permission>[
    Permission.microphone,
    Permission.notification,
  ];

  // Add optional permissions based on platform availability
  try {
    if (await Permission.systemAlertWindow.status !=
        PermissionStatus.permanentlyDenied) {
      permissions.add(Permission.systemAlertWindow);
    }
  } catch (e) {
    debugPrint('Main: System alert window permission not available: $e');
  }

  try {
    if (await Permission.ignoreBatteryOptimizations.status !=
        PermissionStatus.permanentlyDenied) {
      permissions.add(Permission.ignoreBatteryOptimizations);
    }
  } catch (e) {
    debugPrint('Main: Battery optimization permission not available: $e');
  }

  // Add Bluetooth permissions for Android 12+ (if available)
  try {
    if (await Permission.bluetoothScan.status !=
        PermissionStatus.permanentlyDenied) {
      permissions.addAll([
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.bluetoothAdvertise,
        Permission.locationWhenInUse,
      ]);
    }
  } catch (e) {
    debugPrint(
        'Main: Bluetooth permissions not available on this platform: $e');
  }

  // Request all permissions
  final statuses = await permissions.request();

  // Log permission status
  statuses.forEach((permission, status) {
    debugPrint('Main: ${permission.toString()} permission: $status');

    // Show user-friendly message for critical permissions
    if (permission == Permission.microphone && !status.isGranted) {
      debugPrint(
          'Main: WARNING - Microphone permission denied. Voice detection will not work.');
    }
    if (permission == Permission.notification && !status.isGranted) {
      debugPrint(
          'Main: WARNING - Notification permission denied. Alerts may not work.');
    }
  });

  // Request battery optimization exemption separately (Android specific)
  try {
    final batteryStatus = await Permission.ignoreBatteryOptimizations.status;
    if (!batteryStatus.isGranted) {
      debugPrint(
          'Main: Requesting battery optimization exemption for background operation');
      await Permission.ignoreBatteryOptimizations.request();
    }
  } catch (e) {
    debugPrint('Main: Battery optimization permission not available: $e');
  }
}

class Vibro2App extends StatelessWidget {
  const Vibro2App({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => BluetoothHelper()),
      ],
      child: MaterialApp(
        title: 'Vibro2 Voice Detection',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF2196F3),
            brightness: Brightness.light,
          ),
          useMaterial3: true,
          appBarTheme: const AppBarTheme(
            centerTitle: true,
            elevation: 0,
            backgroundColor: Colors.transparent,
            foregroundColor: Colors.black87,
            systemOverlayStyle: SystemUiOverlayStyle.dark,
            titleTextStyle: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
            ),
          ),
          elevatedButtonTheme: ElevatedButtonThemeData(
            style: ElevatedButton.styleFrom(
              elevation: 2,
              shadowColor: Colors.black26,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
            ),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
            ),
          ),
          cardTheme: CardThemeData(
            elevation: 4,
            shadowColor: Colors.black12,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            margin: const EdgeInsets.all(8),
          ),
          snackBarTheme: SnackBarThemeData(
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        home: const SplashScreen(),
        routes: {
          '/home': (context) => const HomeScreen(),
          '/splash': (context) => const SplashScreen(),
          '/training': (context) => const VoiceTrainingScreen(),
        },
      ),
    );
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late AnimationController _logoController;
  late AnimationController _textController;
  late AnimationController _fadeController;

  late Animation<double> _logoScale;
  late Animation<double> _textOpacity;
  late Animation<double> _fadeOpacity;

  @override
  void initState() {
    super.initState();
    _initializeAnimations();
    _startSplashSequence();
  }

  @override
  void dispose() {
    _logoController.dispose();
    _textController.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  void _initializeAnimations() {
    // Logo scaling animation
    _logoController = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    );

    // Text fade in animation
    _textController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );

    // Fade out animation
    _fadeController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );

    _logoScale = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _logoController,
      curve: Curves.elasticOut,
    ));

    _textOpacity = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _textController,
      curve: Curves.easeInOut,
    ));

    _fadeOpacity = Tween<double>(
      begin: 1.0,
      end: 0.0,
    ).animate(CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeInOut,
    ));
  }

  void _startSplashSequence() async {
    try {
      // Start logo animation immediately
      _logoController.forward();

      // Start text animation after a brief delay
      await Future.delayed(const Duration(milliseconds: 600));
      if (mounted) {
        _textController.forward();
      }

      // Wait for animations to complete, then navigate
      await Future.delayed(const Duration(milliseconds: 1400));
      if (mounted) {
        await _fadeController.forward();
        _navigateToHome();
      }
    } catch (e) {
      debugPrint('SplashScreen: Animation error: $e');
      // Navigate anyway if animations fail
      if (mounted) {
        _navigateToHome();
      }
    }
  }

  void _navigateToHome() {
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            const HomeScreen(),
        transitionDuration: const Duration(milliseconds: 300),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(
            opacity: animation,
            child: child,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: AnimatedBuilder(
        animation: Listenable.merge(
            [_logoController, _textController, _fadeController]),
        builder: (context, child) {
          return Opacity(
            opacity: _fadeOpacity.value,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    const Color(0xFF2196F3).withOpacity(0.1),
                    Colors.white,
                    const Color(0xFF2196F3).withOpacity(0.05),
                  ],
                ),
              ),
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Animated Logo
                    Transform.scale(
                      scale: _logoScale.value,
                      child: Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const RadialGradient(
                            colors: [
                              Color(0xFF2196F3),
                              Color(0xFF1976D2),
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Color(0xFF2196F3).withOpacity(0.3),
                              blurRadius: 20,
                              spreadRadius: 5,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.vibration,
                          size: 60,
                          color: Colors.white,
                        ),
                      ),
                    ),

                    const SizedBox(height: 32),

                    // Animated Text
                    Opacity(
                      opacity: _textOpacity.value,
                      child: Column(
                        children: [
                          ShaderMask(
                            shaderCallback: (bounds) => const LinearGradient(
                              colors: [
                                Color(0xFF2196F3),
                                Color(0xFF1976D2),
                              ],
                            ).createShader(bounds),
                            child: const Text(
                              'Vibro2',
                              style: TextStyle(
                                fontSize: 48,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                letterSpacing: 2,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Voice Detection System',
                            style: TextStyle(
                              fontSize: 16,
                              color: Colors.grey.shade600,
                              letterSpacing: 1,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 80),

                    // Loading indicator
                    Opacity(
                      opacity: _textOpacity.value,
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            const Color(0xFF2196F3).withOpacity(0.7),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ============================================================================
// HOME SCREEN WITH PROPER TOGGLE LOGIC
// ============================================================================

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  // Toggle state management - this is the key fix
  bool _isListeningEnabled = false; // Master switch state
  bool _isTogglingInProgress = false; // Prevent rapid toggling

  // Stream subscriptions for real-time updates
  StreamSubscription<bool>? _isListeningSubscription;
  StreamSubscription<ListeningState>? _stateSubscription;
  StreamSubscription<String>? _detectionSubscription;
  StreamSubscription<String>? _statusSubscription;

  // Current service state
  ListeningState _currentState = ListeningState.idle;
  String _currentStatus = 'Voice detection is off';
  String? _lastDetection;
  DateTime? _lastDetectionTime;
  String? _targetName;

  // UI state
  bool _hasPermissions = false;
  bool _serviceInitialized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeHomeScreen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _isListeningSubscription?.cancel();
    _stateSubscription?.cancel();
    _detectionSubscription?.cancel();
    _statusSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (state == AppLifecycleState.resumed) {
      // App came back to foreground - refresh state
      debugPrint('HomeScreen: App resumed - refreshing service state');
      _refreshServiceState();
    }
  }

  Future<void> _initializeHomeScreen() async {
    debugPrint('HomeScreen: Initializing...');

    try {
      // Load target name
      await _loadTargetName();

      // Check permissions
      await _checkPermissions();

      // Initialize service connection
      await _initializeServiceConnection();

      // Set up stream listeners for real-time updates
      _setupStreamListeners();

      // Refresh current state
      _refreshServiceState();

      debugPrint('HomeScreen: ✓ Initialization complete');
    } catch (e) {
      debugPrint('HomeScreen: Initialization error: $e');
      if (mounted) {
        _showErrorSnackBar('Failed to initialize voice detection: $e');
      }
    }
  }

  Future<void> _loadTargetName() async {
    try {
      _targetName = await StorageHelper.getName();
      debugPrint('HomeScreen: Target name loaded: $_targetName');
    } catch (e) {
      debugPrint('HomeScreen: Error loading target name: $e');
    }
  }

  Future<void> _checkPermissions() async {
    try {
      final micStatus = await Permission.microphone.status;
      final notificationStatus = await Permission.notification.status;

      final hasRequiredPermissions = micStatus.isGranted;

      if (mounted) {
        setState(() {
          _hasPermissions = hasRequiredPermissions;
        });
      }

      debugPrint(
          'HomeScreen: Permissions - Mic: $micStatus, Notifications: $notificationStatus');

      if (!hasRequiredPermissions && mounted) {
        _showErrorSnackBar(
            'Microphone permission is required for voice detection');
      }
    } catch (e) {
      debugPrint('HomeScreen: Permission check error: $e');
    }
  }

  Future<void> _initializeServiceConnection() async {
    try {
      // Ensure global service is initialized
      final isReady = await globalListeningService.restartIfDisposed();

      if (mounted) {
        setState(() {
          _serviceInitialized = isReady;
        });
      }

      debugPrint('HomeScreen: Service connection ready: $isReady');
    } catch (e) {
      debugPrint('HomeScreen: Service connection error: $e');
      if (mounted) {
        setState(() {
          _serviceInitialized = false;
        });
      }
    }
  }

  void _setupStreamListeners() {
    // Listen to service state changes
    _stateSubscription = globalListeningService.stateStream.listen(
      (state) {
        if (mounted) {
          setState(() {
            _currentState = state;
          });

          // Update listening enabled state based on service state
          if (state == ListeningState.listening && !_isListeningEnabled) {
            setState(() {
              _isListeningEnabled = true;
            });
          } else if (state == ListeningState.idle && _isListeningEnabled) {
            setState(() {
              _isListeningEnabled = false;
            });
          }

          debugPrint('HomeScreen: Service state changed to: $state');
        }
      },
      onError: (error) {
        debugPrint('HomeScreen: State stream error: $error');
      },
    );

    // Listen to actual listening state changes
    _isListeningSubscription = globalListeningService.isListeningStream.listen(
      (isListening) {
        debugPrint('HomeScreen: Is listening changed to: $isListening');
        // Real-time sync with service state
      },
      onError: (error) {
        debugPrint('HomeScreen: Listening stream error: $error');
      },
    );

    // Listen to voice detections
    _detectionSubscription = globalListeningService.detectionStream.listen(
      (detection) {
        if (mounted) {
          setState(() {
            _lastDetection = detection;
            _lastDetectionTime = DateTime.now();
          });

          debugPrint('HomeScreen: Voice detected: $detection');
          _showDetectionSnackBar('Voice detected: $detection');
        }
      },
      onError: (error) {
        debugPrint('HomeScreen: Detection stream error: $error');
      },
    );

    // Listen to status updates
    _statusSubscription = globalListeningService.statusStream.listen(
      (status) {
        if (mounted) {
          setState(() {
            _currentStatus = status;
          });
        }
      },
      onError: (error) {
        debugPrint('HomeScreen: Status stream error: $error');
      },
    );

    debugPrint('HomeScreen: ✓ Stream listeners set up');
  }

  void _refreshServiceState() {
    if (mounted) {
      setState(() {
        _currentState = globalListeningService.currentState;
        _isListeningEnabled = globalListeningService.isListening;
        _serviceInitialized = globalListeningService.isInitialized;
      });

      // Update status based on current state
      _updateStatusFromState(_currentState);
    }
  }

  void _updateStatusFromState(ListeningState state) {
    String status;
    switch (state) {
      case ListeningState.listening:
        status = _targetName != null
            ? 'Listening for "$_targetName"...'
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

    if (mounted && _currentStatus != status) {
      setState(() {
        _currentStatus = status;
      });
    }
  }

  // ============================================================================
  // FIXED TOGGLE LOGIC - This ensures microphone stays ON continuously
  // ============================================================================

  Future<void> _toggleVoiceDetection() async {
    if (_isTogglingInProgress) {
      debugPrint('HomeScreen: Toggle already in progress - ignoring');
      return;
    }

    if (!_hasPermissions) {
      await _requestPermissions();
      if (!_hasPermissions) {
        _showErrorSnackBar('Microphone permission is required');
        return;
      }
    }

    if (!_serviceInitialized) {
      _showErrorSnackBar('Voice detection service not ready');
      return;
    }

    if (_targetName == null || _targetName!.isEmpty) {
      _showErrorSnackBar(
          'No target name configured. Please complete voice training first.');
      return;
    }

    setState(() {
      _isTogglingInProgress = true;
    });

    try {
      if (_isListeningEnabled) {
        // TURN OFF - Stop continuous listening
        debugPrint('HomeScreen: TURNING OFF voice detection');

        await globalListeningService.stopListening();

        if (mounted) {
          setState(() {
            _isListeningEnabled = false;
            _currentStatus = 'Voice detection stopped';
          });
        }

        _showSuccessSnackBar('Voice detection stopped');
        debugPrint('HomeScreen: ✓ Voice detection turned OFF');
      } else {
        // TURN ON - Start continuous listening
        debugPrint('HomeScreen: TURNING ON voice detection for "$_targetName"');

        final success = await globalListeningService.startListening();

        if (success) {
          if (mounted) {
            setState(() {
              _isListeningEnabled = true;
              _currentStatus = 'Starting voice detection...';
            });
          }

          _showSuccessSnackBar(
              'Voice detection started - listening for "$_targetName"');
          debugPrint(
              'HomeScreen: ✓ Voice detection turned ON and will stay ON continuously');
        } else {
          _showErrorSnackBar('Failed to start voice detection');
          debugPrint('HomeScreen: ❌ Failed to start voice detection');
        }
      }
    } catch (e) {
      debugPrint('HomeScreen: Toggle error: $e');
      _showErrorSnackBar('Error toggling voice detection: $e');

      // Reset state on error
      if (mounted) {
        setState(() {
          _isListeningEnabled = false;
          _currentStatus = 'Voice detection error';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isTogglingInProgress = false;
        });
      }
    }
  }

  Future<void> _requestPermissions() async {
    try {
      final micResult = await Permission.microphone.request();
      final notificationResult = await Permission.notification.request();

      final hasRequired = micResult.isGranted;

      if (mounted) {
        setState(() {
          _hasPermissions = hasRequired;
        });
      }

      debugPrint(
          'HomeScreen: Permissions requested - Mic: $micResult, Notifications: $notificationResult');

      if (!hasRequired) {
        _showErrorSnackBar(
            'Microphone permission is required for voice detection');
      }
    } catch (e) {
      debugPrint('HomeScreen: Permission request error: $e');
    }
  }

  Future<void> _navigateToTraining() async {
    try {
      // Temporarily pause listening if active for training
      final wasListening = _isListeningEnabled;

      if (wasListening) {
        debugPrint('HomeScreen: Temporarily pausing listening for training');
        await globalListeningService.pauseListening();
      }

      if (!mounted) return;

      final result = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => const VoiceTrainingScreen(),
        ),
      );

      // Resume listening after training if it was active before
      if (wasListening && result != null) {
        debugPrint('HomeScreen: Resuming listening after training');
        await globalListeningService.resumeListening();
      }

      // Reload target name and refresh state
      await _loadTargetName();
      _refreshServiceState();
    } catch (e) {
      debugPrint('HomeScreen: Training navigation error: $e');
      _showErrorSnackBar('Error opening voice training: $e');
    }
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

  void _showDetectionSnackBar(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.mic, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(child: Text(message)),
          ],
        ),
        backgroundColor: Colors.orange,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Vibro2 Voice Detection'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_voice),
            onPressed: _navigateToTraining,
            tooltip: 'Voice Training',
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Status Header
              _buildStatusSection(),

              const SizedBox(height: 32),

              // Main Toggle Button
              _buildMainToggleButton(),

              const SizedBox(height: 24),

              // Quick Actions
              _buildQuickActions(),

              const SizedBox(height: 32),

              // Service Information
              _buildServiceInfo(),

              const SizedBox(height: 24),

              // Recent Detection
              if (_lastDetection != null) _buildRecentDetection(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusSection() {
    Color statusColor;
    IconData statusIcon;

    switch (_currentState) {
      case ListeningState.listening:
        statusColor = Colors.green;
        statusIcon = Icons.mic;
        break;
      case ListeningState.error:
        statusColor = Colors.red;
        statusIcon = Icons.error;
        break;
      case ListeningState.paused:
        statusColor = Colors.orange;
        statusIcon = Icons.pause;
        break;
      case ListeningState.training:
        statusColor = Colors.blue;
        statusIcon = Icons.school;
        break;
      default:
        statusColor = Colors.grey;
        statusIcon = Icons.mic_off;
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: statusColor.withOpacity(0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: statusColor.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Icon(
            statusIcon,
            size: 48,
            color: statusColor,
          ),
          const SizedBox(height: 12),
          Text(
            _currentStatus,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: statusColor,
            ),
            textAlign: TextAlign.center,
          ),
          if (_targetName != null) ...[
            const SizedBox(height: 8),
            Text(
              'Target: "$_targetName"',
              style: TextStyle(
                fontSize: 14,
                color: statusColor.withOpacity(0.8),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMainToggleButton() {
    final isReady =
        _hasPermissions && _serviceInitialized && _targetName != null;

    return SizedBox(
      width: double.infinity,
      height: 120,
      child: ElevatedButton(
        onPressed:
            (isReady && !_isTogglingInProgress) ? _toggleVoiceDetection : null,
        style: ElevatedButton.styleFrom(
          backgroundColor:
              _isListeningEnabled ? Colors.red : const Color(0xFF2196F3),
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.grey.shade300,
          elevation: _isListeningEnabled ? 8 : 4,
          shadowColor: _isListeningEnabled
              ? Colors.red.withOpacity(0.4)
              : Colors.blue.withOpacity(0.4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_isTogglingInProgress) ...[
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
                _isListeningEnabled ? Icons.mic_off : Icons.mic,
                size: 40,
              ),
              const SizedBox(height: 8),
              Text(
                _isListeningEnabled ? 'STOP LISTENING' : 'START LISTENING',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (!isReady) ...[
                const SizedBox(height: 4),
                Text(
                  _getReadinessMessage(),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.normal,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  String _getReadinessMessage() {
    if (!_hasPermissions) return 'Microphone permission needed';
    if (!_serviceInitialized) return 'Service initializing...';
    if (_targetName == null) return 'Complete voice training first';
    return 'Ready';
  }

  Widget _buildQuickActions() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _navigateToTraining,
            icon: const Icon(Icons.settings_voice),
            label: const Text('Voice Training'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 48),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _hasPermissions ? null : _requestPermissions,
            icon: Icon(_hasPermissions ? Icons.check_circle : Icons.security),
            label:
                Text(_hasPermissions ? 'Permissions OK' : 'Grant Permissions'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 48),
              foregroundColor: _hasPermissions ? Colors.green : Colors.orange,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildServiceInfo() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Service Status',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          _buildStatusRow('Microphone Permission', _hasPermissions),
          _buildStatusRow('Service Initialized', _serviceInitialized),
          _buildStatusRow('Target Name Set', _targetName != null),
          _buildStatusRow('Currently Listening', _isListeningEnabled),
          const SizedBox(height: 12),
          Text(
            'Current State: ${_currentState.name.toUpperCase()}',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Colors.grey.shade700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusRow(String label, bool status) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            status ? Icons.check_circle : Icons.cancel,
            size: 16,
            color: status ? Colors.green : Colors.red,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey.shade700,
              ),
            ),
          ),
          Text(
            status ? 'OK' : 'NO',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: status ? Colors.green : Colors.red,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentDetection() {
    final timeAgo =
        _lastDetectionTime != null ? _formatTimeAgo(_lastDetectionTime!) : '';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.record_voice_over,
                color: Colors.green.shade600,
                size: 20,
              ),
              const SizedBox(width: 8),
              const Text(
                'Last Detection',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '"$_lastDetection"',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: Colors.green.shade700,
            ),
          ),
          if (timeAgo.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              timeAgo,
              style: TextStyle(
                fontSize: 12,
                color: Colors.green.shade600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatTimeAgo(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inMinutes < 1) {
      return 'Just now';
    } else if (difference.inHours < 1) {
      return '${difference.inMinutes} minute${difference.inMinutes == 1 ? '' : 's'} ago';
    } else if (difference.inDays < 1) {
      return '${difference.inHours} hour${difference.inHours == 1 ? '' : 's'} ago';
    } else {
      return '${difference.inDays} day${difference.inDays == 1 ? '' : 's'} ago';
    }
  }
}
