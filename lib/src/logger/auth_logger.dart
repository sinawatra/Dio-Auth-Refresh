/// Interface for receiving authentication log messages.
///
/// The package does not currently write to a logger itself; this is a contract
/// for your own implementations.
abstract class AuthLogger {
  /// Logs an informational [message].
  void info(String message);

  /// Logs a warning [message].
  void warning(String message);

  /// Logs an error [message].
  void error(String message);
}
