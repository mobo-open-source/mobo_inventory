import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/core/exceptions/odoo_error_mapper.dart';
import 'package:mobo_inv_app/core/services/error_manager.dart';
import 'package:odoo_rpc/odoo_rpc.dart';

/// An error as Odoo sends it, traceback included.
OdooException _odoo(String name, String message) => OdooException({
  'code': 200,
  'message': 'Odoo Server Error',
  'data': {
    'name': name,
    'message': message,
    'arguments': [message],
    'debug':
        'File "odoo/models.py", in read: self.env(context=ctx, user=uid)\n'
        'authentication model product.product not found',
  },
});

void main() {
  test('Odoo\'s own message for the user is shown as it is', () {
    final error = _odoo(
      'odoo.exceptions.UserError',
      'No stock.rule was found.',
    );
    expect(OdooErrorMapper.toUserMessage(error), 'No stock.rule was found.');
    expect(ErrorManager.analyzeError(error).type, ErrorType.server);
  });

  test('missing rights on a model are not a missing module', () {
    final error = _odoo(
      'odoo.exceptions.AccessError',
      'You are not allowed to access "Quants" (stock.quant) records.',
    );
    expect(ErrorManager.analyzeError(error).type, ErrorType.permission);
    expect(OdooErrorMapper.toUserMessage(error), startsWith('Access Denied'));
  });

  test('a deleted record is not a missing module', () {
    final error = _odoo(
      'odoo.exceptions.MissingError',
      'Record does not exist or has been deleted. (stock.picking model)',
    );
    expect(ErrorManager.analyzeError(error).type, ErrorType.server);
    expect(OdooErrorMapper.toUserMessage(error), contains('no longer exists'));
  });

  test('a missing model names the app it comes from', () {
    final error = _odoo('builtins.KeyError', 'mrp.production');
    final info = ErrorManager.analyzeError(error);
    expect(info.type, ErrorType.moduleNotInstalled);
    expect(info.moduleName, 'Manufacturing');
  });

  test('the traceback does not decide what went wrong', () {
    final error = _odoo('builtins.TypeError', 'unsupported operand');
    expect(
      OdooErrorMapper.toUserMessage(error),
      OdooErrorMapper.fallbackMessage,
    );
    expect(ErrorManager.analyzeError(error).type, ErrorType.server);
  });

  test('a missing key without a dot is not a model', () {
    final error = _odoo('builtins.KeyError', 'quantity');
    expect(ErrorManager.analyzeError(error).type, ErrorType.server);
  });
}
