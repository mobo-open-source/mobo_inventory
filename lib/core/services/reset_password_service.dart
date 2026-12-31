import 'dart:convert';
import 'package:http/http.dart' as http;

import 'device_user_agent.dart';

/// Requests an Odoo password reset email.
///
/// Works on the server's own web pages: it loads the reset form and submits it
/// as a browser would.
class ResetPasswordService {
  /// Asks the server to email a password reset link to [login].
  ///
  /// Tries `/web/reset_password` first ([_tryWebInterfaceReset]), then the
  /// other known reset and sign-up pages. Failures are returned, not thrown, in
  /// a map with:
  ///
  /// * `success`: whether the request was accepted;
  /// * `message`: the text to show the user;
  /// * `fromServer`: true when Odoo itself gave the answer.
  static Future<Map<String, dynamic>> sendResetPasswordEmail({
    required String serverUrl,
    required String database,
    required String login,
  }) async {
    try {
      String cleanUrl = serverUrl.trim();
      if (!cleanUrl.startsWith('http://') && !cleanUrl.startsWith('https://')) {
        cleanUrl = 'https://$cleanUrl';
      }
      if (cleanUrl.endsWith('/')) {
        cleanUrl = cleanUrl.substring(0, cleanUrl.length - 1);
      }

      final webFlowResult = await _tryWebInterfaceReset(
        cleanUrl,
        database,
        login,
      );

      // A result from Odoo itself is final: trying further would submit the
      // request twice and replace the server's reason with a guess.
      if (webFlowResult['success'] == true ||
          webFlowResult['fromServer'] == true) {
        return webFlowResult;
      }

      final possibleEndpoints = [
        '/web/reset_password',
        '/auth_signup/reset_password',
        '/web/signup',
        '/web/database/reset_password',
        '/auth_signup/signup',
      ];

      String? workingEndpoint;
      String? responseBody;
      Map<String, String>? cookies;
      bool requiresRecaptcha = false;

      for (final endpoint in possibleEndpoints) {
        try {
          final response = await http
              .get(
                Uri.parse('$cleanUrl$endpoint?db=$database'),
                headers: {
                  'User-Agent': DeviceUserAgent.value,
                  'Accept':
                      'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8',
                  'Accept-Language': 'en-US,en;q=0.5',
                },
              )
              .timeout(Duration(seconds: 10));

          if (response.statusCode == 200) {
            final body = response.body.toLowerCase();

            bool isValidResetForm = false;

            if (body.contains('password') &&
                (body.contains('reset') || body.contains('forgot'))) {
              if (!body.contains('400 |') &&
                  !body.contains('404 |') &&
                  !body.contains('error')) {
                if (body.contains('<form') &&
                    (body.contains('name="login"') ||
                        body.contains('type="email"'))) {
                  isValidResetForm = true;
                }
              }
            }

            if (isValidResetForm) {
              workingEndpoint = endpoint;
              responseBody = response.body;

              requiresRecaptcha = _detectRecaptcha(response.body);

              final cookieHeader = response.headers['set-cookie'];
              if (cookieHeader != null) {
                cookies = _parseCookies(cookieHeader);
              }
              break;
            }
          }
        } catch (e) {
          continue;
        }
      }

      if (workingEndpoint == null) {
        return await _tryDirectApiReset(cleanUrl, database, login);
      }

      if (requiresRecaptcha) {
        return {
          'success': false,
          'message':
              'Unable to reset automatically due to server security (reCAPTCHA). Please try again later or contact your administrator.',
        };
      }

      final Map<String, String> formData = _extractAllFormData(
        responseBody!,
        login,
        database,
      );

      final headers = {
        'Content-Type': 'application/x-www-form-urlencoded',
        'User-Agent': DeviceUserAgent.value,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8',
        'Accept-Language': 'en-US,en;q=0.5',
        'Accept-Encoding': 'gzip, deflate',
        'Origin': cleanUrl,
        'Referer': '$cleanUrl$workingEndpoint',
        'Upgrade-Insecure-Requests': '1',
      };

      if (cookies != null) {
        headers['Cookie'] = cookies.values.join('; ');
      }

      var response = await http
          .post(
            Uri.parse('$cleanUrl$workingEndpoint'),
            headers: headers,
            body: Uri(queryParameters: formData).query,
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 400) {
        final simpleFormData = {
          'login': login,
          if (database.isNotEmpty) 'db': database,
          'redirect': '/web/login',
        };

        response = await http
            .post(
              Uri.parse('$cleanUrl$workingEndpoint'),
              headers: headers,
              body: Uri(queryParameters: simpleFormData).query,
            )
            .timeout(const Duration(seconds: 30));

        if (response.statusCode == 400 && database.isNotEmpty) {
          final urlWithDb = '$cleanUrl$workingEndpoint?db=$database';
          final formDataWithoutDb = Map<String, String>.from(formData);
          formDataWithoutDb.remove('db');

          response = await http
              .post(
                Uri.parse(urlWithDb),
                headers: {...headers, 'Referer': urlWithDb},
                body: Uri(queryParameters: formDataWithoutDb).query,
              )
              .timeout(const Duration(seconds: 30));

          if (response.statusCode == 400) {
            final minimalData = {'login': login};

            response = await http
                .post(
                  Uri.parse(urlWithDb),
                  headers: {...headers, 'Referer': urlWithDb},
                  body: Uri(queryParameters: minimalData).query,
                )
                .timeout(const Duration(seconds: 30));
          }
        }
      }

      if (response.statusCode == 302 || response.statusCode == 303) {
        final location = response.headers['location'];

        if (location != null) {
          try {
            final redirectUrl = location.startsWith('http')
                ? location
                : '$cleanUrl$location';
            final redirectResponse = await http
                .get(
                  Uri.parse(redirectUrl),
                  headers: {
                    'User-Agent': headers['User-Agent']!,
                    'Accept': headers['Accept']!,
                    if (cookies != null)
                      'Cookie': cookies.entries
                          .map((e) => '${e.key}=${e.value}')
                          .join('; '),
                  },
                )
                .timeout(const Duration(seconds: 30));

            final alertResult = _resultFromOdooAlert(redirectResponse.body);
            if (alertResult != null) return alertResult;

            final responseBody = redirectResponse.body.toLowerCase();
            if (_containsSuccessIndicators(responseBody)) {
              return {
                'success': true,
                'message':
                    'Password reset email sent successfully. Please check your email for reset instructions.',
              };
            } else if (_containsErrorIndicators(responseBody)) {
              return {
                'success': false,
                'message': 'User not found or invalid email address.',
              };
            }
          } catch (_) {
            // Best effort: the generic result below is used instead.
          }
        }

        return {
          'success': true,
          'message':
              'Password reset email sent successfully. Please check your email for reset instructions.',
        };
      }

      if (response.statusCode == 200) {
        final alertResult = _resultFromOdooAlert(response.body);
        if (alertResult != null) return alertResult;

        final responseBody = response.body.toLowerCase();

        if (_containsSuccessIndicators(responseBody)) {
          return {
            'success': true,
            'message':
                'Password reset email sent successfully. Please check your email for reset instructions.',
          };
        } else if (_containsErrorIndicators(responseBody)) {
          return {
            'success': false,
            'message': 'User not found or invalid email address.',
          };
        } else {
          if (responseBody.contains('<form') &&
              responseBody.contains('reset') &&
              responseBody.contains('password')) {
            return {
              'success': false,
              'message':
                  'Unable to send reset email. Please verify the email address is correct.',
            };
          }

          return {
            'success': true,
            'message':
                'Password reset email sent successfully. Please check your email for reset instructions.',
          };
        }
      } else if (response.statusCode == 400) {
        final errorBody = response.body.toLowerCase();
        if (errorBody.contains('user not found') ||
            errorBody.contains('no user found')) {
          return {
            'success': false,
            'message': 'No user found with this email address.',
          };
        } else if (errorBody.contains('invalid email') ||
            errorBody.contains('invalid login')) {
          return {
            'success': false,
            'message': 'Please enter a valid email address.',
          };
        }

        return {
          'success': false,
          'message':
              'Unable to send reset email. Please verify your email address and try again.',
        };
      } else if (response.statusCode == 404) {
        return {'success': false, 'message': _resetDisabledMessage};
      } else {
        return {
          'success': false,
          'message':
              'Failed to send reset email. Server returned status: ${response.statusCode}',
        };
      }
    } catch (e) {
      if (e.toString().contains('TimeoutException')) {
        return {
          'success': false,
          'message':
              'Request timeout. Please check your internet connection and try again.',
        };
      } else if (e.toString().contains('SocketException')) {
        return {
          'success': false,
          'message': 'Network error. Please check your internet connection.',
        };
      } else {
        return {
          'success': false,
          'message': 'An error occurred: ${e.toString()}',
        };
      }
    }
  }

  static const String _resetDisabledMessage =
      'Password reset is not enabled for this database. Please ask your '
      'administrator to enable "Password Reset" in Odoo Settings, or to '
      'reset your password for you.';

  /// Matches the success or danger alert on Odoo's reset page.
  static final RegExp _odooAlertPattern = RegExp(
    r'''<p[^>]*class=["'][^"']*\balert-(danger|success)\b[^"']*["'][^>]*>(.*?)</p>''',
    caseSensitive: false,
    dotAll: true,
  );

  /// Reads the outcome Odoo itself rendered on the reset page, or null when the
  /// page carries no alert.
  ///
  /// `auth_signup.reset_password` answers HTTP 200 for both outcomes. Odoo 17,
  /// 18 and 19 show the confirmation in a `<p class="alert alert-success">` and
  /// the reason for a failure in a `<p class="alert alert-danger">`. This must
  /// be checked before any keyword matching, which cannot tell the two apart
  /// reliably. The server's own wording is what the user reads.
  static Map<String, dynamic>? _resultFromOdooAlert(String html) {
    final match = _odooAlertPattern.firstMatch(html);
    if (match == null) return null;

    final text = (match.group(2) ?? '')
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (match.group(1)!.toLowerCase() == 'success') {
      return {
        'success': true,
        'fromServer': true,
        'message': text.isNotEmpty
            ? text
            : 'Password reset email sent successfully. Please check your '
                  'email for reset instructions.',
      };
    }
    return {
      'success': false,
      'fromServer': true,
      'message': text.isNotEmpty
          ? text
          : 'Unable to send reset email. Please verify the email address is '
                'correct.',
    };
  }

  /// Whether the lower-case page text reads like a confirmation.
  static bool _containsSuccessIndicators(String responseBody) {
    return responseBody.contains('password reset') ||
        responseBody.contains('email sent') ||
        responseBody.contains('check your email') ||
        responseBody.contains('reset link') ||
        responseBody.contains('instructions sent') ||
        responseBody.contains('email has been sent');
  }

  /// Whether the lower-case page text reads like a failure.
  static bool _containsErrorIndicators(String responseBody) {
    return responseBody.contains('user not found') ||
        responseBody.contains('invalid email') ||
        responseBody.contains('error') ||
        responseBody.contains('not found') ||
        responseBody.contains('invalid user');
  }

  /// Whether [email] is a syntactically valid email address.
  static bool isValidEmail(String email) {
    return RegExp(
      r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
    ).hasMatch(email);
  }

  /// Whether [url] is a valid http or https address. A missing scheme is read
  /// as `https://`.
  static bool isValidUrl(String url) {
    if (url.trim().isEmpty) return false;
    try {
      final input = url.trim();
      final withScheme =
          input.startsWith('http://') || input.startsWith('https://')
          ? input
          : 'https://$input';

      final uri = Uri.tryParse(withScheme);
      if (uri == null) return false;

      if (!(uri.hasScheme && (uri.scheme == 'http' || uri.scheme == 'https'))) {
        return false;
      }
      if (!uri.hasAuthority || (uri.host).isEmpty) {
        return false;
      }

      final host = uri.host;
      final hostPattern = RegExp(
        r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$',
      );
      if (!hostPattern.hasMatch(host)) {
        return false;
      }

      return true;
    } catch (_) {
      return false;
    }
  }

  /// Collects the fields to submit: the login, the database, the redirect, and
  /// the token fields found in [html].
  static Map<String, String> _extractAllFormData(
    String html,
    String login,
    String database,
  ) {
    final Map<String, String> formData = {};

    formData['login'] = login;

    if (database.isNotEmpty) {
      formData['db'] = database;
    }

    formData['redirect'] = '/web/login';

    final inputPattern = RegExp(
      r'<input[^>]*name=["\x27]([^"\x27]+)["\x27][^>]*(?:value=["\x27]([^"\x27]*)["\x27])?[^>]*>',
      caseSensitive: false,
    );

    final matches = inputPattern.allMatches(html);
    for (final match in matches) {
      final name = match.group(1);
      final value = match.group(2) ?? '';

      if (name != null && name.isNotEmpty) {
        if (name.toLowerCase() == 'login') continue;

        if (name.toLowerCase().contains('token') ||
            name.toLowerCase().contains('csrf') ||
            name.toLowerCase() == 'db' ||
            name.toLowerCase() == 'redirect') {
          formData[name] = value;
        }
      }
    }

    final metaCsrfPattern = RegExp(
      r'<meta[^>]*name=["\x27]csrf-token["\x27][^>]*content=["\x27]([^"\x27]*)["\x27]',
      caseSensitive: false,
    );
    final metaMatch = metaCsrfPattern.firstMatch(html);
    if (metaMatch != null && metaMatch.group(1) != null) {
      formData['csrf_token'] = metaMatch.group(1)!;
    }

    final jsTokenPatterns = [
      RegExp(
        r'csrf_token["\x27]?\s*:\s*["\x27]([^"\x27]+)["\x27]',
        caseSensitive: false,
      ),
      RegExp(r'"csrf_token"\s*:\s*"([^"]+)"', caseSensitive: false),
      RegExp(
        r'var\s+csrf_token\s*=\s*["\x27]([^"\x27]+)["\x27]',
        caseSensitive: false,
      ),
    ];

    for (final pattern in jsTokenPatterns) {
      final match = pattern.firstMatch(html);
      if (match != null &&
          match.group(1) != null &&
          match.group(1)!.isNotEmpty) {
        formData['csrf_token'] = match.group(1)!;
        break;
      }
    }

    return formData;
  }

  /// Returns the CSRF token from a form field, meta tag or script in [html], or
  /// null.
  static String? _extractCsrfToken(String html) {
    final patterns = [
      RegExp(
        r'<input[^>]*name=["\x27]csrf_token["\x27][^>]*value=["\x27]([^"\x27]*)["\x27]',
      ),
      RegExp(
        r'<meta[^>]*name=["\x27]csrf-token["\x27][^>]*content=["\x27]([^"\x27]*)["\x27]',
      ),
      RegExp(r'csrf_token["\x27]?\s*:\s*["\x27]([^"\x27]*)'),
      RegExp(r'"csrf_token"\s*:\s*"([^"]*)"'),
      RegExp(
        r'name=["\x27]csrf_token["\x27]\s+value=["\x27]([^"\x27]*)["\x27]',
      ),
      RegExp(
        r'value=["\x27]([^"\x27]*)["\x27]\s+name=["\x27]csrf_token["\x27]',
      ),
    ];

    for (final pattern in patterns) {
      final match = pattern.firstMatch(html);
      if (match != null &&
          match.group(1) != null &&
          match.group(1)!.isNotEmpty) {
        return match.group(1);
      }
    }

    return null;
  }

  /// Whether the page asks for a reCAPTCHA, which the app cannot answer.
  static bool _detectRecaptcha(String responseBody) {
    final body = responseBody.toLowerCase();

    final recaptchaIndicators = [
      'recaptcha',
      'grecaptcha',
      'google.com/recaptcha',
      'recaptcha_token_response',
      'data-sitekey',
      'g-recaptcha',
    ];

    for (String indicator in recaptchaIndicators) {
      if (body.contains(indicator)) {
        return true;
      }
    }

    return false;
  }

  /// Posts the request as JSON to `/auth_signup/signup`, then falls back to
  /// [_tryWebInterfaceReset].
  static Future<Map<String, dynamic>> _tryDirectApiReset(
    String cleanUrl,
    String database,
    String login,
  ) async {
    try {
      final signupUrl = '$cleanUrl/auth_signup/signup';

      final signupBody = {
        'jsonrpc': '2.0',
        'method': 'call',
        'params': {
          'dbname': database,
          'login': login,
          'name': login,
          'password': '',
          'confirm_password': '',
          'redirect': '/web',
          'token': '',
          'type': 'reset',
        },
        'id': DateTime.now().millisecondsSinceEpoch,
      };

      final response = await http
          .post(
            Uri.parse(signupUrl),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(signupBody),
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 200) {
        final responseData = jsonDecode(response.body);

        if (responseData['error'] == null) {
          return {
            'success': true,
            'message':
                'Password reset email sent successfully. Please check your email for reset instructions.',
          };
        }
      }

      return await _tryWebInterfaceReset(cleanUrl, database, login);
    } catch (e) {
      return await _tryWebInterfaceReset(cleanUrl, database, login);
    }
  }

  /// Loads `/web/reset_password`, submits its form and reads the outcome.
  ///
  /// A 404 is final. Odoo answers it when password reset is switched off for
  /// the database (Settings > Permissions > Password Reset) or `auth_signup` is
  /// not installed, so trying other pages or trying later would not help.
  static Future<Map<String, dynamic>> _tryWebInterfaceReset(
    String cleanUrl,
    String database,
    String login,
  ) async {
    try {
      final loginUrl = '$cleanUrl/web/login';
      final resetUrl = '$cleanUrl/web/reset_password';
      final dbQuery = database.isNotEmpty ? '&db=$database' : '';

      final Map<String, String> cookies = {};

      // Seeds the cookie jar; the response body itself is not needed.
      await _getFollowingRedirects(
        '$loginUrl?redirect=/web/login$dbQuery',
        cookies,
      );

      final resetGet = await _getFollowingRedirects(
        '$resetUrl?redirect=/web/login$dbQuery',
        cookies,
        referer: '$loginUrl?redirect=/web/login$dbQuery',
      );

      if (resetGet.statusCode == 404) {
        return {
          'success': false,
          'fromServer': true,
          'message': _resetDisabledMessage,
        };
      }

      if (resetGet.statusCode != 200) {
        return {
          'success': false,
          'message':
              'Unable to load reset form automatically (status ${resetGet.statusCode}). Please try again later.',
        };
      }

      final csrfToken = _extractCsrfToken(resetGet.body);
      final formData = _extractAllFormData(resetGet.body, login, database);
      if (csrfToken != null && csrfToken.isNotEmpty) {
        formData['csrf_token'] = csrfToken;
      }

      formData['login'] = login;
      formData['redirect'] = '/web/login';
      final postHeaders = {
        'Content-Type': 'application/x-www-form-urlencoded',
        'User-Agent': DeviceUserAgent.value,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8',
        'Origin': cleanUrl,
        'Referer': '$resetUrl?redirect=/web/login$dbQuery',
        if (cookies.isNotEmpty)
          'Cookie': cookies.entries
              .map((e) => '${e.key}=${e.value}')
              .join('; '),
      };

      final postRequest =
          http.Request(
              'POST',
              Uri.parse('$resetUrl?redirect=/web/login$dbQuery'),
            )
            ..followRedirects = false
            ..headers.addAll(postHeaders)
            ..body = Uri(queryParameters: formData).query;

      final postClient = http.Client();
      final http.Response postResponse;
      try {
        final streamedResponse = await postClient
            .send(postRequest)
            .timeout(const Duration(seconds: 30));
        postResponse = await http.Response.fromStream(streamedResponse);
      } finally {
        postClient.close();
      }

      if (postResponse.statusCode == 302 || postResponse.statusCode == 303) {
        return {
          'success': true,
          'message':
              'Password reset email sent successfully. Please check your email for reset instructions.',
        };
      }

      if (postResponse.statusCode == 200) {
        final alertResult = _resultFromOdooAlert(postResponse.body);
        if (alertResult != null) return alertResult;

        final body = postResponse.body.toLowerCase();
        if (_containsSuccessIndicators(body)) {
          return {
            'success': true,
            'message':
                'Password reset email sent successfully. Please check your email for reset instructions.',
          };
        }
        if (_containsErrorIndicators(body)) {
          return {
            'success': false,
            'message': 'No user found with this email address.',
          };
        }

        return {
          'success': true,
          'message':
              'Password reset email sent successfully. Please check your email for reset instructions.',
        };
      }

      return {
        'success': false,
        'message':
            'Unable to reset password automatically. Please try again later or contact your administrator.',
      };
    } catch (e) {
      return {
        'success': false,
        'message':
            'Unable to reset password automatically. Please try again later or contact your administrator.',
      };
    }
  }

  /// Sends a GET and follows its redirects by hand, adding the cookies set on
  /// the way to [cookies].
  ///
  /// Throws an [http.ClientException] on a redirect loop or after [maxHops]
  /// redirects.
  static Future<http.Response> _getFollowingRedirects(
    String url,
    Map<String, String> cookies, {
    String? referer,
    int maxHops = 5,
  }) async {
    var currentUrl = url;
    var currentReferer = referer;
    final visitedCookieState = <String, String>{};

    for (var hop = 0; hop <= maxHops; hop++) {
      final cookieHeaderNow = cookies.entries
          .map((e) => '${e.key}=${e.value}')
          .join('; ');

      if (visitedCookieState[currentUrl] == cookieHeaderNow) {
        throw http.ClientException(
          'Redirect loop detected (same URL and cookies repeated)',
          Uri.parse(currentUrl),
        );
      }
      visitedCookieState[currentUrl] = cookieHeaderNow;

      final request = http.Request('GET', Uri.parse(currentUrl))
        ..followRedirects = false
        ..headers['User-Agent'] = DeviceUserAgent.value
        ..headers['Accept'] =
            'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8';
      if (cookies.isNotEmpty) {
        request.headers['Cookie'] = cookies.entries
            .map((e) => '${e.key}=${e.value}')
            .join('; ');
      }
      if (currentReferer != null) {
        request.headers['Referer'] = currentReferer;
      }

      final client = http.Client();
      http.Response response;
      try {
        final streamedResponse = await client
            .send(request)
            .timeout(const Duration(seconds: 15));
        response = await http.Response.fromStream(streamedResponse);
      } finally {
        client.close();
      }

      final setCookie = response.headers['set-cookie'];
      if (setCookie != null) {
        cookies.addAll(_parseCookies(setCookie));
      }

      if (response.statusCode < 300 || response.statusCode >= 400) {
        return response;
      }

      final location = response.headers['location'];
      if (location == null) {
        return response;
      }

      currentReferer = currentUrl;
      currentUrl = location.startsWith('http')
          ? location
          : Uri.parse(currentUrl).resolve(location).toString();
    }

    throw http.ClientException('Too many redirects', Uri.parse(currentUrl));
  }

  /// Reads the cookie names and values of a combined `set-cookie` header.
  static Map<String, String> _parseCookies(String cookieHeader) {
    final cookies = <String, String>{};
    final cookiePattern = RegExp(
      r'(?:(?<=^)|(?<=,\s))([^=;,\s]+)=([^;\r\n,]+)',
    );
    for (final match in cookiePattern.allMatches(cookieHeader)) {
      final name = match.group(1);
      final value = match.group(2);
      if (name != null && value != null) {
        cookies[name.trim()] = value.trim();
      }
    }
    return cookies;
  }
}
