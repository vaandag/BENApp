import 'progression_preview.dart';

/// Reads the authenticated account's XP, level and badge progression.
abstract interface class ProgressionRepositoryContract {
  Future<ProgressionPreview> getProgression();
}
