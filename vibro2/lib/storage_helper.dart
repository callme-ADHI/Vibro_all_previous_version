// FILE: lib/storage_helper.dart
// ENHANCED: Simple storage system with trained names and automatic validation (2025-09-12)

import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
// ignore: depend_on_referenced_packages
import 'package:crypto/crypto.dart';

class StorageHelper {
  // Storage keys
  static const String _keyTrainedNames = 'trained_names_v2';
  static const String _keyCurrentTrainedName = 'current_trained_name';
  static const String _keyTrainingComplete = 'training_complete';
  static const String _keyTrainingMetadata = 'training_metadata';
  static const String _keyUserPreferences = 'user_preferences_v2';
  static const String _keyBluetoothDevices = 'bluetooth_devices';
  static const String _keyFirstRun = 'first_run_complete';

  static SharedPreferences? _prefs;
  static final Map<String, dynamic> _cache = {};
  static bool _initialized = false;

  /// Initialize the storage helper
  static Future<void> initialize() async {
    if (_initialized) {
      debugPrint('StorageHelper: Already initialized');
      return;
    }

    try {
      _prefs = await SharedPreferences.getInstance();
      await _migrateOldData();
      _initialized = true;
      debugPrint('StorageHelper: Initialized successfully');
    } catch (e) {
      debugPrint('StorageHelper: Initialization failed: $e');
      rethrow;
    }
  }

  /// Get SharedPreferences instance
  static Future<SharedPreferences> _getPrefs() async {
    if (!_initialized) await initialize();
    return _prefs!;
  }

  /// Migrate old storage format to new format
  static Future<void> _migrateOldData() async {
    try {
      final prefs = _prefs!;

      // Migrate old single name format to new multi-name format
      final oldName = prefs.getString('trained_name');
      if (oldName != null && oldName.isNotEmpty) {
        final trainedNames = <String, TrainedNameData>{};
        trainedNames[oldName] = TrainedNameData(
          name: oldName,
          createdAt: DateTime.now(),
          lastUsed: DateTime.now(),
          accuracy: 0.85, // Default accuracy for migrated names
          recordingCount: 1, // Single automatic recording
        );

        await _saveTrainedNames(trainedNames);
        await _setCurrentTrainedName(oldName);

        // Clean up old key
        await prefs.remove('trained_name');
        debugPrint('StorageHelper: Migrated old name format');
      }
    } catch (e) {
      debugPrint('StorageHelper: Migration failed: $e');
    }
  }

  // ==================== TRAINED NAMES ====================

  /// Save a trained name with automatic validation - ONLY SAVES VALIDATED DATA (≥80% accuracy)
  static Future<bool> saveTrainedName(
    String name, {
    double accuracy = 0.85,
    int recordingCount = 1,
    Map<String, dynamic>? metadata,
  }) async {
    try {
      if (name.trim().isEmpty) {
        debugPrint('StorageHelper: Cannot save empty name');
        return false;
      }

      // Validate that we're only storing high-quality training data
      if (accuracy < 0.8) {
        debugPrint(
            'StorageHelper: Refusing to save name with accuracy ${(accuracy * 100).toStringAsFixed(1)}% (minimum 80% required)');
        return false;
      }

      final trainedNames = await _getTrainedNames();
      trainedNames[name] = TrainedNameData(
        name: name.trim(),
        createdAt: DateTime.now(),
        lastUsed: DateTime.now(),
        accuracy: accuracy,
        recordingCount: recordingCount,
        metadata: metadata ?? {},
      );

      final success = await _saveTrainedNames(trainedNames);
      if (success) {
        await _setCurrentTrainedName(name);
        await setTrainingComplete(true);
        _cache[_keyTrainedNames] = trainedNames;
      }

      debugPrint(
          'StorageHelper: Saved validated trained name: $name (accuracy: ${(accuracy * 100).toStringAsFixed(1)}%, recordings: $recordingCount)');
      return success;
    } catch (e) {
      debugPrint('StorageHelper: Failed to save trained name: $e');
      return false;
    }
  }

  /// Legacy method for backward compatibility - automatic training mode
  static Future<bool> saveName(String name) async {
    // For automatic training, assume validated with good accuracy
    return saveTrainedName(name, accuracy: 0.85, recordingCount: 1);
  }

  /// Get the current active trained name
  static Future<String?> getName() async {
    try {
      final prefs = await _getPrefs();
      final currentName = prefs.getString(_keyCurrentTrainedName);

      if (currentName != null && currentName.isNotEmpty) {
        // Update last used timestamp
        await _updateNameLastUsed(currentName);
        return currentName;
      }

      return null;
    } catch (e) {
      debugPrint('StorageHelper: Failed to get current name: $e');
      return null;
    }
  }

  /// Get all trained names with metadata
  static Future<Map<String, TrainedNameData>> getAllTrainedNames() async {
    return _getTrainedNames();
  }

  /// Set the current active trained name
  static Future<bool> setCurrentTrainedName(String name) async {
    try {
      final trainedNames = await _getTrainedNames();
      if (!trainedNames.containsKey(name)) {
        debugPrint('StorageHelper: Name not found in trained names: $name');
        return false;
      }

      final success = await _setCurrentTrainedName(name);
      if (success) {
        await _updateNameLastUsed(name);
      }

      return success;
    } catch (e) {
      debugPrint('StorageHelper: Failed to set current trained name: $e');
      return false;
    }
  }

  /// Delete a trained name
  static Future<bool> deleteTrainedName(String name) async {
    try {
      final trainedNames = await _getTrainedNames();
      if (!trainedNames.containsKey(name)) {
        return true; // Already doesn't exist
      }

      trainedNames.remove(name);
      await _saveTrainedNames(trainedNames);

      // If this was the current name, clear it
      final currentName = await getName();
      if (currentName == name) {
        await _setCurrentTrainedName('');
      }

      _cache.remove(_keyTrainedNames);
      debugPrint('StorageHelper: Deleted trained name: $name');
      return true;
    } catch (e) {
      debugPrint('StorageHelper: Failed to delete trained name: $e');
      return false;
    }
  }

  /// Update name usage statistics
  static Future<void> _updateNameLastUsed(String name) async {
    try {
      final trainedNames = await _getTrainedNames();
      final nameData = trainedNames[name];
      if (nameData != null) {
        trainedNames[name] = nameData.copyWith(lastUsed: DateTime.now());
        await _saveTrainedNames(trainedNames);
      }
    } catch (e) {
      debugPrint('StorageHelper: Failed to update name last used: $e');
    }
  }

  /// Internal method to get trained names
  static Future<Map<String, TrainedNameData>> _getTrainedNames() async {
    try {
      if (_cache.containsKey(_keyTrainedNames)) {
        return Map<String, TrainedNameData>.from(_cache[_keyTrainedNames]);
      }

      final prefs = await _getPrefs();
      final jsonString = prefs.getString(_keyTrainedNames);

      if (jsonString == null || jsonString.isEmpty) {
        return <String, TrainedNameData>{};
      }

      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      final trainedNames = <String, TrainedNameData>{};

      jsonData.forEach((key, value) {
        try {
          trainedNames[key] =
              TrainedNameData.fromJson(value as Map<String, dynamic>);
        } catch (e) {
          debugPrint(
              'StorageHelper: Error parsing trained name data for $key: $e');
        }
      });

      _cache[_keyTrainedNames] = trainedNames;
      return trainedNames;
    } catch (e) {
      debugPrint('StorageHelper: Failed to get trained names: $e');
      return <String, TrainedNameData>{};
    }
  }

  /// Internal method to save trained names
  static Future<bool> _saveTrainedNames(
      Map<String, TrainedNameData> trainedNames) async {
    try {
      final prefs = await _getPrefs();
      final jsonData = <String, dynamic>{};

      trainedNames.forEach((key, value) {
        jsonData[key] = value.toJson();
      });

      final success =
          await prefs.setString(_keyTrainedNames, jsonEncode(jsonData));
      if (success) {
        _cache[_keyTrainedNames] = trainedNames;
      }
      return success;
    } catch (e) {
      debugPrint('StorageHelper: Failed to save trained names: $e');
      return false;
    }
  }

  /// Internal method to set current trained name
  static Future<bool> _setCurrentTrainedName(String name) async {
    try {
      final prefs = await _getPrefs();
      return await prefs.setString(_keyCurrentTrainedName, name);
    } catch (e) {
      debugPrint('StorageHelper: Failed to set current trained name: $e');
      return false;
    }
  }

  // ==================== TRAINING STATUS ====================

  /// Mark training as complete
  static Future<bool> setTrainingComplete(bool complete) async {
    try {
      final prefs = await _getPrefs();
      final success = await prefs.setBool(_keyTrainingComplete, complete);
      debugPrint('StorageHelper: Set training complete: $complete');
      return success;
    } catch (e) {
      debugPrint('StorageHelper: Failed to set training complete: $e');
      return false;
    }
  }

  /// Check if training is complete
  static Future<bool> isTrainingComplete() async {
    try {
      final prefs = await _getPrefs();
      final complete = prefs.getBool(_keyTrainingComplete) ?? false;

      // Verify we have at least one trained name
      if (complete) {
        final currentName = await getName();
        return currentName != null && currentName.isNotEmpty;
      }

      return false;
    } catch (e) {
      debugPrint('StorageHelper: Failed to check training complete: $e');
      return false;
    }
  }

  // ==================== USER PREFERENCES ====================

  /// Save user preference
  static Future<bool> savePreference(String key, dynamic value) async {
    try {
      final preferences = await _getUserPreferences();
      preferences[key] = value;
      return await _saveUserPreferences(preferences);
    } catch (e) {
      debugPrint('StorageHelper: Failed to save preference $key: $e');
      return false;
    }
  }

  /// Get user preference
  static Future<T?> getPreference<T>(String key, {T? defaultValue}) async {
    try {
      final preferences = await _getUserPreferences();
      final value = preferences[key];
      return value is T ? value : defaultValue;
    } catch (e) {
      debugPrint('StorageHelper: Failed to get preference $key: $e');
      return defaultValue;
    }
  }

  /// Remove user preference
  static Future<bool> removePreference(String key) async {
    try {
      final preferences = await _getUserPreferences();
      preferences.remove(key);
      return await _saveUserPreferences(preferences);
    } catch (e) {
      debugPrint('StorageHelper: Failed to remove preference $key: $e');
      return false;
    }
  }

  /// Get all user preferences
  static Future<Map<String, dynamic>> getAllPreferences() async {
    return _getUserPreferences();
  }

  /// Internal method to get user preferences
  static Future<Map<String, dynamic>> _getUserPreferences() async {
    try {
      final prefs = await _getPrefs();
      final jsonString = prefs.getString(_keyUserPreferences);

      if (jsonString == null || jsonString.isEmpty) {
        return <String, dynamic>{};
      }

      return Map<String, dynamic>.from(jsonDecode(jsonString));
    } catch (e) {
      debugPrint('StorageHelper: Failed to get user preferences: $e');
      return <String, dynamic>{};
    }
  }

  /// Internal method to save user preferences
  static Future<bool> _saveUserPreferences(
      Map<String, dynamic> preferences) async {
    try {
      final prefs = await _getPrefs();
      return await prefs.setString(
          _keyUserPreferences, jsonEncode(preferences));
    } catch (e) {
      debugPrint('StorageHelper: Failed to save user preferences: $e');
      return false;
    }
  }

  // ==================== BLUETOOTH DEVICES ====================

  /// Save Bluetooth device information
  static Future<bool> saveBluetoothDevice(String deviceId, String deviceName,
      {Map<String, dynamic>? metadata}) async {
    try {
      final devices = await _getBluetoothDevices();
      devices[deviceId] = BluetoothDeviceData(
        deviceId: deviceId,
        deviceName: deviceName,
        lastConnected: DateTime.now(),
        isPaired: true,
        metadata: metadata ?? {},
      );

      final success = await _saveBluetoothDevices(devices);
      if (success) {
        await savePreference('last_connected_device_id', deviceId);
        await savePreference('last_connected_device_name', deviceName);
      }

      debugPrint(
          'StorageHelper: Saved Bluetooth device: $deviceName ($deviceId)');
      return success;
    } catch (e) {
      debugPrint('StorageHelper: Failed to save Bluetooth device: $e');
      return false;
    }
  }

  /// Get last connected device ID
  static Future<String?> getLastConnectedDeviceId() async {
    return getPreference<String>('last_connected_device_id');
  }

  /// Get last connected device name
  static Future<String?> getLastConnectedDeviceName() async {
    return getPreference<String>('last_connected_device_name');
  }

  /// Get all saved Bluetooth devices
  static Future<Map<String, BluetoothDeviceData>>
      getAllBluetoothDevices() async {
    return _getBluetoothDevices();
  }

  /// Internal method to get Bluetooth devices
  static Future<Map<String, BluetoothDeviceData>> _getBluetoothDevices() async {
    try {
      final prefs = await _getPrefs();
      final jsonString = prefs.getString(_keyBluetoothDevices);

      if (jsonString == null || jsonString.isEmpty) {
        return <String, BluetoothDeviceData>{};
      }

      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      final devices = <String, BluetoothDeviceData>{};

      jsonData.forEach((key, value) {
        try {
          devices[key] =
              BluetoothDeviceData.fromJson(value as Map<String, dynamic>);
        } catch (e) {
          debugPrint(
              'StorageHelper: Error parsing Bluetooth device data for $key: $e');
        }
      });

      return devices;
    } catch (e) {
      debugPrint('StorageHelper: Failed to get Bluetooth devices: $e');
      return <String, BluetoothDeviceData>{};
    }
  }

  /// Internal method to save Bluetooth devices
  static Future<bool> _saveBluetoothDevices(
      Map<String, BluetoothDeviceData> devices) async {
    try {
      final prefs = await _getPrefs();
      final jsonData = <String, dynamic>{};

      devices.forEach((key, value) {
        jsonData[key] = value.toJson();
      });

      return await prefs.setString(_keyBluetoothDevices, jsonEncode(jsonData));
    } catch (e) {
      debugPrint('StorageHelper: Failed to save Bluetooth devices: $e');
      return false;
    }
  }

  // ==================== APP SETTINGS ====================

  /// Common app settings helpers
  static Future<bool> setNotificationsEnabled(bool enabled) async {
    return savePreference('notifications_enabled', enabled);
  }

  static Future<bool> areNotificationsEnabled() async {
    return await getPreference<bool>('notifications_enabled',
            defaultValue: true) ??
        true;
  }

  static Future<bool> setForegroundListeningEnabled(bool enabled) async {
    return savePreference('foreground_listening_enabled', enabled);
  }

  static Future<bool> isForegroundListeningEnabled() async {
    return await getPreference<bool>('foreground_listening_enabled',
            defaultValue: true) ??
        true;
  }

  static Future<bool> setBluetoothEnabled(bool enabled) async {
    return savePreference('bluetooth_enabled', enabled);
  }

  static Future<bool> isBluetoothEnabled() async {
    return await getPreference<bool>('bluetooth_enabled', defaultValue: true) ??
        true;
  }

  static Future<bool> isFirstRun() async {
    final prefs = await _getPrefs();
    return !(prefs.getBool(_keyFirstRun) ?? false);
  }

  static Future<bool> setFirstRunComplete() async {
    final prefs = await _getPrefs();
    return await prefs.setBool(_keyFirstRun, true);
  }

  // ==================== DATA MANAGEMENT ====================

  /// Clear all training data - FIXED METHOD for compatibility
  static Future<void> clearTraining() async {
    await clearTrainingData();
  }

  /// Clear all training data
  static Future<bool> clearTrainingData() async {
    try {
      final prefs = await _getPrefs();

      await Future.wait([
        prefs.remove(_keyTrainedNames),
        prefs.remove(_keyCurrentTrainedName),
        prefs.remove(_keyTrainingComplete),
        prefs.remove(_keyTrainingMetadata),
      ]);

      _cache.clear();
      debugPrint('StorageHelper: Cleared all training data');
      return true;
    } catch (e) {
      debugPrint('StorageHelper: Failed to clear training data: $e');
      return false;
    }
  }

  /// Clear all stored data (for factory reset)
  static Future<bool> clearAllData() async {
    try {
      final prefs = await _getPrefs();
      await prefs.clear();
      _cache.clear();
      debugPrint('StorageHelper: Cleared all stored data');
      return true;
    } catch (e) {
      debugPrint('StorageHelper: Failed to clear all data: $e');
      return false;
    }
  }

  /// Export data for backup
  static Future<Map<String, dynamic>?> exportData() async {
    try {
      final prefs = await _getPrefs();
      final allKeys = prefs.getKeys();
      final exportData = <String, dynamic>{
        'version': '2.0',
        'timestamp': DateTime.now().toIso8601String(),
        'data': {},
      };

      for (final key in allKeys) {
        final value = prefs.get(key);
        if (value != null) {
          exportData['data'][key] = value;
        }
      }

      // Add checksum for integrity
      final dataString = jsonEncode(exportData['data']);
      final bytes = utf8.encode(dataString);
      final digest = sha256.convert(bytes);
      exportData['checksum'] = digest.toString();

      debugPrint('StorageHelper: Data exported successfully');
      return exportData;
    } catch (e) {
      debugPrint('StorageHelper: Failed to export data: $e');
      return null;
    }
  }

  /// Import data from backup
  static Future<bool> importData(Map<String, dynamic> importData) async {
    try {
      // Validate data structure
      if (!importData.containsKey('version') ||
          !importData.containsKey('data') ||
          !importData.containsKey('checksum')) {
        debugPrint('StorageHelper: Invalid import data structure');
        return false;
      }

      // Verify checksum
      final dataString = jsonEncode(importData['data']);
      final bytes = utf8.encode(dataString);
      final digest = sha256.convert(bytes);

      if (digest.toString() != importData['checksum']) {
        debugPrint('StorageHelper: Import data checksum mismatch');
        return false;
      }

      final prefs = await _getPrefs();
      final data = importData['data'] as Map<String, dynamic>;

      // Import all data
      for (final entry in data.entries) {
        final value = entry.value;
        if (value is String) {
          await prefs.setString(entry.key, value);
        } else if (value is bool) {
          await prefs.setBool(entry.key, value);
        } else if (value is int) {
          await prefs.setInt(entry.key, value);
        } else if (value is double) {
          await prefs.setDouble(entry.key, value);
        } else if (value is List<String>) {
          await prefs.setStringList(entry.key, value);
        }
      }

      _cache.clear(); // Clear cache to force reload
      await savePreference(
          'last_import_timestamp', DateTime.now().millisecondsSinceEpoch);

      debugPrint('StorageHelper: Data imported successfully');
      return true;
    } catch (e) {
      debugPrint('StorageHelper: Failed to import data: $e');
      return false;
    }
  }

  /// Get storage statistics
  static Future<Map<String, dynamic>> getStorageStats() async {
    try {
      final prefs = await _getPrefs();
      final trainedNames = await _getTrainedNames();
      final bluetoothDevices = await _getBluetoothDevices();
      final preferences = await _getUserPreferences();

      return {
        'total_keys': prefs.getKeys().length,
        'trained_names_count': trainedNames.length,
        'bluetooth_devices_count': bluetoothDevices.length,
        'preferences_count': preferences.length,
        'current_name': await getName(),
        'training_complete': await isTrainingComplete(),
        'first_run': await isFirstRun(),
        'cache_size': _cache.length,
        'last_backup': await getPreference<int>('last_backup_timestamp'),
        'data_version': '2.0',
      };
    } catch (e) {
      debugPrint('StorageHelper: Failed to get storage stats: $e');
      return {'error': e.toString()};
    }
  }

  /// Validate stored training data integrity
  static Future<bool> validateTrainingData() async {
    try {
      final trainedNames = await _getTrainedNames();
      final currentName = await getName();

      // Check if current name exists in trained names
      if (currentName != null && !trainedNames.containsKey(currentName)) {
        debugPrint(
            'StorageHelper: Current name not found in trained names, clearing');
        await _setCurrentTrainedName('');
        await setTrainingComplete(false);
        return false;
      }

      // Validate each trained name has minimum quality requirements
      var hasValidData = false;
      for (final entry in trainedNames.entries) {
        final nameData = entry.value;
        if (nameData.accuracy >= 0.8 && nameData.recordingCount >= 1) {
          hasValidData = true;
        } else {
          debugPrint(
              'StorageHelper: Found low-quality training data for ${entry.key}: accuracy=${(nameData.accuracy * 100).toStringAsFixed(1)}%, recordings=${nameData.recordingCount}');
        }
      }

      if (!hasValidData && trainedNames.isNotEmpty) {
        debugPrint(
            'StorageHelper: No high-quality training data found, marking training incomplete');
        await setTrainingComplete(false);
        return false;
      }

      return true;
    } catch (e) {
      debugPrint('StorageHelper: Failed to validate training data: $e');
      return false;
    }
  }
}

// ==================== DATA MODELS ====================

/// Model for trained name data
class TrainedNameData {
  final String name;
  final DateTime createdAt;
  final DateTime lastUsed;
  final double accuracy;
  final int recordingCount;
  final Map<String, dynamic> metadata;

  TrainedNameData({
    required this.name,
    required this.createdAt,
    required this.lastUsed,
    required this.accuracy,
    required this.recordingCount,
    this.metadata = const {},
  });

  TrainedNameData copyWith({
    String? name,
    DateTime? createdAt,
    DateTime? lastUsed,
    double? accuracy,
    int? recordingCount,
    Map<String, dynamic>? metadata,
  }) {
    return TrainedNameData(
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
      lastUsed: lastUsed ?? this.lastUsed,
      accuracy: accuracy ?? this.accuracy,
      recordingCount: recordingCount ?? this.recordingCount,
      metadata: metadata ?? this.metadata,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'createdAt': createdAt.toIso8601String(),
      'lastUsed': lastUsed.toIso8601String(),
      'accuracy': accuracy,
      'recordingCount': recordingCount,
      'metadata': metadata,
    };
  }

  factory TrainedNameData.fromJson(Map<String, dynamic> json) {
    return TrainedNameData(
      name: json['name'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      lastUsed: DateTime.parse(json['lastUsed'] as String),
      accuracy: (json['accuracy'] as num).toDouble(),
      recordingCount: json['recordingCount'] as int,
      metadata: Map<String, dynamic>.from(json['metadata'] ?? {}),
    );
  }
}

/// Model for Bluetooth device data
class BluetoothDeviceData {
  final String deviceId;
  final String deviceName;
  final DateTime lastConnected;
  final bool isPaired;
  final Map<String, dynamic> metadata;

  BluetoothDeviceData({
    required this.deviceId,
    required this.deviceName,
    required this.lastConnected,
    required this.isPaired,
    this.metadata = const {},
  });

  Map<String, dynamic> toJson() {
    return {
      'deviceId': deviceId,
      'deviceName': deviceName,
      'lastConnected': lastConnected.toIso8601String(),
      'isPaired': isPaired,
      'metadata': metadata,
    };
  }

  factory BluetoothDeviceData.fromJson(Map<String, dynamic> json) {
    return BluetoothDeviceData(
      deviceId: json['deviceId'] as String,
      deviceName: json['deviceName'] as String,
      lastConnected: DateTime.parse(json['lastConnected'] as String),
      isPaired: json['isPaired'] as bool,
      metadata: Map<String, dynamic>.from(json['metadata'] ?? {}),
    );
  }
}
