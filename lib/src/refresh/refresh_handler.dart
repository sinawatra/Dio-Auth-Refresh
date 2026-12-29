import '../model/auth_tokens.dart';

/// Exchanges a refresh token for new tokens using your API.
///
/// Use a separate `Dio` instance for the refresh call, or list the endpoint in
/// `EasyAuthOptions.excludedPaths`, so that the call is not intercepted.
abstract class RefreshHandler {
  /// Requests new tokens using [refreshToken].
  ///
  /// Throw if the refresh fails. The stored tokens are cleared only if the
  /// refresh token was rejected, which means either:
  ///
  /// * a `DioException` whose response status is 400, 401 or 403, or
  /// * a [RefreshRejectedException], for APIs that report it differently.
  ///
  /// After any other error, such as a lost connection, the tokens are kept so
  /// that a later request can try again.
  Future<AuthTokens> refresh(String refreshToken);
}

/// Thrown when the refresh token is missing or no longer valid, so the user
/// has to sign in again.
///
/// Throw this from [RefreshHandler.refresh] to have the stored tokens cleared.
class RefreshRejectedException implements Exception {
  /// Creates an exception with an optional [message].
  const RefreshRejectedException([this.message = 'Refresh token rejected']);

  /// Describes why the refresh was rejected.
  final String message;

  @override
  String toString() => 'RefreshRejectedException: $message';
}
