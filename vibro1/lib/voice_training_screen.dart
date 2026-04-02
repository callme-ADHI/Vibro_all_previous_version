// lib/voice_training_screen.dart
import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'storage_helper.dart';
import 'home_screen.dart';

class VoiceTrainingScreen extends StatefulWidget {
  const VoiceTrainingScreen({super.key});

  @override
  State<VoiceTrainingScreen> createState() => _VoiceTrainingScreenState();
}

class _VoiceTrainingScreenState extends State<VoiceTrainingScreen> {
  final TextEditingController _nameController = TextEditingController();
  final stt.SpeechToText _speech = stt.SpeechToText();

  bool _isListening = false;
  bool _speechEnabled = false;
  bool _isTraining = false;
  String _targetName = '';
  int _trainingProgress = 0;
  final int _maxTrainingCount = 10;
  String _lastWords = '';
  String _feedback = '';

  @override
  void initState() {
    super.initState();
    _initSpeech();
    _loadExistingName();
  }

  Future<void> _loadExistingName() async {
    final savedName = await StorageHelper.getName();
    if (savedName != null) {
      _nameController.text = savedName;
    }
  }

  void _initSpeech() async {
    _speechEnabled = await _speech.initialize();
    setState(() {});
  }

  void _startTraining() {
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a name to train')),
      );
      return;
    }

    setState(() {
      _isTraining = true;
      _targetName = _nameController.text.trim().toLowerCase();
      _trainingProgress = 0;
      _feedback = 'Say "${_nameController.text.trim()}" clearly';
    });

    _startListening();
  }

  void _startListening() async {
    if (!_speechEnabled) return;

    setState(() {
      _isListening = true;
      _lastWords = '';
    });

    await _speech.listen(
      onResult: (result) {
        setState(() {
          _lastWords = result.recognizedWords.toLowerCase();
        });

        if (result.finalResult) {
          _processTrainingResult(_lastWords);
        }
      },
      listenOptions: stt.SpeechListenOptions(
        listenMode: stt.ListenMode.confirmation,
        cancelOnError: true,
        partialResults: true,
      ),
    );
  }

  void _processTrainingResult(String recognizedText) {
    final words = recognizedText.split(' ');
    bool nameDetected = words.any((word) =>
        word.toLowerCase().contains(_targetName) ||
        _targetName.contains(word.toLowerCase()));

    if (nameDetected && recognizedText.isNotEmpty) {
      setState(() {
        _trainingProgress++;
        _feedback = 'Good! Progress: $_trainingProgress/$_maxTrainingCount';
      });

      if (_trainingProgress >= _maxTrainingCount) {
        _completeTraining();
        return;
      }
    } else {
      setState(() {
        _feedback = 'Try again. Say "${_nameController.text.trim()}" clearly';
      });
    }

    // Continue listening for next attempt
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (_isTraining && _trainingProgress < _maxTrainingCount) {
        _startListening();
      }
    });

    setState(() {
      _isListening = false;
    });
  }

  void _completeTraining() async {
    await StorageHelper.saveName(_nameController.text.trim());
    await StorageHelper.saveTrainingComplete(true);

    setState(() {
      _isTraining = false;
      _isListening = false;
      _feedback = 'Training completed successfully!';
    });

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Training complete! You can now use voice detection.'),
        backgroundColor: Colors.green,
      ),
    );

    // Navigate to home screen
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (context) => const HomeScreen()),
    );
  }

  void _stopTraining() {
    setState(() {
      _isTraining = false;
      _isListening = false;
      _trainingProgress = 0;
      _feedback = '';
    });
    _speech.stop();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _speech.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Voice Training'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.record_voice_over,
              size: 80,
              color: Colors.blue,
            ),
            const SizedBox(height: 32),
            const Text(
              'Enter the name you want to train',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _nameController,
              enabled: !_isTraining,
              decoration: const InputDecoration(
                labelText: 'Name (e.g., Dad, Mom, etc.)',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.person),
              ),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 32),
            if (!_isTraining) ...[
              ElevatedButton.icon(
                onPressed: _speechEnabled ? _startTraining : null,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Start Training'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(200, 50),
                  textStyle: const TextStyle(fontSize: 16),
                ),
              ),
            ] else ...[
              Text(
                'Training Progress: $_trainingProgress/$_maxTrainingCount',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              LinearProgressIndicator(
                value: _trainingProgress / _maxTrainingCount,
                minHeight: 8,
              ),
              const SizedBox(height: 24),
              if (_isListening) ...[
                const Icon(
                  Icons.mic,
                  color: Colors.red,
                  size: 60,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Listening...',
                  style: TextStyle(fontSize: 16, color: Colors.red),
                ),
              ] else ...[
                const Icon(
                  Icons.mic_off,
                  color: Colors.grey,
                  size: 60,
                ),
              ],
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _stopTraining,
                icon: const Icon(Icons.stop),
                label: const Text('Stop Training'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(200, 50),
                ),
              ),
            ],
            const SizedBox(height: 32),
            if (_feedback.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.blue.shade200),
                ),
                child: Text(
                  _feedback,
                  style: const TextStyle(fontSize: 16),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
            if (_lastWords.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Heard: "$_lastWords"',
                style:
                    const TextStyle(fontSize: 14, fontStyle: FontStyle.italic),
                textAlign: TextAlign.center,
              ),
            ],
            if (!_speechEnabled) ...[
              const SizedBox(height: 32),
              const Text(
                'Speech recognition not available',
                style: TextStyle(color: Colors.red),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
