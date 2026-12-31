import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio_auth_refresh/dio_auth_refresh.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeStorage implements TokenStorage {
  AuthTokens? tokens = const AuthTokens(
    accessToken: 'old',
    refreshToken: 'refresh',
  );
  bool failClear = false;

  @override
  Future<String?> getAccessToken() async => tokens?.accessToken;

  @override
  Future<String?> getRefreshToken() async => tokens?.refreshToken;

  @override
  Future<void> save(AuthTokens value) async => tokens = value;

  @override
  Future<void> clear() async {
    if (failClear) throw StateError('clear failed');
    tokens = null;
  }
}

class FakeRefreshHandler implements RefreshHandler {
  Future<AuthTokens> Function() onRefresh = () async =>
      const AuthTokens(accessToken: 'new', refreshToken: 'refresh-2');
  int calls = 0;

  @override
  Future<AuthTokens> refresh(String refreshToken) {
    calls++;
    return onRefresh();
  }
}

class FakeAdapter implements HttpClientAdapter {
  FutureOr<int> Function(RequestOptions) status = (o) =>
      o.headers['Authorization'] == 'Bearer new' ? 200 : 401;
  String body = 'ok';
  final requests = <RequestOptions>[];
  final bodies = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final chunks = await requestStream?.toList() ?? [];
    bodies.add(utf8.decode(chunks.expand((c) => c).toList()));
    return ResponseBody.fromString(body, await status(options));
  }

  @override
  void close({bool force = false}) {}
}

Matcher failsWith(int status) => throwsA(
  isA<DioException>().having((e) => e.response?.statusCode, 'status', status),
);

DioException refreshError(int? status) {
  final request = RequestOptions(path: '/refresh');
  return DioException(
    requestOptions: request,
    response: status == null
        ? null
        : Response(requestOptions: request, statusCode: status),
  );
}

void main() {
  late FakeStorage storage;
  late FakeRefreshHandler refresher;
  late FakeAdapter adapter;

  Dio build({
    EasyAuthOptions options = const EasyAuthOptions(),
    String baseUrl = 'https://api.test',
  }) {
    final dio = Dio(BaseOptions(baseUrl: baseUrl))..httpClientAdapter = adapter;
    dio.interceptors.add(
      AuthInterceptor(
        dio: dio,
        auth: AuthenticationManager(
          dio: dio,
          tokenStorage: storage,
          refreshHandler: refresher,
          options: options,
          mutex: RefreshMutex(),
        ),
      ),
    );
    return dio;
  }

  setUp(() {
    storage = FakeStorage();
    refresher = FakeRefreshHandler();
    adapter = FakeAdapter();
  });

  test('refreshes and retries after a 401', () async {
    final response = await build().get<String>('/me');

    expect(response.statusCode, 200);
    expect(adapter.requests, hasLength(2));
    expect(storage.tokens?.accessToken, 'new');
  });

  test('retries only once', () async {
    adapter.status = (_) => 401;

    await expectLater(build().get<String>('/me'), failsWith(401));
    expect(adapter.requests, hasLength(2));
    expect(refresher.calls, 1);
  });

  group('failed refresh', () {
    test('does not block later requests if clearing storage throws', () async {
      storage.failClear = true;
      refresher.onRefresh = () async => throw refreshError(401);
      final dio = build();

      await expectLater(dio.get<String>('/a'), failsWith(401));
      await expectLater(
        dio.get<String>('/b').timeout(const Duration(seconds: 2)),
        failsWith(401),
      );
    });

    test('keeps tokens after errors that are not a rejection', () async {
      final dio = build();

      for (final error in [
        refreshError(null),
        refreshError(503),
        TimeoutException('slow'),
      ]) {
        refresher.onRefresh = () async => throw error;
        await expectLater(dio.get<String>('/me'), failsWith(401));
        expect(storage.tokens?.refreshToken, 'refresh', reason: '$error');
      }
    });

    test('clears tokens when the refresh token is rejected', () async {
      for (final error in [
        refreshError(400),
        refreshError(401),
        refreshError(403),
        const RefreshRejectedException(),
      ]) {
        storage = FakeStorage();
        refresher.onRefresh = () async => throw error;
        await expectLater(build().get<String>('/me'), failsWith(401));
        expect(storage.tokens, isNull, reason: '$error');
      }
    });

    test('does not raise an uncaught error', () async {
      final uncaught = <Object>[];
      refresher.onRefresh = () async => throw refreshError(401);

      await runZonedGuarded(() async {
        await expectLater(build().get<String>('/me'), failsWith(401));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }, (error, _) => uncaught.add(error));

      expect(uncaught, isEmpty);
    });

    test('fails every waiting request', () async {
      refresher.onRefresh = () async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        throw refreshError(401);
      };
      final dio = build();

      await Future.wait([
        expectLater(dio.get<String>('/a'), failsWith(401)),
        expectLater(dio.get<String>('/b'), failsWith(401)),
      ]);
      expect(refresher.calls, 1);
    });
  });

  group('shouldRefresh', () {
    test('refreshes on a custom status code', () async {
      adapter.status = (o) =>
          o.headers['Authorization'] == 'Bearer new' ? 200 : 419;
      final dio = build(
        options: EasyAuthOptions(shouldRefresh: (r) => r.statusCode == 419),
      );

      expect((await dio.get<String>('/me')).statusCode, 200);
      expect(refresher.calls, 1);
    });

    test('replaces the default 401 check', () async {
      final dio = build(
        options: EasyAuthOptions(shouldRefresh: (r) => r.statusCode == 419),
      );

      await expectLater(dio.get<String>('/me'), failsWith(401));
      expect(refresher.calls, 0);
    });

    test('can tell responses with the same status apart by body', () async {
      adapter.status = (o) =>
          o.headers['Authorization'] == 'Bearer new' ? 200 : 403;
      final dio = build(
        options: EasyAuthOptions(
          shouldRefresh: (r) =>
              r.statusCode == 403 && '${r.data}'.contains('TOKEN_EXPIRED'),
        ),
      );

      adapter.body = 'FORBIDDEN';
      await expectLater(dio.get<String>('/me'), failsWith(403));
      expect(refresher.calls, 0);

      adapter.body = 'TOKEN_EXPIRED';
      expect((await dio.get<String>('/me')).statusCode, 200);
      expect(refresher.calls, 1);
    });

    test('retries only once', () async {
      adapter.status = (_) => 419;
      final dio = build(
        options: EasyAuthOptions(shouldRefresh: (r) => r.statusCode == 419),
      );

      await expectLater(dio.get<String>('/me'), failsWith(419));
      expect(adapter.requests, hasLength(2));
      expect(refresher.calls, 1);
    });

    test('passes on the original error if it throws', () async {
      final dio = build(
        options: EasyAuthOptions(shouldRefresh: (_) => throw StateError('x')),
      );

      await expectLater(
        dio.get<String>('/me').timeout(const Duration(seconds: 2)),
        failsWith(401),
      );
      expect(refresher.calls, 0);
    });

    test('is ignored by default for codes other than 401', () async {
      adapter.status = (_) => 403;

      await expectLater(build().get<String>('/me'), failsWith(403));
      expect(refresher.calls, 0);
    });
  });

  group('origins', () {
    test('does not send the token to, or refresh for, other origins', () async {
      await expectLater(
        build().get<String>('https://other.test/x'),
        failsWith(401),
      );

      expect(adapter.requests.single.headers, isNot(contains('Authorization')));
      expect(refresher.calls, 0);
    });

    test(
      'sends the token to full URLs on the base and allowed origins',
      () async {
        final dio = build(
          options: const EasyAuthOptions(
            allowedOrigins: ['https://files.test'],
          ),
        );

        await dio.get<String>('https://api.test/x');
        await dio.get<String>('https://files.test/x');

        expect(adapter.requests.map((r) => r.headers['Authorization']), [
          'Bearer old',
          'Bearer new',
          'Bearer new',
        ]);
      },
    );

    test('sends the token everywhere without a base URL', () async {
      final response = await build(
        baseUrl: '',
      ).get<String>('https://any.test/x');

      expect(response.statusCode, 200);
    });
  });

  group('retry', () {
    test('resends FormData', () async {
      final response = await build().post<String>(
        '/upload',
        data: FormData.fromMap({
          'name': 'Ada',
          'file': MultipartFile.fromString('contents', filename: 'a.txt'),
        }),
      );

      expect(response.statusCode, 200);
      expect(adapter.bodies, hasLength(2));
      expect(adapter.bodies.last, contains('contents'));
      expect(adapter.bodies.last, adapter.bodies.first);
    });

    test('passes on the 401 for a stream body', () async {
      await expectLater(
        build().post<String>(
          '/upload',
          data: Stream.value(Uint8List.fromList([97])),
        ),
        failsWith(401),
      );
      expect(adapter.requests, hasLength(1));
      expect(storage.tokens?.accessToken, 'new');
    });

    test('reports the error of the retry', () async {
      adapter.status = (o) =>
          o.headers['Authorization'] == 'Bearer new' ? 500 : 401;

      await expectLater(build().get<String>('/me'), failsWith(500));
    });
  });

  group('refreshes once', () {
    test('for simultaneous 401s', () async {
      refresher.onRefresh = () async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return const AuthTokens(accessToken: 'new', refreshToken: 'refresh-2');
      };
      final dio = build();

      await Future.wait([dio.get<String>('/a'), dio.get<String>('/b')]);
      expect(refresher.calls, 1);
    });

    test('when a 401 arrives after the refresh has finished', () async {
      adapter.status = (o) async {
        if (o.headers['Authorization'] == 'Bearer new') return 200;
        if (o.path == '/slow') {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        return 401;
      };
      final dio = build();

      final responses = await Future.wait([
        dio.get<String>('/fast'),
        dio.get<String>('/slow'),
      ]);

      expect(responses.map((r) => r.statusCode), [200, 200]);
      expect(refresher.calls, 1);
    });
  });

  group('while a refresh is running', () {
    late Completer<AuthTokens> refresh;

    setUp(() {
      refresh = Completer<AuthTokens>();
      refresher.onRefresh = () => refresh.future;
    });

    // Lets pending work run, so that requests get as far as they can.
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 20));

    List<String> sent() => [
      for (final r in adapter.requests)
        '${r.path} ${r.headers['Authorization']}',
    ];

    test('new requests wait and are sent once with the new token', () async {
      final dio = build();
      final first = dio.get<String>('/1');
      await settle();
      final others = ['/2', '/3', '/4'].map((p) => dio.get<String>(p)).toList();
      await settle();

      expect(sent(), ['/1 Bearer old']);

      refresh.complete(
        const AuthTokens(accessToken: 'new', refreshToken: 'refresh-2'),
      );
      await Future.wait([first, ...others]);

      expect(sent().first, '/1 Bearer old');
      expect(
        sent().skip(1),
        unorderedEquals([for (var i = 1; i <= 4; i++) '/$i Bearer new']),
      );
      expect(refresher.calls, 1);
    });

    test('waiting requests are released if the refresh fails', () async {
      final dio = build();
      final first = expectLater(dio.get<String>('/1'), failsWith(401));
      await settle();
      final second = expectLater(
        dio.get<String>('/2').timeout(const Duration(seconds: 2)),
        failsWith(401),
      );
      await settle();
      refresh.completeError(refreshError(401));

      await Future.wait([first, second]);
      expect(sent(), ['/1 Bearer old', '/2 null']);
    });

    test('excluded and custom-header requests do not wait', () async {
      final dio = build(
        options: const EasyAuthOptions(excludedPaths: ['/public']),
      );
      adapter.status = (o) => o.path == '/1' ? 401 : 200;
      final first = expectLater(dio.get<String>('/1'), failsWith(401));
      await settle();

      await dio.get<String>('/public').timeout(const Duration(seconds: 2));
      await dio
          .get<String>(
            '/custom',
            options: Options(headers: {'Authorization': 'Bearer mine'}),
          )
          .timeout(const Duration(seconds: 2));

      refresh.completeError(refreshError(null));
      await first;
    });
  });

  group('refreshing through the same Dio without excluding the path', () {
    test('does not wait for itself', () async {
      late final Dio dio;
      refresher.onRefresh = () async {
        await dio.post<String>('/auth/refresh');
        return const AuthTokens(accessToken: 'new', refreshToken: 'refresh-2');
      };
      adapter.status = (o) =>
          o.path == '/auth/refresh' ||
              o.headers['Authorization'] == 'Bearer new'
          ? 200
          : 401;
      dio = build();

      final response = await dio
          .get<String>('/me')
          .timeout(const Duration(seconds: 2));
      expect(response.statusCode, 200);
    });

    test('does not wait for itself when it is rejected', () async {
      late final Dio dio;
      refresher.onRefresh = () async {
        await dio.post<String>('/auth/refresh');
        throw StateError('unreachable');
      };
      dio = build();

      await expectLater(
        dio.get<String>('/me').timeout(const Duration(seconds: 2)),
        failsWith(401),
      );
      expect(storage.tokens, isNull);
    });
  });

  group('excluded paths', () {
    test('match whole segments, ignoring queries', () {
      const options = EasyAuthOptions(excludedPaths: ['/auth', 'login/']);

      for (final path in [
        '/auth',
        '/auth/login',
        '/auth?a=1',
        'auth',
        '/login',
        'https://api.test/auth/login',
      ]) {
        expect(options.isExcluded(path), isTrue, reason: path);
      }
      for (final path in ['/authors', '/me', '/me?next=/auth']) {
        expect(options.isExcluded(path), isFalse, reason: path);
      }
    });

    test('that are full URLs only match their own origin', () {
      const options = EasyAuthOptions(excludedPaths: ['https://a.test/auth']);

      expect(options.isExcluded('https://a.test/auth/x'), isTrue);
      expect(options.isExcluded('https://b.test/auth/x'), isFalse);
    });

    test('apply to full URLs under a base URL with a path', () async {
      final dio = build(
        baseUrl: 'https://api.test/v1',
        options: const EasyAuthOptions(excludedPaths: ['/auth']),
      );

      await expectLater(
        dio.get<String>('https://api.test/v1/auth/login'),
        failsWith(401),
      );
      expect(adapter.requests.single.headers, isNot(contains('Authorization')));
      expect(refresher.calls, 0);
    });
  });
}
