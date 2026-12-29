import 'dart:async';

/// A lock that lets only one token refresh run at a time.
///
/// [AuthenticationManager.refreshToken] holds the lock while refreshing.
/// Callers that arrive meanwhile [wait] for the result instead of starting
/// another refresh. Share one instance per [AuthenticationManager].
class RefreshMutex {
  Completer<void>? _completer;

  /// Whether a refresh is currently in progress.
  bool get isLocked => _completer != null;

  /// Completes when the current refresh finishes.
  ///
  /// Returns immediately if the mutex is not locked. Throws the error passed to
  /// [reject] if the refresh fails.
  Future<void> wait() async {
    if (_completer == null) return;

    await _completer!.future;
  }

  /// Acquires the lock. Does nothing if it is already locked.
  void lock() {
    if (_completer == null) {
      _completer = Completer<void>();
      // Without this, a rejection that nobody waits for is reported as an
      // uncaught error. Waiters still receive the error.
      _completer!.future.ignore();
    }
  }

  /// Releases the lock after a successful refresh and resumes all waiters.
  void unlock() {
    _completer?.complete();
    _completer = null;
  }

  /// Releases the lock after a failed refresh, passing [error] to all waiters.
  void reject(Object error) {
    _completer?.completeError(error);
    _completer = null;
  }
}
