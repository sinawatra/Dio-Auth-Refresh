import 'dart:async';

import 'package:dio/dio.dart';
import '../motex/refresh_mutex.dart';
import '../config/easy_auth_options.dart';
import '../model/auth_tokens.dart';
import '../refresh/refresh_handler.dart';
import '../storage/token_storage.dart';

/// Coordinates reading, refreshing and clearing tokens.
///
/// Used by `AuthInterceptor`, and can be called directly, for example to
/// [clear] the tokens on logout.
class AuthenticationManager {
  /// The client used by [retry] to resend requests.
  final Dio dio;

  /// Where the tokens are stored.
  final TokenStorage tokenStorage;

  /// Performs the refresh call to your API.
  final RefreshHandler refreshHandler;

  /// Header, scheme and excluded path settings.
  final EasyAuthOptions options;

  /// Ensures only one refresh runs at a time.
  final RefreshMutex mutex;

  /// Creates a manager from its collaborators.
  AuthenticationManager({
    required this.dio,
    required this.tokenStorage,
    required this.refreshHandler,
    required this.options,
    required this.mutex,
  });

  /// Returns the stored access token, or `null` if there is none.
  Future<String?> accessToken() {
    return tokenStorage.getAccessToken();
  }

  /// Removes all stored tokens.
  Future<void> clear() async {
    await tokenStorage.clear();
  }

  /// Refreshes the tokens, saves them and returns them.
  ///
  /// If a refresh is already running, waits for it and returns the tokens it
  /// saved.
  ///
  /// Pass the access token that the server refused as [rejectedAccessToken] to
  /// skip the refresh when a newer token has already been stored.
  ///
  /// If the refresh fails, rethrows the error. The stored tokens are cleared
  /// only if the refresh token was rejected; see [RefreshHandler.refresh].
  /// Throws a [RefreshRejectedException] if no refresh token is stored.
  Future<AuthTokens> refreshToken({String? rejectedAccessToken}) async {
    // Someone else is already refreshing.
    if (mutex.isLocked) {
      await mutex.wait();

      final access = await tokenStorage.getAccessToken();
      final refresh = await tokenStorage.getRefreshToken();

      if (access == null || refresh == null) {
        throw Exception("Authentication failed");
      }

      return AuthTokens(accessToken: access, refreshToken: refresh);
    }

    mutex.lock();

    try {
      final refreshToken = await tokenStorage.getRefreshToken();

      if (refreshToken == null) {
        throw const RefreshRejectedException('No refresh token');
      }

      if (rejectedAccessToken != null) {
        final current = await tokenStorage.getAccessToken();

        // Another request refreshed the tokens after this one was sent.
        if (current != null && current != rejectedAccessToken) {
          mutex.unlock();

          return AuthTokens(accessToken: current, refreshToken: refreshToken);
        }
      }

      // Mark everything the handler does, so that its own requests are not
      // held until the refresh they belong to has finished.
      final tokens = await runZoned(
        () => refreshHandler.refresh(refreshToken),
        zoneValues: {this: true},
      );

      await tokenStorage.save(tokens);

      mutex.unlock();

      return tokens;
    } catch (e) {
      try {
        if (_isRejection(e)) await tokenStorage.clear();
      } catch (_) {
        // The refresh error is the one worth reporting.
      } finally {
        // Always release the lock, or later requests would wait forever.
        mutex.reject(e);
      }

      rethrow;
    }
  }

  /// Whether the current code was called by [refreshHandler] during a refresh.
  ///
  /// `AuthInterceptor` uses this to let the refresh request itself through.
  bool get isInsideRefresh => Zone.current[this] == true;

  /// Whether [error] means the refresh token itself is no longer valid.
  static bool _isRejection(Object error) {
    if (error is RefreshRejectedException) return true;

    return error is DioException &&
        const [400, 401, 403].contains(error.response?.statusCode);
  }

  /// Resends [request] through [dio] using [accessToken].
  ///
  /// This updates the headers of [request] in place.
  Future<Response<dynamic>> retry(RequestOptions request, String accessToken) {
    request.headers[options.authorizationHeader] =
        '${options.authorizationScheme} $accessToken';

    return dio.fetch(request);
  }
}
