/// A protected media URL resolved against BEN's configured API origin.
final class ProtectedMediaRequest {
  const ProtectedMediaRequest({
    required this.uri,
    required this.headers,
  });

  final Uri uri;
  final Map<String, String> headers;
}

/// Server-side media operations used by profile and content features.
abstract interface class MediaRepositoryContract {
  /// Resolves a stored media URL into a safe, authenticated media request.
  ///
  /// Presentation layers should use this instead of depending on ApiClient.
  ProtectedMediaRequest resolveProtectedMedia(String storedUrl);

  Future<String> uploadAvatar({required String filePath});

  Future<String> uploadMemoryMedia({
    required String filePath,
    String? idempotencyKey,
  });
}
