// lib/main.dart
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'notification_helper.dart';
import 'storage_helper.dart';
import 'voice_training_screen.dart';
import 'home_screen.dart';
import 'background_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize notification helper first
  await NotificationHelper.initialize();

  // Initialize background service
  await BackgroundVoiceService.initializeService();

  // Request all necessary permissions
  await requestPermissions();

  runApp(const MyApp());
}

Future<void> requestPermissions() async {
  // Request microphone permission
  final micStatus = await Permission.microphone.request();
  if (micStatus.isDenied) {
    print('Microphone permission denied');
  }

  // Request notification permission (Android 13+)
  if (await Permission.notification.isDenied) {
    final notificationStatus = await Permission.notification.request();
    if (notificationStatus.isDenied) {
      print('Notification permission denied');
    }
  }

  // Request to ignore battery optimizations (important for background service)
  if (await Permission.ignoreBatteryOptimizations.isDenied) {
    await Permission.ignoreBatteryOptimizations.request();
  }

  // Request system alert window permission (for overlay notifications)
  if (await Permission.systemAlertWindow.isDenied) {
    await Permission.systemAlertWindow.request();
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Voice Detection App',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: const SplashScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _initializeApp();
  }

  Future<void> _initializeApp() async {
    // Show splash screen for a moment
    await Future.delayed(const Duration(seconds: 2));

    if (!mounted) return;

    // Check if training is complete
    final isTrainingComplete = await StorageHelper.isTrainingComplete();
    final targetName = await StorageHelper.getName();

    if (isTrainingComplete && targetName != null) {
      // Training is complete, go to home screen
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (context) => const HomeScreen()),
      );

      // Check if service should be running and start it
      final shouldServiceRun = await StorageHelper.isServiceRunning();
      if (shouldServiceRun) {
        await BackgroundVoiceService.startService();
      }
    } else {
      // Training not complete, go to training screen
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (context) => const VoiceTrainingScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.primary,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.2),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.mic,
                size: 80,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 30),
            const Text(
              'Voice Detection App',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Always listening for your voice',
              style: TextStyle(
                fontSize: 16,
                color: Colors.white.withOpacity(0.9),
              ),
            ),
            const SizedBox(height: 40),
            const SizedBox(
              width: 50,
              height: 50,
              child: CircularProgressIndicator(
                color: Colors.white,
                strokeWidth: 3,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Initializing...',
              style: TextStyle(
                fontSize: 14,
                color: Colors.white.withOpacity(0.8),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
