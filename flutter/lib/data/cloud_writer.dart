// The write side of the cloud, and what it is allowed to touch.
const writableCollections = {'pharmacy_invoices', 'pharmacy_moves', 'pharmacy_stock', 'pharmacy_products', 'pharmacy_log'};

/// Throws unless [path] is one document of a writable collection. Ids starting
/// with `_` are settings documents and are never written.
void checkWritePath(String path) {
  final parts = path.split('/');
  if (parts.length != 2 || !writableCollections.contains(parts[0]) || parts[1].isEmpty || parts[1].startsWith('_')) {
    throw ArgumentError('write refused: $path');
  }
}

abstract class CloudWriter {
  /// One WriteBatch. Completes when the server has accepted it, which may be
  /// long after the call when there is no network. Throws RemoteError.
  Future<void> commit(List<Map<String, dynamic>> writes);
}
