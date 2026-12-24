/// One page of results.
final class AnythinkPage<T> {
  /// Creates a page.
  const AnythinkPage({
    required this.items,
    required this.page,
    required this.pageSize,
    required this.totalItems,
    required this.hasNextPage,
  });

  /// Reads Anythink's list envelope.
  factory AnythinkPage.fromJson(
    Map<String, Object?> json,
    T Function(Map<String, Object?>) fromJson,
  ) => AnythinkPage(
    items: [
      for (final item in json['items']! as List<Object?>)
        fromJson(item! as Map<String, Object?>),
    ],
    page: (json['page'] as num? ?? 1).toInt(),
    pageSize: (json['page_size'] as num? ?? 0).toInt(),
    totalItems: (json['total_items'] as num? ?? 0).toInt(),
    hasNextPage: json['has_next_page'] as bool? ?? false,
  );

  /// The items on this page.
  final List<T> items;

  /// Page number, starting at 1.
  final int page;

  /// Items requested per page.
  final int pageSize;

  /// Matching items across every page.
  final int totalItems;

  /// Whether there is another page after this one.
  final bool hasNextPage;
}
