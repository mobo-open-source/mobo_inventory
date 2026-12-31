import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobo_inv_app/core/routing/app_routes.dart';
import 'package:mobo_inv_app/shared/widgets/snackbars/custom_snackbar.dart';
import 'package:provider/provider.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:shimmer/shimmer.dart';
import '../../../core/const/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/decimal_input.dart';
import '../../../shared/widgets/dialogs/confirm_discard_dialog.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/forms/mobo_form_card.dart';
import '../../../shared/widgets/forms/mobo_form_field.dart';
import '../../../shared/widgets/forms/mobo_typeahead_dropdown_field.dart';
import '../../../shared/widgets/layout/pinned_action_bar.dart';
import '../../../shared/widgets/mobo/mobo_multi_select_field.dart';
import '../viewmodels/inventory_product_edit_view_model.dart';
import '../utils/inventory_access.dart';
import '../../../core/services/haptics_service.dart';
import '../../../core/services/runtime_permission_service.dart';

/// The product form: edits a `product.product`, or creates a new product when
/// [productId] is null.
///
/// Pops `true` once the product is saved.
class InventoryProductEditScreen extends StatefulWidget {
  /// The `product.product` to edit; null opens the form in create mode.
  final int? productId;

  /// Supplied by tests; the screen otherwise makes (and disposes) its own.
  final InventoryProductEditViewModel? viewModel;

  const InventoryProductEditScreen({super.key, this.productId, this.viewModel});

  bool get isCreateMode => productId == null;

  @override
  State<InventoryProductEditScreen> createState() =>
      _InventoryProductEditScreenState();
}

/// Holds the text fields and the view model behind them.
class _InventoryProductEditScreenState
    extends State<InventoryProductEditScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _skuCtrl = TextEditingController();
  final _barcodeCtrl = TextEditingController();
  final _salePriceCtrl = TextEditingController();
  final _costPriceCtrl = TextEditingController();
  final _weightCtrl = TextEditingController();
  final _volumeCtrl = TextEditingController();
  final _descriptionCtrl = TextEditingController();

  final ImagePicker _picker = ImagePicker();
  bool _controllersInitialized = false;

  late final InventoryProductEditViewModel _vm;

  @override
  void initState() {
    super.initState();
    _vm = widget.viewModel ?? InventoryProductEditViewModel();
    _loadRecord();
  }

  /// Loads the product, or the defaults for a new one, into the form.
  void _loadRecord() {
    _controllersInitialized = false;
    final id = widget.productId;
    if (id == null) {
      _vm.initCreate();
    } else {
      _vm.load(id);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _skuCtrl.dispose();
    _barcodeCtrl.dispose();
    _salePriceCtrl.dispose();
    _costPriceCtrl.dispose();
    _weightCtrl.dispose();
    _volumeCtrl.dispose();
    _descriptionCtrl.dispose();
    _vm.dispose();
    super.dispose();
  }

  /// Fills the text fields once, when the product or the create defaults
  /// arrive.
  ///
  /// Must depend on [InventoryProductEditViewModel.recordLoaded] and not on the
  /// name, so a product with odd data still fills every other field.
  void _initializeControllers(InventoryProductEditViewModel vm) {
    if (!_controllersInitialized && !vm.loading && vm.recordLoaded) {
      _nameCtrl.text = vm.name;
      _skuCtrl.text = vm.sku;
      _barcodeCtrl.text = vm.barcode;
      _descriptionCtrl.text = vm.description;
      _salePriceCtrl.text = _formatNumber(vm.listPrice, minDecimals: 2);
      _costPriceCtrl.text = _formatNumber(vm.standardPrice, minDecimals: 2);
      _weightCtrl.text = _formatNumber(vm.weight);
      _volumeCtrl.text = _formatNumber(vm.volume);
      _controllersInitialized = true;
    }
  }

  /// Validates and saves the form, then closes the screen or shows the error.
  Future<void> _saveProduct(InventoryProductEditViewModel vm) async {
    final invalid = _formKey.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      // The field may be scrolled out of sight.
      Scrollable.ensureVisible(
        invalid.first.context,
        alignment: 0.2,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
      );
      CustomSnackbar.showWarning(
        context,
        'Please fix the errors before saving',
      );
      return;
    }

    if (vm.categId == null || vm.uomId == null) {
      CustomSnackbar.showWarning(context, 'Please fill all required fields');
      return;
    }

    // Numeric fields are already in the view model. Re-parsing the 2-decimal
    // text here would round a price the user never touched.
    vm.name = _nameCtrl.text.trim();
    vm.sku = _skuCtrl.text.trim();
    vm.barcode = _barcodeCtrl.text.trim();
    vm.description = _descriptionCtrl.text.trim();

    final success = await vm.save();

    if (!mounted) return;

    if (success) {
      HapticsService.success();
      context.pop(true);
    } else {
      CustomSnackbar.showError(
        context,
        vm.error ??
            (vm.isCreateMode
                ? 'Failed to create product'
                : 'Failed to save product'),
      );
      HapticsService.error();
    }
  }

  /// The full number: a rounded price would be sent back rounded.
  static String _formatNumber(double? value, {int minDecimals = 0}) =>
      value == null ? '' : formatDecimalInput(value, minDecimals: minDecimals);

  /// Takes a photo or picks one, and puts it in the form.
  Future<void> _pickImage(
    InventoryProductEditViewModel vm,
    ImageSource source,
  ) async {
    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1024,
      );
      if (picked != null) {
        final bytes = await picked.readAsBytes();
        vm.setImage(base64Encode(bytes));
      }
    } catch (e) {
      if (!mounted) return;
      // A refused permission gets its own message, with a shortcut to Settings.
      if (await RuntimePermissionService.handleImagePickerError(context, e)) {
        return;
      }
      if (!mounted) return;
      CustomSnackbar.showError(context, 'Failed to pick image: $e');
    }
  }

  /// Offers to take, choose or remove the product image.
  void _showImageOptions(InventoryProductEditViewModel vm) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? AppTheme.darkSurface : Colors.grey[50],
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[700] : Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt),
                title: const Text('Take Photo'),
                onTap: () {
                  context.pop();
                  _pickImage(vm, ImageSource.camera);
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_library),
                title: const Text('Choose from Gallery'),
                onTap: () {
                  context.pop();
                  _pickImage(vm, ImageSource.gallery);
                },
              ),
              if (vm.imageBase64 != null)
                ListTile(
                  leading: const Icon(Icons.delete, color: StatusColors.red),
                  title: const Text(
                    'Remove Image',
                    style: TextStyle(color: StatusColors.red),
                  ),
                  onTap: () {
                    context.pop();
                    vm.setImage(null);
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  /// Scans a barcode into the Barcode field.
  Future<void> _scanBarcode(InventoryProductEditViewModel vm) async {
    final result = await context.pushNamed<String>(AppRoutes.barcodeScanner);
    if (result != null && result.isNotEmpty) {
      _barcodeCtrl.text = result;
      vm.setBarcode(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pageColor = isDark ? Colors.grey[900] : AppTheme.background;
    final access = InventoryAccess.watch(context);
    // Without the right to save there is no save button.
    final canSubmit = widget.isCreateMode
        ? access.canCreateProducts
        : access.canEditProducts;

    return ChangeNotifierProvider<InventoryProductEditViewModel>.value(
      value: _vm,
      child: Consumer<InventoryProductEditViewModel>(
        builder: (context, vm, _) {
          _initializeControllers(vm);

          return PopScope(
            canPop: !vm.hasUnsavedChanges,
            onPopInvokedWithResult: (didPop, _) async {
              if (didPop) return;

              final discard = await ConfirmDiscardDialog.show(context);
              if (discard == true && context.mounted) {
                context.pop();
              }
            },
            child: Scaffold(
              backgroundColor: pageColor,
              appBar: AppBar(
                leading: IconButton(
                  icon: Icon(
                    HugeIcons.strokeRoundedArrowLeft01,
                    color: isDark ? Colors.white : Colors.black,
                  ),
                  // maybePop, so this button runs the unsaved-changes check
                  // too.
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                title: Text(
                  widget.isCreateMode ? 'Create Product' : 'Edit Product',
                  style: TextStyle(
                    color: isDark ? Colors.white : Colors.black,
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                centerTitle: false,
                backgroundColor: pageColor,
                foregroundColor: primaryColor,
                elevation: 0,
                scrolledUnderElevation: 0,
                actions: [
                  if (!widget.isCreateMode)
                    IconButton(
                      tooltip: 'Reload',
                      icon: Icon(
                        Icons.refresh,
                        color: isDark ? Colors.white : Colors.black,
                      ),
                      onPressed: vm.loading ? null : _loadRecord,
                    ),
                ],
              ),
              body: vm.loading
                  ? _buildShimmerLoading(isDark)
                  : !vm.recordLoaded
                  ? _buildLoadError(vm)
                  : Form(
                      key: _formKey,
                      // Not a ListView: it drops fields scrolled out of it, and
                      // validation would skip them.
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            _buildProductCard(vm, isDark),
                            _buildPricingCard(vm, isDark),
                            _buildLogisticsCard(vm, isDark),
                            _buildAdditionalCard(vm, isDark),
                          ],
                        ),
                      ),
                    ),
              bottomNavigationBar: canSubmit && !vm.loading && vm.recordLoaded
                  ? PinnedActionBar(child: _buildSaveButton(vm, isDark))
                  : null,
            ),
          );
        },
      ),
    );
  }

  Widget _buildProductCard(InventoryProductEditViewModel vm, bool isDark) {
    return MoboFormCard(
      title: 'Product Information',
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: _buildImageSection(vm, isDark),
        ),
        MoboFormField(
          label: 'Product Name',
          isRequired: true,
          controller: _nameCtrl,
          hintText: 'Enter product name',
          validator: (v) =>
              (v?.trim().isEmpty ?? true) ? 'Product name is required' : null,
          onChanged: vm.setName,
          isDark: isDark,
        ),
        MoboFormField(
          controller: _skuCtrl,
          label: 'SKU/Default Code',
          hintText: 'Enter SKU',
          onChanged: vm.setSku,
          isDark: isDark,
        ),
        MoboFormField(
          label: 'Barcode',
          controller: _barcodeCtrl,
          hintText: 'Enter barcode or scan using camera',
          onChanged: vm.setBarcode,
          isDark: isDark,
          suffixWidget: IconButton(
            tooltip: 'Scan barcode',
            icon: const Icon(
              HugeIcons.strokeRoundedCameraAi,
              size: 22,
              color: primaryColor,
            ),
            onPressed: () => _scanBarcode(vm),
          ),
        ),
        MoboTypeaheadDropdownField<String>(
          label: 'Category',
          isRequired: true,
          hintText: 'Select category',
          isDark: isDark,
          compact: true,
          selectedItem: vm.categId?.toString(),
          items: [for (final opt in vm.categoryOptions) opt['value']!],
          displayText: (val) => _optionLabel(vm.categoryOptions, val),
          onChanged: (val) =>
              vm.setCategory(val == null ? null : int.tryParse(val)),
        ),
      ],
    );
  }

  Widget _buildPricingCard(InventoryProductEditViewModel vm, bool isDark) {
    return MoboFormCard(
      title: 'Pricing Information',
      children: [
        MoboFormField(
          controller: _salePriceCtrl,
          label: 'List Price',
          hintText: '0.00',
          prefixText: vm.currencySymbol,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          isDark: isDark,
          validator: _validatePrice,
          onChanged: (v) => vm.setListPrice(parseDecimalInput(v)),
        ),
        MoboFormField(
          controller: _costPriceCtrl,
          label: 'Cost Price',
          hintText: '0.00',
          prefixText: vm.currencySymbol,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          isDark: isDark,
          validator: _validatePrice,
          onChanged: (v) => vm.setStandardPrice(parseDecimalInput(v)),
        ),
        // `taxes_id` is many2many, so every tax must stay selectable. The field
        // exists only with the Invoicing app installed.
        if (vm.hasTaxesField)
          MoboMultiSelectField<String>(
            label: 'Taxes',
            panelTitle: 'Select Taxes',
            hintText: 'Select taxes',
            searchHintText: 'Search taxes...',
            selectedItems: [for (final id in vm.taxes) id.toString()],
            items: [for (final opt in vm.taxOptions) opt['value']!],
            displayText: (val) => _optionLabel(vm.taxOptions, val),
            onChanged: (vals) => vm.setTaxes([
              for (final v in vals)
                if (int.tryParse(v) != null) int.parse(v),
            ]),
          ),
        if (vm.canEditCurrency)
          MoboTypeaheadDropdownField<String>(
            label: 'Currency',
            hintText: 'Select currency',
            isDark: isDark,
            compact: true,
            selectedItem: vm.currencyId?.toString(),
            items: [for (final opt in vm.currencyOptions) opt['value']!],
            displayText: (val) => _optionLabel(vm.currencyOptions, val),
            onChanged: (val) =>
                vm.setCurrency(val == null ? null : int.tryParse(val)),
          ),
      ],
    );
  }

  Widget _buildLogisticsCard(InventoryProductEditViewModel vm, bool isDark) {
    return MoboFormCard(
      title: 'Logistics Information',
      children: [
        MoboTypeaheadDropdownField<String>(
          label: 'Unit of Measure',
          isRequired: true,
          hintText: 'Select unit',
          isDark: isDark,
          compact: true,
          selectedItem: vm.uomId?.toString(),
          items: [for (final opt in vm.uomOptions) opt['value']!],
          displayText: (val) => _optionLabel(vm.uomOptions, val),
          onChanged: (val) => vm.setUom(val == null ? null : int.tryParse(val)),
        ),
        MoboFormField(
          controller: _weightCtrl,
          label: 'Weight',
          hintText: '0.0',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          isDark: isDark,
          validator: _validateNumber,
          onChanged: (v) => vm.setWeight(parseDecimalInput(v)),
        ),
        MoboFormField(
          controller: _volumeCtrl,
          label: 'Volume',
          hintText: '0.0',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          isDark: isDark,
          validator: _validateNumber,
          onChanged: (v) => vm.setVolume(parseDecimalInput(v)),
        ),
      ],
    );
  }

  Widget _buildAdditionalCard(InventoryProductEditViewModel vm, bool isDark) {
    return MoboFormCard(
      title: 'Additional Information',
      children: [
        MoboFormField(
          controller: _descriptionCtrl,
          label: 'Description',
          hintText: 'Enter product description',
          maxLines: 4,
          isDark: isDark,
          onChanged: vm.setDescription,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            spacing: 12,
            children: [
              if (widget.isCreateMode && vm.canTrackInventory)
                _buildCheckboxTile(
                  'Track Inventory',
                  vm.trackInventory,
                  vm.setTrackInventory,
                  isDark,
                ),
              _buildCheckboxTile('Active', vm.isActive, vm.setIsActive, isDark),
              _buildCheckboxTile(
                'Can be Sold',
                vm.saleOk,
                vm.setSaleOk,
                isDark,
              ),
              _buildCheckboxTile(
                'Can be Purchased',
                vm.purchaseOk,
                vm.setPurchaseOk,
                isDark,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The label of the option holding [value], or [value] itself when the
  /// options don't include it.
  String _optionLabel(List<Map<String, String>> options, String value) =>
      options.firstWhere(
        (opt) => opt['value'] == value,
        orElse: () => const {},
      )['label'] ??
      value;

  Widget _buildSaveButton(InventoryProductEditViewModel vm, bool isDark) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: ElevatedButton(
        onPressed: vm.canSave ? () => _saveProduct(vm) : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          // Grey is for nothing to save, not for a save in progress.
          disabledBackgroundColor: vm.saving
              ? primaryColor
              : AppTheme.disabledButtonFillFor(isDark),
          disabledForegroundColor: vm.saving
              ? Colors.white
              : AppTheme.disabledButtonText,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
        ),
        child: Builder(
          builder: (context) {
            final foreground = vm.canSave || vm.saving
                ? Colors.white
                : AppTheme.disabledButtonText;
            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (vm.saving)
                  LoadingAnimationWidget.staggeredDotsWave(
                    color: Colors.white,
                    size: 20,
                  )
                else
                  Icon(
                    widget.isCreateMode
                        ? HugeIcons.strokeRoundedFileAdd
                        : HugeIcons.strokeRoundedFloppyDisk,
                    color: foreground,
                    size: 22,
                  ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    vm.saving
                        ? (widget.isCreateMode ? 'Creating...' : 'Saving...')
                        : (widget.isCreateMode
                              ? 'Create Product'
                              : 'Save Changes'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildImageSection(InventoryProductEditViewModel vm, bool isDark) {
    final bytes = vm.imageBytes;
    const placeholder = Icon(
      HugeIcons.strokeRoundedImage01,
      size: 40,
      color: primaryColor,
    );

    return Center(
      child: GestureDetector(
        onTap: () {
          if (bytes != null) {
            context.pushNamed(
              AppRoutes.fullImage,
              extra: {'imageBytes': bytes, 'title': vm.name},
            );
          } else {
            _showImageOptions(vm);
          }
        },
        child: Stack(
          children: [
            Container(
              key: const ValueKey('productImage'),
              width: 100,
              height: 100,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: isDark ? Colors.grey[800] : Colors.grey[100],
                shape: BoxShape.circle,
              ),
              child: bytes != null
                  ? Image.memory(
                      bytes,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, __, ___) =>
                          const Center(child: placeholder),
                    )
                  : const Center(child: placeholder),
            ),
            Positioned(
              bottom: 0,
              right: 0,
              child: GestureDetector(
                onTap: () => _showImageOptions(vm),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(
                    color: primaryColor,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    HugeIcons.strokeRoundedImageAdd02,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Replaces the form when the product couldn't be read, so a failed load
  /// never looks like an empty form.
  Widget _buildLoadError(InventoryProductEditViewModel vm) {
    return ListView(
      children: [
        const SizedBox(height: 48),
        EmptyState(
          title: 'Couldn\'t load this product',
          subtitle: vm.error ?? 'Something went wrong while loading it.',
          lottieAsset: 'assets/lotties/Error 404.json',
          actionLabel: 'Retry',
          onAction: _loadRecord,
        ),
      ],
    );
  }

  Widget _buildCheckboxTile(
    String label,
    bool value,
    Function(bool) onChanged,
    bool isDark,
  ) {
    return Row(
      children: [
        // Material centres an 18px box in these 24px; the nudge lines its edge
        // up with the fields above.
        Transform.translate(
          offset: const Offset(-3, 0),
          child: SizedBox(
            width: 24,
            height: 24,
            child: Checkbox(
              value: value,
              onChanged: (v) => onChanged(v ?? false),
            ),
          ),
        ),
        const SizedBox(width: 9),
        Text(
          label,
          style: TextStyle(
            color: AppTheme.labelColor(isDark),
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  /// Placeholder with the form's own cards, so nothing moves when the product
  /// arrives.
  Widget _buildShimmerLoading(bool isDark) {
    Widget bar(double width, double height, double radius) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
      ),
    );

    Widget card(String title, {required int fields, bool image = false}) =>
        MoboFormCard(
          title: title,
          children: [
            Shimmer.fromColors(
              baseColor: isDark ? Colors.grey[800]! : Colors.grey[300]!,
              highlightColor: isDark ? Colors.grey[700]! : Colors.grey[100]!,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  if (image)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Center(child: bar(100, 100, 50)),
                    ),
                  for (var i = 0; i < fields; i++) ...[
                    // A label's 20px line, then a field's 50px box.
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: bar(100, 14, AppRadius.xs),
                    ),
                    bar(double.infinity, 50, AppRadius.md),
                  ],
                ],
              ),
            ),
          ],
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          card('Product Information', fields: 4, image: true),
          card('Pricing Information', fields: 4),
          card('Logistics Information', fields: 3),
          card('Additional Information', fields: 1),
        ],
      ),
    );
  }

  String? _validatePrice(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final parsed = parseDecimalInput(value);
    if (parsed == null) return 'Invalid number';
    if (parsed < 0) return 'Must be positive';
    return null;
  }

  String? _validateNumber(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final parsed = parseDecimalInput(value);
    if (parsed == null) return 'Invalid number';
    if (parsed < 0) return 'Must be non-negative';
    return null;
  }
}
