import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../shared/widgets/loaders/loading_widget.dart';
import '../../../shared/widgets/loaders/list_shimmer.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../../../core/services/error_manager.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import '../providers/inventory_product_provider.dart';
import '../../../core/services/runtime_permission_service.dart';
import '../../../shared/widgets/pagination/pagination_controls.dart';
import '../../../shared/widgets/kanban/mobo_kanban_board.dart';
import '../../../shared/widgets/toggles/view_mode_toggle.dart';
import '../../../shared/widgets/filters/group_by_pill.dart';
import '../../../shared/widgets/filters/active_filters_badge.dart';
import '../widgets/inventory_product_list_tile.dart';
import '../../../shared/widgets/search/mobo_search_filter_bar.dart';
import '../../../shared/widgets/filters/premium_filter_bottom_sheet.dart';
import '../../../shared/widgets/snackbars/custom_snackbar.dart';
import '../../adjustment/providers/adjustment_provider.dart';
import '../../adjustment/widgets/adjustment_dialog_widget.dart';
import '../../adjustment/models/inventory_adjustment_model.dart';
import '../../adjustment/services/adjustment_service.dart';
import '../../../shared/widgets/layout/collapsible_header_layout.dart';
import '../models/inventory_product.dart';
import '../services/inventory_product_service.dart';
import '../widgets/adjustment_picker_sheet.dart';
import '../widgets/create_adjustment_dialog.dart';
import '../widgets/inventory_product_kanban_card.dart';
import '../widgets/variant_picker_sheet.dart';
import '../utils/inventory_access.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/routing/refresh_on_tab_enter.dart';
import '../../../core/services/access_rights_service.dart';
import '../../../core/utils/debouncer.dart';
import '../../../core/services/haptics_service.dart';
import '../../../shared/widgets/cards/group_section_card.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../core/theme/app_theme.dart';

/// The Inventory tab: the product list with search, filters and grouping.
///
/// Shows the products as a list or as kanban cards.
class InventoryProductsListScreen extends StatefulWidget {
  const InventoryProductsListScreen({super.key});

  @override
  State<InventoryProductsListScreen> createState() =>
      _InventoryProductsListScreenState();
}

/// Holds the search field, voice search, view mode and open groups.
class _InventoryProductsListScreenState
    extends State<InventoryProductsListScreen>
    with RefreshOnTabEnter {
  final TextEditingController _searchController = TextEditingController();
  // The product lists must not get a ScrollController: on a short screen the
  // header scrolls away through NestedScrollView, which needs the primary one.
  final Debouncer _searchDebouncer = Debouncer(milliseconds: 500);

  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isListening = false;
  String _voiceInput = '';
  bool _isListeningDialogShown = false;
  Timer? _listeningTimeoutTimer;

  /// Rebuilds the listening dialog with the words heard so far.
  VoidCallback? _updateDialogCallback;
  bool _isProcessingSpeech = false;

  bool _isScanning = false;

  /// Decoded product images by [InventoryProduct.listId].
  ///
  /// Each keeps the base64 it came from, so a changed image is decoded again.
  final Map<int, ({String source, Uint8List bytes})> _imageCache = {};

  /// Whether each group is open, by group label.
  final Map<String, bool> _expandedGroups = {};
  bool _allGroupsExpanded = false;

  /// Groups whose "Load more" is fetching.
  final Set<String> _loadingMoreGroups = {};

  static const String _viewModePrefKey = 'inventory_products_view_mode';

  /// Whether products show as kanban cards rather than as a list.
  bool _isKanban = false;

  /// The user's access rights, refreshed on each build.
  late InventoryAccess _access;

  @override
  int get tabBranch => AccessRightsService.inventoryBranch;

  /// Reloads the list and its groups, keeping the search and filters.
  @override
  Future<void> onTabEntered() async {
    final provider = context.read<InventoryProductProvider>();
    await provider.fetchProducts();
    if (provider.selectedGroupBy != null) await provider.fetchGroupSummary();
  }

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _restoreViewMode();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<InventoryProductProvider>();
      _fetchData(provider);
    });
  }

  /// Loads the products and group-by options that aren't there yet.
  void _fetchData(InventoryProductProvider provider) {
    if (provider.products.isEmpty) provider.fetchProducts();
    if (provider.groupByOptions.isEmpty) {
      provider.fetchGroupByOptions();
    }
  }

  /// Restores the view the user chose last.
  Future<void> _restoreViewMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final isKanban = prefs.getString(_viewModePrefKey) == 'kanban';
      if (mounted && isKanban != _isKanban) {
        setState(() => _isKanban = isKanban);
      }
    } catch (_) {
      // Unreadable: stay on the list view.
    }
  }

  /// Switches between list and kanban, and remembers the choice.
  Future<void> _setViewMode(bool isKanban) async {
    if (isKanban == _isKanban) return;
    HapticsService.light();
    setState(() => _isKanban = isKanban);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_viewModePrefKey, isKanban ? 'kanban' : 'list');
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchDebouncer.dispose();
    _listeningTimeoutTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// The variant an action on [product]'s row applies to.
  ///
  /// Rows are templates. With several variants, or none active (an archived
  /// template), the user picks one. Null when dismissed or not found.
  Future<InventoryProduct?> _pickVariant(InventoryProduct product) async {
    final templateId = product.templateId;
    if (templateId == null || product.hasSingleVariant) return product;

    List<InventoryProduct> variants;
    try {
      variants = await InventoryProductService.fetchVariants(templateId);
    } catch (e) {
      if (mounted) {
        CustomSnackbar.showError(context, 'Could not load the variants: $e');
      }
      return null;
    }
    if (!mounted) return null;
    if (variants.isEmpty) {
      CustomSnackbar.showError(context, 'This product has no variants');
      return null;
    }
    if (variants.length == 1) return variants.first;
    return VariantPickerSheet.show(context, variants: variants);
  }

  /// Opens the product's details and reloads the list if it was changed there.
  Future<void> _openProductDetail(InventoryProduct product) async {
    final variant = await _pickVariant(product);
    if (variant == null || !mounted) return;
    final updated = await context.pushNamed<bool>(
      AppRoutes.inventoryProductDetail,
      extra: {'productId': variant.id},
    );
    if (updated == true && mounted) await _reloadAfterChange();
  }

  /// Opens the stock per location of the product.
  Future<void> _openViewStock(InventoryProduct product) async {
    final variant = await _pickVariant(product);
    if (variant == null || !mounted) return;
    context.pushNamed(
      AppRoutes.viewStock,
      extra: {'productId': variant.id, 'productName': variant.displayname},
    );
  }

  /// Opens the create form and reloads the list once a product is created.
  Future<void> _openCreateProduct() async {
    final created = await context.pushNamed<bool>(
      AppRoutes.inventoryProductEdit,
      extra: {'create': true},
    );
    if (created != true || !mounted) return;
    CustomSnackbar.showSuccess(context, 'Product created successfully');
    await _reloadAfterChange();
  }

  /// Reloads the list and its groups, keeping the search and filters.
  Future<void> _reloadAfterChange() async {
    final provider = context.read<InventoryProductProvider>();
    await provider.fetchProducts(forceRefresh: true);
    if (provider.selectedGroupBy != null) await provider.fetchGroupSummary();
  }

  /// Searches half a second after the last change to the search field.
  void _onSearchChanged() {
    _searchDebouncer.run(() {
      if (mounted) _search();
    });
  }

  /// Searches for the text in the field, under the filters already applied.
  ///
  /// Typing, the clear button, voice and the barcode scan all end up here.
  void _search() {
    final provider = context.read<InventoryProductProvider>();
    final query = _searchController.text.trim();
    // The field also notifies on a cursor move or a focus change.
    if (query == provider.searchQuery) return;

    // Forced, or a search typed while another is loading would be dropped.
    provider.fetchProducts(searchQuery: query, forceRefresh: true);
    // A grouped list shows its groups, not `products`, so search those too.
    if (provider.selectedGroupBy != null) provider.fetchGroupSummary();
    HapticsService.light();
  }

  /// Clears the search, every filter and the grouping, and reloads.
  void _clearAllFilters() {
    final provider = context.read<InventoryProductProvider>();
    _searchController.clear();
    _searchDebouncer.cancel();
    provider.clearFilters();
    provider.fetchProducts(searchQuery: '', forceRefresh: true);
  }

  /// Reloads the list, with Odoo's default filter when none is active.
  ///
  /// Reloading the page in Odoo does the same.
  Future<void> _onRefresh() async {
    context.read<InventoryProductProvider>().restoreDefaultFilters();
    await _reload();
  }

  /// Reloads the list, and the groups when it is grouped.
  Future<void> _reload() async {
    final provider = context.read<InventoryProductProvider>();
    await provider.fetchProducts(forceRefresh: true);
    if (provider.selectedGroupBy != null) await provider.fetchGroupSummary();
  }

  /// Counts the stock of [row]'s product.
  ///
  /// Opens its stock line, lets the user pick one when there are several, or
  /// creates one when there is none.
  Future<void> _openAdjustmentForProduct(InventoryProduct row) async {
    final product = await _pickVariant(row);
    if (product == null || !mounted) return;
    final theme = Theme.of(context);

    showDialog(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (_) =>
          Center(child: CircularProgressIndicator(color: theme.primaryColor)),
    );

    final adjProvider = AdjustmentProvider();
    await adjProvider.fetchAdjustments(
      productId: product.id,
      updateFilters: true,
    );

    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    if (!mounted) return;

    // Not taken for a product without stock: that would create a second line.
    final loadError = adjProvider.error;
    if (loadError != null) {
      CustomSnackbar.showError(context, loadError);
      return;
    }

    if (adjProvider.adjustments.isEmpty) {
      final svc = AdjustmentService();

      final List<Map<String, dynamic>> locations;
      try {
        locations = await svc.fetchLocations();
      } catch (e) {
        if (mounted) {
          CustomSnackbar.showError(context, OdooErrorMapper.toUserMessage(e));
        }
        return;
      }
      if (!mounted) return;
      if (locations.isEmpty) {
        CustomSnackbar.showError(context, 'No internal locations available');
        return;
      }

      // Saves while the dialog is open, so its button can show progress. The
      // outcome is reported once the dialog has closed.
      int? createdId;
      Object? saveError;
      final adjustment = await CreateAdjustmentDialog.show(
        context,
        locations: locations,
        onSubmit: (result) async {
          try {
            createdId = await svc.createInventoryLine(
              productId: product.id,
              locationId: result.locationId,
              countedQuantity: result.countedQuantity,
            );
            // Otherwise the count is left for a stock manager to apply.
            if (createdId != null && result.apply) {
              await svc.applyAdjustment(createdId!);
            }
          } catch (e) {
            saveError = e;
          }
        },
      );
      if (adjustment != null) {
        final countedQty = adjustment.countedQuantity;
        try {
          if (saveError != null) throw saveError!;
          if (createdId != null) {
            if (mounted) {
              CustomSnackbar.showSuccess(
                context,
                adjustment.apply
                    ? 'Inventory applied: qty $countedQty at selected location'
                    : 'Count of $countedQty saved; a stock manager needs to apply it',
              );
              HapticsService.success();
            }
          } else {
            if (mounted) {
              CustomSnackbar.showError(
                context,
                'Failed to create inventory line',
              );
            }
          }
        } catch (e) {
          if (mounted) {
            CustomSnackbar.showError(context, OdooErrorMapper.toUserMessage(e));
          }
          HapticsService.error();
        }
        if (mounted) await _reload();
      }
      return;
    }

    Future<void> openDialog(InventoryAdjustment adjustment) async {
      await showDialog(
        context: context,
        builder: (_) => ChangeNotifierProvider<AdjustmentProvider>.value(
          value: adjProvider,
          child: AdjustmentDialog(adjustment: adjustment),
        ),
      );
    }

    if (adjProvider.adjustments.length == 1) {
      await openDialog(adjProvider.adjustments.first);
    } else {
      final selected = await AdjustmentPickerSheet.show(
        context,
        adjustments: adjProvider.adjustments,
      );

      if (selected == null || !mounted) return;
      await openDialog(selected);
    }

    if (mounted) await _reload();
  }

  /// Starts voice search, or stops it when it is already listening.
  Future<void> _listen() async {
    if (_isProcessingSpeech) return;

    try {
      if (!_isListening) {
        final hasPermission =
            await RuntimePermissionService.requestMicrophonePermission(
              context,
              showRationale: true,
            );

        if (!hasPermission) return;

        if (!_speech.isAvailable) {
          final isInitialized = await _speech.initialize(
            onStatus: (status) {
              if (!mounted) return;
              setState(() {
                switch (status) {
                  case 'listening':
                    _isListening = true;
                    _isProcessingSpeech = false;
                    break;
                  case 'done':
                  case 'notListening':
                    _isListening = false;
                    _isProcessingSpeech = false;
                    _dismissListeningDialog();
                    _cancelListeningTimeout();
                    break;
                  default:
                    break;
                }
              });
            },
            onError: (error) {
              if (!mounted) return;
              setState(() {
                _isListening = false;
                _isProcessingSpeech = false;
              });
              _dismissListeningDialog();
              _cancelListeningTimeout();
            },
          );

          if (!isInitialized) {
            throw Exception('Failed to initialize speech recognition');
          }
        }

        if (!mounted) return;
        setState(() {
          _isListening = true;
        });
        _showListeningDialog();
        _startListeningTimeout();

        await _speech.listen(
          onResult: (result) {
            // Words that still arrive after Cancel are dropped.
            if (!mounted || !_isListening) return;
            setState(() {
              _voiceInput = result.recognizedWords;
              _searchController.text = _voiceInput;
              _searchController.selection = TextSelection.fromPosition(
                TextPosition(offset: _searchController.text.length),
              );
            });
            _updateDialogCallback?.call();
            if (result.recognizedWords.isNotEmpty && result.finalResult) {
              HapticsService.success();

              _speech.stop();
              setState(() {
                _isListening = false;
                _isProcessingSpeech = false;
              });
              _dismissListeningDialog();
              _cancelListeningTimeout();

              _searchDebouncer.cancel();
              _search();
            }
          },
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 3),
          partialResults: true,
          cancelOnError: false,
          listenMode: stt.ListenMode.dictation,
        );
      } else {
        await _speech.stop();
        if (!mounted) return;
        setState(() {
          _isListening = false;
          _isProcessingSpeech = false;
        });
        _dismissListeningDialog();
        _cancelListeningTimeout();
      }
    } catch (e) {
      if (!mounted) return;
      CustomSnackbar.showError(context, 'Voice recognition error: $e');
    }
  }

  /// Shows the words heard so far while voice search is listening.
  void _showListeningDialog() {
    if (_isListeningDialogShown) return;
    _isListeningDialogShown = true;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = Theme.of(context).colorScheme.primary;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          _updateDialogCallback = () => setDialogState(() {});

          return AlertDialog(
            backgroundColor: isDark ? AppTheme.darkSurface : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Text(
              'Voice Search',
              style: TextStyle(
                color: isDark ? Colors.white : Colors.black87,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 16),
                SizedBox(
                  width: 48,
                  height: 48,
                  child: LoadingWidget(
                    color: primaryColor,
                    size: 48,
                    variant: LoadingVariant.staggeredDots,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  _voiceInput.isEmpty ? 'Listening...' : _voiceInput,
                  style: TextStyle(
                    fontSize: 16,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  _speech.cancel();
                  setState(() {
                    _isListening = false;
                    _isProcessingSpeech = false;
                  });
                  Navigator.of(context).pop();
                  _isListeningDialogShown = false;
                  _cancelListeningTimeout();
                },
                child: const Text('Cancel'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Closes the listening dialog if it is open.
  void _dismissListeningDialog() {
    if (_isListeningDialogShown && mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      _isListeningDialogShown = false;
    }
  }

  /// Stops voice search after 15 seconds.
  void _startListeningTimeout() {
    _cancelListeningTimeout();
    _listeningTimeoutTimer = Timer(const Duration(seconds: 15), () {
      if (mounted && _isListening) {
        setState(() => _isListening = false);
        _speech.stop();
        _dismissListeningDialog();
      }
    });
  }

  void _cancelListeningTimeout() {
    _listeningTimeoutTimer?.cancel();
    _listeningTimeoutTimer = null;
  }

  /// Scans a barcode into the search field, which starts the search.
  Future<void> _scanBarcode() async {
    final hasPermission =
        await RuntimePermissionService.requestCameraPermission(
          context,
          showRationale: true,
        );

    if (!hasPermission) return;

    setState(() => _isScanning = true);

    if (!mounted) return;

    final result = await context.pushNamed<String>(AppRoutes.barcodeScanner);

    if (mounted) {
      setState(() => _isScanning = false);
    }

    if (result != null && result.isNotEmpty && mounted) {
      _searchController.text = result;
    }
  }

  /// The form the filter sheet gives a title in its value keys.
  static String _snake(String s) => s.toLowerCase().replaceAll(' ', '_');

  /// The sheet's value key for the filter [label] of section [index].
  static String _filterKey(int index, String label) =>
      'odoo_section_${index}_${_snake(label)}';

  /// Opens Filter & Group By.
  ///
  /// The filters are those of Odoo's Inventory › Products, read from the
  /// server. Filters of one section are alternatives, and sections narrow each
  /// other.
  Future<void> _showFilterBottomSheet() async {
    final provider = context.read<InventoryProductProvider>();
    // Loaded with the first page; waited for only if that load failed.
    await provider.loadSearchFilters();
    if (!mounted) return;

    final sections = provider.searchFilters.sections;
    final filterGroups = [
      for (final (index, section) in sections.indexed)
        FilterGroup(
          // Untitled, as in Odoo's own filter menu.
          title: '',
          id: 'odoo_section_$index',
          options: [
            for (final filter in section)
              FilterOption(
                title: filter.label,
                value: provider.activeFilters.contains(filter.name),
              ),
          ],
        ),
    ];

    final groupByGroup = FilterGroup(
      title: 'Group By',
      options: provider.groupByOptions.entries
          .map(
            (entry) => FilterOption(
              title: entry.value,
              value: provider.selectedGroupBy == entry.key,
            ),
          )
          .toList(),
    );

    PremiumFilterBottomSheet.show(
      context: context,
      title: 'Filter & Group By',
      filterGroups: filterGroups,
      groupByOptions: [groupByGroup],
      onApply: (values) {
        final filters = {
          for (final (index, section) in sections.indexed)
            for (final filter in section)
              if (values[_filterKey(index, filter.label)] == true) filter.name,
        };

        String? groupBy;
        for (final entry in provider.groupByOptions.entries) {
          if (values['group_by_${_snake(entry.value)}'] == true) {
            groupBy = entry.key;
            break;
          }
        }

        provider.setGroupBy(groupBy);
        provider.applyFilters(filters: filters);
        if (groupBy != null) {
          provider.fetchGroupSummary();
        }
      },
    );
  }

  /// Decodes an `image_128`, reusing the earlier result when it is unchanged.
  ///
  /// Accepts data URIs and missing padding. Null when it can't be decoded.
  Uint8List? _decodeImage(String? base64String, int productId) {
    if (base64String == null ||
        base64String.isEmpty ||
        base64String == 'false') {
      return null;
    }

    final cached = _imageCache[productId];
    if (cached != null && cached.source == base64String) return cached.bytes;

    try {
      var cleaned = base64String;
      final commaIndex = cleaned.indexOf(',');
      if (cleaned.startsWith('data:') && commaIndex != -1) {
        cleaned = cleaned.substring(commaIndex + 1);
      }

      cleaned = cleaned.replaceAll(RegExp(r'\s+'), '');

      final remainder = cleaned.length % 4;
      if (remainder != 0) {
        cleaned = cleaned.padRight(cleaned.length + (4 - remainder), '=');
      }

      final bytes = base64Decode(cleaned);
      _imageCache[productId] = (source: base64String, bytes: bytes);
      return bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);

    return Consumer<InventoryProductProvider>(
      builder: (context, provider, child) {
        if (!provider.isLoading &&
            !provider.hasLoadedOnce &&
            provider.error == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _fetchData(provider);
          });
        }

        _access = InventoryAccess.watch(context);
        final compact = isCompactHeight(context);
        // Not over the full-screen error state, e.g. Inventory not installed.
        final showFab =
            _access.canCreateProducts &&
            !(provider.error != null && provider.products.isEmpty);

        return Scaffold(
          floatingActionButton: showFab
              ? FloatingActionButton(
                  heroTag: 'createInventoryProductFab',
                  onPressed: _openCreateProduct,
                  backgroundColor: theme.primaryColor,
                  elevation: 0,
                  highlightElevation: 0,
                  tooltip: 'Create Product',
                  child: const Icon(
                    HugeIcons.strokeRoundedPackageAdd,
                    color: Colors.white,
                  ),
                )
              : null,
          body: CollapsibleHeaderLayout(
            header: _buildHeader(isDark, theme, provider, compact),
            body: _buildBody(isDark, theme, provider, compact, showFab),
          ),
        );
      },
    );
  }

  /// The search bar and the filter row.
  ///
  /// Pinned on a normal screen; scrolls away with the list on a short one (see
  /// [CollapsibleHeaderLayout]).
  Widget _buildHeader(
    bool isDark,
    ThemeData theme,
    InventoryProductProvider provider,
    bool compact,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: compact
              ? const EdgeInsets.fromLTRB(16, 12, 16, 10)
              : const EdgeInsets.all(16),
          decoration: BoxDecoration(color: theme.scaffoldBackgroundColor),
          child: MoboSearchFilterBar(
            controller: _searchController,
            hintText: 'Search products...',
            hasActiveFilter: _activeFilterCount(provider) > 0,
            onFilterTap: _showFilterBottomSheet,
            onChanged: (value) {
              setState(() {});
              _onSearchChanged();
            },
            extraActions: [
              SearchBarAction(
                icon: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: _isListening
                      ? const Icon(
                          HugeIcons.strokeRoundedMic01,
                          key: ValueKey('listening'),
                          color: StatusColors.red,
                          size: 20,
                        )
                      : Icon(
                          HugeIcons.strokeRoundedMic01,
                          key: const ValueKey('idle'),
                          color: MoboSearchFilterBar.actionIconColor(context),
                          size: 20,
                        ),
                ),
                onTap: _listen,
                tooltip: _isListening ? 'Listening...' : 'Voice Search',
              ),
              SearchBarAction(
                icon: _isScanning
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: theme.primaryColor,
                        ),
                      )
                    : Icon(
                        HugeIcons.strokeRoundedCameraAi,
                        color: MoboSearchFilterBar.actionIconColor(context),
                        size: 20,
                      ),
                onTap: _isScanning ? null : _scanBarcode,
                tooltip: 'Scan Barcode',
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (provider.hasLoadedOnce)
                        _buildActiveFiltersBadge(provider, theme),
                      if (provider.selectedGroupBy != null) ...[
                        const SizedBox(width: 8),
                        _buildGroupByPill(theme, provider.selectedGroupBy),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ViewModeToggle(
                keyPrefix: 'inventory',
                isKanban: _isKanban,
                isDark: isDark,
                onChanged: _setViewMode,
              ),
              ..._buildPager(provider, isDark, theme),
            ],
          ),
        ),
        if (compact) const SizedBox(height: 4),
      ],
    );
  }

  bool _hasActiveFilters(InventoryProductProvider provider) =>
      _searchController.text.trim().isNotEmpty ||
      provider.activeFilters.isNotEmpty ||
      provider.hasActivityException != null ||
      provider.hasNegativeStock != null;

  /// The empty state for a search without matches, with a button to clear it.
  Widget _buildNoResults() {
    return EmptyState(
      title: 'No results found',
      subtitle: 'Try adjusting your filters or group by',
      lottieAsset: 'assets/lotties/empty ghost.json',
      actionLabel: 'Clear All Filters',
      onAction: _clearAllFilters,
    );
  }

  /// The reason a load failed, with a button to reload.
  Widget _buildErrorState(String error) {
    final info = ErrorManager.analyzeError(error);
    final lottiePath = info.type == ErrorType.moduleNotInstalled
        ? 'assets/lotties/socialv no data.json'
        : 'assets/lotties/Error 404.json';

    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        children: [
          const SizedBox(height: 48),
          EmptyState(
            title: info.title,
            subtitle: info.message,
            lottieAsset: lottiePath,
            actionLabel: 'Retry',
            onAction: _reload,
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    bool isDark,
    ThemeData theme,
    InventoryProductProvider provider,
    bool compact,
    bool showFab,
  ) {
    // Keeps the create button from covering the last item.
    final bottomPadding = showFab ? AppSpacing.fabClearance : 16.0;

    if ((!provider.hasLoadedOnce || provider.isLoading) &&
        provider.products.isEmpty) {
      if (_isKanban) return const InventoryProductKanbanShimmer();
      return ListShimmer.buildListShimmer(
        context,
        itemCount: 8,
        type: ShimmerType.product,
      );
    }

    if (provider.error != null && provider.products.isEmpty) {
      return _buildErrorState(provider.error!);
    }

    if (provider.products.isEmpty && provider.hasLoadedOnce) {
      final hasActiveFilters =
          _hasActiveFilters(provider) || provider.selectedGroupBy != null;

      return ListView(
        padding: EdgeInsets.only(bottom: bottomPadding),
        children: [
          const SizedBox(height: 48),
          hasActiveFilters
              ? _buildNoResults()
              : const EmptyState(
                  title: 'No products found',
                  subtitle: 'Items will appear here',
                  lottieAsset: 'assets/lotties/empty ghost.json',
                ),
        ],
      );
    }

    if (provider.isGrouped && provider.selectedGroupBy != null) {
      return _buildGroupedBody(isDark, theme, provider, compact, bottomPadding);
    }

    final padding = EdgeInsets.fromLTRB(16, 10, 16, bottomPadding);

    if (_isKanban) {
      return RefreshIndicator(
        onRefresh: _onRefresh,
        color: theme.primaryColor,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return GridView.builder(
              key: const ValueKey('inventoryKanbanGrid'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: padding,
              gridDelegate: InventoryKanbanLayout.delegate(
                context,
                constraints.maxWidth - padding.horizontal,
              ),
              itemCount: provider.products.length,
              itemBuilder: (context, index) => _buildKanbanCard(
                provider.products[index],
                isDark,
                name: provider.products[index].displayname,
              ),
            );
          },
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _onRefresh,
      color: theme.primaryColor,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        itemCount: provider.products.length,
        itemBuilder: (context, index) {
          final product = provider.products[index];
          return _buildListTile(product, isDark, name: product.displayname);
        },
      ),
    );
  }

  Widget _buildListTile(
    InventoryProduct product,
    bool isDark, {
    required String name,
  }) {
    return InventoryProductListTile(
      id: product.listId.toString(),
      name: name,
      defaultCode: product.defaultCode,
      barcode: product.barcode,
      qtyOnHand: product.qtyOnHand,
      qtyIncoming: product.qtyIncoming,
      qtyOutgoing: product.qtyOutgoing,
      qtyAvailable: product.qtyAvailable,
      freeQty: product.freeQty,
      avgCost: product.avgCost,
      totalValue: product.totalValue,
      uomName: product.uomName,
      category: product.categoryName,
      imageBytes: _decodeImage(product.imageSmall, product.listId),
      isDark: isDark,
      onTap: () => _openProductDetail(product),
      onEdit: _access.canCountStock
          ? () => _openAdjustmentForProduct(product)
          : null,
      onLocate: () => _openViewStock(product),
    );
  }

  Widget _buildKanbanCard(
    InventoryProduct product,
    bool isDark, {
    required String name,
    bool compact = false,
  }) {
    return InventoryProductKanbanCard(
      key: ValueKey('inventoryKanbanCard_${product.listId}'),
      compact: compact,
      name: name,
      defaultCode: product.defaultCode,
      qtyOnHand: product.qtyOnHand,
      freeQty: product.freeQty,
      listPrice: product.listPrice,
      uomName: product.uomName,
      imageBytes: _decodeImage(product.imageSmall, product.listId),
      isDark: isDark,
      onTap: () => _openProductDetail(product),
      onEdit: _access.canCountStock
          ? () => _openAdjustmentForProduct(product)
          : null,
      onLocate: () => _openViewStock(product),
    );
  }

  Widget _buildGroupedBody(
    bool isDark,
    ThemeData theme,
    InventoryProductProvider provider,
    bool compact,
    double bottomPadding,
  ) {
    if ((provider.isLoading || provider.isLoadingGroups) &&
        provider.groupSummary.isEmpty) {
      return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: ListShimmer.buildGroupedListShimmer(
            context,
            groupCount: 4,
            itemsPerGroup: 2,
            type: ShimmerType.product,
          ),
        ),
      );
    }
    final groupError = provider.groupError;
    if (groupError != null) return _buildErrorState(groupError);
    if (provider.groupSummary.isEmpty) {
      return ListView(
        padding: EdgeInsets.only(bottom: bottomPadding),
        children: [const SizedBox(height: 48), _buildNoResults()],
      );
    }

    if (_isKanban) {
      // As in Odoo: a column per group, scrolled sideways.
      return MoboKanbanBoard<InventoryProduct>(
        key: ValueKey('inventoryKanbanBoard_${provider.selectedGroupBy}'),
        groups: provider.groupSummary,
        loadedGroups: provider.loadedGroups,
        onLoadGroup: provider.loadGroupProducts,
        onLoadMore: provider.loadMoreGroupProducts,
        onRefresh: _onRefresh,
        bottomPadding: bottomPadding,
        itemBuilder: (context, product) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _buildKanbanCard(
            product,
            isDark,
            name: product.displayname,
            compact: true,
          ),
        ),
      );
    }

    // Forget groups the search dropped, or they would come back open on a
    // spinner that never ends.
    _expandedGroups.removeWhere(
      (key, _) => !provider.groupSummary.containsKey(key),
    );
    for (final groupKey in provider.groupSummary.keys) {
      if (!_expandedGroups.containsKey(groupKey)) {
        _expandedGroups[groupKey] = false;
      }
    }
    _allGroupsExpanded =
        _expandedGroups.isNotEmpty &&
        _expandedGroups.values.every((expanded) => expanded);

    final groupKeys = provider.groupSummary.keys.toList();
    // On a short screen the groups row is the list's first item, so it scrolls
    // away too.
    final leading = compact ? 1 : 0;

    final list = RefreshIndicator(
      onRefresh: _onRefresh,
      color: theme.primaryColor,
      child: ListView.builder(
        key: const ValueKey('inventoryGroupedList'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, compact ? 4 : 16, 16, bottomPadding),
        itemCount: groupKeys.length + leading,
        itemBuilder: (context, index) {
          if (index < leading) {
            return _buildGroupSummaryRow(
              provider,
              isDark,
              padding: const EdgeInsets.only(bottom: 8),
            );
          }
          final groupKey = groupKeys[index - leading];
          return _buildGroupTile(
            groupKey,
            provider.groupSummary[groupKey] ?? 0,
            provider.loadedGroups[groupKey] ?? const [],
            _expandedGroups[groupKey] ?? false,
            isDark,
            theme,
            provider,
          );
        },
      ),
    );

    if (compact) return list;

    return Column(
      children: [
        _buildGroupSummaryRow(
          provider,
          isDark,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
        Expanded(child: list),
      ],
    );
  }

  /// The number of groups, with Expand All and Collapse All.
  Widget _buildGroupSummaryRow(
    InventoryProductProvider provider,
    bool isDark, {
    required EdgeInsets padding,
  }) {
    final actionStyle = TextButton.styleFrom(
      foregroundColor: isDark ? Colors.white : Colors.black87,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      visualDensity: VisualDensity.compact,
    );
    final showExpand = !_allGroupsExpanded && provider.groupSummary.isNotEmpty;
    final showCollapse = _expandedGroups.values.any((expanded) => expanded);

    return Padding(
      key: const ValueKey('inventoryGroupSummaryRow'),
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${provider.groupSummary.length} groups',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isDark ? Colors.grey[400] : Colors.grey[600],
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (showExpand || showCollapse)
            // Both buttons can show at once; they shrink to fit a narrow phone.
            Flexible(
              flex: 3,
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showExpand)
                        TextButton.icon(
                          onPressed: () async {
                            setState(() {
                              for (final key in provider.groupSummary.keys) {
                                _expandedGroups[key] = true;
                              }
                              _allGroupsExpanded = true;
                            });

                            for (final key in provider.groupSummary.keys) {
                              if (provider.loadedGroups[key] == null ||
                                  provider.loadedGroups[key]!.isEmpty) {
                                await provider.loadGroupProducts(key);
                              }
                            }
                          },
                          icon: const Icon(Icons.expand_more, size: 18),
                          label: const Text('Expand All'),
                          style: actionStyle,
                        ),
                      if (showCollapse)
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              for (final key in provider.groupSummary.keys) {
                                _expandedGroups[key] = false;
                              }
                              _allGroupsExpanded = false;
                            });
                          },
                          icon: const Icon(Icons.expand_less, size: 18),
                          label: const Text('Collapse All'),
                          style: actionStyle,
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The pager beside the view toggle.
  ///
  /// It pages the products, or counts the groups of a grouped list. A grouped
  /// kanban has none, since each column shows its own count.
  List<Widget> _buildPager(
    InventoryProductProvider provider,
    bool isDark,
    ThemeData theme,
  ) {
    if (provider.isGrouped && provider.selectedGroupBy != null) {
      if (_isKanban || provider.groupSummary.isEmpty) return const [];
      return [
        const SizedBox(width: 8),
        PaginationControls(
          canGoToPreviousPage: false,
          canGoToNextPage: false,
          onPreviousPage: () {},
          onNextPage: () {},
          paginationText: PaginationControls.groupsText(
            provider.groupSummary.length,
          ),
          isDark: isDark,
          theme: theme,
        ),
      ];
    }
    if (provider.totalProducts == 0 || provider.isLoading) return const [];
    return [
      const SizedBox(width: 8),
      PaginationControls(
        canGoToPreviousPage: provider.canGoToPreviousPage,
        canGoToNextPage: provider.canGoToNextPage,
        onPreviousPage: () => provider.goToPreviousPage(),
        onNextPage: () => provider.goToNextPage(),
        paginationText: provider.getPaginationText(),
        isDark: isDark,
        theme: theme,
      ),
    ];
  }

  /// "Load more" at the foot of an open group that has more products.
  Widget _buildGroupLoadMore(
    InventoryProductProvider provider,
    String groupKey,
    int remaining,
  ) {
    final loading = _loadingMoreGroups.contains(groupKey);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextButton(
        onPressed: loading
            ? null
            : () async {
                setState(() => _loadingMoreGroups.add(groupKey));
                await provider.loadMoreGroupProducts(groupKey);
                if (mounted) {
                  setState(() => _loadingMoreGroups.remove(groupKey));
                }
              },
        child: loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text('Load more ($remaining)'),
      ),
    );
  }

  String _groupByLabel(String? groupByField) {
    switch (groupByField) {
      case 'type':
        return 'Type';
      case 'categ_id':
        return 'Category';
      case 'company_id':
        return 'Company';
      case 'uom_id':
        return 'UoM';
      case 'active':
        return 'Active';
      default:
        return 'Custom';
    }
  }

  Widget _buildGroupByPill(ThemeData theme, String? groupBy) {
    return GroupByPill(label: _groupByLabel(groupBy), theme: theme);
  }

  int _activeFilterCount(InventoryProductProvider provider) {
    int count = 0;

    count += provider.activeFilters.length;
    if (provider.hasActivityException != null) count++;
    if (provider.hasNegativeStock != null) count++;
    if (_searchController.text.trim().isNotEmpty) count++;

    return count;
  }

  Widget _buildActiveFiltersBadge(
    InventoryProductProvider provider,
    ThemeData theme,
  ) {
    return ActiveFiltersBadge(
      count: _activeFilterCount(provider),
      theme: theme,
      hasGroupBy: provider.selectedGroupBy != null,
    );
  }

  Widget _buildGroupTile(
    String groupKey,
    int count,
    List<InventoryProduct> loadedProducts,
    bool isExpanded,
    bool isDark,
    ThemeData theme,
    InventoryProductProvider provider,
  ) {
    return GroupSectionCard(
      title: groupKey,
      subtitle: '$count ${count == 1 ? 'product' : 'products'}',
      isExpanded: isExpanded,
      onToggle: () async {
        setState(() {
          _expandedGroups[groupKey] = !isExpanded;
          _allGroupsExpanded = _expandedGroups.values.every(
            (expanded) => expanded,
          );
        });

        if (!isExpanded && loadedProducts.isEmpty) {
          await provider.loadGroupProducts(groupKey);
        }
      },
      isLoading: loadedProducts.isEmpty,
      onRetry: provider.hasGroupFailed(groupKey)
          ? () => provider.loadGroupProducts(groupKey)
          : null,
      body: Column(
        children: [
          for (final product in loadedProducts)
            _buildListTile(product, isDark, name: product.displayname),
          if (loadedProducts.isNotEmpty && loadedProducts.length < count)
            _buildGroupLoadMore(
              provider,
              groupKey,
              count - loadedProducts.length,
            ),
        ],
      ),
    );
  }
}

/// A full-screen scanner that pops the first barcode it reads.
class _BarcodeScannerScreen extends StatefulWidget {
  @override
  State<_BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

/// Holds the camera and stops after the first barcode.
class _BarcodeScannerScreenState extends State<_BarcodeScannerScreen> {
  MobileScannerController controller = MobileScannerController();
  bool isScanned = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan Barcode'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: MobileScanner(
        controller: controller,
        onDetect: (capture) {
          if (!isScanned) {
            final List<Barcode> barcodes = capture.barcodes;
            for (final barcode in barcodes) {
              if (barcode.rawValue != null) {
                setState(() => isScanned = true);
                Navigator.pop(context, barcode.rawValue!);
                break;
              }
            }
          }
        },
      ),
    );
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }
}
