import 'dart:io';

/// Device media-selection boundary used by Memory creation.
abstract interface class MediaCaptureContract {
  Future<File?> takePhoto();
  Future<File?> pickPhotoFromGallery();
  Future<File?> recordVideo();
  Future<File?> pickVideoFromGallery();
  Future<File?> pickAudioFromDevice();
}
