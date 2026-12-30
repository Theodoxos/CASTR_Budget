import 'package:budget_app/embedded_server_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('finds the cargo server and uses repo data', () {
    const sep = r'\';
    final files = {
      r'E:\Apps\Budget\Cargo.toml',
      r'E:\Apps\Budget\target\debug\server.exe',
      r'E:\Apps\Budget\apps\app\build\windows\x64\runner\Debug\budget_app.exe',
    };
    final located = locateBudgetServer(
      resolvedExecutable: r'E:\Apps\Budget\apps\app\build\windows\x64\runner\Debug\budget_app.exe',
      exists: files.contains,
      pathSeparator: sep,
      serverFileName: 'server.exe',
      bundledDataDirectory: r'C:\Users\edac\AppData\Roaming\Budget',
    );
    expect(located?.executable, r'E:\Apps\Budget\target\debug\server.exe');
    expect(located?.dataDirectory, r'E:\Apps\Budget\data');
    expect(located?.fromSourceTree, isTrue);
  });

  test('prefers the release cargo server', () {
    const sep = r'\';
    final files = {
      r'E:\Apps\Budget\Cargo.toml',
      r'E:\Apps\Budget\target\debug\server.exe',
      r'E:\Apps\Budget\target\release\server.exe',
    };
    final located = locateBudgetServer(
      resolvedExecutable: r'E:\Apps\Budget\apps\app\build\windows\x64\runner\Release\budget_app.exe',
      exists: files.contains,
      pathSeparator: sep,
      serverFileName: 'server.exe',
      bundledDataDirectory: r'C:\Users\edac\AppData\Roaming\Budget',
    );
    expect(located?.executable, r'E:\Apps\Budget\target\release\server.exe');
    expect(located?.fromSourceTree, isTrue);
  });

  test('uses a bundled server next to the app with AppData', () {
    const sep = r'\';
    const bundled = r'C:\Program Files\Budget\server.exe';
    final files = {bundled};
    final located = locateBudgetServer(
      resolvedExecutable: r'C:\Program Files\Budget\budget_app.exe',
      exists: files.contains,
      pathSeparator: sep,
      serverFileName: 'server.exe',
      bundledDataDirectory: r'C:\Users\edac\AppData\Roaming\Budget',
    );
    expect(located?.executable, bundled);
    expect(located?.dataDirectory, r'C:\Users\edac\AppData\Roaming\Budget');
    expect(located?.fromSourceTree, isFalse);
  });

  test('returns null when no server is nearby', () {
    final located = locateBudgetServer(
      resolvedExecutable: r'C:\Program Files\Budget\budget_app.exe',
      exists: (_) => false,
      pathSeparator: r'\',
      serverFileName: 'server.exe',
      bundledDataDirectory: r'C:\Users\edac\AppData\Roaming\Budget',
    );
    expect(located, isNull);
  });
}
