import '../../../core/network/api_client.dart';
import '../domain/progression_preview.dart';
import '../domain/progression_repository_contract.dart';

final class ApiProgressionRepository implements ProgressionRepositoryContract {
  ApiProgressionRepository(this._api);

  final ApiClient _api;

  @override
  Future<ProgressionPreview> getProgression() async {
    final result = await _api.get('rank');
    if (result is! Map ||
        result['xp'] is! num ||
        result['level'] is! num ||
        result['badges'] is! List) {
      throw const FormatException('BEN ilerleme özeti geçersiz.');
    }
    return ProgressionPreview.fromJson(Map<String, dynamic>.from(result));
  }
}
