/// A condition on one field, built with the static methods.
///
/// ```dart
/// orders.list(where: {
///   'status': Filter.isIn(['paid', 'shipped']),
///   'total': Filter.gte(10) & Filter.lt(100),
/// });
/// ```
///
/// Conditions on different fields must all match. Anythink has no OR across
/// fields; [Filter.isIn] is the only OR, and works within one field.
final class Filter {
  const Filter._(this._parts);

  /// Equal to [value]. Case-sensitive for text.
  factory Filter.eq(Object value) {
    final text = _text(value);
    if (_looksLikeOperator.hasMatch(text)) {
      throw ArgumentError.value(
        value,
        'value',
        'Anythink would read this text as a filter operator',
      );
    }
    return Filter._([text]);
  }

  /// Not equal to [value]. Empty fields never match.
  factory Filter.notEq(Object value) => Filter._(['!${_text(value)}']);

  /// Greater than [value].
  factory Filter.gt(Object value) => Filter._(['GT:${_text(value)}']);

  /// Greater than or equal to [value].
  factory Filter.gte(Object value) => Filter._(['GTE:${_text(value)}']);

  /// Less than [value].
  factory Filter.lt(Object value) => Filter._(['LT:${_text(value)}']);

  /// Less than or equal to [value].
  factory Filter.lte(Object value) => Filter._(['LTE:${_text(value)}']);

  /// Contains [text], ignoring case.
  factory Filter.contains(String text) => Filter._(['C:$text']);

  /// Does not contain [text], ignoring case.
  factory Filter.notContains(String text) => Filter._(['NC:$text']);

  /// Starts with [text], ignoring case.
  factory Filter.startsWith(String text) => Filter._(['SW:$text']);

  /// Ends with [text], ignoring case.
  factory Filter.endsWith(String text) => Filter._(['EW:$text']);

  /// Equal to any of [values]. They cannot contain commas.
  factory Filter.isIn(Iterable<Object> values) {
    final texts = values.map(_text).toList();
    if (texts.isEmpty) throw ArgumentError('isIn needs at least one value');
    texts.forEach(_rejectComma);
    return Filter._(['IN:${texts.join(',')}']);
  }

  /// The field has no value.
  factory Filter.isEmpty() => const Filter._(['NULL:']);

  /// The field has a value.
  factory Filter.isNotEmpty() => const Filter._(['NNULL:']);

  static final _looksLikeOperator = RegExp(
    r'^(!|(GTE?|LTE?|N?C|SW|EW|IN|N?NULL|(NOT_)?EXISTS):)',
    caseSensitive: false,
  );

  final List<String> _parts;

  /// Both conditions must match. Use it for ranges.
  Filter operator &(Filter other) {
    final parts = [..._parts, ...other._parts];
    for (final part in parts) {
      if (part.startsWith('IN:')) {
        throw ArgumentError('isIn cannot be combined with another condition');
      }
      _rejectComma(part);
    }
    return Filter._(parts);
  }

  /// The query-string value.
  String toQueryValue() => _parts.join(',');

  static String _text(Object value) =>
      value is DateTime ? value.toUtc().toIso8601String() : '$value';

  static void _rejectComma(String text) {
    if (text.contains(',')) {
      throw ArgumentError.value(text, 'value', 'Commas separate conditions');
    }
  }
}
