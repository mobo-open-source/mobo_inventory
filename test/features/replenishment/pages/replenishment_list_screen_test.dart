import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/core/services/access_rights_service.dart';
import 'package:mobo_inv_app/core/services/session_service.dart';
import 'package:mobo_inv_app/features/company/providers/company_provider.dart';
import 'package:mobo_inv_app/features/profile/providers/profile_provider.dart';
import 'package:mobo_inv_app/features/replenishment/models/replenishment_orderpoint.dart';
import 'package:mobo_inv_app/features/replenishment/pages/replenishment_list_screen.dart';
import 'package:mobo_inv_app/features/replenishment/providers/replenishment_provider.dart';
import 'package:mobo_inv_app/features/replenishment/services/replenishment_service.dart';
import 'package:mobo_inv_app/features/replenishment/widgets/edit_orderpoint_values_sheet.dart';
import 'package:mobo_inv_app/features/replenishment/widgets/replenishment_list_tile.dart';
import 'package:mobo_inv_app/features/replenishment/widgets/snooze_bottom_sheet.dart';
import 'package:mobo_inv_app/shared/widgets/filters/active_filters_badge.dart';
import 'package:provider/provider.dart';

import '../../../helpers/fake_access_rights.dart';
import '../../../shared/widgets/layout/landscape_test_helpers.dart';

/// A [ReplenishmentProvider] that serves fixed data and never hits the
/// network.
class _FakeReplenishmentProvider extends ReplenishmentProvider {
  _FakeReplenishmentProvider({
    this.fakeItems = const [],
    this.fakeGroups = const [],
    this.groupBy,
  });

  final List<ReplenishmentOrderpoint> fakeItems;
  final List<ReplenishmentGroup> fakeGroups;
  final String? groupBy;
  int refreshCalls = 0;
  int syncCalls = 0;

  @override
  List<ReplenishmentOrderpoint> get items => fakeItems;
  @override
  List<ReplenishmentGroup> get groups => fakeGroups;
  @override
  bool get isLoading => false;
  @override
  bool get hasLoadedOnce => true;
  @override
  String? get error => null;
  @override
  int get totalCount => groupBy == null
      ? fakeItems.length
      : fakeGroups.fold(0, (a, g) => a + g.count);
  @override
  String? get selectedGroupBy => groupBy;
  @override
  bool get isGrouped => groupBy != null;
  @override
  bool get isEmpty => isGrouped ? fakeGroups.isEmpty : fakeItems.isEmpty;
  @override
  bool get canGoToNextPage => false;
  @override
  bool get canGoToPreviousPage => false;
  @override
  String getPaginationText() => '1-${fakeItems.length}/${fakeItems.length}';
  @override
  List<ReplenishmentOrderpoint>? itemsForGroup(String key) => fakeItems;
  @override
  bool isGroupLoading(String key) => false;
  @override
  bool isGroupFailed(String key) => false;

  @override
  Future<void> fetch({
    String? searchQuery,
    bool? notSnoozed,
    bool? toReorder,
    Set<String>? triggers,
    bool forceRefresh = false,
    bool syncShortages = false,
  }) async {
    if (forceRefresh) refreshCalls++;
    if (syncShortages) syncCalls++;
  }

  @override
  Future<void> loadGroup(String key, {bool force = false}) async {}
}

List<ReplenishmentOrderpoint> _rules(int n) => [
  for (var i = 0; i < n; i++)
    ReplenishmentOrderpoint(
      id: i,
      productId: i,
      productName: 'Product $i',
      locationId: 1,
      locationName: 'WH/Stock',
      onHand: 0,
      forecast: 0,
      minQty: 5,
      maxQty: 10,
      toOrder: 10,
      trigger: 'manual',
      snoozed: false,
    ),
];

// As in the tester's screenshot: one warehouse group of nine rules.
_FakeReplenishmentProvider _grouped() => _FakeReplenishmentProvider(
  fakeItems: _rules(9),
  fakeGroups: const [
    ReplenishmentGroup(key: '1', label: 'Main Warehouse', value: 1, count: 9),
  ],
  groupBy: 'warehouse_id',
);

Widget _app(ReplenishmentProvider provider, {Set<String> denied = const {}}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<ReplenishmentProvider>.value(value: provider),
      ChangeNotifierProvider<AccessRightsService>(
        create: (_) => fakeAccessRights(denied: denied),
      ),
      ChangeNotifierProvider<CompanyProvider>(create: (_) => CompanyProvider()),
      ChangeNotifierProvider<SessionService>.value(
        value: SessionService.instance,
      ),
      ChangeNotifierProvider<ProfileProvider>(create: (_) => ProfileProvider()),
    ],
    // The shell shows no AppBar on this tab; the screen draws its own.
    child: const MaterialApp(
      home: FakeShell(showAppBar: false, child: ReplenishmentListScreen()),
    ),
  );
}

Finder _inList(Finder finder) => find.descendant(
  of: find.byWidgetPredicate(
    (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
  ),
  matching: finder,
);

void main() {
  group('landscape, grouped (issue 8)', () {
    testWidgets(
      'title, search and chips scroll away; the group gets the room',
      (tester) async {
        setLandscapePhone(tester);
        await tester.pumpWidget(_app(_grouped()));
        await tester.pump();

        final body = tabBodyRect(tester);
        expect(find.byType(NestedScrollView), findsOneWidget);
        // The title row is part of the scrolling header, not a pinned AppBar.
        expect(
          find.descendant(
            of: find.byType(NestedScrollView),
            matching: find.text('Replenishment'),
          ),
          findsOneWidget,
        );
        // It sits below the status bar, not under it.
        expect(
          tester.getTopLeft(find.byType(NestedScrollView)).dy,
          moreOrLessEquals(body.top),
        );
        expect(_inList(find.text('1 groups · 9 rules')), findsOneWidget);
        // Same compact height as the shell's app bar on the other tabs.
        expect(tester.getSize(find.byType(AppBar)).height, 48);

        await tester.drag(find.text('Main Warehouse'), const Offset(0, -200));
        await tester.pumpAndSettle();

        final group = tester.getRect(find.text('Main Warehouse'));
        expect(group.top, greaterThanOrEqualTo(body.top));
        expect(group.bottom, lessThan(body.bottom));
        expect(find.text('Replenishment'), findsNothing); // scrolled off
      },
    );

    testWidgets('Expand All from inside the list shows the rules', (
      tester,
    ) async {
      setLandscapePhone(tester);
      await tester.pumpWidget(_app(_grouped()));
      await tester.pump();

      await tester.tap(find.text('Expand All'));
      await tester.pumpAndSettle();
      expect(find.text('Collapse All'), findsOneWidget);

      await tester.drag(find.text('Main Warehouse'), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(find.text('Product 0'), findsOneWidget);
      final body = tabBodyRect(tester);
      expect(
        tester.getRect(find.text('Product 0')).bottom,
        lessThan(body.bottom),
      );
    });

    testWidgets('pull to refresh still works', (tester) async {
      setLandscapePhone(tester);
      final provider = _grouped();
      await tester.pumpWidget(_app(provider));
      await tester.pump();

      await tester.fling(
        find.text('1 groups · 9 rules'),
        const Offset(0, 300),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(provider.refreshCalls, 1);
      // New shortages only get an orderpoint once Odoo is asked to make it.
      expect(provider.syncCalls, 1);
    });
  });

  testWidgets('portrait keeps the AppBar and the pinned summary row', (
    tester,
  ) async {
    setPortraitPhone(tester);
    await tester.pumpWidget(_app(_grouped()));
    await tester.pump();

    expect(find.byType(NestedScrollView), findsNothing);
    final scaffold = tester.widget<Scaffold>(
      find
          .ancestor(
            of: find.byType(ReplenishmentListScreen),
            matching: find.byType(Scaffold),
          )
          .first,
    );
    expect(scaffold.appBar, isNull); // the shell's
    final screenScaffold = tester.widget<Scaffold>(
      find.descendant(
        of: find.byType(ReplenishmentListScreen),
        matching: find.byType(Scaffold),
      ),
    );
    expect(screenScaffold.appBar, isA<AppBar>());
    expect(tester.getSize(find.byType(AppBar)).height, kToolbarHeight + 24);
    expect(find.text('1 groups · 9 rules'), findsOneWidget);
    expect(_inList(find.text('1 groups · 9 rules')), findsNothing);
  });

  group('trigger filter', () {
    test('Manual and Automatic are ORed, as in Odoo\'s one section', () {
      final service = ReplenishmentService();
      expect(service.buildDomain(notSnoozed: false, triggers: {'manual'}), [
        ['trigger', '=', 'manual'],
      ]);
      expect(
        service.buildDomain(notSnoozed: false, triggers: {'auto', 'manual'}),
        [
          [
            'trigger',
            'in',
            ['auto', 'manual'],
          ],
        ],
      );
      expect(service.buildDomain(notSnoozed: false), []);
    });

    test('the TRIGGER panel narrows the filters, as in Odoo', () {
      // "Manual or Automatic" with the panel on Manual: manual rules only.
      expect(
        ReplenishmentService().buildDomain(
          notSnoozed: false,
          triggers: {'auto', 'manual'},
          panelTrigger: 'manual',
        ),
        [
          [
            'trigger',
            'in',
            ['auto', 'manual'],
          ],
          ['trigger', '=', 'manual'],
        ],
      );
      expect(
        ReplenishmentService().buildDomain(notSnoozed: false, archived: true),
        [
          ['active', '=', false],
        ],
      );
    });

    test('opens as Odoo\'s Replenishment does', () {
      final provider = ReplenishmentProvider();
      expect(provider.panelTrigger, 'manual');
      expect(provider.triggers, isEmpty);
      expect(provider.toReorder, isTrue);
      expect(provider.notSnoozed, isTrue);
      expect(provider.activeFilterCount, 2); // To Reorder, Not Snoozed
    });

    testWidgets('the panel and the Manual / Automatic filters are separate', (
      tester,
    ) async {
      setPortraitPhone(tester);
      final provider = _FakeReplenishmentProvider(fakeItems: _rules(2));
      await tester.pumpWidget(_app(provider));
      await tester.pump();

      await tester.tap(find.byTooltip('Filter & Group By'));
      await tester.pumpAndSettle();
      expect(find.text('Trigger: Manual'), findsOneWidget);
      // The filter section's Manual, below the panel's.
      await tester.tap(find.text('Manual').last);
      await tester.tap(find.text('Automatic'));
      await tester.pump();
      expect(find.text('Manual or Automatic'), findsOneWidget);
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(provider.triggers, {'manual', 'auto'});
      expect(provider.panelTrigger, 'manual');
      expect(provider.activeFilterCount, 3);

      await tester.tap(find.byTooltip('Filter & Group By'));
      await tester.pumpAndSettle();
      expect(find.text('Manual or Automatic'), findsOneWidget);
      await tester.tap(find.text('All'));
      await tester.pump();
      expect(find.text('Trigger: All'), findsOneWidget);
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(provider.panelTrigger, isNull);
    });
  });

  group('landscape sheets fit', () {
    Widget launcher(Future<void> Function(BuildContext) open) => MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => open(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    testWidgets('snooze sheet scrolls instead of overflowing', (tester) async {
      setLandscapePhone(tester);
      await tester.pumpWidget(launcher(SnoozeBottomSheet.show));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Below the status bar; the last option is reachable by scrolling.
      expect(
        tester.getTopLeft(find.byType(SnoozeBottomSheet)).dy,
        greaterThanOrEqualTo(24),
      );
      await tester.dragUntilVisible(
        find.text('Custom...'),
        find.byType(SnoozeBottomSheet),
        const Offset(0, -100),
      );
      expect(
        tester.getRect(find.text('Custom...')).bottom,
        lessThanOrEqualTo(360),
      );
    });

    testWidgets('edit values sheet keeps its buttons reachable', (
      tester,
    ) async {
      setLandscapePhone(tester);
      await tester.pumpWidget(
        launcher(
          (context) => EditOrderpointValuesSheet.show(
            context,
            initialMin: 1,
            initialMax: 5,
            initialToOrder: 0,
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(
        find.text('Save'),
        find.byType(EditOrderpointValuesSheet),
        const Offset(0, -100),
      );
      expect(tester.getRect(find.text('Save')).bottom, lessThanOrEqualTo(360));
    });
  });

  testWidgets('cards scrolling up stop short of the pinned filter pills', (
    tester,
  ) async {
    setPortraitPhone(tester);
    await tester.pumpWidget(
      _app(_FakeReplenishmentProvider(fakeItems: _rules(12))),
    );
    await tester.pump();

    final pills = tester.getRect(find.byType(ActiveFiltersBadge)).bottom;
    final firstCard = find.byType(ReplenishmentListTile).first;
    // At rest the first card keeps its 16px.
    expect(tester.getRect(firstCard).top - pills, 16);

    await tester.drag(find.text('Product 0'), const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(tester.getRect(firstCard).top, lessThan(pills));
    // The list, which clips its cards, begins below the pills.
    expect(tester.getRect(find.byType(ListView)).top - pills, 8);
    expect(tester.getRect(find.byType(ActiveFiltersBadge)).bottom, pills);
  });

  testWidgets('edit values sheet: the heading, the × and every field share '
      'the same edges, and the fields one height', (tester) async {
    setPortraitPhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditOrderpointValuesSheet(
            initialMin: 0,
            initialMax: 5,
            initialToOrder: 4,
            initialLocationId: 8,
            initialLocationName: 'WH/Stock',
            loadLocations: () async => const [],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Rect field(String text) => tester.getRect(
      find
          .ancestor(of: find.text(text), matching: find.byType(InputDecorator))
          .first,
    );
    final location = field('WH/Stock');
    final min = field('0');
    final max = field('5');
    final order = field('4');

    expect(
      tester.getTopLeft(find.text('Edit Replenishment Values')).dx,
      location.left,
    );
    // Material's × has 5px of blank icon on each side.
    expect(tester.getRect(find.byIcon(Icons.close)).right - 5, location.right);
    expect(min.left, location.left);
    expect(max.right, location.right);
    expect((order.left, order.right), (location.left, location.right));

    for (final box in [min, max, order]) {
      expect(box.height, location.height);
    }
    expect(min.top - location.bottom, order.top - min.bottom);
  });

  group('orderpoint write access', () {
    Future<void> pumpFlat(
      WidgetTester tester, {
      Set<String> denied = const {},
    }) async {
      setPortraitPhone(tester);
      await tester.pumpWidget(
        _app(_FakeReplenishmentProvider(fakeItems: _rules(2)), denied: denied),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
    }

    testWidgets('with it, each rule has its actions menu', (tester) async {
      await pumpFlat(tester);
      expect(find.byTooltip('Actions'), findsNWidgets(2));
    });

    testWidgets('without it, the menu and the edit tap are gone', (
      tester,
    ) async {
      await pumpFlat(tester, denied: {'stock.warehouse.orderpoint|write'});
      expect(find.byTooltip('Actions'), findsNothing);

      await tester.tap(find.text('On Hand').first);
      await tester.pumpAndSettle();
      expect(find.byType(EditOrderpointValuesSheet), findsNothing);
    });
  });
}
