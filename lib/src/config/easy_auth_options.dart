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
  /// origin are sent without a token and are not refreshed on a `401`.
  ///
  /// If Dio has no `baseUrl` and this list is empty, there is nothing to
  /// compare with, so the token is sent to every origin.
  final List<String> allowedOrigins;

  /// Header used for the access token.
  final String authorizationHeader;

  /// Prefix before the access token.
  final String authorizationScheme;

  /// Creates authentication options.
  ///
  /// By default no path is excluded and tokens are sent as
  /// `Authorization: Bearer <token>`.
  const EasyAuthOptions({
    this.excludedPaths = const [],
    this.allowedOrigins = const [],
    this.authorizationHeader = 'Authorization',
    this.authorizationScheme = 'Bearer',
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
