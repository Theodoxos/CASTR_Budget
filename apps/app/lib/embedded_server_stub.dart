class EmbeddedServer {
  bool get started => false;

  Future<String?> ensureStarted({
    required String baseUrl,
    required Future<bool> Function() healthy,
    Future<String?> Function()? healthDataDir,
    void Function(String baseUrl)? onBound,
  }) async {
    return null;
  }

  void stop() {}
}
