import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/features/locations/models/location_model.dart';
import 'package:mobo_inv_app/features/locations/pages/location_list_screen.dart';
import 'package:mobo_inv_app/features/locations/providers/location_provider.dart';
import 'package:mobo_inv_app/features/locations/services/location_service.dart';
import 'package:mobo_inv_app/shared/widgets/filters/premium_filter_bottom_sheet.dart';
import 'package:provider/provider.dart';

import '../../../shared/widgets/layout/landscape_test_helpers.dart';

/// A [LocationProvider] that records the usages the screen asks for and keeps
/// them the way the real one does, without a network.
class _RecordingLocationProvider extends LocationProvider {
  /// The `usages` of every `fetchLocations` call, in order.
  final List<List<String>?> fetches = [];
  List<String> applied = ['internal'];

  @override
  List<String> get usages => applied;
  @override
  bool get hasDefaultUsages =>
      applied.length == 1 && applied.first == 'internal';

  @override
  bool get isLoading => false;
  @override
  String? get error => null;
  @override
  List<StockLocation> get locations => [
    StockLocation(id: 1, name: 'Stock', usage: 'internal'),
  ];
  @override
  int get totalCount => 1;

  @override
  Future<void> fetchLocations({
    String? searchQuery,
    List<String>? usages,
    int? parentId,
    bool forceRefresh = false,
  }) async {
    fetches.add(usages);
    if (usages != null) applied = usages;
    notifyListeners();
  }
}

Widget _app(LocationProvider provider) {
  return ChangeNotifierProvider<LocationProvider>.value(
    value: provider,
    child: const MaterialApp(
      home: FakeShell(child: LocationListScreen(title: 'Locations')),
    ),
  );
}

Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Filter & Group By'));
  await tester.pumpAndSettle();
  expect(find.byType(PremiumFilterBottomSheet), findsOneWidget);
}

bool _selected(WidgetTester tester, String label) =>
    tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label)).selected;

void main() {
  testWidgets('several Location Usage chips applied together all reach the '
      'provider, not just the first', (tester) async {
    setPortraitPhone(tester);
    final provider = _RecordingLocationProvider();
    await tester.pumpWidget(_app(provider));
    await tester.pumpAndSettle();

    await _openSheet(tester);
    expect(_selected(tester, 'Internal'), isTrue);
    await tester.tap(find.text('Customer'));
    await tester.pump();
    await tester.tap(find.text('Transit'));
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(provider.fetches.last, ['internal', 'customer', 'transit']);
    // Any change from the default is one active filter.
    expect(find.text('1'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);

    // Reopened, every applied usage is still selected.
    await _openSheet(tester);
    expect(_selected(tester, 'Internal'), isTrue);
    expect(_selected(tester, 'Customer'), isTrue);
    expect(_selected(tester, 'Transit'), isTrue);
    expect(_selected(tester, 'Supplier'), isFalse);
  });

  testWidgets('deselecting Internal and picking another applies only that '
      'one', (tester) async {
    setPortraitPhone(tester);
    final provider = _RecordingLocationProvider();
    await tester.pumpWidget(_app(provider));
    await tester.pumpAndSettle();

    await _openSheet(tester);
    await tester.tap(find.text('Internal'));
    await tester.pump();
    await tester.tap(find.text('Supplier'));
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(provider.fetches.last, ['supplier']);
  });

  testWidgets('with nothing selected the list falls back to Internal', (
    tester,
  ) async {
    setPortraitPhone(tester);
    final provider = _RecordingLocationProvider();
    await tester.pumpWidget(_app(provider));
    await tester.pumpAndSettle();

    await _openSheet(tester);
    await tester.tap(find.text('Internal'));
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(provider.fetches.last, LocationProvider.defaultUsages);
    expect(find.text('No filters applied'), findsOneWidget);
  });

  group('LocationService.usageTerm', () {
    test('one usage is an exact match', () {
      expect(LocationService.usageTerm(['internal']), [
        'usage',
        '=',
        'internal',
      ]);
    });

    test('several usages match any of them', () {
      expect(LocationService.usageTerm(['internal', 'customer']), [
        'usage',
        'in',
        ['internal', 'customer'],
      ]);
    });

    test('none is no restriction', () {
      expect(LocationService.usageTerm([]), isNull);
    });
  });
}
