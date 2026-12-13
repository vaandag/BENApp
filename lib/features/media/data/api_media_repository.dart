import 'dart:io';

import '../../../core/network/api_client.dart';
import '../domain/media_repository_contract.dart';

/// BEN API adapter for authenticated avatar uploads.
final class ApiMediaRepository implements MediaRepositoryContract {
  const ApiMediaRepository(this._api);

  static const int maxMemoryMediaBytes = 100 * 1024 * 1024;
  static const int maxImageBytes = 15 * 1024 * 1024;
  static const int maxAudioBytes = 25 * 1024 * 1024;

  final ApiClient _api;

  @override
  ProtectedMediaRequest resolveProtectedMedia(String storedUrl) {
    return ProtectedMediaRequest(
      uri: _api.resolveMediaUri(storedUrl),
      headers: Map<String, String>.unmodifiable(_api.authorizationHeaders),
    );
  }

  @override
  Future<String> uploadMemoryMedia({
    required String filePath,
    String? idempotencyKey,
  }) async {
    final normalized = filePath.trim();
    if (normalized.isEmpty) {
      throw ArgumentError('Anı medya dosyasının yolu gerekli.');
    }
    final file = File(normalized);
    if (!await file.exists()) {
      throw FileSystemException('Anı medya dosyası bulunamadı.', normalized);
    }
    final size = await file.length();
    if (size <= 0) {
      throw FileSystemException('Anı medya dosyası boş.', normalized);
    }
    final extension = normalized.split('.').last.toLowerCase();
    final maxBytes = switch (extension) {
      'jpg' || 'jpeg' || 'png' || 'webp' => maxImageBytes,
      'mp3' || 'm4a' || 'aac' || 'wav' || 'ogg' || 'flac' => maxAudioBytes,
      _ => maxMemoryMediaBytes,
    };
    if (size > maxBytes) {
      final limitMb = maxBytes ~/ (1024 * 1024);
      throw FileSystemException(
        'Bu medya dosyası en fazla $limitMb MB olabilir.',
        normalized,
      );
    }
    final url = await _api.uploadFile(
      normalized,
      field: 'media',
      endpoint: 'uploads/media',
      idempotencyKey: idempotencyKey,
    );
    if (url.trim().isEmpty) {
      throw const FormatException('Medya yüklemesi geçerli adres döndürmedi.');
    }
    return url;
  }

  @override
  Future<String> uploadAvatar({required String filePath}) async {
    final normalized = filePath.trim();
    if (normalized.isEmpty) {
      throw ArgumentError('Avatar dosyasının yolu gerekli.');
    }
    final file = File(normalized);
    if (!await file.exists()) {
      throw const FileSystemException('Avatar dosyası bulunamadı.');
    }
    final url = await _api.uploadFile(
      normalized,
      field: 'avatar',
      endpoint: 'uploads/avatar',
    );
    if (url.trim().isEmpty) {
      throw const FormatException('Avatar yüklemesi geçerli adres döndürmedi.');
    }
    return url;
  }
}
