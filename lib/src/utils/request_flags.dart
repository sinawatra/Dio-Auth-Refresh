/// Keys stored in `RequestOptions.extra` to control authentication handling.
class RequestFlags {
  /// Set to `true` on a request that was retried after a token refresh.
  static const retried = 'easy_auth_retried';

  /// Set to `true` on a request to stop its failure from triggering a refresh.
  ///
  /// Useful for the refresh request itself.
  static const isRefreshing = 'easy_auth_refreshing';
}
