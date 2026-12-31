## 0.0.7

* Fixed the README diagram not showing on pub.dev. No code changes.

## 0.0.6

* **Changed:** requests that start while a refresh is running now wait for it and
  are sent once with the new token, instead of failing with the old one first.
* The refresh request itself never waits, even if it uses the same Dio instance
  and its path is not excluded.
* Added a before and after diagram to the README.

## 0.0.5

* Added `EasyAuthOptions.shouldRefresh`, for APIs that report an expired token
  with something other than a 401. The default is still 401 only.

## 0.0.4

* Rewrote the README with a step-by-step quick start, an options table and an FAQ.
* Fixed lint and formatting issues. No behaviour changes.

## 0.0.3

* Added API documentation for all public classes and members.
* Added a runnable example.
* **Changed:** the access token is only sent to the origin of Dio's `baseUrl`.
  List other origins in the new `EasyAuthOptions.allowedOrigins`. Without a
  `baseUrl` or `allowedOrigins`, it is still sent to every origin.
* **Changed:** tokens are cleared only when the refresh token is rejected (a
  400, 401 or 403 response, or the new `RefreshRejectedException`), not after
  other errors such as a lost connection.
* **Changed:** `excludedPaths` match whole path segments, so `/auth` no longer
  excludes `/authors`. Full URLs are now matched too.
* **Changed:** when a retried request fails, its own error is reported instead
  of the original 401.
* Fixed requests hanging if clearing the token storage failed.
* Fixed an uncaught error when a refresh failed.
* Fixed `FormData` requests not being retried.
* Fixed an unnecessary second refresh when a 401 arrived after a refresh.

## 0.0.2

* Improved: ReadMe and its usage instruction 

## 0.0.1

* TODO: Describe initial release.



