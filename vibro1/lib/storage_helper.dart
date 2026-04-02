// lib/storage_helper.dart
import 'package:shared_preferences/shared_preferences.dart';

class StorageHelper {
  static const String _nameKey = 'trained_name';
  static const String _trainingCompleteKey = 'training_complete';
  static const String _serviceRunningKey = 'service_running';

  static Future<void> saveName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_nameKey, name);
  }

  static Future<String?> getName() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_nameKey);
  }

  static Future<void> saveTrainingComplete(bool isComplete) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_trainingCompleteKey, isComplete);
  }

  static Future<bool> isTrainingComplete() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_trainingCompleteKey) ?? false;
  }

  static Future<void> saveServiceRunning(bool isRunning) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_serviceRunningKey, isRunning);
  }

  static Future<bool> isServiceRunning() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_serviceRunningKey) ?? false;
  }

  static Future<void> clearTraining() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_nameKey);
    await prefs.remove(_trainingCompleteKey);
    await prefs.setBool(_serviceRunningKey, false);
  }
}
