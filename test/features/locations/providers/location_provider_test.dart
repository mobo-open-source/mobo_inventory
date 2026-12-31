import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/features/locations/models/location_model.dart';
import 'package:mobo_inv_app/features/locations/providers/location_provider.dart';
import 'package:mobo_inv_app/features/locations/services/location_service.dart';

typedef _Call = ({String? search, List<String> usages, int offset, int? limit});

/// A [LocationService] that answers when the test says so, and never touches
/// the network or the cache.
class _FakeLocationService extends LocationService {
  /// Every fetch the provider made, and the completer that answers it.
  final List<_Call> fetchCalls = [];
  final List<Completer<List<StockLocation>>> pending = [];

  /// The usages of every `getLocationsCount` call, and what it answers.
  final List<List<String>> countCalls = [];
  int count = 1;

  /// Every list written to the cache.
  final List<List<StockLocation>> cached = [];

  @override
  Future<List<StockLocation>> fetchLocations({
    String? searchQuery,
    List<String> usages = const ['internal'],
    int? parentId,
    int? limit = 30,
    int offset = 0,
  }) {
    fetchCalls.add((
      search: searchQuery,
      usages: usages,
      offset: offset,
      limit: limit,
    ));
    final completer = Completer<List<StockLocation>>();
    pending.add(completer);
    return completer.future;
  }

  @override
  Future<int> getLocationsCount({
    String? searchQuery,
    List<String> usages = const ['internal'],
    int? parentId,
  }) async {
    countCalls.add(usages);
    return count;
  }

  @override
  Future<List<StockLocation>> loadCachedLocations({int? parentId}) async =>
      const [];

  @override
  Future<void> cacheLocations(
    List<StockLocation> items, {
    int? parentId,
  }) async => cached.add(items);
}

StockLocation _loc(int id, String name, String usage) =>
    StockLocation(id: id, name: name, usage: usage);

void main() {
  late _FakeLocationService service;
  late LocationProvider provider;

  setUp(() {
    service = _FakeLocationService();
    provider = LocationProvider(service: service);
  });

  group('usage filter', () {
    test('several usages reach both the list and its count together', () async {
      final done = provider.fetchLocations(
        usages: ['internal', 'transit'],
        forceRefresh: true,
      );
      service.pending.single.complete([_loc(1, 'WH/Stock', 'internal')]);
      await done;

      expect(service.fetchCalls.single.usages, ['internal', 'transit']);
      expect(service.countCalls.single, ['internal', 'transit']);
      expect(provider.usages, ['internal', 'transit']);
      expect(provider.hasDefaultUsages, isFalse);
    });

    test('a search keeps the usages already applied', () async {
      var done = provider.fetchLocations(
        usages: ['internal', 'transit'],
        forceRefresh: true,
      );
      service.pending[0].complete(const []);
      await done;

      done = provider.fetchLocations(searchQuery: 'dock');
      service.pending[1].complete(const []);
      await done;

      expect(service.fetchCalls[1].search, 'dock');
      expect(service.fetchCalls[1].usages, ['internal', 'transit']);
    });

    test('clearFilters goes back to the default usage', () async {
      final done = provider.fetchLocations(
        usages: ['customer', 'supplier'],
        forceRefresh: true,
      );
      service.pending.single.complete(const []);
      await done;

      provider.clearFilters();

      expect(provider.usages, LocationProvider.defaultUsages);
      expect(provider.hasDefaultUsages, isTrue);
    });
  });

  group('group by', () {
    test(
      'a grouped list fetches every location, so no group is cut short',
      () async {
        var done = provider.fetchLocations(forceRefresh: true);
        service.pending[0].complete(const []);
        await done;
        expect(service.fetchCalls[0].limit, 30);

        provider.setGroupBy('parent');
        done = provider.fetchLocations(forceRefresh: true);
        service.pending[1].complete(const []);
        await done;
        expect(service.fetchCalls[1].limit, isNull);
      },
    );
  });

  group('overlapping fetches', () {
    test(
      'an older answer arriving last does not overwrite the newer one',
      () async {
        final older = provider.fetchLocations(
          searchQuery: 'wh',
          forceRefresh: true,
        );
        final newer = provider.fetchLocations(
          usages: ['transit'],
          forceRefresh: true,
        );

        // The newer answers first, the older (slow) one lands after it.
        service.pending[1].complete([
          _loc(2, 'Inter-company transit', 'transit'),
        ]);
        await newer;
        service.pending[0].complete([_loc(1, 'WH/Stock', 'internal')]);
        await older;

        expect(provider.locations.map((l) => l.name), [
          'Inter-company transit',
        ]);
        expect(provider.isLoading, isFalse);
      },
    );

    test(
      'an older answer does not end the loading of the newer fetch',
      () async {
        final older = provider.fetchLocations(forceRefresh: true);
        final newer = provider.fetchLocations(
          usages: ['transit'],
          forceRefresh: true,
        );

        service.pending[0].complete(const []);
        await older;
        expect(provider.isLoading, isTrue);

        service.pending[1].complete(const []);
        await newer;
        expect(provider.isLoading, isFalse);
      },
    );

    test(
      'a search typed while the list is loading is applied, not dropped',
      () async {
        final first = provider.fetchLocations(usages: ['internal']);
        // The first request is on its way when the search is typed.
        await pumpEventQueue();
        expect(service.pending, hasLength(1));
        final search = provider.fetchLocations(searchQuery: 'dock');

        service.pending[0].complete([_loc(1, 'WH/Stock', 'internal')]);
        await first;
        service.pending[1].complete([_loc(3, 'WH/Dock', 'internal')]);
        await search;

        expect(service.fetchCalls[1].search, 'dock');
        expect(provider.searchQuery, 'dock');
        expect(provider.locations.map((l) => l.name), ['WH/Dock']);
      },
    );

    test('a page answered after a new filter is dropped', () async {
      service.count = 60;
      final load = provider.fetchLocations(forceRefresh: true);
      service.pending[0].complete(
        List.generate(30, (i) => _loc(i, 'Loc $i', 'internal')),
      );
      await load;
      expect(provider.canGoToNextPage, isTrue);

      final page = provider.goToNextPage();
      final filter = provider.fetchLocations(
        usages: ['transit'],
        forceRefresh: true,
      );

      service.pending[2].complete([
        _loc(2, 'Inter-company transit', 'transit'),
      ]);
      await filter;
      service.pending[1].complete([_loc(99, 'Loc 31', 'internal')]);
      await page;

      expect(provider.locations.map((l) => l.name), ['Inter-company transit']);
      expect(provider.isLoading, isFalse);
    });
  });

  group('offline cache', () {
    test('only the default usage list is cached', () async {
      var done = provider.fetchLocations(forceRefresh: true);
      service.pending[0].complete([_loc(1, 'WH/Stock', 'internal')]);
      await done;
      expect(service.cached, hasLength(1));

      done = provider.fetchLocations(
        usages: ['internal', 'transit'],
        forceRefresh: true,
      );
      service.pending[1].complete([
        _loc(1, 'WH/Stock', 'internal'),
        _loc(2, 'Transit', 'transit'),
      ]);
      await done;
      expect(service.cached, hasLength(1));
    });
  });

  group('LocationService.buildDomain', () {
    test('defaults to internal locations', () {
      expect(LocationService.buildDomain(), [
        ['usage', '=', 'internal'],
      ]);
    });

    test('several usages, a parent and a search are all AND-ed', () {
      expect(
        LocationService.buildDomain(
          searchQuery: 'dock',
          usages: ['internal', 'transit'],
          parentId: 7,
        ),
        [
          [
            'usage',
            'in',
            ['internal', 'transit'],
          ],
          ['id', 'child_of', 7],
          '|',
          ['name', 'ilike', 'dock'],
          ['complete_name', 'ilike', 'dock'],
        ],
      );
    });

    test('no usages and no search is an empty domain', () {
      expect(LocationService.buildDomain(usages: const []), isEmpty);
    });
  });
}
