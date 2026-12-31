import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/core/odoo/odoo_search_filters.dart';
import 'package:mobo_inv_app/features/inventory/services/product_search_filters_service.dart';

/// Inventory › Products' search view as `get_views` returns it on Odoo 19/20
/// with Point of Sale, Rental, Expenses and Website installed: the filters of
/// the Filters menu in the screenshot, plus the hidden activity filters and
/// the group-bys Odoo also keeps in the view.
const _odooArch = '''
<search string="Product">
  <field name="name" string="Product"/>
  <field name="categ_id" filter_domain="[('categ_id', 'child_of', raw_value)]"/>
  <separator/>
  <filter string="Goods" name="goods" domain="[('type', '=', 'consu')]"/>
  <filter string="Services" name="services" domain="[('type','=','service')]"/>
  <filter string="Combo" name="combo" domain="[('type', '=', 'combo')]"/>
  <separator/>
  <filter string="Favorites" name="favorites" domain="[('is_favorite', '=', True)]"/>
  <filter string="Published" name="published" domain="[('is_published', '=', True)]"/>
  <separator/>
  <filter name="is_storable" string="Tracked Stock" domain="[('is_storable','=',True)]"/>
  <separator/>
  <filter string="Sales" name="filter_to_sell" domain="[('sale_ok','=',True)]"/>
  <filter string="Point of Sale" name="filter_to_availabe_pos" domain="[('available_in_pos', '=', True)]"/>
  <filter string="Rental" name="filter_to_rent" domain="[('rent_ok', '=', True)]"/>
  <filter string="Expenses" name="filter_to_expense" domain="[('can_be_expensed', '=', True)]"/>
  <filter string="Purchase" name="filter_to_purchase" domain="[('purchase_ok', '=', True)]"/>
  <separator/>
  <filter invisible="1" string="My Activities" name="filter_activities_my" domain="[('activity_user_id', '=', uid)]"/>
  <separator invisible="1"/>
  <filter invisible="1" string="Late Activities" name="activities_overdue" domain="[('my_activity_date_deadline', '&lt;', context_today().strftime('%Y-%m-%d'))]"/>
  <separator/>
  <filter string="Warnings" name="activities_exception" domain="[('activity_exception_decoration', '!=', False)]"/>
  <separator/>
  <filter string="Archived" name="inactive" domain="[('active','=',False)]"/>
  <group>
    <filter string="Product Type" name="group_by_type" context="{'group_by':'type'}"/>
    <filter string="Product Category" name="group_by_categ_id" context="{'group_by':'categ_id'}"/>
  </group>
</search>
''';

void main() {
  group('OdooSearchFilters.parse', () {
    test('lists the Filters menu, in its sections', () {
      final filters = OdooSearchFilters.parse(_odooArch, uid: 2);

      expect(
        [
          for (final section in filters.sections)
            [for (final filter in section) filter.label],
        ],
        [
          ['Goods', 'Services', 'Combo'],
          ['Favorites', 'Published'],
          ['Tracked Stock'],
          ['Sales', 'Point of Sale', 'Rental', 'Expenses', 'Purchase'],
          ['Warnings'],
          ['Archived'],
        ],
      );
      // No category list: Odoo's Filters have none.
      expect(filters.all.map((f) => f.label), isNot(contains('Furniture')));
    });

    test('keeps each filter\'s own domain, as RPC takes it', () {
      final filters = OdooSearchFilters.parse(_odooArch);
      final byName = {for (final f in filters.all) f.name: f.domain};

      expect(byName['goods'], [
        ['type', '=', 'consu'],
      ]);
      expect(byName['activities_exception'], [
        ['activity_exception_decoration', '!=', false],
      ]);
      expect(byName['inactive'], [
        ['active', '=', false],
      ]);
    });

    test('leaves out hidden filters, group-bys and date filters', () {
      final filters = OdooSearchFilters.parse('''
<search>
  <filter string="Shown" name="shown" domain="[('a', '=', 1)]"/>
  <filter string="Hidden" name="hidden" invisible="1" domain="[('a', '=', 2)]"/>
  <filter string="Odoo 16 hidden" name="old_hidden" modifiers='{"invisible": true}' domain="[('a', '=', 3)]"/>
  <filter string="By type" name="by_type" context="{'group_by': 'type'}"/>
  <filter string="Created" name="created" date="create_date"/>
  <filter string="No domain" name="nothing" context="{'search_location': 1}"/>
</search>''');

      expect(filters.all.map((f) => f.name), ['shown']);
    });

    test('a domain only the web client can evaluate is left out', () {
      final filters = OdooSearchFilters.parse('''
<search>
  <filter string="Mine" name="mine" domain="[('user_id', '=', uid)]"/>
  <filter string="Catalog" name="catalog" domain="[('id', 'in', context.get('ids'))]"/>
  <filter string="Late" name="late" domain="[('date', '&lt;', context_today())]"/>
</search>''', uid: 7);

      expect(filters.all.map((f) => f.name), ['mine']);
      expect(filters.all.single.domain, [
        ['user_id', '=', 7],
      ]);
      // Without a signed-in user `uid` is unknown too.
      expect(
        OdooSearchFilters.parse(
          '<search><filter string="Mine" name="mine" '
          'domain="[(\'user_id\', \'=\', uid)]"/></search>',
        ).isEmpty,
        true,
      );
    });

    test('a field or a group ends a section, as a separator does', () {
      final filters = OdooSearchFilters.parse('''
<search>
  <filter string="A" name="a" domain="[('a', '=', 1)]"/>
  <field name="name"/>
  <filter string="B" name="b" domain="[('b', '=', 1)]"/>
  <group><filter string="C" name="c" domain="[('c', '=', 1)]"/></group>
  <filter string="D" name="d" domain="[('d', '=', 1)]"/>
</search>''');

      expect(filters.sections.map((s) => s.map((f) => f.name).toList()), [
        ['a'],
        ['b'],
        ['c'],
        ['d'],
      ]);
    });

    test('the action\'s search defaults are the default filters', () {
      // Odoo 18+: Goods. A default naming no visible filter is dropped.
      expect(
        OdooSearchFilters.parse(
          _odooArch,
          actionContext:
              '{"search_default_goods": 1, \'default_is_storable\': True, '
              '"search_default_gone": 1}',
        ).defaults,
        {'goods'},
      );
    });
  });

  group('OdooSearchFilters.where', () {
    test('the product list leaves out Favorites, which it has no star for', () {
      final filters = OdooSearchFilters.parse(
        _odooArch,
        uid: 2,
        actionContext: {'search_default_goods': 1},
      ).where((f) => !ProductSearchFiltersService.isFavoritesFilter(f));

      expect(filters.all.map((f) => f.label), isNot(contains('Favorites')));
      expect(filters.sections[1].map((f) => f.label), ['Published']);
      expect(filters.defaults, {'goods'});
    });

    test('a section left empty goes, and so does its default', () {
      final filters = OdooSearchFilters.parse(
        _odooArch,
        uid: 2,
        actionContext: {'search_default_is_storable': 1},
      ).where((f) => f.name != 'is_storable');

      expect(filters.sections.map((s) => s.first.label), [
        'Goods',
        'Favorites',
        'Sales',
        'Warnings',
        'Archived',
      ]);
      expect(filters.defaults, isEmpty);
    });
  });

  group('OdooSearchFilters.searchDefaults', () {
    test('reads them from the raw context or a decoded one', () {
      // Odoo 16/17's Inventory › Products.
      expect(
        OdooSearchFilters.searchDefaults(
          "{'search_default_consumable': 1, 'default_detailed_type': 'product'}",
        ),
        {'consumable'},
      );
      expect(
        OdooSearchFilters.searchDefaults({
          'search_default_goods': 1,
          'search_default_off': 0,
          'default_is_storable': true,
        }),
        {'goods'},
      );
      expect(
        OdooSearchFilters.searchDefaults("{'search_default_x': False}"),
        isEmpty,
      );
      expect(OdooSearchFilters.searchDefaults(null), isEmpty);
    });
  });

  group('OdooSearchFilters.domainFor', () {
    final filters = OdooSearchFilters.parse(_odooArch);

    test('ORs a section\'s filters and ANDs the sections', () {
      expect(filters.domainFor({'goods', 'services', 'filter_to_sell'}), [
        '|',
        ['type', '=', 'consu'],
        ['type', '=', 'service'],
        ['sale_ok', '=', true],
      ]);
    });

    test('nothing chosen adds nothing; unknown names are ignored', () {
      expect(filters.domainFor({}), isEmpty);
      expect(filters.domainFor({'furniture'}), isEmpty);
    });
  });

  group('OdooDomain', () {
    test('parses the literals a domain is written in', () {
      expect(
        OdooDomain.parse(
          "['|', ('state', 'in', ('draft', 'sent')), "
          "('qty', '>', -1.5), ('x', '=', None), ('n', '!=', \"it's\")]",
        ),
        [
          '|',
          [
            'state',
            'in',
            ['draft', 'sent'],
          ],
          ['qty', '>', -1.5],
          ['x', '=', null],
          ['n', '!=', "it's"],
        ],
      );
      expect(OdooDomain.parse(r"[('name', '=', 'a\'b')]"), [
        ['name', '=', "a'b"],
      ]);
      expect(OdooDomain.parse('[]'), isEmpty);
    });

    test('rejects what is not a plain domain', () {
      for (final source in [
        "[('date', '<', context_today())]",
        "[('id', 'in', context.get('ids'))]",
        "[('user_id', '=', uid)]",
        "[('a', '=')]",
        "('a', '=', 1)",
        "[('a', '=', 1)",
        "['^', ('a', '=', 1)]",
      ]) {
        expect(
          () => OdooDomain.parse(source),
          throwsFormatException,
          reason: source,
        );
      }
    });

    test('ORing writes out the implicit ANDs first', () {
      expect(
        OdooDomain.or([
          [
            ['type', '=', 'service'],
            ['invoice_policy', '=', 'order'],
          ],
          [
            ['type', '=', 'combo'],
          ],
        ]),
        [
          '|',
          '&',
          ['type', '=', 'service'],
          ['invoice_policy', '=', 'order'],
          ['type', '=', 'combo'],
        ],
      );
      // An empty domain is "everything", so the OR is too.
      expect(
        OdooDomain.or([
          [],
          [
            ['a', '=', 1],
          ],
        ]),
        isEmpty,
      );
    });
  });
}
