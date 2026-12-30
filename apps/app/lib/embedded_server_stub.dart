class EmbeddedServer {
  bool get started => false;

  Future<String?> ensureStarted({
    required String baseUrl,
    required Future<bool> Function() healthy,
  }) async {
    return null;
  }

  void stop() {}
}
