import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/odoo/odoo_user_tz.dart';
import '../../../core/services/odoo_session_manager.dart';

/// Device preferences, and the language and timezone of the signed-in Odoo
/// user.
class SettingsProvider extends ChangeNotifier {
  String? _error;

  bool _isLoadingLanguages = false;
  bool _isLoadingTimezones = false;

  bool _enableNotifications = true;
  bool _reduceMotion = false;

  List<Map<String, dynamic>> _availableLanguages = [];
  List<Map<String, dynamic>> _availableTimezones = [];

  DateTime? _languagesUpdatedAt;
  DateTime? _timezonesUpdatedAt;

  String _selectedLanguage = 'en_US';
  String _selectedTimezone = 'UTC';

  String? get error => _error;
  bool get enableNotifications => _enableNotifications;
  bool get reduceMotion => _reduceMotion;

  bool get isLoadingLanguages => _isLoadingLanguages;
  bool get isLoadingTimezones => _isLoadingTimezones;

  List<Map<String, dynamic>> get availableLanguages => _availableLanguages;
  List<Map<String, dynamic>> get availableTimezones => _availableTimezones;

  DateTime? get languagesUpdatedAt => _languagesUpdatedAt;
  DateTime? get timezonesUpdatedAt => _timezonesUpdatedAt;

  String get selectedLanguage => _selectedLanguage;
  String get selectedTimezone => _selectedTimezone;

  /// Loads the saved settings, then refreshes the language and timezone lists
  /// in the background.
  Future<void> initialize() async {
    await loadLocalSettings();

    fetchAllLanguageRegionData();
  }

  /// Forgets the language and timezone lists of the outgoing account's server,
  /// since another server has its own.
  ///
  /// Device preferences (notifications, reduce motion) are kept.
  Future<void> resetServerData() async {
    _availableLanguages = [];
    _availableTimezones = [];
    _languagesUpdatedAt = null;
    _timezonesUpdatedAt = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in const [
        'available_languages',
        'available_timezones',
        'langs_updated_at',
        'tz_updated_at',
      ]) {
        await prefs.remove(key);
      }
    } catch (_) {
      // Left on the device: the next fetch replaces them.
    }
  }

  /// Reads the settings and the cached lists saved on this device.
  Future<void> loadLocalSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enableNotifications = prefs.getBool('enable_notifications') ?? true;
      _reduceMotion = prefs.getBool('reduce_motion') ?? false;

      _selectedLanguage = prefs.getString('selected_language') ?? 'en_US';
      _selectedTimezone = prefs.getString('selected_timezone') ?? 'UTC';

      final cachedLangs = prefs.getString('available_languages');
      final cachedTimezones = prefs.getString('available_timezones');

      if (cachedLangs != null && cachedLangs.isNotEmpty) {
        try {
          _availableLanguages = List<Map<String, dynamic>>.from(
            jsonDecode(cachedLangs),
          );
        } catch (_) {
          // Unreadable: fetched again.
        }
      }
      if (cachedTimezones != null && cachedTimezones.isNotEmpty) {
        try {
          _availableTimezones = List<Map<String, dynamic>>.from(
            jsonDecode(cachedTimezones),
          );
        } catch (_) {
          // Unreadable: fetched again.
        }
      }

      final langsTs = prefs.getInt('langs_updated_at');
      final tzTs = prefs.getInt('tz_updated_at');

      if (langsTs != null && langsTs > 0) {
        _languagesUpdatedAt = DateTime.fromMillisecondsSinceEpoch(langsTs);
      }
      if (tzTs != null && tzTs > 0) {
        _timezonesUpdatedAt = DateTime.fromMillisecondsSinceEpoch(tzTs);
      }

      notifyListeners();
    } catch (e) {
      _error = 'Failed to load settings: $e';
      notifyListeners();
    }
  }

  /// Saves every setting and the fetched lists on this device.
  Future<void> saveLocalSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('enable_notifications', _enableNotifications);
      await prefs.setBool('reduce_motion', _reduceMotion);

      await prefs.setString('selected_language', _selectedLanguage);
      await prefs.setString('selected_timezone', _selectedTimezone);

      await prefs.setString(
        'available_languages',
        jsonEncode(_availableLanguages),
      );
      await prefs.setString(
        'available_timezones',
        jsonEncode(_availableTimezones),
      );

      if (_languagesUpdatedAt != null) {
        await prefs.setInt(
          'langs_updated_at',
          _languagesUpdatedAt!.millisecondsSinceEpoch,
        );
      }
      if (_timezonesUpdatedAt != null) {
        await prefs.setInt(
          'tz_updated_at',
          _timezonesUpdatedAt!.millisecondsSinceEpoch,
        );
      }
    } catch (e) {
      _error = 'Failed to save settings: $e';
    }
  }

  Future<void> updateNotifications(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('enable_notifications', value);
      _enableNotifications = value;
      notifyListeners();
    } catch (e) {
      _error = 'Failed to update notifications: $e';
      notifyListeners();
    }
  }

  Future<void> updateReduceMotion(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('reduce_motion', value);
      _reduceMotion = value;
      notifyListeners();
    } catch (e) {
      _error = 'Failed to update reduce motion: $e';
      notifyListeners();
    }
  }

  Future<void> fetchAllLanguageRegionData() async {
    await Future.wait([fetchAvailableLanguages(), fetchAvailableTimezones()]);
  }

  /// Loads the server's active languages and the one set on the user.
  ///
  /// A short built-in list is shown when the server cannot be read and none is
  /// loaded yet.
  Future<void> fetchAvailableLanguages({bool markManual = false}) async {
    _isLoadingLanguages = true;
    notifyListeners();

    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'res.lang',
        'method': 'search_read',
        'args': [
          [
            ['active', '=', true],
          ],
          ['code', 'name', 'iso_code', 'direction'],
        ],
        'kwargs': {'order': 'name'},
      });

      if (result != null) {
        _availableLanguages = List<Map<String, dynamic>>.from(result);
        _languagesUpdatedAt = DateTime.now();
        await saveLocalSettings();
      }

      final lang = await _readCurrentUserField('lang');
      if (lang != null) {
        _selectedLanguage = lang;
        await saveLocalSettings();
      }
    } catch (e) {
      if (_availableLanguages.isEmpty) {
        _availableLanguages = [
          {'code': 'en_US', 'name': 'English (US)'},
          {'code': 'es_ES', 'name': 'Spanish'},
          {'code': 'fr_FR', 'name': 'French'},
          {'code': 'de_DE', 'name': 'German'},
          {'code': 'ar_001', 'name': 'Arabic'},
        ];
      }
    } finally {
      _isLoadingLanguages = false;
      notifyListeners();
    }
  }

  /// Loads the server's timezones and the one set on the user.
  ///
  /// A short built-in list is shown when the server cannot be read and none is
  /// loaded yet.
  Future<void> fetchAvailableTimezones({bool markManual = false}) async {
    _isLoadingTimezones = true;
    notifyListeners();

    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'res.users',
        'method': 'fields_get',
        'args': [
          ['tz'],
        ],
        'kwargs': {
          'attributes': ['selection', 'string'],
        },
      });

      final tzField = (result != null)
          ? result['tz'] as Map<String, dynamic>?
          : null;
      final selection = tzField != null
          ? tzField['selection'] as List<dynamic>?
          : null;

      if (selection != null && selection.isNotEmpty) {
        _availableTimezones = selection.map<Map<String, dynamic>>((item) {
          if (item is List && item.length >= 2) {
            return {'code': item[0].toString(), 'name': item[1].toString()};
          }
          return {'code': item.toString(), 'name': item.toString()};
        }).toList();
        _timezonesUpdatedAt = DateTime.now();
        await saveLocalSettings();
      }

      final tz = await _readCurrentUserField('tz');
      if (tz != null) {
        _selectedTimezone = tz;
        await saveLocalSettings();
      }
    } catch (e) {
      if (_availableTimezones.isEmpty) {
        _availableTimezones = [
          {'code': 'UTC', 'name': 'UTC'},
          {'code': 'America/New_York', 'name': 'Eastern Time (US & Canada)'},
          {'code': 'Europe/London', 'name': 'London'},
          {'code': 'Asia/Kolkata', 'name': 'Mumbai, Kolkata, New Delhi'},
        ];
      }
    } finally {
      _isLoadingTimezones = false;
      notifyListeners();
    }
  }

  /// Reads [field] from the logged-in `res.users` record; null when it is unset
  /// (Odoo returns `false`) or the server can't be reached.
  Future<String?> _readCurrentUserField(String field) async {
    try {
      final session = await OdooSessionManager.getCurrentSession();
      if (session == null) return null;
      final data = await OdooSessionManager.callKwWithCompany({
        'model': 'res.users',
        'method': 'read',
        'args': [
          [session.userId],
          [field],
        ],
        'kwargs': {},
      });
      if (data is List && data.isNotEmpty) {
        final value = data.first[field];
        if (value is String && value.isNotEmpty) return value;
      }
    } catch (_) {
      // Unknown: the caller keeps the value it has.
    }
    return null;
  }

  Future<void> updateLanguage(String value) async {
    await updateUserPreferences(language: value);
  }

  Future<void> updateTimezone(String value) async {
    await updateUserPreferences(timezone: value);
  }

  /// Writes the user's [language] and [timezone] to Odoo, skipping the ones
  /// left null.
  ///
  /// Sets [error] and rethrows when the write fails.
  Future<void> updateUserPreferences({
    String? language,
    String? timezone,
  }) async {
    _error = null;
    try {
      final session = await OdooSessionManager.getCurrentSession();

      if (session == null) {
        throw Exception('No active session');
      }

      final updateData = <String, dynamic>{};
      if (language != null) updateData['lang'] = language;
      if (timezone != null) updateData['tz'] = timezone;

      if (updateData.isNotEmpty) {
        await OdooSessionManager.callKwWithCompany({
          'model': 'res.users',
          'method': 'write',
          'args': [
            [session.userId],
            updateData,
          ],
          'kwargs': {},
        });

        if (language != null) _selectedLanguage = language;
        if (timezone != null) {
          _selectedTimezone = timezone;
          OdooUserTz.clear();
        }

        await saveLocalSettings();
        notifyListeners();
      }
    } catch (e) {
      _error = 'Failed to update user preferences: $e';
      rethrow;
    }
  }

  /// Returns the name of the language [code], or the code itself when it is
  /// unknown.
  String getLanguageDisplayName(String code) {
    final language = _availableLanguages.firstWhere(
      (lang) => lang['code'] == code,
      orElse: () => {'name': code},
    );
    return language['name'] ?? code;
  }

  /// Returns the name of the timezone [code], or the code itself when it is
  /// unknown.
  String getTimezoneDisplayName(String code) {
    final timezone = _availableTimezones.firstWhere(
      (tz) => tz['code'] == code,
      orElse: () => {'name': code},
    );
    return timezone['name'] ?? code;
  }
}
