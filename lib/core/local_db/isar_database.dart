import 'package:isar_community/isar.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:async';

import 'entities/company_entity.dart';

/// Opens the Isar database that holds the offline company list.
class IsarDatabase {
  IsarDatabase._();
  static Future<Isar>? _instance;

  /// Returns the open database, opening it on the first call.
  ///
  /// Concurrent callers share one opening, as Isar refuses a second one. A
  /// failed opening is tried again on the next call.
  static Future<Isar> instance() =>
      _instance ??= _open().catchError((Object error) {
        _instance = null;
        throw error;
      });

  static Future<Isar> _open() async {
    final dir = await getApplicationDocumentsDirectory();
    return Isar.open(
      [CompanyEntitySchema],
      directory: dir.path,
      inspector: false,
    );
  }
}
