import 'package:dio/dio.dart';

/// Converts a Dio [Response] into a value of type [T], such as `AuthTokens`.
///
/// Not called by the package itself; use it inside your own refresh handler.
abstract class TokenParser<T> {
  /// Parses [response] into a [T].
  Future<T> parse(Response response);
}
