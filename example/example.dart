// A runnable example: a local server rejects an expired token, and the
// interceptor refreshes it and retries the request.
//
// Run with: dart run example/example.dart
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio_auth_refresh/dio_auth_refresh.dart';

/// Keeps tokens in memory. Use secure storage in a real app.
class MemoryTokenStorage implements TokenStorage {
  AuthTokens? _tokens;

  @override
  Future<String?> getAccessToken() async => _tokens?.accessToken;

  @override
  Future<String?> getRefreshToken() async => _tokens?.refreshToken;

  @override
  Future<void> save(AuthTokens tokens) async => _tokens = tokens;

  @override
  Future<void> clear() async => _tokens = null;
}

/// Calls the API's refresh endpoint.
class ApiRefreshHandler implements RefreshHandler {
  ApiRefreshHandler(this.dio);

  final Dio dio;

  @override
  Future<AuthTokens> refresh(String refreshToken) async {
    final response = await dio.post<Map<String, dynamic>>(
      '/auth/refresh',
      data: {'refreshToken': refreshToken},
    );
    final data = response.data!;

    return AuthTokens(
      accessToken: data['accessToken'] as String,
      refreshToken: data['refreshToken'] as String,
    );
  }
}

Future<void> main() async {
  final server = await startDemoServer();
  final baseUrl = 'http://${server.address.host}:${server.port}';

  final storage = MemoryTokenStorage();
  await storage.save(
    const AuthTokens(accessToken: 'expired', refreshToken: 'refresh-1'),
  );

  final dio = Dio(BaseOptions(baseUrl: baseUrl));
  // A separate client, so the refresh call is not intercepted.
  final refreshDio = Dio(BaseOptions(baseUrl: baseUrl));

  final auth = AuthenticationManager(
    dio: dio,
    tokenStorage: storage,
    refreshHandler: ApiRefreshHandler(refreshDio),
    options: const EasyAuthOptions(
      excludedPaths: ['/auth/login', '/auth/refresh'],
    ),
    mutex: RefreshMutex(),
  );

  dio.interceptors.add(AuthInterceptor(dio: dio, auth: auth));

  // The first attempt gets a 401; the refresh and retry are automatic.
  final response = await dio.get<Map<String, dynamic>>('/profile');
  print('Profile: ${response.data}');
  print('Stored access token: ${await auth.accessToken()}');

  // Log out.
  await auth.clear();

  dio.close();
  refreshDio.close();
  await server.close(force: true);
}

/// Stands in for your API. Only the access token `fresh` is accepted.
Future<HttpServer> startDemoServer() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);

  server.listen((request) async {
    await request.drain<void>();
    final response = request.response..headers.contentType = ContentType.json;

    if (request.uri.path == '/auth/refresh') {
      response.write(
        jsonEncode({'accessToken': 'fresh', 'refreshToken': 'refresh-2'}),
      );
    } else if (request.headers.value('authorization') == 'Bearer fresh') {
      response.write(jsonEncode({'name': 'Ada'}));
    } else {
      response.statusCode = HttpStatus.unauthorized;
      response.write(jsonEncode({'message': 'Token expired'}));
    }

    print('${request.method} ${request.uri.path} -> ${response.statusCode}');
    await response.close();
  });

  return server;
}
