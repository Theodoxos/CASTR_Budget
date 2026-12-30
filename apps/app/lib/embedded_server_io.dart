import 'dart:async';
import 'dart:io';

class LocatedServer {
  const LocatedServer({
    required this.executable,
    required this.dataDirectory,
    required this.fromSourceTree,
  });

  final String executable;
  final String dataDirectory;
  final bool fromSourceTree;
}

class EmbeddedServer {
  Process? _process;

  bool get started => _process != null;

  Future<String?> ensureStarted({
    required String baseUrl,
    required Future<bool> Function() healthy,
    Future<String?> Function()? healthDataDir,
    void Function(String baseUrl)? onBound,
  }) async {
    final origin = Uri.tryParse(baseUrl);
    if (origin == null || !_isLoopback(origin.host)) {
      return null;
    }
    final located = locateBudgetServer(
      resolvedExecutable: Platform.resolvedExecutable,
      exists: (path) => File(path).existsSync(),
      pathSeparator: Platform.pathSeparator,
      serverFileName: Platform.isWindows ? 'server.exe' : 'server',
      bundledDataDirectory: bundledDataDirectory(),
    );
    if (located == null) {
      return null;
    }
    if (await _healthUsesDataDir(healthDataDir, located.dataDirectory) &&
        await _tryHealthy(healthy)) {
      return null;
    }
    await Directory(located.dataDirectory).create(recursive: true);
    final preferred = origin.hasPort ? origin.port : 8787;
    final port = await _freeLoopbackPort(preferred);
    final bound = 'http://127.0.0.1:$port';
    onBound?.call(bound);
    try {
      _process = await Process.start(
        located.executable,
        const [],
        workingDirectory: File(located.executable).parent.path,
        environment: {
          'BUDGET_BIND': '127.0.0.1',
          'BUDGET_PORT': '$port',
          'BUDGET_DATA_DIR': located.dataDirectory,
          'BUDGET_HIDE_CONSOLE': '1',
        },
        includeParentEnvironment: true,
        mode: ProcessStartMode.normal,
      );
    } catch (err) {
      return 'Could not start the local server: $err';
    }
    final ready = await _waitUntilHealthy(healthy);
    if (!ready) {
      stop();
      return 'The local server started but did not answer on $bound.';
    }
    return null;
  }

  void stop() {
    final process = _process;
    _process = null;
    if (process == null) {
      return;
    }
    process.kill();
    if (Platform.isWindows) {
      Process.killPid(process.pid, ProcessSignal.sigkill);
    }
  }
}

bool _isLoopback(String host) {
  return host == 'localhost' || host == '127.0.0.1' || host == '::1';
}

Future<bool> _tryHealthy(Future<bool> Function() healthy) async {
  try {
    return await healthy().timeout(const Duration(seconds: 1));
  } catch (_) {
    return false;
  }
}

bool sameDataDirectory(String a, String b) {
  String normalize(String path) {
    var value = path.replaceAll('/', r'\').toLowerCase();
    if (value.startsWith('\\\\?\\')) {
      value = value.substring(4);
    }
    while (value.endsWith(r'\')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  return normalize(a) == normalize(b);
}

Future<bool> _healthUsesDataDir(
  Future<String?> Function()? healthDataDir,
  String expected,
) async {
  if (healthDataDir == null) {
    return false;
  }
  try {
    final actual = await healthDataDir().timeout(const Duration(seconds: 1));
    return actual != null && sameDataDirectory(actual, expected);
  } catch (_) {
    return false;
  }
}

Future<bool> _waitUntilHealthy(Future<bool> Function() healthy) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (DateTime.now().isBefore(deadline)) {
    if (await _tryHealthy(healthy)) {
      return true;
    }
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }
  return false;
}

Future<int> _freeLoopbackPort(int preferred) async {
  try {
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, preferred);
    final port = probe.port;
    await probe.close();
    return port;
  } catch (_) {
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close();
    return port;
  }
}

String bundledDataDirectory() {
  if (Platform.isWindows) {
    final appData = Platform.environment['APPDATA'];
    if (appData != null && appData.isNotEmpty) {
      return '$appData${Platform.pathSeparator}CASTR_Budget';
    }
  }
  final xdg = Platform.environment['XDG_DATA_HOME'];
  if (xdg != null && xdg.isNotEmpty) {
    return '$xdg${Platform.pathSeparator}CASTR_Budget';
  }
  final home = Platform.environment['HOME'] ?? '';
  return '$home${Platform.pathSeparator}.local${Platform.pathSeparator}share${Platform.pathSeparator}CASTR_Budget';
}

LocatedServer? locateBudgetServer({
  required String resolvedExecutable,
  required bool Function(String path) exists,
  required String pathSeparator,
  required String serverFileName,
  required String bundledDataDirectory,
}) {
  final exeDir = _parentPath(resolvedExecutable, pathSeparator);
  if (exeDir == null) {
    return null;
  }
  final beside = [exeDir, serverFileName].join(pathSeparator);
  var dir = exeDir;
  for (var i = 0; i < 10; i++) {
    final release = [dir, 'target', 'release', serverFileName].join(pathSeparator);
    final debug = [dir, 'target', 'debug', serverFileName].join(pathSeparator);
    final cargo = [dir, 'Cargo.toml'].join(pathSeparator);
    if (exists(cargo)) {
      final dataDirectory = [dir, 'data'].join(pathSeparator);
      if (exists(beside)) {
        return LocatedServer(
          executable: beside,
          dataDirectory: dataDirectory,
          fromSourceTree: true,
        );
      }
      if (exists(release)) {
        return LocatedServer(
          executable: release,
          dataDirectory: dataDirectory,
          fromSourceTree: true,
        );
      }
      if (exists(debug)) {
        return LocatedServer(
          executable: debug,
          dataDirectory: dataDirectory,
          fromSourceTree: true,
        );
      }
    }
    final parent = _parentPath(dir, pathSeparator);
    if (parent == null || parent == dir) {
      break;
    }
    dir = parent;
  }
  if (exists(beside)) {
    return LocatedServer(
      executable: beside,
      dataDirectory: bundledDataDirectory,
      fromSourceTree: false,
    );
  }
  return null;
}

String? _parentPath(String path, String sep) {
  final normalized = path.endsWith(sep) ? path.substring(0, path.length - sep.length) : path;
  final index = normalized.lastIndexOf(sep);
  if (index <= 0) {
    return null;
  }
  return normalized.substring(0, index);
}
