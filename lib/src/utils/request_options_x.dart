import 'package:dio/dio.dart';
import 'request_flags.dart';

/// Helpers for reading and writing the retry flag on a request.
extension RequestOptionsX on RequestOptions {
  /// Whether this request has already been retried after a token refresh.
  bool get isRetried => extra[RequestFlags.retried] == true;

  /// Marks whether this request has been retried after a token refresh.
  set retried(bool value) {
    extra[RequestFlags.retried] = value;
  }
}
