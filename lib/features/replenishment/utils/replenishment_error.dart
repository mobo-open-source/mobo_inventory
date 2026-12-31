import '../../../core/exceptions/odoo_error_mapper.dart';

/// Why ordering, automating or snoozing an orderpoint failed, in words for the
/// user.
///
/// Odoo's `action_replenish` (17 to 19) re-raises a procurement `UserError`,
/// such as a missing rule or vendor price, as a `RedirectWarning`, whose own
/// sentence is shown (see [OdooErrorMapper.businessMessage]).
class ReplenishmentError {
  const ReplenishmentError({required this.message});

  /// The reason to show: Odoo's own message where there is one.
  final String message;

  factory ReplenishmentError.from(Object error) =>
      ReplenishmentError(message: OdooErrorMapper.toUserMessage(error));
}
