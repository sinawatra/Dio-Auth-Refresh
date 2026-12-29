// Printing is the purpose of this logger.
// ignore_for_file: avoid_print

import 'auth_logger.dart';

class ConsoleLogger implements AuthLogger {
  @override
  void info(String message) {
    print(message);
  }

  @override
  void warning(String message) {
    print(message);
  }

  @override
  void error(String message) {
    print(message);
  }
}
