import 'dart:io';

import '../domain/media_capture_contract.dart';

import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

class DeviceMediaCapture implements MediaCaptureContract {
  final ImagePicker _picker = ImagePicker();

  @override
  Future<File?> takePhoto() async {
    final XFile? picked = await _picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 78,
    );

    if (picked == null) {
      return null;
    }

    return _persistPickedFile(picked);
  }

  @override
  Future<File?> pickPhotoFromGallery() async {
    final XFile? picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 78,
    );

    if (picked == null) {
      return null;
    }

    return _persistPickedFile(picked);
  }

  @override
  Future<File?> recordVideo() async {
    final XFile? picked = await _picker.pickVideo(
      source: ImageSource.camera,
      maxDuration: const Duration(
        minutes: 5,
      ),
    );

    if (picked == null) {
      return null;
    }

    return _persistPickedFile(picked);
  }

  @override
  Future<File?> pickVideoFromGallery() async {
    final XFile? picked = await _picker.pickVideo(
      source: ImageSource.gallery,
      maxDuration: const Duration(
        minutes: 5,
      ),
    );

    if (picked == null) {
      return null;
    }

    return _persistPickedFile(picked);
  }

  @override
  Future<({File file, bool isVideo})?> retrieveLostMedia() async {
    // image_picker exposes lost-activity recovery only on Android.
    if (!Platform.isAndroid) return null;

    final response = await _picker.retrieveLostData();
    if (response.isEmpty) return null;
    if (response.exception != null) throw response.exception!;

    final files = response.files;
    final picked = files != null && files.isNotEmpty
        ? files.first
        : response.file;
    if (picked == null) return null;

    final file = await _persistPickedFile(picked);
    final name = picked.name.toLowerCase();
    final isVideo = <String>{
      'mp4', 'mov', 'm4v', 'avi', 'mkv', 'webm', '3gp',
    }.any((extension) => name.endsWith('.$extension'));

    return (file: file, isVideo: isVideo);
  }

  @override
  Future<File?> pickAudioFromDevice() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['mp3', 'm4a', 'aac', 'wav', 'ogg', 'flac'],
    );
    final pickedPath = picked?.path;
    if (pickedPath == null || pickedPath.isEmpty) return null;
    final source = File(pickedPath);
    if (!await source.exists()) {
      throw const FileSystemException('Seçilen ses dosyası bulunamadı.');
    }
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory('${documents.path}/ben_media');
    await directory.create(recursive: true);
    final extension = (picked?.extension ?? 'mp3').toLowerCase();
    final destination = File(
      '${directory.path}/audio_${DateTime.now().microsecondsSinceEpoch}.$extension',
    );
    return source.copy(destination.path);
  }

  Future<File> _persistPickedFile(XFile picked) async {
    final source = File(picked.path);
    if (!await source.exists()) {
      throw const FileSystemException('Seçilen medya dosyası bulunamadı.');
    }

    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory('${documents.path}/ben_media');
    await directory.create(recursive: true);

    final extension = picked.path.contains('.')
        ? picked.path.split('.').last.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')
        : '';
    final suffix = extension.isEmpty ? '' : '.$extension';
    final destination = File(
      '${directory.path}/media_${DateTime.now().microsecondsSinceEpoch}$suffix',
    );
    return source.copy(destination.path);
  }
}