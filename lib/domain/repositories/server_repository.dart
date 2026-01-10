import '../../data/datasources/server_discovery_datasource.dart';

abstract class ServerRepository {
  Stream<DiscoveredServer> get discoveredServers;
  Future<void> startDiscovery();
  Future<void> stopDiscovery();
  void dispose();
}

class ServerRepositoryImpl implements ServerRepository {
  final ServerDiscoveryDataSource _dataSource;
  ServerRepositoryImpl(this._dataSource);

  @override
  Stream<DiscoveredServer> get discoveredServers =>
      _dataSource.discoveredServers;

  @override
  Future<void> startDiscovery() => _dataSource.startDiscovery();

  @override
  Future<void> stopDiscovery() => _dataSource.stopDiscovery();

  @override
  void dispose() => _dataSource.dispose();
}
