import 'filter.dart';
import 'page.dart';
import 'transport.dart';

/// Creates a collection. Internal.
AnythinkCollection<T> createCollection<T>(
  Transport transport,
  String entity,
  T Function(Map<String, Object?>) fromJson,
  Set<String>? fields,
) => AnythinkCollection._(transport, entity, fromJson, fields);

/// Reads and writes the records of one entity.
final class AnythinkCollection<T> {
  AnythinkCollection._(
    this._transport,
    this.entity,
    this._fromJson,
    this._fields,
  );

  final Transport _transport;

  /// Entity name, such as `orders`.
  final String entity;

  final T Function(Map<String, Object?>) _fromJson;
  final Set<String>? _fields;

  String get _path => '/entities/${Uri.encodeComponent(entity)}/items';

  /// Loads one page of records.
  ///
  /// Anythink ignores filters on fields it does not know, so a typo returns
  /// *every* record. Give the collection its field names and this throws
  /// instead.
  Future<AnythinkPage<T>> list({
    Map<String, Filter> where = const {},
    List<String>? select,
    String? sortBy,
    bool descending = false,
    int page = 1,
    int pageSize = 25,
  }) async {
    RangeError.checkValueInInterval(pageSize, 1, 1000, 'pageSize');
    for (final name in [...where.keys, ?sortBy]) {
      _checkField(name);
    }
    final response = await _transport.request(
      'GET',
      _path,
      query: {
        for (final MapEntry(:key, :value) in where.entries)
          key: value.toQueryValue(),
        if (select != null) 'fields': select.join(','),
        'sortBy': ?sortBy,
        if (descending) 'sortDirection': 'desc',
        'page': '$page',
        'pageSize': '$pageSize',
      },
    );
    return AnythinkPage.fromJson(jsonObject(response), _fromJson);
  }

  /// Streams every matching record, loading pages as they are needed.
  ///
  /// Pages are numbered, so records added or removed meanwhile can be missed
  /// or repeated.
  Stream<T> all({
    Map<String, Filter> where = const {},
    List<String>? select,
    String? sortBy,
    bool descending = false,
    int pageSize = 100,
  }) async* {
    for (var number = 1; ; number++) {
      final result = await list(
        where: where,
        select: select,
        sortBy: sortBy,
        descending: descending,
        page: number,
        pageSize: pageSize,
      );
      yield* Stream.fromIterable(result.items);
      if (!result.hasNextPage) return;
    }
  }

  /// Loads one record.
  Future<T> get(int id) async =>
      _fromJson(jsonObject(await _transport.request('GET', '$_path/$id')));

  /// Creates a record and returns it.
  ///
  /// When the response has no body, the new record is loaded from its
  /// `Location` header, which needs read permission.
  Future<T> create(Map<String, Object?> data) async {
    final response = await _transport.request('POST', _path, body: data);
    if (response.body.trimLeft().startsWith('{')) {
      return _fromJson(jsonObject(response));
    }
    final id = int.tryParse(
      Uri.parse(response.headers['location'] ?? '').pathSegments.lastOrNull ??
          '',
    );
    if (id == null) {
      throw const FormatException(
        'The record was created, but the response did not identify it',
      );
    }
    return get(id);
  }

  /// Creates several records in one request.
  Future<List<T>> createMany(List<Map<String, Object?>> records) async {
    final response = await _transport.request(
      'POST',
      '$_path/bulk',
      body: records,
    );
    return jsonObjects(response).map(_fromJson).toList();
  }

  /// Changes the given fields and leaves the others as they are.
  Future<void> update(int id, Map<String, Object?> changes) =>
      _transport.request('PUT', '$_path/$id', body: changes);

  /// Deletes a record. Succeeds even if it is already gone.
  Future<void> delete(int id) => _transport.request('DELETE', '$_path/$id');

  /// Deletes several records in one request.
  Future<void> deleteMany(List<int> ids) =>
      _transport.request('POST', '$_path/delete-many', body: ids);

  void _checkField(String name) {
    final fields = _fields;
    if (fields == null || fields.contains(name) || _builtIn.contains(name)) {
      return;
    }
    throw ArgumentError.value(
      name,
      'field',
      'Not a field of "$entity". Known fields: ${fields.join(', ')}',
    );
  }

  static const _builtIn = {'id', 'locked', 'created_at', 'updated_at'};
}
