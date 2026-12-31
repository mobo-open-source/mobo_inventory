import 'dart:convert';

import 'package:xml/xml.dart';

/// One `<filter>` of an Odoo search view that narrows the records.
///
/// These are the entries the web client lists under Filters. Group-bys, date
/// filters and hidden filters are not included.
class OdooSearchFilter {
  const OdooSearchFilter({
    required this.name,
    required this.label,
    required this.domain,
  });

  /// The filter's `name`, which an action's `search_default_<name>` turns on.
  final String name;

  /// What Odoo shows, in the user's language.
  final String label;

  final List<dynamic> domain;
}

/// The Filters of an Odoo search view, divided into sections by its separators,
/// and the ones its action turns on by default.
///
/// Read from the server rather than written into the app, so the list matches
/// the backend's on every release and with every module installed: Point of
/// Sale adds "Point of Sale", Rental "Rental", Website "Published".
class OdooSearchFilters {
  const OdooSearchFilters({required this.sections, this.defaults = const {}});

  /// A view without any filter.
  static const empty = OdooSearchFilters(sections: []);

  final List<List<OdooSearchFilter>> sections;

  /// Names of the filters the action turns on (`search_default_<name>`).
  final Set<String> defaults;

  Iterable<OdooSearchFilter> get all => sections.expand((s) => s);

  bool get isEmpty => sections.isEmpty;

  /// Keeps only the filters [keep] accepts.
  ///
  /// A section left empty is dropped, and so is a default no longer offered.
  OdooSearchFilters where(bool Function(OdooSearchFilter filter) keep) {
    final kept = [
      for (final section in sections) section.where(keep).toList(),
    ].where((section) => section.isNotEmpty).toList();
    final names = {for (final section in kept) ...section.map((f) => f.name)};
    return OdooSearchFilters(
      sections: kept,
      defaults: defaults.intersection(names),
    );
  }

  /// The domain of the filters named in [active], combined as Odoo's search
  /// does: filters of one section are alternatives (OR), and sections narrow
  /// each other (AND). Names not in the view are ignored.
  List<dynamic> domainFor(Set<String> active) {
    final result = <dynamic>[];
    for (final section in sections) {
      final on = [
        for (final filter in section)
          if (active.contains(filter.name)) filter.domain,
      ];
      if (on.isNotEmpty) result.addAll(OdooDomain.or(on));
    }
    return result;
  }

  /// Reads the filters of a search view's [arch], as `get_views` returns it,
  /// and its defaults from the action's [actionContext].
  ///
  /// A filter whose domain only the web client can evaluate, because it uses
  /// the date (`context_today()`) or the context, is left out rather than
  /// guessed. `uid` in a domain stands for the signed-in user, [uid].
  factory OdooSearchFilters.parse(
    String arch, {
    int? uid,
    Object? actionContext,
  }) {
    final sections = <List<OdooSearchFilter>>[];
    var current = <OdooSearchFilter>[];
    void endSection() {
      if (current.isNotEmpty) sections.add(current);
      current = [];
    }

    // Odoo's web client starts a new section at a separator, a field and a
    // group, so the filters on either side are never ORed together.
    void visit(XmlElement parent) {
      for (final node in parent.childElements) {
        switch (node.name.local) {
          case 'filter':
            final filter = _filter(node, uid);
            if (filter != null) current.add(filter);
          case 'group':
            endSection();
            visit(node);
            endSection();
          case 'separator':
          case 'field':
            endSection();
        }
      }
    }

    visit(XmlDocument.parse(arch).rootElement);
    endSection();

    final names = {for (final s in sections) ...s.map((f) => f.name)};
    return OdooSearchFilters(
      sections: sections,
      defaults: searchDefaults(actionContext).intersection(names),
    );
  }

  /// Reads one `<filter>` node, or returns null when it is hidden or has no
  /// domain the app can apply.
  static OdooSearchFilter? _filter(XmlElement node, int? uid) {
    if (_isHidden(node)) return null;
    // A group-by or a date filter is not a domain to apply.
    if ((node.getAttribute('context') ?? '').contains('group_by')) return null;
    if (node.getAttribute('date') != null) return null;

    final source = node.getAttribute('domain')?.trim() ?? '';
    if (source.isEmpty) return null;
    final List<dynamic> domain;
    try {
      domain = OdooDomain.parse(source, names: {if (uid != null) 'uid': uid});
    } on FormatException {
      return null;
    }

    final label = node.getAttribute('string') ?? node.getAttribute('help');
    final name = node.getAttribute('name') ?? label;
    if (name == null || label == null || label.trim().isEmpty) return null;
    return OdooSearchFilter(name: name, label: label.trim(), domain: domain);
  }

  /// Whether [node] is hidden: `invisible="1"` from Odoo 17 on, or
  /// `modifiers='{"invisible": true}'` as Odoo 16 sends it.
  static bool _isHidden(XmlElement node) {
    final invisible = node.getAttribute('invisible')?.trim();
    if (invisible != null &&
        !const {'', '0', 'False', 'false'}.contains(invisible)) {
      return true;
    }
    final modifiers = node.getAttribute('modifiers');
    if (modifiers != null && modifiers.isNotEmpty) {
      try {
        final decoded = jsonDecode(modifiers);
        if (decoded is Map && decoded['invisible'] == true) return true;
      } catch (_) {}
    }
    return false;
  }

  /// The filter names an action's context turns on, such as `goods` for
  /// `{"search_default_goods": 1, 'default_is_storable': True}`.
  ///
  /// [context] is the action's raw context (a string) or a decoded map.
  static Set<String> searchDefaults(Object? context) {
    const prefix = 'search_default_';
    bool on(String value) =>
        !const {'0', 'False', 'false', 'None', 'null', ''}.contains(value);
    if (context is Map) {
      return {
        for (final entry in context.entries)
          if (entry.key.toString().startsWith(prefix) &&
              on(entry.value.toString().trim()))
            entry.key.toString().substring(prefix.length),
      };
    }
    if (context is! String) return {};
    final pattern = RegExp('[\'"]$prefix(\\w+)[\'"]\\s*:\\s*([^,}]+)');
    return {
      for (final match in pattern.allMatches(context))
        if (on(match.group(2)!.trim())) match.group(1)!,
    };
  }
}

/// Parses Odoo domains from the Python literal a view holds, and combines them.
class OdooDomain {
  OdooDomain._();

  /// How many operands each domain operator takes.
  static const _arity = {'!': 1, '&': 2, '|': 2};

  /// Parses a domain written as a Python literal, such as `[('type', '=',
  /// 'consu'), ('active', '=', False)]`, into the JSON form RPC takes. Tuples
  /// become lists; [names] are the variables it may use (`uid`).
  ///
  /// Throws a [FormatException] for anything else: a call (`context_today()`),
  /// an attribute (`context.get(...)`) or an unknown name.
  static List<dynamic> parse(
    String source, {
    Map<String, Object?> names = const {},
  }) {
    final value = _PyLiteralParser(source, names).parse();
    if (value is! List) throw const FormatException('Not a list');
    for (final term in value) {
      final isLeaf = term is List && term.length == 3;
      final isOperator = term is String && _arity.containsKey(term);
      if (!isLeaf && !isOperator) {
        throw FormatException('Not a domain term: $term');
      }
    }
    return value;
  }

  /// Returns [domain] with its implicit ANDs written out, so it can be combined
  /// with another. Same as Odoo's `normalize_domain`.
  static List<dynamic> normalize(List<dynamic> domain) {
    if (domain.length <= 1) return domain;
    final result = <dynamic>[];
    var expected = 1;
    for (final term in domain) {
      if (expected == 0) {
        result.insert(0, '&');
        expected = 1;
      }
      if (term is List) {
        expected -= 1;
      } else {
        expected += (_arity[term] ?? 0) - 1;
      }
      result.add(term);
    }
    return result;
  }

  /// The domain of records matching any of [domains]. An empty domain matches
  /// everything, so the result does too.
  static List<dynamic> or(List<List<dynamic>> domains) {
    if (domains.any((d) => d.isEmpty)) return const [];
    if (domains.length == 1) return domains.single;
    return [
      for (var i = 1; i < domains.length; i++) '|',
      for (final domain in domains) ...normalize(domain),
    ];
  }
}

/// Parses the Python literals a domain is written in: lists, tuples, strings,
/// numbers, `True`, `False`, `None` and the given names.
class _PyLiteralParser {
  _PyLiteralParser(this._source, this._names);

  final String _source;
  final Map<String, Object?> _names;
  int _pos = 0;

  /// Parses the whole source as a single value.
  Object? parse() {
    final value = _value();
    _skipSpace();
    if (_pos != _source.length) _fail('Unexpected "${_source[_pos]}"');
    return value;
  }

  Never _fail(String message) => throw FormatException(message, _source, _pos);

  void _skipSpace() {
    while (_pos < _source.length && _source[_pos].trim().isEmpty) {
      _pos++;
    }
  }

  /// Parses the value at the current position.
  Object? _value() {
    _skipSpace();
    if (_pos >= _source.length) _fail('Unexpected end');
    final char = _source[_pos];
    if (char == '[') return _sequence(']');
    if (char == '(') return _sequence(')');
    if (char == "'" || char == '"') return _string(char);
    if (RegExp(r'[-+.\d]').hasMatch(char)) return _number();
    if (RegExp(r'[A-Za-z_]').hasMatch(char)) return _name();
    _fail('Unexpected "$char"');
  }

  /// Parses the items of a list or tuple, up to its [close] bracket.
  List<dynamic> _sequence(String close) {
    _pos++;
    final items = <dynamic>[];
    while (true) {
      _skipSpace();
      if (_pos >= _source.length) _fail('Unclosed "$close"');
      if (_source[_pos] == close) {
        _pos++;
        return items;
      }
      items.add(_value());
      _skipSpace();
      if (_pos < _source.length && _source[_pos] == ',') {
        _pos++;
      } else if (_pos >= _source.length || _source[_pos] != close) {
        _fail('Expected "," or "$close"');
      }
    }
  }

  String _string(String quote) {
    _pos++;
    final buffer = StringBuffer();
    while (_pos < _source.length) {
      final char = _source[_pos++];
      if (char == quote) return buffer.toString();
      if (char == r'\' && _pos < _source.length) {
        final escaped = _source[_pos++];
        buffer.write(switch (escaped) {
          'n' => '\n',
          't' => '\t',
          _ => escaped,
        });
      } else {
        buffer.write(char);
      }
    }
    _fail('Unclosed string');
  }

  num _number() {
    final match = RegExp(
      r'[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?',
    ).matchAsPrefix(_source, _pos);
    if (match == null) _fail('Bad number');
    _pos = match.end;
    return num.parse(match.group(0)!);
  }

  /// Parses `True`, `False`, `None` or one of the given names.
  Object? _name() {
    final match = RegExp(r'[A-Za-z_]\w*').matchAsPrefix(_source, _pos)!;
    _pos = match.end;
    final name = match.group(0)!;
    _skipSpace();
    // Only the web client can evaluate `context.get(...)` or `context_today()`.
    if (_pos < _source.length &&
        (_source[_pos] == '.' || _source[_pos] == '(')) {
      _fail('"$name" needs evaluating');
    }
    switch (name) {
      case 'True':
        return true;
      case 'False':
        return false;
      case 'None':
        return null;
    }
    if (!_names.containsKey(name)) _fail('Unknown name "$name"');
    return _names[name];
  }
}
