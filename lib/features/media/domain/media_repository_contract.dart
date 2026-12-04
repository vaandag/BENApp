/// Server-side media operations used by profile and content features.
abstract interface class MediaRepositoryContract {
  Future<String> uploadAvatar({required String filePath});

  Future<String> uploadMemoryMedia({
    required String filePath,
    String? idempotencyKey,
  });
}
