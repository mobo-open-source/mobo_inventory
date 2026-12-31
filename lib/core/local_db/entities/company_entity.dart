import 'package:isar_community/isar.dart';

part 'company_entity.g.dart';

/// A company the user may access, stored for offline use.
@Collection()
class CompanyEntity {
  Id id = Isar.autoIncrement;

  @Index(unique: true, replace: true)
  late int companyId;

  @Index()
  late String name;

  /// Lower-case copy of [name].
  late String nameLower;

  CompanyEntity();

  /// Builds an entity from an Odoo `{'id': ..., 'name': ...}` map.
  CompanyEntity.fromMap(Map<String, dynamic> map) {
    companyId = map['id'] as int;
    name = (map['name']?.toString() ?? '').trim();
    nameLower = name.toLowerCase();
  }

  /// Returns the `{'id': ..., 'name': ...}` map the company screens use.
  Map<String, dynamic> toMap() => {'id': companyId, 'name': name};
}
