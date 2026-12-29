/// An access token and its matching refresh token.
class AuthTokens {
  /// The token sent with each authenticated request.
  final String accessToken;
  /// The token used to obtain a new [accessToken].
  final String refreshToken;

  /// Creates a pair of tokens.
  const AuthTokens({
    required this.accessToken,
    required this.refreshToken,
  });
}
