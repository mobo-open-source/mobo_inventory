import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../../../core/utils/base64_utils.dart';

/// One Odoo `call_kw` round trip.
///
/// It is [OdooSessionManager.callKwWithCompany] in the app and a fake in tests.
typedef OdooCallKw = Future<dynamic> Function(Map<String, dynamic> payload);

/// State of the product form, for editing a `product.product` ([load]) or
/// creating a `product.template` ([initCreate]).
///
/// Every read and write is checked against the server's `fields_get` first.
/// Some fields come from apps a database may not have, such as `taxes_id`
/// (Invoicing) and `sale_delay` (Sales), and naming a missing field makes Odoo
/// reject the whole call.
class InventoryProductEditViewModel extends ChangeNotifier {
  InventoryProductEditViewModel({OdooCallKw? callKw})
    : _callKw = callKw ?? OdooSessionManager.callKwWithCompany;

  final OdooCallKw _callKw;

  String name = '';
  String sku = '';
  String barcode = '';
  String description = '';
  double? listPrice;
  double? standardPrice;
  double? weight;
  double? volume;
  double? leadTime;
  int? categId;
  int? uomId;
  int? currencyId;
  List<int> taxes = [];
  bool isActive = true;
  bool saleOk = true;
  bool purchaseOk = true;
  String? imageBase64;

  /// Whether a new product tracks its stock. Only sent on create.
  ///
  /// This is `is_storable` on Odoo 18+, and the "Storable Product" type before.
  bool trackInventory = true;

  /// The `product.product` being edited; null in create mode.
  int? productId;
  int? templateId;

  /// The `product.template` id [save] created, in create mode.
  int? createdTemplateId;

  /// Dropdown options: each map has a `value` (the id) and a `label`.
  List<Map<String, String>> categoryOptions = [];
  List<Map<String, String>> taxOptions = [];
  List<Map<String, String>> uomOptions = [];
  List<Map<String, String>> currencyOptions = [];

  bool loading = true;
  bool saving = false;

  /// What went wrong, worded for the user.
  String? error;

  /// Whether there is a product to show in the form.
  ///
  /// True once [load] has read one or [initCreate] has set up a blank one.
  /// Until then the screen shows [error] with a retry, so a failed load never
  /// looks like an empty "create" form.
  bool recordLoaded = false;

  bool get isCreateMode => productId == null;

  /// The `fields_get` answer for the model the form uses, by field name.
  ///
  /// Null until fetched, or when fetching it failed.
  Map<String, dynamic>? _fieldsInfo;

  bool get hasTaxesField => _hasField('taxes_id');

  /// Whether the server lets the product's currency be set. In standard Odoo it
  /// follows the company.
  bool get canEditCurrency => _isWritable('currency_id');

  /// Whether the server can mark a new product as tracking its stock.
  bool get canTrackInventory =>
      _hasField('is_storable') || _typeSelection.contains('product');

  /// The values the server allows for the product's `type`.
  List<String> get _typeSelection {
    final type = _fieldsInfo?['type'];
    final selection = type is Map ? type['selection'] : null;
    return [
      if (selection is List)
        for (final option in selection)
          if (option is List && option.isNotEmpty) option.first.toString(),
    ];
  }

  /// The category's name, for when the capped dropdown options don't include
  /// it.
  String? _categLabel;

  /// The same as [_categLabel], for the unit of measure.
  String? _uomLabel;

  /// The same as [_categLabel], for the currency.
  String? _currencyLabel;

  Uint8List? _imageBytes;

  /// The base64 text [_imageBytes] was decoded from.
  String? _imageBytesSource;

  /// [imageBase64] decoded; null when empty or invalid.
  ///
  /// Decoded once per image. Decoding on every rebuild would hand the image
  /// widget a new provider on each keystroke.
  Uint8List? get imageBytes {
    final b64 = imageBase64;
    if (b64 == null || b64.isEmpty) return null;
    if (_imageBytesSource != b64) {
      _imageBytesSource = b64;
      try {
        _imageBytes = base64Decode(b64.replaceAll(RegExp(r'\s+'), ''));
      } catch (_) {
        _imageBytes = null;
      }
    }
    return _imageBytes;
  }

  /// The values last loaded or saved; [save] sends only what differs.
  String _origName = '';
  String _origSku = '';
  String _origBarcode = '';
  String _origDescription = '';
  double? _origListPrice;
  double? _origStandardPrice;
  double? _origWeight;
  double? _origVolume;
  double? _origLeadTime;
  int? _origCategId;
  int? _origUomId;
  int? _origCurrencyId;
  List<int> _origTaxes = const [];
  bool _origIsActive = true;
  bool _origSaleOk = true;
  bool _origPurchaseOk = true;
  String? _origImageBase64;
  bool _origTrackInventory = true;

  bool get hasUnsavedChanges {
    if (name != _origName) return true;
    if (sku != _origSku) return true;
    if (barcode != _origBarcode) return true;
    if (description != _origDescription) return true;
    if (!_doubleEquals(listPrice, _origListPrice)) return true;
    if (!_doubleEquals(standardPrice, _origStandardPrice)) return true;
    if (!_doubleEquals(weight, _origWeight)) return true;
    if (!_doubleEquals(volume, _origVolume)) return true;
    if (!_doubleEquals(leadTime, _origLeadTime)) return true;
    if (categId != _origCategId) return true;
    if (uomId != _origUomId) return true;
    if (canEditCurrency && currencyId != _origCurrencyId) return true;
    if (!_sameIds(taxes, _origTaxes)) return true;
    if (isActive != _origIsActive) return true;
    if (saleOk != _origSaleOk) return true;
    if (purchaseOk != _origPurchaseOk) return true;
    if (imageBase64 != _origImageBase64) return true;
    if (trackInventory != _origTrackInventory) return true;
    return false;
  }

  bool get requiredFieldsFilled =>
      name.trim().isNotEmpty && categId != null && uomId != null;

  /// Whether Save is enabled.
  ///
  /// A new product only needs its required fields; an existing one also needs a
  /// change.
  bool get canSave =>
      !saving &&
      recordLoaded &&
      requiredFieldsFilled &&
      (isCreateMode || hasUnsavedChanges);

  /// Fields read for the form. Those the server lacks are left out of the read.
  static const List<String> readFields = [
    'name',
    'default_code',
    'barcode',
    'description_sale',
    'list_price',
    'standard_price',
    'weight',
    'volume',
    'sale_delay',
    'categ_id',
    'uom_id',
    'currency_id',
    'taxes_id',
    'product_tmpl_id',
    'active',
    'sale_ok',
    'purchase_ok',
    'image_1920',
  ];

  /// Fields every database with the `product` app has, used when `fields_get`
  /// fails.
  static const Set<String> _coreProductFields = {
    'name',
    'default_code',
    'barcode',
    'description_sale',
    'list_price',
    'standard_price',
    'weight',
    'volume',
    'categ_id',
    'uom_id',
    'currency_id',
    'product_tmpl_id',
    'active',
    'sale_ok',
    'purchase_ok',
    'image_1920',
    'type',
  };

  /// Whether the server has [field].
  bool _hasField(String field) {
    final info = _fieldsInfo;
    if (info == null) return _coreProductFields.contains(field);
    return info.containsKey(field);
  }

  /// Whether [field] can be sent in a create or write.
  ///
  /// Computed fields without an inverse, such as `currency_id`, are read-only.
  bool _isWritable(String field) {
    final info = _fieldsInfo;
    if (info == null) {
      return _coreProductFields.contains(field) && field != 'currency_id';
    }
    final meta = info[field];
    if (meta == null) return false;
    return !(meta is Map && meta['readonly'] == true);
  }

  /// [vals] without the fields the server would refuse.
  Map<String, dynamic> _writable(Map<String, dynamic> vals) => {
    for (final entry in vals.entries)
      if (_isWritable(entry.key)) entry.key: entry.value,
  };

  /// Fetches the field definitions of [model] into [_fieldsInfo].
  Future<void> _fetchFieldsInfo(String model) async {
    try {
      final res = await _callKw({
        'model': model,
        'method': 'fields_get',
        'args': [],
        'kwargs': {
          'attributes': ['type', 'readonly', 'required', 'selection'],
        },
      });
      _fieldsInfo = res is Map ? Map<String, dynamic>.from(res) : null;
    } catch (_) {
      _fieldsInfo = null;
    }
  }

  /// Loads `product.product` [productId] into the form.
  Future<void> load(int productId) async {
    this.productId = productId;
    loading = true;
    error = null;
    recordLoaded = false;
    notifyListeners();

    await _fetchFieldsInfo('product.product');

    final fields = readFields.where(_hasField).toList();

    Future<void> readProduct() async {
      try {
        final res = await _callKw({
          'model': 'product.product',
          'method': 'read',
          'args': [
            [productId],
          ],
          'kwargs': {'fields': fields},
        });

        if (res is List && res.isNotEmpty) {
          _parseProductData(Map<String, dynamic>.from(res.first as Map));
          recordLoaded = true;
        } else {
          error =
              'This product no longer exists or you do not have access to it.';
        }
      } catch (e) {
        error = _getUserFriendlyErrorMessage(e, action: 'load');
      }
    }

    await Future.wait([readProduct(), _loadDropdownOptions()]);
    await _ensureSelectedOptions();

    loading = false;
    notifyListeners();
  }

  /// Sets the form up for a new product, prefilled with the server's defaults.
  Future<void> initCreate() async {
    productId = null;
    templateId = null;
    loading = true;
    error = null;
    recordLoaded = false;
    notifyListeners();

    await _fetchFieldsInfo('product.template');

    Future<void> applyDefaults() async {
      final wanted = [
        'categ_id',
        'uom_id',
        'currency_id',
        'taxes_id',
        'sale_ok',
        'purchase_ok',
        'list_price',
        'active',
      ].where(_hasField).toList();
      try {
        final res = await _callKw({
          'model': 'product.template',
          'method': 'default_get',
          'args': [wanted],
          'kwargs': {},
        });
        if (res is Map) _parseDefaults(Map<String, dynamic>.from(res));
      } catch (_) {
        // No defaults: the user fills the required fields in.
      }
    }

    await Future.wait([applyDefaults(), _loadDropdownOptions()]);
    await _ensureSelectedOptions();

    _snapshotOriginals();
    recordLoaded = true;
    loading = false;
    notifyListeners();
  }

  /// The text of [v]; Odoo sends `false` for an empty text field.
  static String _text(dynamic v) =>
      (v == null || v == false) ? '' : v.toString();

  /// Fills the form from a `read` row and remembers it as the original.
  void _parseProductData(Map<String, dynamic> m) {
    name = _text(m['name']).trim();
    sku = _text(m['default_code']).trim();
    barcode = _text(m['barcode']);
    description = _text(m['description_sale']);
    listPrice = _toDouble(m['list_price']);
    standardPrice = _toDouble(m['standard_price']);
    weight = _toDouble(m['weight']);
    volume = _toDouble(m['volume']);
    leadTime = _toDouble(m['sale_delay']);

    categId = _m2oId(m['categ_id']);
    uomId = _m2oId(m['uom_id']);
    currencyId = _m2oId(m['currency_id']);
    _categLabel = _m2oLabel(m['categ_id']);
    _uomLabel = _m2oLabel(m['uom_id']);
    _currencyLabel = _m2oLabel(m['currency_id']);
    taxes = _many2manyIds(m['taxes_id']);
    templateId = _m2oId(m['product_tmpl_id']);

    isActive = (m['active'] as bool?) ?? true;
    saleOk = (m['sale_ok'] as bool?) ?? true;
    purchaseOk = (m['purchase_ok'] as bool?) ?? true;

    final img = odooBinaryToBase64(m['image_1920']);
    imageBase64 = img.isNotEmpty ? img : null;

    _snapshotOriginals();
  }

  /// Fills the form from a `default_get` answer.
  void _parseDefaults(Map<String, dynamic> d) {
    if (d.containsKey('categ_id')) categId = _m2oId(d['categ_id']);
    if (d.containsKey('uom_id')) uomId = _m2oId(d['uom_id']);
    if (d.containsKey('currency_id')) currencyId = _m2oId(d['currency_id']);
    if (d.containsKey('taxes_id')) taxes = _commandIds(d['taxes_id']);
    if (d['sale_ok'] is bool) saleOk = d['sale_ok'] as bool;
    if (d['purchase_ok'] is bool) purchaseOk = d['purchase_ok'] as bool;
    if (d['active'] is bool) isActive = d['active'] as bool;
    listPrice = _toDouble(d['list_price']) ?? listPrice;
  }

  /// Makes the current values the ones later changes are compared with.
  void _snapshotOriginals() {
    _origName = name;
    _origSku = sku;
    _origBarcode = barcode;
    _origDescription = description;
    _origListPrice = listPrice;
    _origStandardPrice = standardPrice;
    _origWeight = weight;
    _origVolume = volume;
    _origLeadTime = leadTime;
    _origCategId = categId;
    _origUomId = uomId;
    _origCurrencyId = currencyId;
    _origTaxes = List<int>.from(taxes);
    _origIsActive = isActive;
    _origSaleOk = saleOk;
    _origPurchaseOk = purchaseOk;
    _origImageBase64 = imageBase64;
    _origTrackInventory = trackInventory;
  }

  /// Fetches the options of every dropdown.
  Future<void> _loadDropdownOptions() async {
    await Future.wait([
      _fetchCategories(),
      _fetchUOMs(),
      _fetchCurrencies(),
      if (hasTaxesField) _fetchTaxes(),
    ]);
  }

  /// Adds the record's own category, unit, currency and taxes to the options.
  ///
  /// The option lists are capped, and a value missing from them would show as a
  /// bare id.
  Future<void> _ensureSelectedOptions() async {
    void ensure(List<Map<String, String>> options, int? id, String? label) {
      if (id == null) return;
      final value = id.toString();
      if (options.any((o) => o['value'] == value)) return;
      options.insert(0, {'value': value, 'label': label ?? value});
    }

    ensure(categoryOptions, categId, _categLabel);
    ensure(uomOptions, uomId, _uomLabel);
    ensure(currencyOptions, currencyId, _currencyLabel);

    final missingTaxes = [
      for (final id in taxes)
        if (!taxOptions.any((o) => o['value'] == id.toString())) id,
    ];
    if (missingTaxes.isEmpty || !hasTaxesField) return;
    try {
      final res = await _callKw({
        'model': 'account.tax',
        'method': 'read',
        'args': [missingTaxes],
        'kwargs': {
          'fields': ['id', 'name', 'amount'],
        },
      });
      if (res is List) {
        taxOptions = [...taxOptions, ...res.map(_taxOption)];
      }
    } catch (_) {
      // Shown by id; still kept on save.
    }
  }

  /// A dropdown option from an `account.tax` row.
  static Map<String, String> _taxOption(dynamic r) => {
    'value': r['id'].toString(),
    'label': '${r['name']} (${r['amount'] ?? 0}%)',
  };

  Future<void> _fetchCategories() async {
    try {
      final res = await _callKw({
        'model': 'product.category',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          // The full path tells sub-categories with the same name apart.
          'fields': ['id', 'name', 'complete_name'],
          'order': 'name ASC',
          'limit': 200,
        },
      });

      if (res is List) {
        categoryOptions =
            res.map((r) {
              final complete = r['complete_name'];
              return {
                'value': r['id'].toString(),
                'label': (complete is String && complete.isNotEmpty)
                    ? complete
                    : r['name'].toString(),
              };
            }).toList()..sort(
              (a, b) => a['label']!.toLowerCase().compareTo(
                b['label']!.toLowerCase(),
              ),
            );
      }
    } catch (_) {
      categoryOptions = [];
    }
  }

  Future<void> _fetchUOMs() async {
    try {
      final res = await _callKw({
        'model': 'uom.uom',
        'method': 'search_read',
        'args': [
          [
            ['active', '=', true],
          ],
        ],
        'kwargs': {
          'fields': ['id', 'name'],
          'order': 'name ASC',
          'limit': 200,
        },
      });

      if (res is List) {
        uomOptions = res
            .map(
              (r) => {
                'value': r['id'].toString(),
                'label': r['name'].toString(),
              },
            )
            .toList();
      }
    } catch (_) {
      uomOptions = [];
    }
  }

  Future<void> _fetchCurrencies() async {
    try {
      final res = await _callKw({
        'model': 'res.currency',
        'method': 'search_read',
        'args': [
          [
            ['active', '=', true],
          ],
        ],
        'kwargs': {
          'fields': ['id', 'name', 'symbol'],
          'order': 'name ASC',
          'limit': 50,
        },
      });

      if (res is List) {
        currencyOptions = res
            .map(
              (r) => {
                'value': r['id'].toString(),
                'label': '${r['name']} (${r['symbol']})',
                if (r['symbol'] is String) 'symbol': r['symbol'] as String,
              },
            )
            .toList();
      }
    } catch (_) {
      currencyOptions = [];
    }
  }

  Future<void> _fetchTaxes() async {
    try {
      final res = await _callKw({
        'model': 'account.tax',
        'method': 'search_read',
        'args': [
          [
            ['type_tax_use', '=', 'sale'],
            ['active', '=', true],
          ],
        ],
        'kwargs': {
          'fields': ['id', 'name', 'amount'],
          'order': 'name ASC',
          'limit': 100,
        },
      });

      if (res is List) {
        taxOptions = res.map(_taxOption).toList();
      }
    } catch (_) {
      taxOptions = [];
    }
  }

  void setImage(String? b64) {
    imageBase64 = b64;
    notifyListeners();
  }

  void setName(String v) {
    name = v;
    notifyListeners();
  }

  void setSku(String v) {
    sku = v;
    notifyListeners();
  }

  void setBarcode(String v) {
    barcode = v;
    notifyListeners();
  }

  void setDescription(String v) {
    description = v;
    notifyListeners();
  }

  void setListPrice(double? v) {
    listPrice = v;
    notifyListeners();
  }

  void setStandardPrice(double? v) {
    standardPrice = v;
    notifyListeners();
  }

  void setWeight(double? v) {
    weight = v;
    notifyListeners();
  }

  void setVolume(double? v) {
    volume = v;
    notifyListeners();
  }

  void setLeadTime(double? v) {
    leadTime = v;
    notifyListeners();
  }

  void setCategory(int? id) {
    categId = id;
    notifyListeners();
  }

  void setUom(int? id) {
    uomId = id;
    notifyListeners();
  }

  /// The symbol of the product's currency, such as "€".
  ///
  /// Null until the currencies have loaded, or when the currency has none.
  String? get currencySymbol {
    final value = currencyId?.toString();
    if (value == null) return null;
    for (final opt in currencyOptions) {
      if (opt['value'] == value) return opt['symbol'];
    }
    return null;
  }

  void setCurrency(int? id) {
    currencyId = id;
    notifyListeners();
  }

  void setTaxes(List<int> ids) {
    taxes = ids;
    notifyListeners();
  }

  void setSaleOk(bool v) {
    saleOk = v;
    notifyListeners();
  }

  void setPurchaseOk(bool v) {
    purchaseOk = v;
    notifyListeners();
  }

  void setIsActive(bool v) {
    isActive = v;
    notifyListeners();
  }

  void setTrackInventory(bool v) {
    trackInventory = v;
    notifyListeners();
  }

  /// Creates the product, or writes the changed fields back to the loaded one.
  ///
  /// Returns false and sets [error] on failure.
  Future<bool> save() async {
    saving = true;
    error = null;
    notifyListeners();

    try {
      if (isCreateMode) {
        await _create();
      } else {
        await _write();
      }
      _snapshotOriginals();
      saving = false;
      notifyListeners();
      return true;
    } catch (e) {
      error = _getUserFriendlyErrorMessage(
        e,
        action: isCreateMode ? 'create' : 'save',
      );
      saving = false;
      notifyListeners();
      return false;
    }
  }

  /// Trimmed text, or `false`, which clears a field in Odoo.
  static dynamic _textOrFalse(String v) => v.trim().isEmpty ? false : v.trim();

  /// Writes only what changed, in one call, then archives or unarchives.
  ///
  /// Everything goes to the `product.product`, which passes the fields of its
  /// template on. Two writes could leave the product half saved. Unchanged
  /// values must not be sent: that could round a price or trip Odoo's checks on
  /// fields such as the unit of measure.
  Future<void> _write() async {
    final vals = <String, dynamic>{};

    if (sku.trim() != _origSku) vals['default_code'] = _textOrFalse(sku);
    if (barcode.trim() != _origBarcode.trim()) {
      vals['barcode'] = _textOrFalse(barcode);
    }
    if (!_doubleEquals(standardPrice, _origStandardPrice)) {
      vals['standard_price'] = standardPrice ?? 0.0;
    }
    if (!_doubleEquals(weight, _origWeight)) {
      vals['weight'] = weight ?? 0.0;
    }
    if (!_doubleEquals(volume, _origVolume)) {
      vals['volume'] = volume ?? 0.0;
    }
    if (imageBase64 != _origImageBase64) {
      vals['image_1920'] = (imageBase64 != null && imageBase64!.isNotEmpty)
          ? imageBase64
          : false;
    }

    if (name.trim() != _origName.trim() && name.trim().isNotEmpty) {
      vals['name'] = name.trim();
    }
    if (description != _origDescription) {
      vals['description_sale'] = description.isNotEmpty ? description : false;
    }
    if (!_doubleEquals(listPrice, _origListPrice)) {
      vals['list_price'] = listPrice ?? 0.0;
    }
    if (!_doubleEquals(leadTime, _origLeadTime)) {
      vals['sale_delay'] = (leadTime ?? 0).round();
    }
    if (categId != _origCategId) vals['categ_id'] = categId ?? false;
    if (uomId != _origUomId && uomId != null) vals['uom_id'] = uomId;
    if (!_sameIds(taxes, _origTaxes)) {
      vals['taxes_id'] = [
        [6, 0, taxes],
      ];
    }
    if (saleOk != _origSaleOk) vals['sale_ok'] = saleOk;
    if (purchaseOk != _origPurchaseOk) {
      vals['purchase_ok'] = purchaseOk;
    }

    if (canEditCurrency && currencyId != _origCurrencyId) {
      vals['currency_id'] = currencyId ?? false;
    }

    final toWrite = _writable(vals);
    if (toWrite.isNotEmpty) {
      await _callKw({
        'model': 'product.product',
        'method': 'write',
        'args': [
          [productId],
          toWrite,
        ],
        'kwargs': {},
      });
    }

    if (isActive == _origIsActive) return;
    // The rest is saved by now. If Odoo refuses the archiving, only that is
    // left to try again.
    final wasActive = _origIsActive;
    _snapshotOriginals();
    _origIsActive = wasActive;
    // Archives the template only when no other variant is active, which writing
    // `active` on it would not.
    await _callKw({
      'model': 'product.product',
      'method': isActive ? 'action_unarchive' : 'action_archive',
      'args': [
        [productId],
      ],
      'kwargs': {},
    });
  }

  /// Creates the template and keeps its id in [createdTemplateId].
  Future<void> _create() async {
    final vals = <String, dynamic>{
      'name': name.trim(),
      if (categId != null) 'categ_id': categId,
      if (uomId != null) 'uom_id': uomId,
      if (sku.trim().isNotEmpty) 'default_code': sku.trim(),
      if (barcode.trim().isNotEmpty) 'barcode': barcode.trim(),
      if (listPrice != null) 'list_price': listPrice,
      if (standardPrice != null) 'standard_price': standardPrice,
      if (weight != null) 'weight': weight,
      if (volume != null) 'volume': volume,
      if (description.trim().isNotEmpty) 'description_sale': description,
      if (hasTaxesField)
        'taxes_id': [
          [6, 0, taxes],
        ],
      'sale_ok': saleOk,
      'purchase_ok': purchaseOk,
      'active': isActive,
      if (imageBase64 != null && imageBase64!.isNotEmpty)
        'image_1920': imageBase64,
    };

    if (_hasField('is_storable')) {
      // On Odoo 18+ a stock-tracked product is "Goods" flagged storable.
      vals['is_storable'] = trackInventory;
    } else if (_typeSelection.contains('product')) {
      vals['type'] = trackInventory ? 'product' : 'consu';
    }

    final res = await _callKw({
      'model': 'product.template',
      'method': 'create',
      'args': [_writable(vals)],
      'kwargs': {},
    });

    if (res is int) {
      createdTemplateId = res;
    } else if (res is List && res.isNotEmpty && res.first is int) {
      createdTemplateId = res.first as int;
    }
  }

  /// Turns a server or network [error] into a message for the user.
  String _getUserFriendlyErrorMessage(Object error, {String action = 'save'}) {
    if (OdooErrorMapper.textOf(error).contains('AccessError')) {
      switch (action) {
        case 'create':
          return 'You don\'t have permission to create products.';
        case 'load':
          return 'You don\'t have permission to view this product.';
        default:
          return 'You don\'t have permission to edit this product.';
      }
    }
    return OdooErrorMapper.toUserMessage(error);
  }

  /// The number in [v]; null when empty (`false`) or not a number.
  double? _toDouble(dynamic v) {
    if (v == null || v == false) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  bool _doubleEquals(double? a, double? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return a == b;
    return (a - b).abs() < 1e-9;
  }

  /// Compares many2many ids as sets, since the order the server returns them in
  /// is not a change.
  bool _sameIds(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    return a.toSet().containsAll(b);
  }

  /// The id of a many2one, sent as `[id, name]`, a map or a bare id.
  int? _m2oId(dynamic v) {
    if (v == null || v == false) return null;
    if (v is List && v.isNotEmpty) return v.first as int;
    if (v is int) return v;
    if (v is Map && v['id'] is int) return v['id'] as int;
    return null;
  }

  /// The name of a many2one, or null when it was sent without one.
  String? _m2oLabel(dynamic v) {
    if (v is List && v.length > 1) return v[1]?.toString();
    if (v is Map) return (v['display_name'] ?? v['name'])?.toString();
    return null;
  }

  List<int> _many2manyIds(dynamic v) {
    if (v is List) {
      return v.whereType<int>().toList();
    }
    return [];
  }

  /// The ids in a `default_get` x2many value.
  ///
  /// It may hold plain ids, or `(6, 0, ids)` and `(4, id)` commands.
  List<int> _commandIds(dynamic v) {
    if (v is! List) return [];
    final ids = <int>[];
    for (final item in v) {
      if (item is int) {
        ids.add(item);
      } else if (item is List && item.isNotEmpty) {
        if (item.first == 6 && item.length > 2 && item[2] is List) {
          ids.addAll((item[2] as List).whereType<int>());
        } else if (item.first == 4 && item.length > 1 && item[1] is int) {
          ids.add(item[1] as int);
        }
      }
    }
    return ids;
  }
}
