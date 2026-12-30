import 'package:budget_app/embedded_server_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('finds the cargo server and uses repo data', () {
    const sep = r'\';
    final files = {
      r'E:\Apps\Budget\Cargo.toml',
      r'E:\Apps\Budget\target\debug\server.exe',
      r'E:\Apps\Budget\apps\app\build\windows\x64\runner\Debug\CASTR_Budget.exe',
    };
    final located = locateBudgetServer(
      resolvedExecutable: r'E:\Apps\Budget\apps\app\build\windows\x64\runner\Debug\CASTR_Budget.exe',
      exists: files.contains,
      pathSeparator: sep,
      serverFileName: 'server.exe',
      bundledDataDirectory: r'C:\Users\edac\AppData\Roaming\CASTR_Budget',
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
      resolvedExecutable: r'E:\Apps\Budget\apps\app\build\windows\x64\runner\Release\CASTR_Budget.exe',
      exists: files.contains,
      pathSeparator: sep,
      serverFileName: 'server.exe',
      bundledDataDirectory: r'C:\Users\edac\AppData\Roaming\CASTR_Budget',
    );
    expect(located?.executable, r'E:\Apps\Budget\target\release\server.exe');
    expect(located?.fromSourceTree, isTrue);
  });

  test('release exe in the repo uses repo data even with a sibling server', () {
    const sep = r'\';
    final files = {
      r'E:\Apps\Budget\Cargo.toml',
      r'E:\Apps\Budget\target\debug\server.exe',
      r'E:\Apps\Budget\apps\app\build\windows\x64\runner\Release\CASTR_Budget.exe',
      r'E:\Apps\Budget\apps\app\build\windows\x64\runner\Release\server.exe',
    };
    final located = locateBudgetServer(
      resolvedExecutable: r'E:\Apps\Budget\apps\app\build\windows\x64\runner\Release\CASTR_Budget.exe',
      exists: files.contains,
      pathSeparator: sep,
      serverFileName: 'server.exe',
      bundledDataDirectory: r'C:\Users\edac\AppData\Roaming\CASTR_Budget',
    );
    expect(
      located?.executable,
      r'E:\Apps\Budget\apps\app\build\windows\x64\runner\Release\server.exe',
    );
    expect(located?.dataDirectory, r'E:\Apps\Budget\data');
    expect(located?.fromSourceTree, isTrue);
  });

  test('installed copy next to server.exe uses AppData', () {
    const sep = r'\';
    const bundled = r'C:\Program Files\Budget\server.exe';
    final files = {bundled};
    final located = locateBudgetServer(
      resolvedExecutable: r'C:\Program Files\Budget\CASTR_Budget.exe',
      exists: files.contains,
      pathSeparator: sep,
      serverFileName: 'server.exe',
      bundledDataDirectory: r'C:\Users\edac\AppData\Roaming\CASTR_Budget',
    );
    expect(located?.executable, bundled);
    expect(located?.dataDirectory, r'C:\Users\edac\AppData\Roaming\CASTR_Budget');
    expect(located?.fromSourceTree, isFalse);
  });

  test('returns null when no server is nearby', () {
    final located = locateBudgetServer(
      resolvedExecutable: r'C:\Program Files\Budget\CASTR_Budget.exe',
      exists: (_) => false,
      pathSeparator: r'\',
      serverFileName: 'server.exe',
      bundledDataDirectory: r'C:\Users\edac\AppData\Roaming\CASTR_Budget',
    );
    expect(located, isNull);
  });

  test('treats Windows data dirs as the same path', () {
    expect(
      sameDataDirectory(r'E:\Apps\Budget\data', r'e:/Apps/Budget/data\'),
      isTrue,
    );
    expect(
      sameDataDirectory(r'E:\Apps\Budget\data', r'C:\Users\edac\AppData\Roaming\CASTR_Budget'),
      isFalse,
    );
  });
}
