import 'dart:io';

/// Device media-selection boundary used by Memory creation.
abstract interface class MediaCaptureContract {
  Future<File?> takePhoto();
  Future<File?> pickPhotoFromGallery();
  Future<File?> recordVideo();
  Future<File?> pickVideoFromGallery();
  Future<File?> pickAudioFromDevice();

  /// Restores a photo or video lost when Android recreated the app activity.
  /// Returns null when no recoverable selection exists or on other platforms.
  Future<({File file, bool isVideo})?> retrieveLostMedia();
}
