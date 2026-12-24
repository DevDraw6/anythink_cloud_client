import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'page.dart';
import 'transport.dart';

/// Creates the files API. Internal.
AnythinkFiles createFiles(Transport transport) => AnythinkFiles._(transport);

/// A stored file's details.
final class AnythinkFile {
  /// Creates file details.
  const AnythinkFile({
    required this.id,
    required this.name,
    required this.size,
    required this.isPublic,
    this.type,
    this.cdnUrl,
  });

  /// Reads a file response.
  factory AnythinkFile.fromJson(Map<String, Object?> json) => AnythinkFile(
    id: (json['id']! as num).toInt(),
    name: json['original_file_name'] as String? ?? '',
    size: (json['file_size'] as num? ?? 0).toInt(),
    isPublic: json['is_public'] as bool? ?? false,
    type: json['file_type'] as String?,
    cdnUrl: json['cdn_url'] as String?,
  );

  /// File id. File fields on records take a list of these.
  final int id;

  /// Name the file was uploaded with.
  final String name;

  /// Size in bytes.
  final int size;

  /// Whether anyone can download it.
  final bool isPublic;

  /// File type reported by the server.
  final String? type;

  /// Permanent address of a public file.
  final String? cdnUrl;
}

/// Uploads, lists and links files.
final class AnythinkFiles {
  AnythinkFiles._(this._transport);

  /// Largest upload Anythink accepts.
  static const maxBytes = 50 * 1024 * 1024;

  final Transport _transport;

  /// Uploads [bytes] as [filename].
  ///
  /// Give [entity] and [field] together to apply a file field's own rules.
  Future<AnythinkFile> upload({
    required Uint8List bytes,
    required String filename,
    bool isPublic = false,
    int? folderId,
    String? entity,
    String? field,
  }) async {
    if (bytes.length > maxBytes) {
      throw ArgumentError('Files can be at most 50 MB');
    }
    final url = _transport.url('/files', {
      'isPublic': '$isPublic',
      if (folderId != null) 'folderId': '$folderId',
      'entityId': ?entity,
      'fieldName': ?field,
    });
    final response = await _transport.send(
      () => http.MultipartRequest('POST', url)
        ..files.add(
          http.MultipartFile.fromBytes('file', bytes, filename: filename),
        ),
    );
    return AnythinkFile.fromJson(jsonObject(response));
  }

  /// Lists files.
  Future<AnythinkPage<AnythinkFile>> list({
    String? search,
    int page = 1,
    int pageSize = 25,
  }) async => AnythinkPage.fromJson(
    jsonObject(
      await _transport.request(
        'GET',
        '/files',
        query: {'search': ?search, 'page': '$page', 'pageSize': '$pageSize'},
      ),
    ),
    AnythinkFile.fromJson,
  );

  /// Loads a file's details.
  Future<AnythinkFile> get(int id) async => AnythinkFile.fromJson(
    jsonObject(await _transport.request('GET', '/files/$id')),
  );

  /// Returns a link to a private file that works for a few minutes.
  ///
  /// The link needs no headers, so it can go straight into `Image.network`.
  Future<Uri> temporaryUrl(int id) async => Uri.parse(
    jsonObject(await _transport.request('GET', '/files/$id/url'))['url']!
        as String,
  );

  /// Deletes a file.
  Future<void> delete(int id) => _transport.request('DELETE', '/files/$id');
}
