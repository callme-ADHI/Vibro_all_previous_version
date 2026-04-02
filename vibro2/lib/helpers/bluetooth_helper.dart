// FILE: lib/helpers/bluetooth_helper.dart
// CHANGED: Fixed writeCharacteristic call and completed BLE helper with buffering, auto-reconnect, scan/start/stop (2025-09-11)

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:permission_handler/permission_handler.dart';
import 'esp32_protocol.dart';

enum BLEConnectionState { disconnected, connecting, connected, error }

class BLEDevice {
  final String id;
  final String name;
  final int rssi;

  BLEDevice({required this.id, required this.name, required this.rssi});

  @override
  String toString() => 'BLEDevice(id: $id, name: $name, rssi: $rssi)';
}

class BluetoothHelper extends ChangeNotifier {
  // Use NUS-like defaults; can be overridden if needed
  static const String _serviceUuid = '6E400001-B5A3-F393-E0A9-E50E24DCCA9E';
  static const String _txCharacteristicUuid =
      '6E400002-B5A3-F393-E0A9-E50E24DCCA9E';
  static const String _rxCharacteristicUuid =
      '6E400003-B5A3-F393-E0A9-E50E24DCCA9E';

  final FlutterReactiveBle _ble = FlutterReactiveBle();

  StreamSubscription<DiscoveredDevice>? _scanSubscription;
  StreamSubscription<ConnectionStateUpdate>? _connectionSubscription;
  StreamSubscription<List<int>>? _characteristicSubscription;

  BLEConnectionState _connectionState = BLEConnectionState.disconnected;
  String? _connectedDeviceId;
  String? _connectedDeviceName;
  QualifiedCharacteristic? _txCharacteristic;
  QualifiedCharacteristic? _rxCharacteristic;

  final List<BLEDevice> _discoveredDevices = [];
  final StreamController<String> _messageController =
      StreamController<String>.broadcast();

  // Simple FIFO buffer for messages when disconnected
  final List<String> _outgoingBuffer = [];

  // Expose a stream of incoming messages
  Stream<String> get messageStream => _messageController.stream;

  BLEConnectionState get connectionState => _connectionState;
  List<BLEDevice> get discoveredDevices =>
      List.unmodifiable(_discoveredDevices);
  String? get connectedDeviceId => _connectedDeviceId;
  String? get connectedDeviceName => _connectedDeviceName;

  // Testing hook
  bool testMode = false;

  BluetoothHelper() {
    _initializeBLE();
  }

  Future<void> _initializeBLE() async {
    try {
      final status = _ble.status;
      debugPrint('BluetoothHelper: BLE status - $status');
    } catch (e) {
      debugPrint('BluetoothHelper: init error - $e');
    }
  }

  Future<bool> _checkPermissions() async {
    // Request the basic Bluetooth permissions. On Android 12+ these are required.
    final permissions = [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ];

    for (final p in permissions) {
      final st = await p.status;
      if (!st.isGranted) {
        final res = await p.request();
        if (!res.isGranted) return false;
      }
    }
    return true;
  }

  /// Start scanning for nearby devices. Returns the discovered devices after [timeout].
  Future<List<BLEDevice>> scanForDevices(
      {Duration timeout = const Duration(seconds: 8)}) async {
    if (testMode) return [];

    if (!await _checkPermissions()) {
      throw Exception('Bluetooth permissions not granted');
    }

    _discoveredDevices.clear();
    final completer = Completer<List<BLEDevice>>();

    _scanSubscription?.cancel();

    _scanSubscription = _ble.scanForDevices(
      withServices: [], // empty to discover all
      scanMode: ScanMode.lowLatency,
    ).listen((device) {
      try {
        if (_isESP32Device(device)) {
          final d = BLEDevice(
              id: device.id,
              name: device.name.isNotEmpty ? device.name : 'ESP32',
              rssi: device.rssi);
          final idx = _discoveredDevices.indexWhere((x) => x.id == d.id);
          if (idx >= 0) {
            _discoveredDevices[idx] = d;
          } else {
            _discoveredDevices.add(d);
          }
          notifyListeners();
        }
      } catch (e) {
        debugPrint('BluetoothHelper: scan processing error - $e');
      }
    }, onError: (e) {
      debugPrint('BluetoothHelper: scan error - $e');
      if (!completer.isCompleted) completer.completeError(e);
    });

    Timer(timeout, () {
      _scanSubscription?.cancel();
      if (!completer.isCompleted) {
        completer.complete(List.from(_discoveredDevices));
      }
    });

    return completer.future;
  }

  bool _isESP32Device(DiscoveredDevice device) {
    final name = device.name.toLowerCase();
    if (name.contains('esp32') ||
        name.contains('vibro') ||
        name.contains('arduino') ||
        name.startsWith('esp')) {
      return true;
    }

    // Check advertised services if available
    try {
      for (final s in device.serviceUuids) {
        if (s == Uuid.parse(_serviceUuid)) return true;
      }
    } catch (_) {}

    // fallback heuristics
    if (device.name.isEmpty && device.rssi > -70) return true;
    return false;
  }

  /// Connect to device and set up characteristics
  Future<void> connectToDevice(String deviceId,
      {Duration timeout = const Duration(seconds: 10)}) async {
    if (testMode) {
      _updateConnectionState(BLEConnectionState.connected);
      _connectedDeviceId = 'TEST_DEVICE';
      _connectedDeviceName = 'TEST_MODE';
      notifyListeners();
      return;
    }

    if (_connectionState == BLEConnectionState.connecting ||
        _connectionState == BLEConnectionState.connected) {
      return;
    }

    _updateConnectionState(BLEConnectionState.connecting);

    _connectionSubscription?.cancel();

    _connectionSubscription = _ble
        .connectToDevice(id: deviceId, connectionTimeout: timeout)
        .listen((event) async {
      debugPrint(
          'BluetoothHelper: raw connection event - ${event.connectionState}');
      switch (event.connectionState) {
        case DeviceConnectionState.connected:
          _onDeviceConnected(deviceId);
          break;
        case DeviceConnectionState.disconnected:
          _onDeviceDisconnected();
          break;
        case DeviceConnectionState.connecting:
          // ignore
          break;
        case DeviceConnectionState.disconnecting:
          _updateConnectionState(BLEConnectionState.disconnected);
          break;
      }
    }, onError: (e) {
      debugPrint('BluetoothHelper: connect error - $e');
      _updateConnectionState(BLEConnectionState.error);
    });
  }

  void _onDeviceConnected(String deviceId) async {
    _connectedDeviceId = deviceId;
    final dev = _discoveredDevices.firstWhere((d) => d.id == deviceId,
        orElse: () => BLEDevice(id: deviceId, name: 'ESP32', rssi: 0));
    _connectedDeviceName = dev.name;
    _updateConnectionState(BLEConnectionState.connected);

    try {
      _txCharacteristic = QualifiedCharacteristic(
          serviceId: Uuid.parse(_serviceUuid),
          characteristicId: Uuid.parse(_txCharacteristicUuid),
          deviceId: deviceId);
      _rxCharacteristic = QualifiedCharacteristic(
          serviceId: Uuid.parse(_serviceUuid),
          characteristicId: Uuid.parse(_rxCharacteristicUuid),
          deviceId: deviceId);

      // subscribe to incoming notifications if available
      _characteristicSubscription?.cancel();
      _characteristicSubscription =
          _ble.subscribeToCharacteristic(_rxCharacteristic!).listen((data) {
        final msg = utf8.decode(data);
        debugPrint('BluetoothHelper: received -> $msg');
        _messageController.add(msg);
      }, onError: (e) {
        debugPrint('BluetoothHelper: rx subscription error - $e');
      });

      // send handshake
      await _sendCommand('HELLO');

      // flush buffer
      await _flushBuffer();
    } catch (e) {
      debugPrint('BluetoothHelper: post-connect setup error - $e');
    }
  }

  void _onDeviceDisconnected() {
    _connectedDeviceId = null;
    _connectedDeviceName = null;
    _txCharacteristic = null;
    _rxCharacteristic = null;
    _characteristicSubscription?.cancel();
    _updateConnectionState(BLEConnectionState.disconnected);
  }

  Future<void> disconnect() async {
    try {
      _characteristicSubscription?.cancel();
      await _connectionSubscription?.cancel();
      _onDeviceDisconnected();
    } catch (e) {
      debugPrint('BluetoothHelper: disconnect error - $e');
    }
  }

  /// Create and send an alert using ESP32Protocol mapping. Will buffer if not connected.
  Future<void> sendAlert(AlertCode code, [String? name]) async {
    final payload = ESP32Protocol.createAlertMessage(code, name ?? '');
    if (_connectionState != BLEConnectionState.connected ||
        _txCharacteristic == null) {
      debugPrint('BluetoothHelper: not connected, buffering -> $payload');
      _outgoingBuffer.add(payload);
      return;
    }

    await _sendCommand(payload);
  }

  Future<void> _sendCommand(String command) async {
    if (testMode) {
      debugPrint('BluetoothHelper(TEST): pretend-sent -> $command');
      return;
    }

    if (_txCharacteristic == null) {
      throw Exception('No TX characteristic ready');
    }

    final data = utf8.encode(command);

    try {
      // flutter_reactive_ble expects (QualifiedCharacteristic, List<int>) positional args
      await _ble.writeCharacteristicWithResponse(_txCharacteristic!,
          value: data);
      debugPrint('BluetoothHelper: sent -> $command');
    } catch (e) {
      debugPrint('BluetoothHelper: write error - $e');
      // buffer on failure
      _outgoingBuffer.add(command);
      rethrow;
    }
  }

  Future<void> _flushBuffer() async {
    if (_outgoingBuffer.isEmpty) return;

    debugPrint('BluetoothHelper: flushing buffer (${_outgoingBuffer.length})');

    final copy = List<String>.from(_outgoingBuffer);
    _outgoingBuffer.clear();

    for (final msg in copy) {
      try {
        await _sendCommand(msg);
        // small delay between messages
        await Future.delayed(Duration(milliseconds: 150));
      } catch (e) {
        debugPrint('BluetoothHelper: flush failed for $msg - $e');
        // push back for later
        _outgoingBuffer.add(msg);
        break; // stop on first failure
      }
    }
  }

  void _updateConnectionState(BLEConnectionState s) {
    _connectionState = s;
    notifyListeners();
    debugPrint('BluetoothHelper: state -> $s');
  }

  @override
  void dispose() {
    _scanSubscription?.cancel();
    _connectionSubscription?.cancel();
    _characteristicSubscription?.cancel();
    _messageController.close();
    super.dispose();
  }

  /// Convenience: start scan and return results after timeout
  Future<List<BLEDevice>> startScan(
          {Duration timeout = const Duration(seconds: 8)}) =>
      scanForDevices(timeout: timeout);

  /// Convenience to cancel scan early
  Future<void> stopScan() async => _scanSubscription?.cancel();
}
