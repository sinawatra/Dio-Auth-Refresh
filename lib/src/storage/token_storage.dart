import '../model/auth_tokens.dart';

/// Stores the access and refresh tokens.
///
/// Implement this with the storage of your choice, such as secure storage.
abstract class TokenStorage {
  /// Returns the stored access token, or `null` if there is none.
  Future<String?> getAccessToken();

  /// Returns the stored refresh token, or `null` if there is none.
  Future<String?> getRefreshToken();

  /// Saves [tokens], replacing any stored tokens.
  Future<void> save(AuthTokens tokens);

  /// Removes all stored tokens.
  ///
  /// Also called automatically when the refresh token is rejected.
  Future<void> clear();
}
