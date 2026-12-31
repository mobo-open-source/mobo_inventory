import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/core/odoo/odoo_search_filters.dart';
import 'package:mocktail/mocktail.dart';
import 'package:mobo_inv_app/features/inventory/models/inventory_product.dart';
import 'package:mobo_inv_app/features/inventory/pages/inventory_products_list_screen.dart';
import '../mocks/mock.dart';
import '../helpers/test_wrapper.dart';

void main() {
  late MockInventoryProductProvider inventoryProductProvider;

  setUp(() {
    inventoryProductProvider = MockInventoryProductProvider();
    registerFallbackValue(FakeBuildContext());

    // Default mocks
    when(() => inventoryProductProvider.isLoading).thenReturn(false);
    when(() => inventoryProductProvider.hasLoadedOnce).thenReturn(true);
    when(() => inventoryProductProvider.error).thenReturn(null);
    when(() => inventoryProductProvider.products).thenReturn([]);
    when(() => inventoryProductProvider.groupByOptions).thenReturn({});
    when(
      () => inventoryProductProvider.fetchProducts(),
    ).thenAnswer((_) async {});
    when(
      () => inventoryProductProvider.fetchGroupByOptions(),
    ).thenAnswer((_) async {});
    when(() => inventoryProductProvider.totalProducts).thenReturn(0);
    when(() => inventoryProductProvider.canGoToPreviousPage).thenReturn(false);
    when(() => inventoryProductProvider.canGoToNextPage).thenReturn(false);
    when(
      () => inventoryProductProvider.getPaginationText(),
    ).thenReturn('0 items');

    // Filters
    when(() => inventoryProductProvider.isStorable).thenReturn(true);
    when(() => inventoryProductProvider.hasActivityException).thenReturn(null);
    when(() => inventoryProductProvider.activeFilters).thenReturn(const {});
    when(
      () => inventoryProductProvider.searchFilters,
    ).thenReturn(OdooSearchFilters.empty);
    when(() => inventoryProductProvider.hasNegativeStock).thenReturn(null);

    // Grouping
    when(() => inventoryProductProvider.selectedGroupBy).thenReturn(null);
    when(() => inventoryProductProvider.isGrouped).thenReturn(false);
    when(() => inventoryProductProvider.groupSummary).thenReturn({});
  });

  testWidgets('InventoryProductsListScreen renders without crashing', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      wrapWithProviders(
        child: const InventoryProductsListScreen(),
        inventoryProductProvider: inventoryProductProvider,
      ),
    );

    expect(find.byType(InventoryProductsListScreen), findsOneWidget);
  });

  testWidgets('Displays products when available', (WidgetTester tester) async {
    final fakeProducts = [
      InventoryProduct(
        id: 1,
        name: 'Product A',
        displayname: 'Product A',
        defaultCode: 'A001',
        qtyOnHand: 10.0,
        qtyIncoming: 0.0,
        qtyOutgoing: 0.0,
        qtyAvailable: 10.0,
        freeQty: 10.0,
        avgCost: 100.0,
        totalValue: 1000.0,
      ),
      InventoryProduct(
        id: 2,
        name: 'Product B',
        displayname: 'Product B',
        defaultCode: 'B001',
        qtyOnHand: 5.0,
        qtyIncoming: 0.0,
        qtyOutgoing: 0.0,
        qtyAvailable: 5.0,
        freeQty: 5.0,
        avgCost: 200.0,
        totalValue: 1000.0,
      ),
    ];

    when(() => inventoryProductProvider.products).thenReturn(fakeProducts);
    when(() => inventoryProductProvider.totalProducts).thenReturn(2);
    when(
      () => inventoryProductProvider.getPaginationText(),
    ).thenReturn('2 items');

    await tester.pumpWidget(
      wrapWithProviders(
        child: const InventoryProductsListScreen(),
        inventoryProductProvider: inventoryProductProvider,
      ),
    );

    await tester.pump(); // frame

    expect(find.text('Product A'), findsOneWidget);
    expect(find.text('Product B'), findsOneWidget);
  });

  testWidgets('Displays empty state when no products found', (
    WidgetTester tester,
  ) async {
    when(() => inventoryProductProvider.products).thenReturn([]);

    await tester.pumpWidget(
      wrapWithProviders(
        child: const InventoryProductsListScreen(),
        inventoryProductProvider: inventoryProductProvider,
      ),
    );

    await tester.pump();

    expect(find.text('No products found'), findsOneWidget);
  });

  testWidgets('the filter sheet offers Odoo\'s own filters, not categories', (
    WidgetTester tester,
  ) async {
    final filters = OdooSearchFilters.parse("""
<search>
  <field name="categ_id"/>
  <separator/>
  <filter string="Goods" name="goods" domain="[('type', '=', 'consu')]"/>
  <filter string="Services" name="services" domain="[('type','=','service')]"/>
  <separator/>
  <filter string="Sales" name="filter_to_sell" domain="[('sale_ok','=',True)]"/>
  <separator/>
  <filter string="Archived" name="inactive" domain="[('active','=',False)]"/>
</search>""", actionContext: '{"search_default_goods": 1}');
    when(() => inventoryProductProvider.searchFilters).thenReturn(filters);
    when(() => inventoryProductProvider.activeFilters).thenReturn({'goods'});
    when(
      () => inventoryProductProvider.loadSearchFilters(),
    ).thenAnswer((_) async {});
    when(() => inventoryProductProvider.setGroupBy(any())).thenReturn(null);
    when(
      () =>
          inventoryProductProvider.applyFilters(filters: any(named: 'filters')),
    ).thenAnswer((_) async {});

    // The empty list's animation never settles: pump past the sheet's.
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await tester.pumpWidget(
      wrapWithProviders(
        child: const InventoryProductsListScreen(),
        inventoryProductProvider: inventoryProductProvider,
      ),
    );
    await tester.pump();

    // The default filter counts as one active filter, as Odoo's facet does.
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.byTooltip('Filter & Group By'));
    await settle();

    for (final label in ['Goods', 'Services', 'Sales', 'Archived']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.text('Category'), findsNothing);
    expect(find.text('Stock Status'), findsNothing);

    await tester.tap(find.text('Services'));
    await settle();
    // Two choices of one section read as Odoo's facet does.
    expect(find.text('Goods or Services'), findsOneWidget);

    await tester.tap(find.text('Apply'));
    await settle();

    verify(
      () =>
          inventoryProductProvider.applyFilters(filters: {'goods', 'services'}),
    ).called(1);
  });
}
