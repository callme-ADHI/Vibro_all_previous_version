// FILE: lib/helpers/esp32_protocol.dart
// CHANGED: ESP32 communication protocol definitions for BLE commands (2025-09-11)

enum AlertCode {
  short('SHORT'),
  long('LONG'),
  doubleBeep('DOUBLE'),
  tripleBeep('TRIPLE'),
  fiveQuick('FIVE_QUICK'),
  sos('SOS');

  const AlertCode(this.command);
  final String command;
}

class ESP32Protocol {
  static const String _messageDelimiter = '|';
  static const String _commandPrefix = 'VIBRO:';

  // Command types
  static const String cmdHello = 'HELLO';
  static const String cmdAlert = 'ALERT';
  static const String cmdStatus = 'STATUS';
  static const String cmdPing = 'PING';
  static const String cmdStop = 'STOP';

  // Response types
  static const String respOk = 'OK';
  static const String respError = 'ERROR';
  static const String respPong = 'PONG';
  static const String respReady = 'READY';

  /// Create an alert message for ESP32
  /// Format: VIBRO:ALERT|{alertCode}|{message}|{timestamp}
  static String createAlertMessage(AlertCode alertCode, String message) {
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    return '$_commandPrefix$cmdAlert$_messageDelimiter'
        '${alertCode.command}$_messageDelimiter'
        '${_sanitizeMessage(message)}$_messageDelimiter'
        '$timestamp';
  }

  /// Create a status request message
  /// Format: VIBRO:STATUS|REQUEST
  static String createStatusRequest() {
    return '$_commandPrefix$cmdStatus${_messageDelimiter}REQUEST';
  }

  /// Create a ping message
  /// Format: VIBRO:PING|{timestamp}
  static String createPingMessage() {
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    return '$_commandPrefix$cmdPing$_messageDelimiter$timestamp';
  }

  /// Create a stop alert message
  /// Format: VIBRO:STOP
  static String createStopMessage() {
    return '$_commandPrefix$cmdStop';
  }

  /// Create a hello/handshake message
  /// Format: VIBRO:HELLO|VIBRO2_APP|{version}
  static String createHelloMessage([String version = '1.0.0']) {
    return '$_commandPrefix$cmdHello${_messageDelimiter}VIBRO2_APP$_messageDelimiter$version';
  }

  /// Parse incoming message from ESP32
  /// Returns Map with command details or null if invalid
  static Map<String, dynamic>? parseIncomingMessage(String message) {
    try {
      if (!message.startsWith(_commandPrefix)) {
        return null;
      }

      final content = message.substring(_commandPrefix.length);
      final parts = content.split(_messageDelimiter);

      if (parts.isEmpty) {
        return null;
      }

      final command = parts[0];
      final result = <String, dynamic>{
        'command': command,
        'raw': message,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };

      switch (command) {
        case respOk:
          result['success'] = true;
          if (parts.length > 1) {
            result['message'] = parts[1];
          }
          break;

        case respError:
          result['success'] = false;
          if (parts.length > 1) {
            result['error'] = parts[1];
          }
          break;

        case respPong:
          if (parts.length > 1) {
            result['timestamp'] = int.tryParse(parts[1]);
          }
          break;

        case respReady:
          result['ready'] = true;
          if (parts.length > 1) {
            result['version'] = parts[1];
          }
          break;

        case cmdStatus:
          if (parts.length > 1) {
            result['status'] = parts[1];
          }
          if (parts.length > 2) {
            result['details'] = parts.sublist(2);
          }
          break;

        default:
          // Unknown command, but still parse parts
          if (parts.length > 1) {
            result['data'] = parts.sublist(1);
          }
      }

      return result;
    } catch (e) {
      return null;
    }
  }

  /// Sanitize message content to prevent protocol issues
  static String _sanitizeMessage(String message) {
    return message
        .replaceAll(_messageDelimiter, '_')
        .replaceAll('\n', ' ')
        .replaceAll('\r', ' ')
        .trim();
  }

  /// Check if message is a valid protocol message
  static bool isValidMessage(String message) {
    return message.startsWith(_commandPrefix) &&
        message.length > _commandPrefix.length;
  }

  /// Get alert code from string command
  static AlertCode? getAlertCodeFromCommand(String command) {
    for (final alertCode in AlertCode.values) {
      if (alertCode.command == command.toUpperCase()) {
        return alertCode;
      }
    }
    return null;
  }

  /// Create a response message (typically used by ESP32, but useful for testing)
  static String createResponse(String command,
      {String? message, bool success = true}) {
    final responseType = success ? respOk : respError;
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();

    if (message != null) {
      return '$_commandPrefix$responseType$_messageDelimiter'
          '${_sanitizeMessage(message)}$_messageDelimiter'
          '$timestamp';
    } else {
      return '$_commandPrefix$responseType$_messageDelimiter$timestamp';
    }
  }
}
