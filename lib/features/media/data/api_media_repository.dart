import 'dart:io';

import '../../../core/network/api_client.dart';
import '../domain/media_repository_contract.dart';

/// BEN API adapter for authenticated avatar uploads.
final class ApiMediaRepository implements MediaRepositoryContract {
  const ApiMediaRepository(this._api);

  final ApiClient _api;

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
