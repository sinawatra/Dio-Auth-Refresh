import 'package:dio/dio.dart';

/// Configures how tokens are attached and which requests are skipped.
///
/// ```dart
/// const options = EasyAuthOptions(
///   excludedPaths: ['/auth/login', '/auth/refresh'],
/// );
/// ```
class EasyAuthOptions {
  /// Endpoints that should never trigger authentication logic.
  ///
  /// See [isExcluded] for how entries are matched.
  final List<String> excludedPaths;

  /// Additional origins that may receive the access token, such as
  /// `https://files.example.com`.
  ///
  /// The origin of Dio's `baseUrl` is always allowed. Requests to any other
  /// origin are sent without a token and never trigger a refresh.
  ///
  /// If Dio has no `baseUrl` and this list is empty, there is nothing to
  /// compare with, so the token is sent to every origin.
  final List<String> allowedOrigins;

  /// Header used for the access token.
  final String authorizationHeader;

  /// Prefix before the access token.
  final String authorizationScheme;

  /// Decides whether a failed response means the access token has expired.
  ///
  /// Return `true` to refresh the tokens and retry the request. If this is
  /// `null`, only a `401` does so.
  ///
  /// Set it if your API reports an expired token in another way:
  ///
  /// ```dart
  /// EasyAuthOptions(
  ///   shouldRefresh: (response) => response.statusCode == 419,
  /// );
  /// ```
  ///
  /// It is called only for responses that Dio treats as errors, which by
  /// default excludes 2xx responses. If it throws, the request fails with its
  /// original error and nothing is refreshed.
  final bool Function(Response<dynamic> response)? shouldRefresh;

  /// Creates authentication options.
  ///
  /// By default no path is excluded, a `401` triggers a refresh, and tokens are
  /// sent as `Authorization: Bearer <token>`.
  const EasyAuthOptions({
    this.excludedPaths = const [],
    this.allowedOrigins = const [],
    this.authorizationHeader = 'Authorization',
    this.authorizationScheme = 'Bearer',
    this.shouldRefresh,
  });

  /// Whether [path] matches an entry in [excludedPaths].
  ///
  /// An entry matches the same path and everything below it: `/auth` matches
  /// `/auth` and `/auth/login`, but not `/authors`. Query strings are ignored.
  ///
  /// [path] may be a full URL, in which case its path is compared. An entry
  /// that is a full URL only matches URLs with the same origin.
  bool isExcluded(String path) {
    return excludedPaths.any((entry) => _matches(entry, path));
  }

  static bool _matches(String entry, String path) {
    final entryUri = Uri.tryParse(entry);
    final pathUri = Uri.tryParse(path);

    if (entryUri != null && entryUri.hasAuthority) {
      if (pathUri == null ||
          pathUri.scheme != entryUri.scheme ||
          pathUri.host != entryUri.host ||
          pathUri.port != entryUri.port) {
        return false;
      }
    }

    final prefix = _normalize(entryUri?.path ?? entry);
    final target = _normalize(pathUri?.path ?? path.split('?').first);

    return target == prefix || target.startsWith('$prefix/');
  }

  /// Adds a leading slash and removes trailing ones, so `/` becomes empty.
  static String _normalize(String path) {
    final rooted = path.startsWith('/') ? path : '/$path';

    return rooted.replaceFirst(RegExp(r'/+$'), '');
  }
}
