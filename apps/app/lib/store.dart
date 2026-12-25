import 'package:flutter/foundation.dart' hide Category;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'models.dart';
import 'money.dart';

double allowedTextScale(double? value) {
  if (value == 2) {
    return value!;
  }
  return 1;
}

class BudgetStore extends ChangeNotifier {
  BudgetStore(this.api);

  final BudgetApi api;
  String period = currentPeriod();
  bool serverUp = false;
  bool loading = false;
  String? error;
  String currency = 'USD';
  FileSettings? fileSettings;
  MonthSummary? summary;
  MonthSummary? homeSummary;
  List<MonthSpend> spendingByMonth = [];
  List<MonthSpend> incomeByMonth = [];
  List<MonthSpend> netWorthByMonth = [];
  List<AllocationRule> allocations = [];
  List<Account> accounts = [];
  List<Category> categories = [];
  BudgetMonth? budget;
  List<TransactionRecord> transactions = [];
  List<TransactionRecord> homeTransactions = [];
  List<TransactionRecord> homeLastMonthTransactions = [];
  List<RecurringRule> rules = [];
  List<BankConnection> connections = [];
  List<ChatLine> chat = [];
  String? threadId;
  bool chatBusy = false;
  double textScale = 1;
  final expandedBudgetCategories = <String, bool>{};

  static Future<BudgetStore> load() async {
    final prefs = await SharedPreferences.getInstance();
    final base = prefs.getString('baseUrl') ?? 'http://127.0.0.1:8787';
    final password = prefs.getString('password') ?? '';
    final store = BudgetStore(BudgetApi(baseUrl: base, password: password));
    store.threadId = prefs.getString('threadId');
    store.textScale = allowedTextScale(prefs.getDouble('textScale'));
    return store;
  }

  String get baseUrl => api.baseUrl;
  String get password => api.password;

  Future<void> setTextScale(double scale) async {
    textScale = allowedTextScale(scale);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('textScale', textScale);
    notifyListeners();
  }

  Future<void> saveConnection(String baseUrl, String password) async {
    api.baseUrl = baseUrl.trim().isEmpty ? 'http://127.0.0.1:8787' : baseUrl.trim();
    api.password = password;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('baseUrl', api.baseUrl);
    await prefs.setString('password', password);
    notifyListeners();
    await refresh();
  }

  Future<void> refresh() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      serverUp = await api.health();
      fileSettings = await api.settings();
      summary = await api.summary(period);
      homeSummary = period == currentPeriod() ? summary : await api.summary(currentPeriod());
      spendingByMonth = await api.spendingByMonth();
      incomeByMonth = await api.incomeByMonth();
      netWorthByMonth = await api.netWorthByMonth();
      accounts = await api.accounts();
      categories = await api.categories();
      allocations = await api.allocations();
      budget = await api.budget(period);
      currency = budget?.currency ?? 'USD';
      transactions = await api.transactions(period);
      homeTransactions = period == currentPeriod() ? List.of(transactions) : await api.transactions(currentPeriod());
      homeLastMonthTransactions = await api.transactions(shiftPeriod(currentPeriod(), -1));
      rules = await api.recurring();
      connections = await api.connections();
    } on ApiException catch (err) {
      error = err.message;
      serverUp = false;
    } catch (err) {
      error = 'Cannot reach the server.';
      serverUp = false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> backupNow() async {
    error = null;
    notifyListeners();
    try {
      await api.backupNow();
      fileSettings = await api.settings();
      error = null;
    } on ApiException catch (err) {
      error = err.message;
    } catch (_) {
      error = 'Cannot reach the server.';
    }
    notifyListeners();
  }

  Future<List<PayeeRule>> listPayeeRules() async {
    return api.payeeRules();
  }

  Future<void> deletePayeeRule(String id) async {
    error = null;
    notifyListeners();
    try {
      await api.deletePayeeRule(id);
      error = null;
    } on ApiException catch (err) {
      error = err.message;
    } catch (_) {
      error = 'Cannot reach the server.';
    }
    notifyListeners();
  }

  Future<List<BackupCopy>> listBackups() async {
    return api.backups();
  }

  Future<void> restoreBackup(String id) async {
    error = null;
    notifyListeners();
    try {
      await api.restoreBackup(id);
      error = null;
      await refresh();
    } on ApiException catch (err) {
      error = err.message;
      notifyListeners();
    } catch (_) {
      error = 'Cannot reach the server.';
      notifyListeners();
    }
  }

  Future<void> checkHealth() async {
    try {
      serverUp = await api.health();
      error = serverUp ? null : 'The server did not answer.';
    } catch (_) {
      serverUp = false;
      error = 'Cannot reach the server.';
    }
    notifyListeners();
  }

  Future<void> setPeriod(String next) async {
    period = next;
    notifyListeners();
    await refresh();
  }

  Future<void> setBudgetType(String type) async {
    final previous = fileSettings;
    fileSettings = _withSettings(fileSettings, budgetType: type);
    notifyListeners();
    try {
      fileSettings = await api.updateSettings({'budget_type': type});
      summary = await api.summary(period);
      categories = await api.categories();
      budget = await api.budget(period);
      error = null;
    } on ApiException catch (err) {
      fileSettings = previous;
      error = err.message;
    } catch (_) {
      fileSettings = previous;
      error = 'Cannot reach the server.';
    }
    notifyListeners();
  }

  Future<void> setBreakdown({bool? useWeek, bool? useDay}) async {
    final previous = fileSettings;
    fileSettings = _withSettings(fileSettings, useWeek: useWeek, useDay: useDay);
    notifyListeners();
    try {
      final payload = <String, dynamic>{};
      if (useWeek != null) {
        payload['use_week'] = useWeek;
      }
      if (useDay != null) {
        payload['use_day'] = useDay;
      }
      fileSettings = await api.updateSettings(payload);
      summary = await api.summary(period);
      error = null;
    } on ApiException catch (err) {
      fileSettings = previous;
      error = err.message;
    } catch (_) {
      fileSettings = previous;
      error = 'Cannot reach the server.';
    }
    notifyListeners();
  }

  FileSettings _withSettings(FileSettings? current, {String? budgetType, bool? useWeek, bool? useDay}) {
    return FileSettings(
      currency: current?.currency ?? currency,
      weekStartsOn: current?.weekStartsOn ?? 'mon',
      useWeek: useWeek ?? current?.useWeek ?? false,
      useDay: useDay ?? current?.useDay ?? false,
      financialGoal: current?.financialGoal,
      budgetType: budgetType ?? current?.budgetType,
      lastBackupOn: current?.lastBackupOn,
    );
  }

  Future<bool> saveBudgetSettings({
    required String type,
    required List<Map<String, dynamic>> rules,
    required Map<String, bool> carryOver,
  }) async {
    try {
      if (type == 'fifty_thirty_twenty' ||
          type == 'fifty_thirty_twenty_envelope' ||
          type == 'pay_yourself_first') {
        final payload = <Map<String, dynamic>>[];
        for (final rule in rules) {
          final name = (rule['name'] as String).trim();
          if (name.isEmpty) {
            error = 'Each rule needs a category name.';
            notifyListeners();
            return false;
          }
          var categoryId = rule['category_id'] as String?;
          final named = _categoryNamed(name);
          if (categoryId == null && named != null) {
            categoryId = named.id;
          }
          if (categoryId == null) {
            final created = await api.createCategory(name: name, kind: 'expense');
            categoryId = created.id;
            categories = [...categories, created];
          } else {
            final current = _categoryById(categoryId);
            if (current != null && current.name != name) {
              await api.updateCategory(categoryId, {'name': name});
            }
          }
          payload.add({
            'category_id': categoryId,
            'role': rule['role'],
            'percent_bps': rule['percent_bps'],
            'amount_cents': rule['amount_cents'],
            'account_ids': rule['role'] == 'debt_paydown' ? rule['account_ids'] : <String>[],
          });
        }
        if (fileSettings?.budgetType != type) {
          fileSettings = await api.updateSettings({'budget_type': type});
          categories = await api.categories();
        }
        allocations = await api.replaceAllocations(payload);
      } else if (fileSettings?.budgetType != type) {
        fileSettings = await api.updateSettings({'budget_type': type});
      }
      if (type == 'envelope' || type == 'fifty_thirty_twenty_envelope') {
        for (final entry in carryOver.entries) {
          await api.updateCategory(entry.key, {'carry_over': entry.value});
        }
      }
      await refresh();
      return true;
    } on ApiException catch (err) {
      error = err.message;
      notifyListeners();
      return false;
    } catch (_) {
      error = 'Cannot reach the server.';
      notifyListeners();
      return false;
    }
  }

  Category? _categoryNamed(String name) {
    final lower = name.toLowerCase();
    for (final category in categories) {
      if (category.name.toLowerCase() == lower) {
        return category;
      }
    }
    return null;
  }

  Category? _categoryById(String id) {
    for (final category in categories) {
      if (category.id == id) {
        return category;
      }
    }
    return null;
  }

  Future<void> addAccount(String name, String kind, int opening, {int? creditLimitCents, String? categoryId}) async {
    try {
      await api.createAccount(
        name: name,
        kind: kind,
        openingBalanceCents: opening,
        creditLimitCents: creditLimitCents,
        categoryId: categoryId,
      );
      await refresh();
    } on ApiException catch (err) {
      error = err.message;
      notifyListeners();
    } catch (_) {
      error = 'Cannot reach the server.';
      notifyListeners();
    }
  }

  Future<void> setCreditLimit(String id, int? cents) async {
    try {
      await api.updateAccount(id, {'credit_limit_cents': cents});
      await refresh();
    } on ApiException catch (err) {
      error = err.message;
      notifyListeners();
    } catch (_) {
      error = 'Cannot reach the server.';
      notifyListeners();
    }
  }

  Future<void> updateAccount(String id, Map<String, dynamic> payload) async {
    try {
      await api.updateAccount(id, payload);
      await refresh();
    } on ApiException catch (err) {
      error = err.message;
      notifyListeners();
    } catch (_) {
      error = 'Cannot reach the server.';
      notifyListeners();
    }
  }

  Future<void> removeAccount(String id) async {
    try {
      await api.deleteAccount(id);
      await refresh();
    } on ApiException catch (err) {
      error = err.message;
      notifyListeners();
    } catch (_) {
      error = 'Cannot reach the server.';
      notifyListeners();
    }
  }

  Future<Category?> addCategory(String name, String kind, {String? budgetCategoryId}) async {
    try {
      final category = await api.createCategory(
        name: name,
        kind: kind,
        budgetCategoryId: budgetCategoryId,
      );
      await refresh();
      return category;
    } on ApiException catch (err) {
      error = err.message;
      notifyListeners();
    } catch (_) {
      error = 'Cannot reach the server.';
      notifyListeners();
    }
    return null;
  }

  Future<bool> deleteCategory(String id) async {
    try {
      await api.deleteCategory(id);
      await refresh();
      return true;
    } on ApiException catch (err) {
      error = err.message;
      notifyListeners();
    } catch (_) {
      error = 'Cannot reach the server.';
      notifyListeners();
    }
    return false;
  }

  Future<void> savePlans(Map<String, int> plans) async {
    final lines = plans.entries
        .map((entry) => {'category_id': entry.key, 'planned_cents': entry.value})
        .toList();
    try {
      budget = await api.saveBudget(period, lines);
      summary = await api.summary(period);
      if (period == currentPeriod()) {
        homeSummary = summary;
      }
      error = null;
    } on ApiException catch (err) {
      error = err.message;
    } catch (_) {
      error = 'Cannot reach the server.';
    }
    notifyListeners();
  }

  Future<void> addTransaction(Map<String, dynamic> payload) async {
    try {
      await api.createTransaction(payload);
      await refresh();
    } on ApiException catch (err) {
      error = err.message;
      notifyListeners();
    } catch (_) {
      error = 'Cannot reach the server.';
      notifyListeners();
    }
  }

  Future<void> updateTransaction(String id, Map<String, dynamic> payload) async {
    try {
      await api.updateTransaction(id, payload);
      await refresh();
    } on ApiException catch (err) {
      error = err.message;
      notifyListeners();
    } catch (_) {
      error = 'Cannot reach the server.';
      notifyListeners();
    }
  }

  Future<void> removeTransaction(String id) async {
    await api.deleteTransaction(id);
    await refresh();
  }

  Future<void> addRecurring(Map<String, dynamic> payload) async {
    await api.createRecurring(payload);
    await refresh();
  }

  Future<void> updateRecurring(String id, Map<String, dynamic> payload) async {
    await api.updateRecurring(id, payload);
    await refresh();
  }

  Future<void> setRecurringActive(String id, bool active) async {
    await api.setRecurringActive(id, active);
    await refresh();
  }

  Future<void> removeRecurring(String id) async {
    await api.deleteRecurring(id);
    await refresh();
  }

  Future<ImportResult> addSimplefin(String label, String setupToken) async {
    final result = await api.createSimplefin(label: label, setupToken: setupToken);
    await refresh();
    return result.import;
  }

  Future<void> addGocardless(String label, String secretId, String secretKey, String requisitionId) async {
    await api.createGocardless(
      label: label,
      secretId: secretId,
      secretKey: secretKey,
      requisitionId: requisitionId,
    );
    await refresh();
  }

  Future<ImportResult> sync(String id) async {
    final result = await api.syncConnection(id);
    await refresh();
    return result;
  }

  Future<void> sendChat(String message) async {
    chatBusy = true;
    chat = [...chat, ChatLine(role: 'user', body: message)];
    final index = chat.length;
    chat = [...chat, ChatLine(role: 'assistant', body: '')];
    notifyListeners();
    try {
      await for (final event in api.chat(message: message, threadId: threadId)) {
        if (event['thread_id'] is String) {
          threadId = event['thread_id'] as String;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('threadId', threadId!);
        }
        final delta = event['delta'];
        if (delta is String && delta.isNotEmpty) {
          final current = chat[index];
          chat[index] = ChatLine(role: current.role, body: current.body + delta, proposal: current.proposal);
        }
        if (event['proposal'] is Map) {
          final current = chat[index];
          chat[index] = ChatLine(
            role: current.role,
            body: current.body,
            proposal: Map<String, dynamic>.from(event['proposal'] as Map),
          );
        }
        notifyListeners();
      }
    } on ApiException catch (err) {
      final current = chat[index];
      chat[index] = ChatLine(role: 'assistant', body: err.message, proposal: current.proposal);
    } catch (_) {
      chat[index] = ChatLine(role: 'assistant', body: 'The assistant is unavailable.');
    } finally {
      chatBusy = false;
      notifyListeners();
    }
  }

  Future<void> applyProposal(Map<String, dynamic> proposal) async {
    final period = proposal['period'] as String? ?? this.period;
    final lines = (proposal['lines'] as List<dynamic>? ?? [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    budget = await api.saveBudget(period, lines);
    this.period = period;
    notifyListeners();
    await refresh();
  }

  String nameForAccount(String id) {
    for (final account in accounts) {
      if (account.id == id) {
        return account.name;
      }
    }
    return 'Account';
  }

  String nameForCategory(String? id) {
    if (id == null) {
      return 'Uncategorized';
    }
    for (final category in categories) {
      if (category.id == id) {
        return category.name;
      }
    }
    return 'Category';
  }
}
