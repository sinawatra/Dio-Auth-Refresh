# dio_auth_refresh

[![pub package](https://img.shields.io/pub/v/dio_auth_refresh.svg)](https://pub.dev/packages/dio_auth_refresh)
[![pub points](https://img.shields.io/pub/points/dio_auth_refresh)](https://pub.dev/packages/dio_auth_refresh/score)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/sinawatra/Dio-Auth-Refresh/blob/main/LICENSE)

Automatic token refresh for [Dio](https://pub.dev/packages/dio). When an access
token expires, it is refreshed and your request is retried, so your app code
never sees the error.

## How it works

Say one page calls 4 APIs, and the access token has just expired:

![Before: all 4 API calls fail with 401 and the user is sent to login. After: the first call gets a 401, dio_auth_refresh gets a new token and sends that call again, then the other 3 calls use the new token and the user stays in the app.](https://raw.githubusercontent.com/sinawatra/Dio-Auth-Refresh/main/doc/images/before-after.png)

1. The first API answers `401`, because the token has expired.
2. The package asks your refresh endpoint for a new token and saves it. The page
   just keeps waiting for its first response.
3. The **first API is called again with the new token**, and the page gets its
   data.
4. The other 3 APIs are called with the new token.

It also works when the page does not wait for the first API:

- **Calls made during the refresh** are held, then sent once with the new token.
- **Calls made all at the same time** each get a `401`. There is still only one
  refresh, and then all of them are sent again with the new token.

## Features

- 🔑 **Attaches the access token** to every request
- 🔄 **Refreshes on `401`**, or any response you choose, and retries once
- 🚦 **One refresh at a time**, even when many requests fail together
- ✋ **Holds new requests** during a refresh, so they go out with the new token
- 📤 **Retries file uploads** sent as `FormData`
- 🔒 **Keeps tokens on your own API**, not on other hosts you call
- 📶 **Keeps users signed in** when a refresh fails because they are offline
- 🧩 **Works with any storage and any API**

## Install

```sh
flutter pub add dio_auth_refresh dio
```

## Quick start

### 1. Store the tokens

This version keeps them in memory. In a real app, use secure storage.

```dart
import 'package:dio/dio.dart';
import 'package:dio_auth_refresh/dio_auth_refresh.dart';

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
```

### 2. Call your refresh endpoint

Change the path and field names to match your API.

```dart
class MyRefreshHandler implements RefreshHandler {
  MyRefreshHandler(this.dio);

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
```

### 3. Add the interceptor

```dart
Dio createDio(TokenStorage storage) {
  final baseOptions = BaseOptions(baseUrl: 'https://api.example.com');
  final dio = Dio(baseOptions);

  dio.interceptors.add(
    AuthInterceptor(
      dio: dio,
      auth: AuthenticationManager(
        dio: dio,
        tokenStorage: storage,
        // A separate Dio, so the refresh call is not intercepted.
        refreshHandler: MyRefreshHandler(Dio(baseOptions)),
        options: const EasyAuthOptions(
          excludedPaths: ['/auth/login', '/auth/refresh'],
        ),
        mutex: RefreshMutex(),
      ),
    ),
  );

  return dio;
}
```

### 4. Use Dio as usual

```dart
Future<void> main() async {
  final storage = MemoryTokenStorage();
  final dio = createDio(storage);

  // After login, save the tokens from your API.
  await storage.save(
    const AuthTokens(accessToken: 'access', refreshToken: 'refresh'),
  );

  // The token is attached, refreshed and retried for you.
  final profile = await dio.get<Map<String, dynamic>>('/profile');
  print(profile.data);

  // On logout, clear them.
  await storage.clear();
}
```

Want to see it run? Try the
[complete example](https://github.com/sinawatra/Dio-Auth-Refresh/blob/main/example/example.dart),
which includes its own local server.

## Options

Set these on `EasyAuthOptions`:

| Option | Default | What it does |
| --- | --- | --- |
| `excludedPaths` | `[]` | Paths that skip authentication. `/auth` also covers `/auth/login`, but not `/authors`. |
| `allowedOrigins` | `[]` | Other origins that may receive the token, such as `https://files.example.com`. |
| `shouldRefresh` | `401` only | Decides which failed responses mean the token has expired. |
| `authorizationHeader` | `Authorization` | Header that carries the token. |
| `authorizationScheme` | `Bearer` | Word placed before the token. |

> **Important:** set a `baseUrl` on your Dio instance. The token is then sent
> only to that origin and to `allowedOrigins`. With neither set, it is sent to
> every URL you request.

### My API doesn't use 401

Use `shouldRefresh` to describe what an expired token looks like. For a
different status code:

```dart
final options = EasyAuthOptions(
  shouldRefresh: (response) => response.statusCode == 419,
);
```

If your API also uses that code for other errors, check the body too. Otherwise
every such error causes a refresh:

```dart
final strictOptions = EasyAuthOptions(
  shouldRefresh: (response) {
    final data = response.data;

    return response.statusCode == 403 &&
        data is Map &&
        data['code'] == 'TOKEN_EXPIRED';
  },
);
```

This replaces the default, so include `401` if your API uses it as well. Only
responses that Dio treats as errors are checked, not a `200` with an error in
its body.

## What happens when something fails

| Situation | Your app gets | Stored tokens |
| --- | --- | --- |
| Refresh answers 400, 401 or 403 | The original error | Cleared: the user must sign in again |
| Refresh fails another way, such as offline | The original error | Kept: the next expired response tries again |
| The retried request fails | The error from the retry | The new tokens are kept |

## FAQ

**My API wraps its response in a `data` field.**
Read the tokens from there: `response.data!['data']['accessToken']`.

**My API reports an invalid refresh token in a different way.**
Throw `RefreshRejectedException` from your `RefreshHandler`, and the stored
tokens are cleared.

**Can it retry a request with a `Stream` body?**
No, because a stream can only be read once. The tokens are refreshed, but you
need to send the request again. `FormData` is retried automatically.

## Issues and contributions

Found a bug or have an idea?
[Open an issue](https://github.com/sinawatra/Dio-Auth-Refresh/issues).
