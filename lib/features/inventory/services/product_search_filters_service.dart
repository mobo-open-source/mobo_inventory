import '../../../core/odoo/odoo_search_filters.dart';
import '../../../core/services/odoo_session_manager.dart';

/// Reads the filters of Odoo's Inventory › Products search from the server.
///
/// The product list therefore offers the backend's own filters and domains, on
/// every release and with whichever modules are installed.
class ProductSearchFiltersService {
  /// Whether [filter] is Odoo's "Favorites" filter, which the app leaves out.
  ///
  /// The app's product list has no star to mark a favorite with.
  static bool isFavoritesFilter(OdooSearchFilter filter) =>
      filter.name == 'favorites' ||
      filter.domain.any(
        (term) =>
            term is List && term.isNotEmpty && term.first == 'is_favorite',
      );

  /// Odoo's Inventory › Products action.
  ///
  /// It supplies the search view and the default filter (`search_default_goods`
  /// on 18+, `search_default_consumable` before).
  static const String actionXmlId = 'stock.product_template_action_product';

  /// Fetches the filters; empty when Odoo sends no search view.
  Future<OdooSearchFilters> fetch() async {
    Object viewId = false;
    Object? actionContext;
    try {
      // `/web/action/load` also works for users who can't read
      // `ir.actions.act_window` or `ir.ui.view`.
      final action = await OdooSessionManager.safeCallRPC(
        '/web/action/load',
        'call',
        {'action_id': actionXmlId},
      );
      if (action is Map) {
        final searchView = action['search_view_id'];
        if (searchView is List && searchView.isNotEmpty) {
          if (searchView.first is int) viewId = searchView.first as int;
        } else if (searchView is int) {
          viewId = searchView;
        }
        actionContext = action['context'];
      }
    } catch (_) {
      // Odoo's default product search view has the same filters, only without a
      // default one.
    }

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'product.template',
      'method': 'get_views',
      'args': [],
      'kwargs': {
        'views': [
          [viewId, 'search'],
        ],
        'options': <String, dynamic>{},
      },
    });
    final views = result is Map ? result['views'] : null;
    final search = views is Map ? views['search'] : null;
    final arch = search is Map ? search['arch'] : null;
    if (arch is! String) return OdooSearchFilters.empty;

    final session = await OdooSessionManager.getCurrentSession();
    return OdooSearchFilters.parse(
      arch,
      uid: session?.userId,
      actionContext: actionContext,
    ).where((filter) => !isFavoritesFilter(filter));
  }
}
