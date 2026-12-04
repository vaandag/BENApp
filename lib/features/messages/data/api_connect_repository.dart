import '../../../core/network/api_client.dart';
import '../domain/connect_repository_contract.dart';

/// Existing API adapter. Endpoint names and payloads remain backward compatible.
final class ApiConnectRepository implements ConnectRepositoryContract {
  const ApiConnectRepository(this._api);
  final ApiClient _api;

  @override
  Future<dynamic> get(String endpoint, {Map<String, String>? query}) =>
      _api.get(endpoint, query: query);

  @override
  Future<dynamic> post(String endpoint, {Object? body}) =>
      _api.post(endpoint, body: body);

  @override
  Future<dynamic> delete(String endpoint) => _api.delete(endpoint);
}
