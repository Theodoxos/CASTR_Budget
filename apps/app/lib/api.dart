import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

class BudgetApi {
  BudgetApi({required this.baseUrl, required this.password, http.Client? client})
      : _client = client ?? http.Client();

  String baseUrl;
  String password;
  final http.Client _client;

  Map<String, String> get _headers {
    final headers = <String, String>{'content-type': 'application/json'};
    if (password.isNotEmpty) {
      headers['authorization'] = 'Bearer $password';
    }
    return headers;
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final root = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    return Uri.parse('$root$path').replace(queryParameters: query);
  }

  Future<bool> health() async {
    final response = await _client.get(_uri('/health'));
    if (response.statusCode != 200) {
      return false;
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return body['status'] == 'ok';
  }

  Future<List<Account>> accounts() async {
    final body = await _get('/accounts');
    return (body as List<dynamic>).map((item) => Account.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<Account> createAccount({
    required String name,
    required String kind,
    required int openingBalanceCents,
    int? creditLimitCents,
    String? categoryId,
  }) async {
    final body = await _post('/accounts', {
      'name': name,
      'kind': kind,
      'opening_balance_cents': openingBalanceCents,
      'credit_limit_cents': creditLimitCents,
      'category_id': categoryId,
    });
    return Account.fromJson(body as Map<String, dynamic>);
  }

  Future<Account> updateAccount(String id, Map<String, dynamic> payload) async {
    final body = await _send('PATCH', '/accounts/$id', payload);
    return Account.fromJson(body as Map<String, dynamic>);
  }

  Future<Account?> deleteAccount(String id) async {
    final response = await _client.delete(_uri('/accounts/$id'), headers: _headers);
    _expect(response, const {200, 204});
    if (response.statusCode == 204 || response.body.isEmpty) {
      return null;
    }
    return Account.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<List<Category>> categories() async {
    final body = await _get('/categories');
    return (body as List<dynamic>).map((item) => Category.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<Category> createCategory({
    required String name,
    required String kind,
    String? budgetCategoryId,
  }) async {
    final body = await _post('/categories', {
      'name': name,
      'kind': kind,
      'budget_category_id': ?budgetCategoryId,
    });
    return Category.fromJson(body as Map<String, dynamic>);
  }

  Future<void> deleteCategory(String id) async {
    final response = await _client.delete(_uri('/categories/$id'), headers: _headers);
    _expect(response, const {200, 204});
  }

  Future<Category> updateCategory(String id, Map<String, dynamic> payload) async {
    final body = await _send('PATCH', '/categories/$id', payload);
    return Category.fromJson(body as Map<String, dynamic>);
  }

  Future<List<PayeeRule>> payeeRules() async {
    final body = await _get('/payee-rules');
    return (body as List<dynamic>).map((item) => PayeeRule.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<void> deletePayeeRule(String id) async {
    final response = await _client.delete(_uri('/payee-rules/$id'), headers: _headers);
    _expect(response, const {200, 204});
  }

  Future<List<AllocationRule>> allocations() async {
    final body = await _get('/allocations');
    return (body as List<dynamic>).map((item) => AllocationRule.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<List<AllocationRule>> replaceAllocations(List<Map<String, dynamic>> rules) async {
    final body = await _send('PUT', '/allocations', {'rules': rules});
    return (body as List<dynamic>).map((item) => AllocationRule.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<FileSettings> settings() async {
    final body = await _get('/settings');
    return FileSettings.fromJson(body as Map<String, dynamic>);
  }

  Future<FileSettings> updateSettings(Map<String, dynamic> payload) async {
    final body = await _send('PUT', '/settings', payload);
    return FileSettings.fromJson(body as Map<String, dynamic>);
  }

  Future<List<MonthSpend>> spendingByMonth() async {
    final body = await _get('/spending-by-month');
    return (body as List<dynamic>).map((item) => MonthSpend.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<List<MonthSpend>> incomeByMonth() async {
    final body = await _get('/income-by-month');
    return (body as List<dynamic>).map((item) => MonthSpend.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<List<MonthSpend>> netWorthByMonth() async {
    final body = await _get('/net-worth-by-month');
    return (body as List<dynamic>).map((item) => MonthSpend.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<MonthSummary> summary(String period) async {
    final body = await _get('/summary', {'period': period});
    return MonthSummary.fromJson(body as Map<String, dynamic>);
  }

  Future<BudgetMonth> budget(String period) async {
    final body = await _get('/budget', {'period': period});
    return BudgetMonth.fromJson(body as Map<String, dynamic>);
  }

  Future<BudgetMonth> saveBudget(String period, List<Map<String, dynamic>> lines) async {
    final body = await _send('PUT', '/budget', {'period': period, 'lines': lines});
    return BudgetMonth.fromJson(body as Map<String, dynamic>);
  }

  Future<List<TransactionRecord>> transactions(String period) async {
    final body = await _get('/transactions', {'period': period});
    return (body as List<dynamic>)
        .map((item) => TransactionRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<TransactionRecord> createTransaction(Map<String, dynamic> payload) async {
    final body = await _post('/transactions', payload);
    return TransactionRecord.fromJson(body as Map<String, dynamic>);
  }

  Future<TransactionRecord> updateTransaction(String id, Map<String, dynamic> payload) async {
    final body = await _send('PATCH', '/transactions/$id', payload);
    return TransactionRecord.fromJson(body as Map<String, dynamic>);
  }

  Future<void> deleteTransaction(String id) async {
    final response = await _client.delete(_uri('/transactions/$id'), headers: _headers);
    _expect(response, const {200, 204});
  }

  Future<List<RecurringRule>> recurring() async {
    final body = await _get('/recurring');
    return (body as List<dynamic>).map((item) => RecurringRule.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<RecurringRule> createRecurring(Map<String, dynamic> payload) async {
    final body = await _post('/recurring', payload);
    return RecurringRule.fromJson(body as Map<String, dynamic>);
  }

  Future<RecurringRule> updateRecurring(String id, Map<String, dynamic> payload) async {
    final body = await _send('PUT', '/recurring/$id', payload);
    return RecurringRule.fromJson(body as Map<String, dynamic>);
  }

  Future<RecurringRule> setRecurringActive(String id, bool active) async {
    final body = await _send('PATCH', '/recurring/$id', {'active': active});
    return RecurringRule.fromJson(body as Map<String, dynamic>);
  }

  Future<void> deleteRecurring(String id) async {
    final response = await _client.delete(_uri('/recurring/$id'), headers: _headers);
    _expect(response, const {200, 204});
  }

  Future<List<BankConnection>> connections() async {
    final body = await _get('/connections');
    return (body as List<dynamic>)
        .map((item) => BankConnection.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<({BankConnection connection, ImportResult import})> createSimplefin({
    required String label,
    required String setupToken,
  }) async {
    final body = await _post('/connections/simplefin', {'label': label, 'setup_token': setupToken});
    final json = body as Map<String, dynamic>;
    return (
      connection: BankConnection.fromJson(json),
      import: ImportResult.fromJson(json),
    );
  }

  Future<BankConnection> createGocardless({
    required String label,
    required String secretId,
    required String secretKey,
    required String requisitionId,
  }) async {
    final body = await _post('/connections/gocardless', {
      'label': label,
      'secret_id': secretId,
      'secret_key': secretKey,
      'requisition_id': requisitionId,
    });
    return BankConnection.fromJson(body as Map<String, dynamic>);
  }

  Stream<Map<String, dynamic>> chat({required String message, String? threadId}) async* {
    final request = http.Request('POST', _uri('/chat'))
      ..headers.addAll(_headers)
      ..body = jsonEncode({'message': message, 'thread_id': threadId});
    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final text = await response.stream.bytesToString();
      throw ApiException(_message(text, response.statusCode));
    }
    var buffer = '';
    await for (final chunk in response.stream.transform(utf8.decoder)) {
      buffer += chunk;
      while (buffer.contains('\n\n')) {
        final index = buffer.indexOf('\n\n');
        final raw = buffer.substring(0, index);
        buffer = buffer.substring(index + 2);
        for (final line in raw.split('\n')) {
          final trimmed = line.trim();
          if (!trimmed.startsWith('data:')) {
            continue;
          }
          final payload = trimmed.substring(5).trim();
          if (payload.isEmpty) {
            continue;
          }
          final decoded = jsonDecode(payload);
          if (decoded is Map<String, dynamic>) {
            yield decoded;
          } else if (decoded is Map) {
            yield Map<String, dynamic>.from(decoded);
          }
        }
      }
    }
  }

  Future<List<BackupCopy>> backups() async {
    final body = await _get('/backups');
    return (body as List<dynamic>).map((item) => BackupCopy.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<BackupCopy> backupNow() async {
    final body = await _post('/backups', {});
    return BackupCopy.fromJson(body as Map<String, dynamic>);
  }

  Future<void> restoreBackup(String id) async {
    await _post('/backups/$id/restore', {});
  }

  Future<ImportResult> syncConnection(String id) async {
    final body = await _post('/connections/$id/sync', {});
    return ImportResult.fromJson(body as Map<String, dynamic>);
  }

  Future<dynamic> _get(String path, [Map<String, String>? query]) async {
    final response = await _client.get(_uri(path, query), headers: _headers);
    _expect(response, const {200});
    return jsonDecode(response.body);
  }

  Future<dynamic> _post(String path, Map<String, dynamic> payload) {
    return _send('POST', path, payload);
  }

  Future<dynamic> _send(String method, String path, Map<String, dynamic> payload) async {
    final response = await _client.send(
      http.Request(method, _uri(path))
        ..headers.addAll(_headers)
        ..body = jsonEncode(payload),
    );
    final text = await response.stream.bytesToString();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(_message(text, response.statusCode));
    }
    if (text.isEmpty) {
      return null;
    }
    return jsonDecode(text);
  }

  void _expect(http.Response response, Set<int> ok) {
    if (!ok.contains(response.statusCode)) {
      throw ApiException(_message(response.body, response.statusCode));
    }
  }

  String _message(String body, int status) {
    try {
      final json = jsonDecode(body);
      if (json is Map && json['error'] is String) {
        return json['error'] as String;
      }
    } catch (_) {}
    if (status == 401) {
      return 'The server asked for a password.';
    }
    return 'The server returned $status.';
  }
}

class ApiException implements Exception {
  ApiException(this.message);
  final String message;

  @override
  String toString() => message;
}
