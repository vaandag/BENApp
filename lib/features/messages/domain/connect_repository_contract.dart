/// Transport boundary for BEN Connect messaging and people discovery.
abstract interface class ConnectRepositoryContract {
  Future<dynamic> get(String endpoint, {Map<String, String>? query});
  Future<dynamic> post(String endpoint, {Object? body});
  Future<dynamic> delete(String endpoint);
}
