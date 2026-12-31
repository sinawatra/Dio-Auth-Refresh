import 'package:dio/dio.dart';

import '../manager/auth_manager.dart';
import '../utils/request_flags.dart';
import '../utils/request_options_x.dart';

/// A Dio interceptor that authenticates requests.
///
/// Adds the stored access token to each request. On a `401` response, or one
/// chosen by `EasyAuthOptions.shouldRefresh`, it refreshes the tokens and
/// retries the request once. If the refresh fails, the original error is passed
/// on. If the retry fails, its own error is reported.
///
/// Requests that start while a refresh is running wait for it, so that they are
/// sent once, with the new token.
///
/// The token is only sent to the origin of the client's `baseUrl` and to
/// `EasyAuthOptions.allowedOrigins`.
///
/// `FormData` bodies are cloned for the retry. Requests with a `Stream` body
/// cannot be replayed, so they refresh the tokens but fail with the
/// original error.
///
/// Paths excluded by `EasyAuthOptions.excludedPaths` are left untouched, and an
/// authorization header already set on a request is kept.
///
/// ```dart
/// dio.interceptors.add(AuthInterceptor(dio: dio, auth: auth));
/// ```
class AuthInterceptor extends Interceptor {
  /// The client used to retry requests.
  final Dio dio;

  /// Supplies and refreshes the tokens.
  final AuthenticationManager auth;

  /// Creates an interceptor that retries with [dio] and gets tokens from [auth].
  AuthInterceptor({required this.dio, required this.auth});

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (!_shouldAuthenticate(options)) {
      return handler.next(options);
    }

    // A header set by the caller is kept, so there is no token to wait for.
    if (!options.headers.containsKey(auth.options.authorizationHeader)) {
      await _waitForRefresh(options);
    }

    final token = await auth.tokenStorage.getAccessToken();

    if (token != null &&
        !options.headers.containsKey(auth.options.authorizationHeader)) {
      options.headers[auth.options.authorizationHeader] =
          '${auth.options.authorizationScheme} $token';
    }

    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final request = err.requestOptions;
    if (!_shouldAuthenticate(request)) {
      return handler.next(err);
    }

    if (_isRefreshRequest(request)) {
      return handler.next(err);
    }

    if (request.isRetried) {
      return handler.next(err);
    }

    if (!_isTokenExpired(err.response)) {
      return handler.next(err);
    }

    final RequestOptions retryRequest;

    try {
      final tokens = await auth.refreshToken(
        rejectedAccessToken: _accessTokenOf(request),
      );

      final data = request.data;

      // A stream has already been consumed and cannot be sent again.
      if (data is Stream) {
        return handler.next(err);
      }

      retryRequest = request.copyWith(
        // FormData can only be sent once, so the retry needs a copy.
        data: data is FormData ? data.clone() : data,
        headers: {
          ...request.headers,
          auth.options.authorizationHeader:
              '${auth.options.authorizationScheme} ${tokens.accessToken}',
        },
        extra: {...request.extra, RequestFlags.retried: true},
      );
    } catch (_) {
      return handler.next(err);
    }

    try {
      return handler.resolve(await dio.fetch(retryRequest));
    } on DioException catch (retryError) {
      // The retry already went through all interceptors, so finish here.
      return handler.reject(retryError);
    }
  }

  /// Waits for a running refresh, unless [request] is part of it.
  Future<void> _waitForRefresh(RequestOptions request) async {
    if (!auth.mutex.isLocked || _isRefreshRequest(request)) return;

    try {
      await auth.mutex.wait();
    } catch (_) {
      // The refresh failed. Send the request anyway and let the API decide.
    }
  }

  bool _isRefreshRequest(RequestOptions request) {
    return auth.isInsideRefresh ||
        request.extra[RequestFlags.isRefreshing] == true;
  }

  bool _isTokenExpired(Response<dynamic>? response) {
    if (response == null) return false;

    final shouldRefresh = auth.options.shouldRefresh;
    if (shouldRefresh == null) return response.statusCode == 401;

    try {
      return shouldRefresh(response);
    } catch (_) {
      // An unexpected body must not leave the request without an answer.
      return false;
    }
  }

  /// The access token [request] was sent with, or `null` if there was none.
  String? _accessTokenOf(RequestOptions request) {
    final header = request.headers[auth.options.authorizationHeader];
    final prefix = '${auth.options.authorizationScheme} ';

    return header is String && header.startsWith(prefix)
        ? header.substring(prefix.length)
        : null;
  }

  bool _shouldAuthenticate(RequestOptions request) {
    return _isAllowedOrigin(request.uri) &&
        !auth.options.isExcluded(_relativePath(request.path));
  }

  bool _isAllowedOrigin(Uri uri) {
    final origins = [
      if (dio.options.baseUrl.isNotEmpty) dio.options.baseUrl,
      ...auth.options.allowedOrigins,
    ];

    if (origins.isEmpty) return true;

    return origins
        .map(Uri.parse)
        .any(
          (origin) =>
              origin.scheme == uri.scheme &&
              origin.host == uri.host &&
              origin.port == uri.port,
        );
  }

  /// Removes the base URL from [path], so that a full URL is excluded by the
  /// same entries as the equivalent relative path.
  String _relativePath(String path) {
    final base = dio.options.baseUrl.replaceFirst(RegExp(r'/+$'), '');

    return base.isNotEmpty && path.startsWith('$base/')
        ? path.substring(base.length)
        : path;
  }
}
