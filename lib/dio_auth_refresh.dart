/// Authentication for Dio: attaches access tokens, refreshes them on a `401`
/// response and retries the original request once.
///
/// Implement [TokenStorage] and [RefreshHandler], pass them to an
/// [AuthenticationManager], then add an [AuthInterceptor] to your `Dio`
/// instance.
library dio_auth_refresh;

export 'src/interceptor/auth_interceptor.dart';
export 'src/manager/auth_manager.dart';
export 'src/motex/refresh_mutex.dart';

export 'src/storage/token_storage.dart';
export 'src/refresh/refresh_handler.dart';
export 'src/retry/retry_options.dart';
export 'src/model/auth_tokens.dart';

export 'src/parser/token_parser.dart';
export 'src/logger/auth_logger.dart';

export 'src/config/easy_auth_options.dart';
export 'src/utils/request_flags.dart';
export 'src/utils/request_options_x.dart';
