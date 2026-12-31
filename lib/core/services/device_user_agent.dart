import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
// `http` comes with odoo_rpc, as in the rest of lib/.
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

/// The `User-Agent` sent with every request to Odoo, so that the server's
/// device list (Preferences > Security > Devices) names this phone instead of
/// "Unknown Unknown".
///
/// Odoo labels a device `"<Platform> <Browser>"`, each picked from a fixed
/// keyword list in its parser (`odoo/tools/_vendor/useragents.py`), so the
/// label reads **Android Mozilla**, **Iphone Mozilla** or **Ipad Mozilla**. The
/// app and the phone are named in the full string, which Odoo stores with the
/// device: `MoboInventory/1.0.0 (Linux; Android 15; Motorola moto g45 5G)
/// Mozilla/5.0`. Odoo reads the browser from the trailing `Mozilla/5.0`.
///
/// The value must not change between requests: Odoo identifies a device by IP
/// address and user agent, so a changing one would list the phone several
/// times.
class DeviceUserAgent {
  DeviceUserAgent._();

  static String _value = fallback();

  /// The value to send. Until [init] completes it is [fallback], which still
  /// names the platform.
  static String get value => _value;

  /// Reads the phone model and app version. Call it once, before the first
  /// request. A failure keeps [fallback].
  static Future<void> init() async {
    try {
      final version = (await PackageInfo.fromPlatform()).version;
      final info = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final android = await info.androidInfo;
        _value = build(
          platform: DevicePlatform.android,
          osVersion: android.version.release,
          model: _androidModel(android.manufacturer, android.model),
          appVersion: version,
        );
      } else if (Platform.isIOS) {
        final ios = await info.iosInfo;
        final model = ios.modelName.isNotEmpty ? ios.modelName : ios.model;
        _value = build(
          platform: model.toLowerCase().startsWith('ipad')
              ? DevicePlatform.ipad
              : DevicePlatform.iphone,
          osVersion: ios.systemVersion,
          model: model,
          appVersion: version,
        );
      }
    } on Object {
      // A missing model must never block sign-in.
    }
  }

  /// The value used until [init] has read the device: the platform only.
  @visibleForTesting
  static String fallback() {
    if (Platform.isAndroid) {
      return build(platform: DevicePlatform.android);
    }
    if (Platform.isIOS) return build(platform: DevicePlatform.iphone);
    return '$_appToken (${Platform.operatingSystem}) Mozilla/5.0';
  }

  /// Builds the user agent.
  ///
  /// Drops the model, then the versions, when they would make Odoo read another
  /// platform or browser: a model such as "Motorola Edge" reads as the Edge
  /// browser, and one containing "ios" as an iPhone.
  @visibleForTesting
  static String build({
    required DevicePlatform platform,
    String osVersion = '',
    String model = '',
    String appVersion = '',
  }) {
    final os = _clean(osVersion);
    final device = _clean(model);
    final app = _clean(appVersion).replaceAll(' ', '');
    final candidates = [
      _format(platform, os, device, app),
      _format(platform, os, '', app),
      _format(platform, '', '', ''),
    ];
    for (final candidate in candidates) {
      final (seenPlatform, seenBrowser) = odooReads(candidate);
      if (seenPlatform == platform.odooName && seenBrowser == 'mozilla') {
        return candidate;
      }
    }
    return candidates.last;
  }

  /// Joins the parts into `App/version (system; model) Mozilla/5.0`.
  static String _format(
    DevicePlatform platform,
    String os,
    String model,
    String app,
  ) {
    final system = switch (platform) {
      DevicePlatform.android => os.isEmpty ? 'Android' : 'Android $os',
      DevicePlatform.iphone => os.isEmpty ? 'iOS' : 'iOS $os',
      DevicePlatform.ipad => os.isEmpty ? 'iPadOS' : 'iPadOS $os',
    };
    final parts = [
      switch (platform) {
        DevicePlatform.android => 'Linux',
        DevicePlatform.iphone => 'iPhone',
        DevicePlatform.ipad => 'iPad',
      },
      system,
      if (model.isNotEmpty) model,
    ];
    final token = app.isEmpty ? _appToken : '$_appToken/$app';
    return '$token (${parts.join('; ')}) Mozilla/5.0';
  }

  /// Product name that opens the value. It must not contain spaces.
  static const _appToken = 'MoboInventory';

  /// Joins the manufacturer and the model: "samsung" and "SM-A525F" give
  /// "Samsung SM-A525F". A manufacturer the model already starts with is not
  /// repeated.
  static String _androidModel(String manufacturer, String model) {
    final maker = manufacturer.trim();
    final name = model.trim();
    if (maker.isEmpty) return name;
    if (name.toLowerCase().startsWith(maker.toLowerCase())) return name;
    return '${maker[0].toUpperCase()}${maker.substring(1)} $name'.trim();
  }

  /// Keeps characters that cannot break the header or its bracketed list.
  static String _clean(String text) => text
      .replaceAll(RegExp(r'[^A-Za-z0-9 ._\-+]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// What Odoo's parser makes of [userAgent]: `(platform, browser)`, each null
  /// for no match. Follows the first-match rules of
  /// `odoo/tools/_vendor/useragents.py`.
  @visibleForTesting
  static (String?, String?) odooReads(String userAgent) {
    String? firstMatch(List<(String, String)> rules) {
      for (final (pattern, name) in rules) {
        if (RegExp(pattern, caseSensitive: false).hasMatch(userAgent)) {
          return name;
        }
      }
      return null;
    }

    return (firstMatch(_odooPlatforms), firstMatch(_odooBrowsers));
  }

  /// Odoo's platform rules, `(pattern, name)`. The order matters: the first
  /// match wins.
  static const _odooPlatforms = [
    ('cros', 'chromeos'),
    ('iphone|ios', 'iphone'),
    ('ipad', 'ipad'),
    (r'darwin|mac|os\s*x', 'macos'),
    ('win', 'windows'),
    ('android', 'android'),
    ('netbsd', 'netbsd'),
    ('openbsd', 'openbsd'),
    ('freebsd', 'freebsd'),
    ('dragonfly', 'dragonflybsd'),
    ('(sun|i86)os', 'solaris'),
    (r'x11|lin(\b|ux)?', 'linux'),
    (r'nintendo\s+wii', 'wii'),
    ('irix', 'irix'),
    ('hp-?ux', 'hpux'),
    ('aix', 'aix'),
    ('sco|unix_sv', 'sco'),
    ('bsd', 'bsd'),
    ('amiga', 'amiga'),
    ('blackberry|playbook', 'blackberry'),
    ('symbian', 'symbian'),
  ];

  /// Odoo's browser rules, in the same form as [_odooPlatforms].
  static const _odooBrowsers = [
    ('googlebot', 'google'),
    ('msnbot', 'msn'),
    ('yahoo', 'yahoo'),
    ('ask jeeves', 'ask'),
    (r'aol|america\s+online\s+browser', 'aol'),
    ('opera', 'opera'),
    ('edge', 'edge'),
    ('chrome|crios', 'chrome'),
    ('seamonkey', 'seamonkey'),
    ('firefox|firebird|phoenix|iceweasel', 'firefox'),
    ('galeon', 'galeon'),
    ('safari|version', 'safari'),
    ('webkit', 'webkit'),
    ('camino', 'camino'),
    ('konqueror', 'konqueror'),
    ('k-meleon', 'kmeleon'),
    ('netscape', 'netscape'),
    (r'msie|microsoft\s+internet\s+explorer|trident/.+? rv:', 'msie'),
    ('lynx', 'lynx'),
    ('links', 'links'),
    ('Baiduspider', 'baidu'),
    ('bingbot', 'bing'),
    ('mozilla', 'mozilla'),
  ];
}

/// The platforms the app reports, by the name Odoo gives each.
enum DevicePlatform {
  android('android'),
  iphone('iphone'),
  ipad('ipad');

  const DevicePlatform(this.odooName);

  /// The platform keyword Odoo's parser returns for this device.
  final String odooName;
}

/// An HTTP client that sends [DeviceUserAgent.value] as `User-Agent` with every
/// request, instead of Dart's default.
class DeviceUserAgentClient extends http.BaseClient {
  DeviceUserAgentClient([http.Client? inner]) : inner = inner ?? http.Client();

  /// The client that sends the requests.
  final http.Client inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['User-Agent'] = DeviceUserAgent.value;
    return inner.send(request);
  }

  @override
  void close() => inner.close();
}
