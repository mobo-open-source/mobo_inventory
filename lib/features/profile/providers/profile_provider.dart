import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../../../core/services/connectivity_service.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../../../core/services/session_service.dart';
import '../../../core/odoo/odoo_compat.dart';
import '../../../core/odoo/odoo_version.dart';
import '../../../core/utils/base64_utils.dart';

/// Loads and saves the signed-in user's profile, and works out which fields the
/// connected server has and which model stores them.
class ProfileProvider extends ChangeNotifier {
  bool _isLoading = true;
  Map<String, dynamic>? _userData;
  Uint8List? _userAvatar;
  String? _error;
  bool _hasInternet = true;
  List<Map<String, dynamic>> _countries = [];
  List<Map<String, dynamic>> _states = [];

  /// The country [_states] belong to, or are being loaded for.
  int? _statesCountryId;
  bool _partnerDetailsKnown = false;
  bool _disposed = false;
  bool _isLoadingCountries = false;
  bool _isLoadingStates = false;

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  /// A cache key without an account, removed from the device on every read.
  static const String _legacyCacheKeyUser = 'user_profile';

  /// The key the cached profile is stored under, or null when signed out.
  ///
  /// It must include the account, or one account's profile is shown for another
  /// until the fetch completes.
  Future<String?> _userCacheKey() async {
    final key = await _accountKey();
    return key == null ? null : '$_legacyCacheKeyUser|$key';
  }

  bool get isLoading => _isLoading;
  Map<String, dynamic>? get userData => _userData;
  Uint8List? get userAvatar => _userAvatar;

  /// The user's photo as base64, or null when there is none.
  String? get userAvatarBase64 {
    final val = odooBinaryToBase64(_userData?['image_1920']);
    if (val.isNotEmpty && val != 'false') {
      return val;
    }
    return null;
  }

  String? get error => _error;
  bool get hasInternet => _hasInternet;
  List<Map<String, dynamic>> get countries => _countries;
  List<Map<String, dynamic>> get states => _states;

  /// The country [states] belong to, or are being loaded for.
  int? get statesCountryId => _statesCountryId;

  /// Whether the address was read, on this start or an earlier one. Editing it
  /// without that would replace the stored address with blanks.
  bool get addressKnown => _partnerDetailsKnown;
  bool get isLoadingCountries => _isLoadingCountries;
  bool get isLoadingStates => _isLoadingStates;

  /// Turns an Odoo value into editable text; `false` and null become empty.
  String normalizeForEdit(dynamic value) {
    if (value == null) return '';
    if (value is bool) return value ? 'true' : '';
    final s = value.toString().trim();
    return (s.toLowerCase() == 'false' || s.isEmpty) ? '' : s;
  }

  /// The `res.users` fields to read when the server's own field list cannot be
  /// discovered. All of them exist on Odoo 16 through 19.
  static const List<String> _fallbackUserFields = [
    'name',
    'login',
    'email',
    'website',
    'function',
    'image_1920',
    'company_id',
    'partner_id',
  ];

  /// The `res.partner` fields the profile wants, in read order.
  static const List<String> _wantedPartnerFields = [
    // `phone` is absent because it may live on res.users instead; see
    // [_getPhoneFieldName].
    'street',
    // The address dialog writes the whole address back, so a street2 that is
    // not read here would be wiped on the server.
    'street2',
    'city',
    'zip',
    'state_id',
    'country_id',
    'parent_id',
  ];

  /// The model that stores each profile field, whose schema decides whether the
  /// field is available.
  static const Map<String, String> _profileFieldOwner = {
    'name': 'res.users',
    'login': 'res.users',
    'email': 'res.users',
    'website': 'res.users',
    'function': 'res.users',
    'image_1920': 'res.users',
    'company_id': 'res.users',
    // `phone` and `mobile` are absent: their owner differs per server.
    'street': 'res.partner',
    'street2': 'res.partner',
    'city': 'res.partner',
    'zip': 'res.partner',
    'state_id': 'res.partner',
    'country_id': 'res.partner',
    'parent_id': 'res.partner',
  };

  List<String>? _profileUserFieldsCache;
  String? _profileFieldsAccountKey;
  Set<String> _discoveredUserFields = {};
  Set<String> _discoveredPartnerFields = {};
  bool _userFieldsDiscovered = false;
  bool _partnerFieldsDiscovered = false;

  /// The field that holds the mobile number, or null when the server has none.
  String? _partnerMobileFieldNameCache;

  /// The model that field is on: `res.partner`, or `res.users` for the field of
  /// Odoo's `hr` module.
  String? _mobileFieldModel;
  String? _mobileFieldAccountKey;
  bool _mobileFieldResolved = false;

  /// Whether this Odoo version has a mobile field, used until the server's
  /// schema has been checked.
  bool? _versionSaysMobileExists;

  String? _phoneFieldName;
  String? _phoneFieldModel;
  String? _phoneFieldAccountKey;
  bool _phoneFieldResolved = false;

  /// Whether the server has a phone field. True until that has been checked,
  /// since `res.partner.phone` exists on every supported release.
  bool get hasPhoneField =>
      _phoneFieldResolved ? _phoneFieldName != null : true;

  /// Whether the server has a mobile field, or null while that is unknown.
  bool? get hasMobileField => _mobileFieldResolved
      ? _partnerMobileFieldNameCache != null
      : _versionSaysMobileExists;

  /// Whether the connected server has [field], so the screen can leave out a
  /// row the server cannot store.
  ///
  /// True until the schema has been read, so a cached profile shows its rows at
  /// once.
  bool isProfileFieldAvailable(String field) {
    if (field == 'mobile') return hasMobileField ?? true;
    if (field == 'phone') return hasPhoneField;
    switch (_profileFieldOwner[field]) {
      case 'res.users':
        return _userFieldsDiscovered
            ? _discoveredUserFields.contains(field)
            : true;
      case 'res.partner':
        return _partnerFieldsDiscovered
            ? _discoveredPartnerFields.contains(field)
            : true;
      default:
        return true;
    }
  }

  /// Identifies the signed-in account, to scope every cache here.
  Future<String?> _accountKey() async {
    final session = await OdooSessionManager.getCurrentSession();
    if (session == null) return null;
    return '${session.serverUrl}|${session.database}|${session.userId}';
  }

  /// Returns the fields of [model] with their type and `related` path.
  ///
  /// Throws when the request fails, so callers can tell a dropped connection
  /// from a model without the field.
  ///
  /// Uses `fields_get` because ordinary users have no access to
  /// `ir.model.fields`.
  Future<Map<String, Map<String, dynamic>>> _describeFields(
    String model,
  ) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': model,
      'method': 'fields_get',
      'args': [
        <String>[],
        ['type', 'related'],
      ],
      'kwargs': const {},
    });
    if (result is! Map) return const {};
    return result.map(
      (key, value) => MapEntry(
        '$key',
        value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{},
      ),
    );
  }

  /// Whether [describe] is a field `related` through `employee_id`.
  ///
  /// Odoo reports `related` as a dotted path (`employee_id.mobile_phone`), and
  /// in some releases as a list of segments.
  bool _isEmployeeBacked(Map<String, dynamic>? describe) {
    final related = describe?['related'];
    if (related is String) return related.startsWith('employee_id.');
    if (related is List && related.isNotEmpty) {
      return '${related.first}' == 'employee_id';
    }
    return false;
  }

  /// Whether the user has an `hr.employee` in the active company.
  ///
  /// Reads `employee_id` alone: Odoo lets users read it on their own record
  /// only when every requested field is self-readable.
  Future<bool> _hasLinkedEmployee() async {
    final session = await OdooSessionManager.getCurrentSession();
    if (session == null) return false;
    final rows = await OdooSessionManager.callKwWithCompany({
      'model': 'res.users',
      'method': 'read',
      'args': [
        [session.userId],
        ['employee_id'],
      ],
      'kwargs': const {},
    });
    if (rows is! List || rows.isEmpty) return false;
    final value = (rows.first as Map)['employee_id'];
    return value is List && value.isNotEmpty;
  }

  /// Finds the field that holds the phone number, and the model it is on.
  ///
  /// Checks `res.users` first. `res.partner.phone` exists on every release, but
  /// with Odoo's `hr` module the user form shows the employee's Work Phone,
  /// which is a different number.
  Future<String?> _getPhoneFieldName() async {
    final accountKey = await _accountKey();
    if (_phoneFieldAccountKey != accountKey) {
      _phoneFieldAccountKey = accountKey;
      _phoneFieldResolved = false;
      _phoneFieldName = null;
      _phoneFieldModel = null;
    }
    if (_phoneFieldResolved) return _phoneFieldName;

    try {
      final userFields = await _describeFields('res.users');
      const userCandidates = ['work_phone', 'x_studio_work_phone'];
      for (final name in userCandidates) {
        final describe = userFields[name];
        if (describe == null) continue;
        // Without a linked employee, Odoo drops a value written to such a
        // field without an error.
        if (_isEmployeeBacked(describe) && !await _hasLinkedEmployee()) {
          continue;
        }
        _phoneFieldName = name;
        _phoneFieldModel = 'res.users';
        _phoneFieldResolved = true;
        return name;
      }

      final partnerFields = await _describeFields('res.partner');
      if (partnerFields.containsKey('phone')) {
        _phoneFieldName = 'phone';
        _phoneFieldModel = 'res.partner';
        _phoneFieldResolved = true;
        return 'phone';
      }

      _phoneFieldName = null;
      _phoneFieldModel = null;
      _phoneFieldResolved = true;
      return null;
    } catch (_) {
      // Not marked resolved, so the next fetch tries again. Every release has
      // `res.partner.phone`.
      _phoneFieldName = null;
      _phoneFieldModel = null;
      return 'phone';
    }
  }

  /// Reads one `res.users` field of the signed-in user, or null when it is
  /// empty or cannot be read.
  ///
  /// Must stay a read of its own. Odoo lets users read `work_phone` and
  /// `mobile_phone` on their own record only when every requested field is
  /// self-readable; together with the rest of the profile the read needs access
  /// to `hr.employee`.
  Future<String?> _readUserFieldValue(String field) async {
    try {
      final session = await OdooSessionManager.getCurrentSession();
      if (session == null) return null;
      final rows = await OdooSessionManager.callKwWithCompany({
        'model': 'res.users',
        'method': 'read',
        'args': [
          [session.userId],
          [field],
        ],
        'kwargs': const {},
      });
      if (rows is! List || rows.isEmpty) return null;
      final value = (rows.first as Map)[field];
      if (value == null || value == false) return null;
      final text = value.toString();
      return text.isEmpty || text == 'false' ? null : text;
    } catch (_) {
      return null;
    }
  }

  /// Returns the `res.users` fields to read for the profile.
  ///
  /// These are the server's own fields without lists, images other than the
  /// photo, and employee fields. Falls back to [_fallbackUserFields] when the
  /// schema cannot be read.
  Future<List<String>> _resolveProfileFields() async {
    final accountKey = await _accountKey();
    if (_profileFieldsAccountKey != accountKey) {
      _profileFieldsAccountKey = accountKey;
      _profileUserFieldsCache = null;
      _discoveredUserFields = {};
      _discoveredPartnerFields = {};
      _userFieldsDiscovered = false;
      _partnerFieldsDiscovered = false;
    }
    // Before the cached list returns, so a failed check is tried again.
    await _ensurePartnerFieldsDiscovered();

    final cached = _profileUserFieldsCache;
    if (cached != null) return cached;

    try {
      final described = await _describeFields('res.users');
      if (described.isEmpty) return _fallbackUserFields;

      const skippedTypes = {'one2many', 'many2many'};
      final fields = <String>[];
      described.forEach((name, describe) {
        final type = describe['type']?.toString() ?? '';
        if (skippedTypes.contains(type)) return;
        // Every image size and avatar variant is base64, megabytes in all.
        if (type == 'binary' && name != 'image_1920') return;
        // Reading one of these fails the whole read for a user without HR
        // rights.
        if (_isEmployeeBacked(describe)) return;
        fields.add(name);
      });

      if (fields.isEmpty) return _fallbackUserFields;
      fields.sort();

      _profileUserFieldsCache = fields;
      _discoveredUserFields = fields.toSet();
      _userFieldsDiscovered = true;
      return fields;
    } catch (_) {
      // Not cached, so the next fetch tries again.
      return _fallbackUserFields;
    }
  }

  /// Learns which `res.partner` fields this server defines.
  ///
  /// A failure leaves [_partnerFieldsDiscovered] false, which means "unknown":
  /// the rows stay visible and the next fetch tries again.
  Future<void> _ensurePartnerFieldsDiscovered() async {
    if (_partnerFieldsDiscovered) return;
    try {
      _discoveredPartnerFields = (await _describeFields(
        'res.partner',
      )).keys.toSet();
      _partnerFieldsDiscovered = _discoveredPartnerFields.isNotEmpty;
    } catch (_) {
      _discoveredPartnerFields = {};
    }
  }

  /// Sets [hasMobileField] from the Odoo version until the schema is checked.
  ///
  /// Must run before the cached profile is shown. Otherwise the Mobile row
  /// appears on servers without that field until the fetch completes.
  Future<void> _primeMobileFieldVersionGuess() async {
    final accountKey = await _accountKey();
    if (_mobileFieldAccountKey != accountKey) {
      _mobileFieldAccountKey = accountKey;
      _mobileFieldResolved = false;
      _partnerMobileFieldNameCache = null;
      _mobileFieldModel = null;
      _versionSaysMobileExists = null;
    }
    if (_versionSaysMobileExists != null || _mobileFieldResolved) return;
    try {
      final compat = await OdooCompat.current();
      _versionSaysMobileExists = compat.hasMobileField;
    } catch (_) {
      // Left null, which counts as available.
    }
  }

  /// Finds the field that holds the mobile number, and the model it is on.
  ///
  /// Checks `res.partner` first, then the employee field of Odoo's `hr` module
  /// on `res.users`. Custom names come after the standard one, so a Studio
  /// field cannot hide `res.partner.mobile` on Odoo 16 to 18.
  Future<String?> _getPartnerMobileFieldName() async {
    await _primeMobileFieldVersionGuess();
    final accountKey = await _accountKey();
    if (_mobileFieldAccountKey != accountKey) {
      _mobileFieldAccountKey = accountKey;
      _mobileFieldResolved = false;
      _partnerMobileFieldNameCache = null;
      _mobileFieldModel = null;
      _versionSaysMobileExists = null;
    }
    if (_mobileFieldResolved) return _partnerMobileFieldNameCache;

    final compat = await OdooCompat.current();
    _versionSaysMobileExists = compat.hasMobileField;

    try {
      final partnerFields = await _describeFields('res.partner');
      final candidates = <String>[
        if (compat.hasMobileField) 'mobile',
        'mobile_phone',
        'x_studio_mobile_phone',
      ];
      for (final name in candidates) {
        if (partnerFields.containsKey(name)) {
          _partnerMobileFieldNameCache = name;
          _mobileFieldModel = 'res.partner';
          _mobileFieldResolved = true;
          return name;
        }
      }

      // Odoo 19 has no res.partner.mobile, so `hr`'s res.users.mobile_phone is
      // the only standard mobile field there.
      final userFields = await _describeFields('res.users');
      const userCandidates = ['mobile_phone', 'x_studio_mobile_phone'];
      for (final name in userCandidates) {
        final describe = userFields[name];
        if (describe == null) continue;
        if (_isEmployeeBacked(describe) && !await _hasLinkedEmployee()) {
          continue;
        }
        _partnerMobileFieldNameCache = name;
        _mobileFieldModel = 'res.users';
        _mobileFieldResolved = true;
        return name;
      }

      _partnerMobileFieldNameCache = null;
      _mobileFieldModel = null;
      _mobileFieldResolved = true;
      return null;
    } catch (_) {
      // Not marked resolved, so the next fetch tries again.
      _partnerMobileFieldNameCache = null;
      _mobileFieldModel = null;
      return compat.hasMobileField ? 'mobile' : null;
    }
  }

  /// Renames a `mobile_phone` key to the app's own `mobile`.
  Map<String, dynamic> _normalizePartnerUpdates(Map<String, dynamic> updates) {
    final out = <String, dynamic>{};
    updates.forEach((key, value) {
      String k = key;
      if (k == 'mobile_phone') k = 'mobile';
      out[k] = value;
    });
    return out;
  }

  /// Renames `mobile` to the `res.partner` field this server has, or drops it
  /// when there is none.
  Future<Map<String, dynamic>> _preparePartnerUpdatesForServer(
    Map<String, dynamic> normalized,
  ) async {
    if (!normalized.containsKey('mobile')) return normalized;
    final fieldName = await _getPartnerMobileFieldName();
    // Odoo rejects the whole write for one unknown field, so a mobile field on
    // res.users must not be sent to res.partner.
    if (fieldName == null || _mobileFieldModel != 'res.partner') {
      final copy = Map<String, dynamic>.from(normalized);
      copy.remove('mobile');
      return copy;
    }
    if (fieldName == 'mobile') return normalized;
    final copy = Map<String, dynamic>.from(normalized);
    final value = copy.remove('mobile');
    copy[fieldName] = value;
    return copy;
  }

  /// Shows the cached profile, then loads the live one and the country list.
  Future<void> initialize() async {
    _startConnectivityListener();
    await loadCachedUser();
    await fetchUserProfile();
    await loadCountries();
  }

  /// Keeps [hasInternet] current while the provider lives.
  void _startConnectivityListener() {
    _connectivitySub?.cancel();
    _connectivitySub = Connectivity().onConnectivityChanged.listen((
      results,
    ) async {
      await _updateHasInternet();
    });
    unawaited(_updateHasInternet());
  }

  Future<void> _updateHasInternet() async {
    final reachable = await ConnectivityService.instance.hasInternetAccess();
    if (_disposed) return;
    _hasInternet = reachable;
    notifyListeners();
  }

  /// Shows the profile stored on the device for this account, if there is one.
  Future<void> loadCachedUser() async {
    await _primeMobileFieldVersionGuess();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_legacyCacheKeyUser);
      final cacheKey = await _userCacheKey();
      final cached = cacheKey == null ? null : prefs.getString(cacheKey);
      if (cached != null && cached.isNotEmpty) {
        final data = jsonDecode(cached) as Map<String, dynamic>;
        _userData = data;
        _partnerDetailsKnown = _wantedPartnerFields.any(data.containsKey);
        final img = odooBinaryToBase64(data['image_1920']);
        if (img.isNotEmpty && img != 'false') {
          try {
            _userAvatar = await compute(decodeBase64ToBytes, img);
          } catch (_) {
            // Not an image: the initials are shown.
          }
        }
        _isLoading = false;
        notifyListeners();
      }
    } catch (_) {
      // Unreadable: the profile is fetched next.
    }
  }

  /// Loads the profile from `res.users` and the user's `res.partner`.
  ///
  /// Stores it on the device and updates the name and photo the account
  /// switcher shows. Sets [error] when it fails.
  Future<void> fetchUserProfile() async {
    if (_userData == null) {
      _isLoading = true;
    }
    _error = null;
    notifyListeners();

    try {
      final session = await OdooSessionManager.getCurrentSession();
      if (session == null) {
        _isLoading = false;
        notifyListeners();
        return;
      }

      Future<dynamic> readUser(List<String> fields) =>
          OdooSessionManager.callKwWithCompany({
            'model': 'res.users',
            'method': 'read',
            'args': [
              [session.userId],
              fields,
            ],
            'kwargs': {},
          });

      final wanted = await _resolveProfileFields();
      dynamic res;
      try {
        res = await readUser(wanted);
      } catch (_) {
        // Modules can add computed fields to res.users that an ordinary user
        // may not read, so a failed read is retried with the short list.
        _profileUserFieldsCache = null;
        res = await readUser(_fallbackUserFields);
      }

      if (res is List && res.isNotEmpty) {
        final data = res.first as Map<String, dynamic>;
        var partnerRead = true;

        final partner = data['partner_id'];
        if (partner != null && partner is List && partner.isNotEmpty) {
          try {
            final mobileFieldName = await _getPartnerMobileFieldName();
            final mobileOnUsers = _mobileFieldModel == 'res.users';
            final phoneFieldName = await _getPhoneFieldName();
            final phoneOnUsers = _phoneFieldModel == 'res.users';

            // Odoo rejects the whole read for one unknown field.
            final fields = _partnerFieldsDiscovered
                ? _wantedPartnerFields
                      .where(_discoveredPartnerFields.contains)
                      .toList()
                : List<String>.from(_wantedPartnerFields);
            if (mobileFieldName != null && !mobileOnUsers) {
              fields.add(mobileFieldName);
            }
            if (phoneFieldName != null && !phoneOnUsers) {
              fields.add(phoneFieldName);
            }

            if (fields.isNotEmpty) {
              final partnerRes = await OdooSessionManager.callKwWithCompany({
                'model': 'res.partner',
                'method': 'read',
                'args': [
                  [partner[0]],
                  fields,
                ],
                'kwargs': {},
              });

              if (partnerRes is List && partnerRes.isNotEmpty) {
                final partnerData = partnerRes.first as Map<String, dynamic>;
                for (final field in fields) {
                  data[field] = partnerData[field];
                }

                String? mobileValue;
                if (mobileFieldName != null) {
                  if (mobileOnUsers) {
                    mobileValue = await _readUserFieldValue(mobileFieldName);
                  } else {
                    // Odoo sends an empty value as the bool `false`, so the
                    // text is compared rather than the raw value.
                    final text = partnerData[mobileFieldName]?.toString() ?? '';
                    if (text.isNotEmpty && text != 'false') {
                      mobileValue = text;
                    }
                  }
                }
                data['mobile'] = mobileValue ?? '';

                String? phoneValue;
                if (phoneFieldName != null) {
                  if (phoneOnUsers) {
                    phoneValue = await _readUserFieldValue(phoneFieldName);
                  } else {
                    final text = partnerData[phoneFieldName]?.toString() ?? '';
                    if (text.isNotEmpty && text != 'false') {
                      phoneValue = text;
                    }
                  }
                }
                data['phone'] = phoneValue ?? '';
              }
            }
          } catch (_) {
            partnerRead = false;
          }
        }

        final known = _userData;
        if (!partnerRead && known != null && known['id'] == data['id']) {
          // The partner's details keep the values last read. Without them the
          // address would look empty.
          for (final entry in known.entries) {
            data.putIfAbsent(entry.key, () => entry.value);
          }
        }
        _partnerDetailsKnown =
            partnerRead || _wantedPartnerFields.any(data.containsKey);

        _userData = data;
        final img = odooBinaryToBase64(data['image_1920']);
        if (img.isNotEmpty && img != 'false') {
          try {
            _userAvatar = base64Decode(img);
          } catch (_) {
            // Not an image: the initials are shown.
          }
        } else {
          _userAvatar = null;
        }

        try {
          await SessionService.instance.updateStoredAccountProfile(
            session,
            name: data['name']?.toString(),
            imageBase64: img,
          );
        } catch (_) {
          // The account switcher keeps the old name and photo.
        }

        final prefs = await SharedPreferences.getInstance();
        final cacheKey = await _userCacheKey();
        if (cacheKey != null) {
          await prefs.setString(cacheKey, jsonEncode(data));
        }
      }
    } catch (e) {
      _error = 'Failed to fetch user profile: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Saves profile edits, sending each field to the model that stores it on the
  /// connected server.
  ///
  /// Users may write their own `res.users` record only when every key is
  /// self-writeable, so the remaining fields go to `res.partner`. The phone and
  /// mobile numbers go to the field found in this server's schema.
  ///
  /// Throws when the server rejects a write. The `res.users` write may already
  /// be saved by then, so the profile is reloaded in any case.
  Future<void> saveProfileEdits(Map<String, dynamic> changes) async {
    if (changes.isEmpty) return;

    final compat = await OdooCompat.current();
    final selfWritable = compat.userSelfWritableFields;

    final userUpdates = <String, dynamic>{};
    final partnerUpdates = <String, dynamic>{};

    final remaining = Map<String, dynamic>.from(changes);
    if (remaining.containsKey('mobile')) {
      final value = remaining.remove('mobile');
      await _getPartnerMobileFieldName();
      final resolvedField = _partnerMobileFieldNameCache;
      if (_mobileFieldModel == 'res.users' && resolvedField != null) {
        userUpdates[resolvedField] = value;
      } else {
        // [_preparePartnerUpdatesForServer] renames or drops it.
        partnerUpdates['mobile'] = value;
      }
    }

    if (remaining.containsKey('phone')) {
      final value = remaining.remove('phone');
      final resolvedPhone = await _getPhoneFieldName();
      if (_phoneFieldModel == 'res.users' && resolvedPhone != null) {
        userUpdates[resolvedPhone] = value;
      } else if (resolvedPhone != null) {
        partnerUpdates[resolvedPhone] = value;
      }
    }

    remaining.forEach((field, value) {
      if (selfWritable.contains(field)) {
        userUpdates[field] = value;
      } else {
        partnerUpdates[field] = value;
      }
    });

    try {
      if (userUpdates.isNotEmpty) {
        await _writeUserFields(userUpdates);
      }
      if (partnerUpdates.isNotEmpty) {
        await _writePartnerFields(partnerUpdates);
      }
    } finally {
      await fetchUserProfile();
    }
  }

  Future<void> _writeUserFields(Map<String, dynamic> updates) async {
    final session = await OdooSessionManager.getCurrentSession();
    if (session == null) {
      throw Exception('No active session');
    }
    await OdooSessionManager.callKwWithCompany({
      'model': 'res.users',
      'method': 'write',
      'args': [
        [session.userId],
        updates,
      ],
      'kwargs': {},
    });
  }

  /// Writes [updates] to the user's own partner record.
  Future<void> _writePartnerFields(Map<String, dynamic> updates) async {
    final partnerId = _userData?['partner_id'];
    if (partnerId == null || partnerId is! List || partnerId.isEmpty) {
      throw Exception('Partner ID not found');
    }
    final toSend = await _preparePartnerUpdatesForServer(
      _normalizePartnerUpdates(updates),
    );
    if (toSend.isEmpty) return;
    await OdooSessionManager.callKwWithCompany({
      'model': 'res.partner',
      'method': 'write',
      'args': [
        [partnerId[0]],
        toSend,
      ],
      'kwargs': {},
    });
  }

  /// Saves a photo for the user and reloads the profile.
  Future<void> updateProfileImage(String base64Image) async {
    await _writeUserFields({'image_1920': base64Image});
    await fetchUserProfile();
  }

  /// Saves the address in one write and reloads the profile.
  ///
  /// Fields this server does not define are left out, because Odoo rejects the
  /// whole write for one unknown field.
  Future<void> updateAddressFields(Map<String, dynamic> addressData) async {
    final partnerId = _userData?['partner_id'];
    if (partnerId == null || partnerId is! List || partnerId.isEmpty) {
      throw Exception('Partner ID not found');
    }

    final toSend = <String, dynamic>{};
    addressData.forEach((field, value) {
      if (isProfileFieldAvailable(field)) toSend[field] = value;
    });
    if (toSend.isEmpty) return;

    await OdooSessionManager.callKwWithCompany({
      'model': 'res.partner',
      'method': 'write',
      'args': [
        [partnerId[0]],
        toSend,
      ],
      'kwargs': {},
    });

    await fetchUserProfile();
  }

  /// Returns the `id` and `name` of the user's parent company, or null when
  /// there is none or it cannot be read.
  Future<Map<String, dynamic>?> loadRelatedCompany() async {
    try {
      final partnerId = _userData?['partner_id'];
      if (partnerId == null || partnerId is! List || partnerId.isEmpty) {
        return null;
      }

      final res = await OdooSessionManager.callKwWithCompany({
        'model': 'res.partner',
        'method': 'read',
        'args': [
          [partnerId[0]],
        ],
        'kwargs': {
          'fields': ['parent_id'],
        },
      });

      if (res is List && res.isNotEmpty) {
        final row = res.first as Map<String, dynamic>;
        if (row['parent_id'] is List &&
            (row['parent_id'] as List).length >= 2 &&
            row['parent_id'][0] != null) {
          return {
            'id': row['parent_id'][0],
            'name': row['parent_id'][1]?.toString(),
          };
        }
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  /// Sets the parent company of the user's partner, or removes it when
  /// [companyId] is null.
  Future<void> updateRelatedCompany(int? companyId) async {
    final partnerId = _userData?['partner_id'];
    if (partnerId == null || partnerId is! List || partnerId.isEmpty) {
      throw Exception('Partner ID not found');
    }

    try {
      await OdooSessionManager.callKwWithCompany({
        'model': 'res.partner',
        'method': 'write',
        'args': [
          [partnerId[0]],
          {'parent_id': companyId ?? false},
        ],
        'kwargs': {},
      });

      await fetchUserProfile();
    } catch (e) {
      _error = 'Failed to update related company: $e';
      rethrow;
    }
  }

  /// Loads [countries]. A failure keeps the list as it is.
  Future<void> loadCountries() async {
    _isLoadingCountries = true;
    notifyListeners();

    try {
      _countries = await fetchCountries();
    } catch (_) {
      // The list stays as it is.
    } finally {
      _isLoadingCountries = false;
      notifyListeners();
    }
  }

  /// Reads all countries from Odoo without storing them; see [loadCountries].
  Future<List<Map<String, dynamic>>> fetchCountries() async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'res.country',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'fields': ['id', 'name', 'code'],
        'order': 'name ASC',
      },
    });
    return result is List ? result.cast<Map<String, dynamic>>() : [];
  }

  /// Loads [states] for a country. The list is empty until they arrive, and
  /// when they cannot be read.
  ///
  /// The answer for a country picked earlier is dropped.
  Future<void> loadStates(int countryId) async {
    _statesCountryId = countryId;
    _states = [];
    _isLoadingStates = true;
    notifyListeners();

    try {
      final loaded = await fetchStates(countryId);
      if (_statesCountryId == countryId) _states = loaded;
    } catch (_) {
      // Forgotten, so opening the address again tries once more.
      if (_statesCountryId == countryId) _statesCountryId = null;
    } finally {
      if (_statesCountryId == countryId || _statesCountryId == null) {
        _isLoadingStates = false;
        notifyListeners();
      }
    }
  }

  /// Reads a country's states from Odoo without storing them; see [loadStates].
  Future<List<Map<String, dynamic>>> fetchStates(int countryId) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'res.country.state',
      'method': 'search_read',
      'args': [
        [
          ['country_id', '=', countryId],
        ],
      ],
      'kwargs': {
        'fields': ['id', 'name', 'code'],
        'order': 'name ASC',
      },
    });
    return result is List ? result.cast<Map<String, dynamic>>() : [];
  }

  /// Joins the address parts of [data] that are set, or returns
  /// `No address set`.
  String formatAddress(Map<String, dynamic> data) {
    final parts = [
      if (data['street'] != null &&
          data['street'].toString().isNotEmpty &&
          data['street'].toString().toLowerCase() != 'false')
        data['street'],
      if (data['street2'] != null &&
          data['street2'].toString().isNotEmpty &&
          data['street2'].toString().toLowerCase() != 'false')
        data['street2'],
      if (data['city'] != null &&
          data['city'].toString().isNotEmpty &&
          data['city'].toString().toLowerCase() != 'false')
        data['city'],
      if (data['state_id'] is List &&
          data['state_id'].length > 1 &&
          data['state_id'][1] != null &&
          data['state_id'][1].toString().isNotEmpty &&
          data['state_id'][1].toString().toLowerCase() != 'false')
        data['state_id'][1],
      if (data['zip'] != null &&
          data['zip'].toString().isNotEmpty &&
          data['zip'].toString().toLowerCase() != 'false')
        data['zip'],
      if (data['country_id'] is List &&
          data['country_id'].length > 1 &&
          data['country_id'][1] != null &&
          data['country_id'][1].toString().isNotEmpty &&
          data['country_id'][1].toString().toLowerCase() != 'false')
        data['country_id'][1],
    ];
    return parts.isNotEmpty ? parts.join(', ') : 'No address set';
  }

  @override
  void dispose() {
    _disposed = true;
    _connectivitySub?.cancel();
    super.dispose();
  }

  /// Drops the profile and everything learned about the server, for use when
  /// the signed-in account changes.
  void resetState() {
    _isLoading = true;
    _userData = null;
    _userAvatar = null;
    _error = null;
    _hasInternet = true;
    _countries = [];
    _states = [];
    _statesCountryId = null;
    _partnerDetailsKnown = false;
    _isLoadingCountries = false;
    _isLoadingStates = false;

    _profileUserFieldsCache = null;
    _profileFieldsAccountKey = null;
    _discoveredUserFields = {};
    _discoveredPartnerFields = {};
    _userFieldsDiscovered = false;
    _partnerFieldsDiscovered = false;
    _partnerMobileFieldNameCache = null;
    _mobileFieldModel = null;
    _mobileFieldAccountKey = null;
    _mobileFieldResolved = false;
    _versionSaysMobileExists = null;
    _phoneFieldName = null;
    _phoneFieldModel = null;
    _phoneFieldAccountKey = null;
    _phoneFieldResolved = false;
    OdooVersion.reset();

    notifyListeners();
  }
}
