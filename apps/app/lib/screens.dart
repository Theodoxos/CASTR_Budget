import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'money.dart';
import 'store.dart';

const budgetTypes = <String, String>{
  'fifty_thirty_twenty_envelope': '50/30/20 Hybrid',
};

bool _isHybrid(String? type) => type == 'fifty_thirty_twenty_envelope';

const _dashboardPanelHeight = 480.0;

String? _fixedPercentRole(String name) {
  switch (name.trim().toLowerCase()) {
    case 'needs':
    case 'wants':
      return 'spending';
    case 'savings':
      return 'savings';
    default:
      return null;
  }
}

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.store});

  final BudgetStore store;

  @override
  Widget build(BuildContext context) {
    final summary = store.homeSummary;
    final incomeTotal = store.incomeByMonth.fold<int>(0, (sum, month) => sum + month.amountCents);
    final expenseTotal = store.spendingByMonth.fold<int>(0, (sum, month) => sum + month.amountCents);
    final netIncome = incomeTotal - expenseTotal;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(formatPeriod(currentPeriod()), style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 16),
        if (summary == null)
          const Text('No summary yet.')
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _statColumn(
                context,
                'Total Income',
                incomeTotal,
                color: _incomeColor,
                onTap: () => _monthDetails(
                  context,
                  title: 'Income',
                  empty: 'No income yet.',
                  months: store.incomeByMonth,
                ),
              ),
              _statColumn(
                context,
                'Total Expenses',
                expenseTotal,
                color: _expenseColor,
                onTap: () => _monthDetails(
                  context,
                  title: 'Expenses',
                  empty: 'No expenses yet.',
                  months: store.spendingByMonth,
                ),
              ),
              _statColumn(
                context,
                'Total Net Income',
                netIncome,
                color: _signedColor(netIncome),
                onTap: () => _netIncomeDetails(context, incomeTotal, expenseTotal),
              ),
              _statColumn(
                context,
                'Net Worth',
                summary.netCents,
                color: _signedColor(summary.netCents),
                onTap: () => _netWorthDetails(context),
              ),
            ],
          ),
        const SizedBox(height: 24),
        _DashboardSpendingChart(store: store),
        const SizedBox(height: 16),
        _DashboardNetWorthRow(store: store),
      ],
    );
  }

  static const _incomeColor = Color(0xFF2E7D32);
  static const _expenseColor = Color(0xFFC62828);

  Color _signedColor(int cents) => cents < 0 ? _expenseColor : _incomeColor;

  Widget _statColumn(BuildContext context, String label, int cents, {Color? color, VoidCallback? onTap}) {
    final column = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                formatCents(cents),
                textAlign: TextAlign.center,
                maxLines: 1,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: color),
              ),
            ),
            const SizedBox(height: 8),
            Text(label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      ),
    );
    return Expanded(
      child: onTap == null ? column : InkWell(onTap: onTap, child: column),
    );
  }

  void _netIncomeDetails(BuildContext context, int incomeTotal, int expenseTotal) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Total net income'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _moneyLine(context, 'Total income', incomeTotal),
            _moneyLine(context, 'Total expenses', expenseTotal),
            const Divider(),
            _moneyLine(context, 'Total net income', incomeTotal - expenseTotal),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  void _monthDetails(
    BuildContext context, {
    required String title,
    required String empty,
    required List<MonthSpend> months,
  }) {
    final total = months.fold<int>(0, (sum, month) => sum + month.amountCents);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (months.isEmpty) Text(empty),
              for (final month in months)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(child: Text(formatPeriod(month.period))),
                      Text(formatCents(month.amountCents)),
                    ],
                  ),
                ),
              if (months.isNotEmpty) ...[
                const Divider(),
                _moneyLine(context, 'Total', total),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  void _netWorthDetails(BuildContext context) {
    final assets = store.accounts.where((account) => !account.isDebt).toList();
    final liabilities = store.accounts.where((account) => account.isDebt).toList();
    final assetTotal = assets.fold<int>(0, (sum, account) => sum + account.balanceCents);
    final liabilityTotal = liabilities.fold<int>(0, (sum, account) => sum + account.balanceCents);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Net worth'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Assets', style: Theme.of(context).textTheme.titleMedium),
              if (assets.isEmpty) const Text('No asset accounts.'),
              for (final account in assets) _accountLine(account),
              _moneyLine(context, 'Total assets', assetTotal),
              const SizedBox(height: 12),
              Text('Liabilities', style: Theme.of(context).textTheme.titleMedium),
              if (liabilities.isEmpty) const Text('No cards or loans.'),
              for (final account in liabilities) _accountLine(account),
              _moneyLine(context, 'Total liabilities', liabilityTotal),
              const Divider(),
              _moneyLine(context, 'Net worth', assetTotal - liabilityTotal),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _accountLine(Account account) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(account.name)),
          Text(formatCents(account.balanceCents)),
        ],
      ),
    );
  }

  Widget _moneyLine(BuildContext context, String label, int cents, {VoidCallback? onTap}) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: Theme.of(context).textTheme.titleMedium)),
          Text(formatCents(cents), style: Theme.of(context).textTheme.titleMedium),
          if (onTap != null) const Icon(Icons.chevron_right),
        ],
      ),
    );
    if (onTap == null) {
      return row;
    }
    return InkWell(onTap: onTap, child: row);
  }
}

class _DashboardSpendingChart extends StatefulWidget {
  const _DashboardSpendingChart({required this.store});

  final BudgetStore store;

  @override
  State<_DashboardSpendingChart> createState() => _DashboardSpendingChartState();
}

class _DashboardSpendingChartState extends State<_DashboardSpendingChart> {
  var _byDay = true;
  var _recentFilter = 'all';
  int? _hoverDay;
  Offset? _hoverOffset;

  static const _thisMonthOver = Color(0xFFE57373);
  static const _thisMonthUnder = Color(0xFF81C784);
  static const _lastMonthColor = Color(0xFF8A8A8A);

  Color _thisMonthColor(int thisCents, int lastCents) {
    return thisCents > lastCents ? _thisMonthOver : _thisMonthUnder;
  }

  @override
  Widget build(BuildContext context) {
    final period = currentPeriod();
    final thisMonth = widget.store.homeTransactions.where((tx) => tx.kind == 'expense').toList();
    final lastMonth = widget.store.homeLastMonthTransactions.where((tx) => tx.kind == 'expense').toList();
    final total = thisMonth.fold<int>(0, (sum, tx) => sum + tx.amountCents);
    final lastTotal = lastMonth.fold<int>(0, (sum, tx) => sum + tx.amountCents);
    final thisMonthColor = _thisMonthColor(total, lastTotal);
    Widget spendingCard({required bool expand}) {
      final plot = thisMonth.isEmpty && lastMonth.isEmpty
          ? const Text('No spending this month or last month.')
          : _byDay
              ? _dayChart(context, period, thisMonth, lastMonth, thisMonthColor)
              : SingleChildScrollView(child: _categoryChart(context, thisMonth, lastMonth));
      return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: 'Spending ', style: Theme.of(context).textTheme.titleMedium),
                  TextSpan(
                    text: '\$${formatCents(total)}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: ' this month', style: Theme.of(context).textTheme.titleMedium),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${formatMonthAbbrev(period)} vs ${formatMonthAbbrev(shiftPeriod(period, -1))}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('By day')),
                    ButtonSegment(value: false, label: Text('By category')),
                  ],
                  selected: {_byDay},
                  onSelectionChanged: (next) => setState(() {
                    _byDay = next.first;
                    _hoverDay = null;
                    _hoverOffset = null;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (expand) Expanded(child: plot) else plot,
            const SizedBox(height: 12),
            Row(
              children: [
                _legendDot(_lastMonthColor),
                const SizedBox(width: 6),
                const Text('Last month'),
                const SizedBox(width: 16),
                _legendDot(thisMonthColor),
                const SizedBox(width: 6),
                const Text('This month'),
              ],
            ),
          ],
        ),
      ),
    );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 900) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              spendingCard(expand: false),
              const SizedBox(height: 16),
              _recentTransactions(context, fillHeight: false),
            ],
          );
        }
        return SizedBox(
          height: _dashboardPanelHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: spendingCard(expand: true)),
              const SizedBox(width: 16),
              Expanded(child: _recentTransactions(context, fillHeight: true)),
            ],
          ),
        );
      },
    );
  }

  Widget _recentTransactions(BuildContext context, {required bool fillHeight}) {
    var rows = widget.store.homeTransactions.toList();
    if (_recentFilter == 'uncategorized') {
      rows = rows.where((tx) => tx.needsCategory).toList();
    } else if (_recentFilter.startsWith('parent:')) {
      final parentId = _recentFilter.substring(7);
      rows = rows.where((tx) => _transactionInParent(widget.store, tx, parentId)).toList();
    } else if (_recentFilter != 'all') {
      rows = rows.where((tx) => tx.kind == _recentFilter).toList();
    }
    rows.sort((a, b) {
      final byDate = b.postedOn.compareTo(a.postedOn);
      if (byDate != 0) {
        return byDate;
      }
      return b.id.compareTo(a.id);
    });
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Transactions', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(width: 8),
                    Text('Most recent', style: Theme.of(context).textTheme.bodyMedium),
                  ],
                ),
                _recentFilterMenu(context),
              ],
            ),
            const SizedBox(height: 8),
            if (fillHeight)
              Expanded(child: _recentList(context, rows, fillHeight: true))
            else
              _recentList(context, rows, fillHeight: false),
          ],
        ),
      ),
    );
  }

  Widget _recentList(BuildContext context, List<TransactionRecord> rows, {required bool fillHeight}) {
    if (rows.isEmpty) {
      return Align(
        alignment: Alignment.topLeft,
        child: Text(
          _recentFilter == 'uncategorized'
              ? 'No uncategorized transactions this month.'
              : _recentFilter.startsWith('parent:')
                  ? 'No transactions in that category this month.'
                  : 'No transactions this month.',
        ),
      );
    }
    if (!fillHeight) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length && i < 12; i++) ...[
            if (i > 0) const Divider(height: 1),
            _recentRow(context, rows[i]),
          ],
        ],
      );
    }
    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: rows.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, index) => _recentRow(context, rows[index]),
    );
  }

  static const _recentFilters = <String, String>{
    'all': 'All transactions',
    'uncategorized': 'Uncategorized',
    'expense': 'Expenses',
    'income': 'Income',
    'transfer': 'Transfers',
    'ignore': 'Ignored',
  };

  String _recentFilterLabel() {
    if (_recentFilter.startsWith('parent:')) {
      final parentId = _recentFilter.substring(7);
      for (final rule in widget.store.allocations) {
        if (rule.categoryId == parentId) {
          return rule.name;
        }
      }
    }
    return _recentFilters[_recentFilter] ?? 'All transactions';
  }

  Widget _recentFilterMenu(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    return PopupMenuButton<String>(
      initialValue: _recentFilter,
      tooltip: 'Filter transactions',
      padding: EdgeInsets.zero,
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: WidgetStatePropertyAll(Size.zero),
        padding: WidgetStatePropertyAll(EdgeInsets.zero),
      ),
      onSelected: (value) => setState(() => _recentFilter = value),
      itemBuilder: (context) => [
        for (final entry in _recentFilters.entries)
          PopupMenuItem(
            value: entry.key,
            height: 36,
            child: Text(entry.value, style: style),
          ),
        for (final rule in widget.store.allocations)
          PopupMenuItem(
            value: 'parent:${rule.categoryId}',
            height: 36,
            child: Text(rule.name, style: style),
          ),
      ],
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: Theme.of(context).colorScheme.outline),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_recentFilterLabel(), style: style),
              Icon(Icons.arrow_drop_down, size: (style?.fontSize ?? 14) + 4),
            ],
          ),
        ),
      ),
    );
  }

  Widget _recentRow(BuildContext context, TransactionRecord transaction) {
    final category = switch (transaction.kind) {
      'income' => 'Income',
      'transfer' => 'Transfer',
      'debt_payment' => 'Debt payment',
      'ignore' => 'Ignored',
      _ => widget.store.nameForCategory(transaction.categoryId),
    };
    final amountColor = transaction.kind == 'income'
        ? const Color(0xFF2E7D32)
        : transaction.kind == 'expense'
            ? const Color(0xFFC62828)
            : null;
    return InkWell(
      onTap: () => _openViewTransaction(context, widget.store, transaction),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 180,
              child: Text(transaction.payee, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(category, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 12),
            Text(
              '\$${formatCents(transaction.amountCents)}',
              style: TextStyle(color: amountColor, fontWeight: FontWeight.w600),
            ),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _legendDot(Color color) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }

  List<int> _daily(List<TransactionRecord> expenses, int days) {
    final amounts = List<int>.filled(days, 0);
    for (final tx in expenses) {
      final parts = tx.postedOn.split('-');
      if (parts.length < 3) {
        continue;
      }
      final day = int.tryParse(parts[2]);
      if (day == null || day < 1 || day > days) {
        continue;
      }
      amounts[day - 1] += tx.amountCents;
    }
    return amounts;
  }

  List<int> _cumulative(List<int> daily) {
    var sum = 0;
    return [for (final value in daily) sum += value];
  }

  Widget _dayChart(
    BuildContext context,
    String period,
    List<TransactionRecord> thisMonth,
    List<TransactionRecord> lastMonth,
    Color thisMonthColor,
  ) {
    final days = daysInPeriod(period);
    final lastDays = daysInPeriod(shiftPeriod(period, -1));
    final thisCumulative = _cumulative(_daily(thisMonth, days));
    final lastCumulative = _cumulative(_daily(lastMonth, lastDays));
    final today = DateTime.now();
    final throughDay = period == currentPeriod() ? today.day.clamp(1, days) : days;
    var maxCents = 0;
    for (final value in thisCumulative.take(throughDay)) {
      if (value > maxCents) {
        maxCents = value;
      }
    }
    for (var i = 0; i < lastCumulative.length && i < days; i++) {
      if (lastCumulative[i] > maxCents) {
        maxCents = lastCumulative[i];
      }
    }
    final ticks = _axisTicks(maxCents);
    final top = ticks.last;
    final label = throughDay > 0 ? thisCumulative[throughDay - 1] : 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.hasBoundedHeight ? constraints.maxHeight : 260.0;
        final width = constraints.hasBoundedWidth ? constraints.maxWidth.clamp(0, 480).toDouble() : 480.0;
        return Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
      height: height,
      width: width,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return MouseRegion(
            onHover: (event) {
              final day = _SpendComparePainter.dayAt(event.localPosition.dx, constraints.maxWidth, days);
              setState(() {
                _hoverDay = day;
                _hoverOffset = event.localPosition;
              });
            },
            onExit: (_) => setState(() {
              _hoverDay = null;
              _hoverOffset = null;
            }),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _SpendComparePainter(
                      thisMonth: thisCumulative,
                      lastMonth: lastCumulative,
                      days: days,
                      throughDay: throughDay,
                      hoveredDay: _hoverDay,
                      maxCents: top == 0 ? 100 : top,
                      ticks: ticks,
                      axisLabel: _axisMoney,
                      dayLabel: (day) => 'Day $day',
                      highlightLabel: _axisMoney(label),
                      labelStyle: Theme.of(context).textTheme.labelSmall ?? const TextStyle(fontSize: 11),
                      thisMonthColor: thisMonthColor,
                      lastMonthColor: _lastMonthColor,
                    ),
                  ),
                ),
                if (_hoverDay != null && _hoverOffset != null)
                  _dayBreakdown(
                    context,
                    period: period,
                    day: _hoverDay!,
                    thisMonth: thisMonth,
                    lastMonth: lastMonth,
                    lastDays: lastDays,
                    chartSize: constraints.biggest,
                    hover: _hoverOffset!,
                  ),
              ],
            ),
          );
        },
      ),
          ),
        );
      },
    );
  }

  List<TransactionRecord> _expensesOnDay(List<TransactionRecord> expenses, int day) {
    return [
      for (final tx in expenses)
        if (tx.postedOn.split('-').length >= 3 && int.tryParse(tx.postedOn.split('-')[2]) == day) tx,
    ];
  }

  Map<String, int> _totalsByCategory(List<TransactionRecord> expenses) {
    final totals = <String, int>{};
    for (final tx in expenses) {
      final name = widget.store.nameForCategory(tx.categoryId);
      totals[name] = (totals[name] ?? 0) + tx.amountCents;
    }
    return totals;
  }

  Widget _dayBreakdown(
    BuildContext context, {
    required String period,
    required int day,
    required List<TransactionRecord> thisMonth,
    required List<TransactionRecord> lastMonth,
    required int lastDays,
    required Size chartSize,
    required Offset hover,
  }) {
    const width = 240.0;
    final left = (hover.dx + 16).clamp(0.0, (chartSize.width - width).clamp(0.0, chartSize.width));
    final top = (hover.dy + 16).clamp(0.0, (chartSize.height - 160).clamp(0.0, chartSize.height));
    final thisDay = _expensesOnDay(thisMonth, day);
    final lastDay = day <= lastDays ? _expensesOnDay(lastMonth, day) : const <TransactionRecord>[];
    final thisTotals = _totalsByCategory(thisDay);
    final lastTotals = _totalsByCategory(lastDay);
    final thisTotal = thisDay.fold<int>(0, (sum, tx) => sum + tx.amountCents);
    final lastTotal = lastDay.fold<int>(0, (sum, tx) => sum + tx.amountCents);
    Widget section(String title, Map<String, int> totals, int total) {
      final names = totals.keys.toList()..sort((a, b) => totals[b]!.compareTo(totals[a]!));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.labelLarge),
          if (names.isEmpty)
            const Text('No spending')
          else ...[
            for (final name in names)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  children: [
                    Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
                    Text(formatCents(totals[name]!)),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  const Expanded(child: Text('Total')),
                  Text(formatCents(total)),
                ],
              ),
            ),
          ],
        ],
      );
    }

    return Positioned(
      left: left,
      top: top,
      child: IgnorePointer(
        child: Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(12),
          color: Theme.of(context).cardTheme.color ?? Colors.white,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: width, minWidth: 200),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Day $day · ${formatPeriod(period)}', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  section('This month', thisTotals, thisTotal),
                  const SizedBox(height: 8),
                  section('Last month', lastTotals, lastTotal),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _categoryChart(
    BuildContext context,
    List<TransactionRecord> thisMonth,
    List<TransactionRecord> lastMonth,
  ) {
    final thisTotals = <String, int>{};
    final lastTotals = <String, int>{};
    for (final tx in thisMonth) {
      final name = widget.store.nameForCategory(tx.categoryId);
      thisTotals[name] = (thisTotals[name] ?? 0) + tx.amountCents;
    }
    for (final tx in lastMonth) {
      final name = widget.store.nameForCategory(tx.categoryId);
      lastTotals[name] = (lastTotals[name] ?? 0) + tx.amountCents;
    }
    final names = {...thisTotals.keys, ...lastTotals.keys}.toList()
      ..sort((a, b) {
        final byAmount = (thisTotals[b] ?? 0).compareTo(thisTotals[a] ?? 0);
        if (byAmount != 0) {
          return byAmount;
        }
        return a.compareTo(b);
      });
    var maxCents = 0;
    for (final name in names) {
      final current = thisTotals[name] ?? 0;
      final previous = lastTotals[name] ?? 0;
      if (current > maxCents) {
        maxCents = current;
      }
      if (previous > maxCents) {
        maxCents = previous;
      }
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: 480,
        child: Column(
          children: [
            for (final name in names)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
                        Text(_axisMoney(thisTotals[name] ?? 0)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final lastWidth =
                            maxCents == 0 ? 0.0 : constraints.maxWidth * ((lastTotals[name] ?? 0) / maxCents);
                        final thisWidth =
                            maxCents == 0 ? 0.0 : constraints.maxWidth * ((thisTotals[name] ?? 0) / maxCents);
                        return Column(
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                height: 8,
                                width: lastWidth,
                                decoration: BoxDecoration(
                                  color: _lastMonthColor,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                height: 8,
                                width: thisWidth,
                                decoration: BoxDecoration(
                                  color: _thisMonthColor(thisTotals[name] ?? 0, lastTotals[name] ?? 0),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DashboardNetWorthRow extends StatelessWidget {
  const _DashboardNetWorthRow({required this.store});

  final BudgetStore store;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 900) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DashboardNetWorthChart(store: store, expand: false),
              const SizedBox(height: 16),
              _DashboardGoalsChart(store: store, expand: false),
            ],
          );
        }
        return SizedBox(
          height: _dashboardPanelHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _DashboardNetWorthChart(store: store, expand: true)),
              const SizedBox(width: 16),
              Expanded(child: _DashboardGoalsChart(store: store, expand: true)),
            ],
          ),
        );
      },
    );
  }
}

class _DashboardGoalsChart extends StatelessWidget {
  const _DashboardGoalsChart({required this.store, required this.expand});

  final BudgetStore store;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final type = store.fileSettings?.budgetType;
    final summary = store.homeSummary;
    final pipes = <({String name, String role, int actual, int planned})>[];
    if (summary != null && _isHybrid(type)) {
      for (final rule in summary.rules) {
        pipes.add((name: rule.name, role: rule.role, actual: rule.actualCents, planned: rule.plannedCents));
      }
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Goals', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            if (pipes.isEmpty)
              const Text('No category goals for this budget type.')
            else
              for (var i = 0; i < pipes.length; i++)
                if (expand)
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _goalPipe(context, pipes[i].name, pipes[i].role, pipes[i].actual, pipes[i].planned),
                    ),
                  )
                else ...[
                  if (i > 0) const SizedBox(height: 12),
                  _goalPipe(context, pipes[i].name, pipes[i].role, pipes[i].actual, pipes[i].planned),
                ],
          ],
        ),
      ),
    );
  }
}

Widget _goalPipe(BuildContext context, String name, String role, int actual, int planned) {
  final savingsLike = role == 'savings' || role == 'debt_paydown';
  final met = savingsLike ? actual >= planned : actual <= planned;
  final ratio = planned <= 0 ? (actual > 0 ? 1.0 : 0.0) : actual / planned;
  final fill = ratio.clamp(0.0, 1.0);
  final color = met ? const Color(0xFF81C784) : const Color(0xFFE57373);
  final percent = (ratio * 100).round();
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(child: Text(name, style: Theme.of(context).textTheme.bodyMedium)),
          Text('$percent%'),
        ],
      ),
      const SizedBox(height: 6),
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: 16,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Color(0xFFE2D9CB)),
              FractionallySizedBox(
                widthFactor: fill,
                alignment: Alignment.centerLeft,
                child: ColoredBox(color: color),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _DashboardNetWorthChart extends StatefulWidget {
  const _DashboardNetWorthChart({required this.store, required this.expand});

  final BudgetStore store;
  final bool expand;

  @override
  State<_DashboardNetWorthChart> createState() => _DashboardNetWorthChartState();
}

class _DashboardNetWorthChartState extends State<_DashboardNetWorthChart> {
  int? _hoverIndex;
  Offset? _hoverOffset;
  static const _lineColor = Color(0xFF0E6B66);

  @override
  Widget build(BuildContext context) {
    final points = widget.store.netWorthByMonth;
    final latest = points.isEmpty ? 0 : points.last.amountCents;
    final previous = points.length >= 2 ? points[points.length - 2].amountCents : null;
    final change = previous == null ? null : latest - previous;
    final titleStyle = Theme.of(context).textTheme.titleMedium;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '\$${formatCents(latest)} Net Worth',
                  style: titleStyle?.copyWith(color: Colors.black, fontWeight: FontWeight.w700),
                ),
                if (change != null && change != 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        change > 0 ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                        size: 22,
                        color: change > 0 ? const Color(0xFF2E7D32) : const Color(0xFFC62828),
                      ),
                      Text(
                        '\$${formatCents(change.abs())}',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: change > 0 ? const Color(0xFF2E7D32) : const Color(0xFFC62828),
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (points.isEmpty)
              const Text('Add an account to track net worth by month.')
            else if (widget.expand)
              Expanded(child: _netWorthPlot(context, points))
            else
              SizedBox(height: 260, child: _netWorthPlot(context, points)),
          ],
        ),
      ),
    );
  }

  Widget _netWorthPlot(BuildContext context, List<MonthSpend> points) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return MouseRegion(
          onHover: (event) {
            final index = _NetWorthPainter.indexAt(
              event.localPosition.dx,
              constraints.maxWidth,
              points.length,
            );
            setState(() {
              _hoverIndex = index;
              _hoverOffset = event.localPosition;
            });
          },
          onExit: (_) => setState(() {
            _hoverIndex = null;
            _hoverOffset = null;
          }),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _NetWorthPainter(
                    points: points,
                    hoveredIndex: _hoverIndex,
                    ticks: _signedAxisTicks(points),
                    axisLabel: _axisMoney,
                    monthLabel: formatMonthAbbrev,
                    labelStyle: Theme.of(context).textTheme.labelSmall ?? const TextStyle(fontSize: 11),
                    lineColor: _lineColor,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
              if (_hoverIndex != null && _hoverOffset != null && _hoverIndex! < points.length)
                _netWorthTip(context, points[_hoverIndex!], constraints.biggest, _hoverOffset!),
            ],
          ),
        );
      },
    );
  }

  Widget _netWorthTip(BuildContext context, MonthSpend point, Size chartSize, Offset hover) {
    const width = 180.0;
    final left = (hover.dx + 16).clamp(0.0, (chartSize.width - width).clamp(0.0, chartSize.width));
    final top = (hover.dy + 16).clamp(0.0, (chartSize.height - 72).clamp(0.0, chartSize.height));
    return Positioned(
      left: left,
      top: top,
      child: IgnorePointer(
        child: Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(12),
          color: Theme.of(context).cardTheme.color ?? Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(formatPeriod(point.period), style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text('\$${formatCents(point.amountCents)}'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

List<int> _signedAxisTicks(List<MonthSpend> points) {
  var lo = 0;
  var hi = 0;
  for (final point in points) {
    if (point.amountCents < lo) {
      lo = point.amountCents;
    }
    if (point.amountCents > hi) {
      hi = point.amountCents;
    }
  }
  if (lo == hi) {
    lo -= 10000;
    hi += 10000;
  }
  return _ticksFromRange(lo, hi);
}

class _NetWorthPainter extends CustomPainter {
  _NetWorthPainter({
    required this.points,
    this.hoveredIndex,
    required this.ticks,
    required this.axisLabel,
    required this.monthLabel,
    required this.labelStyle,
    required this.lineColor,
  });

  static const plotLeft = 72.0;
  static const plotRight = 16.0;
  static const plotTop = 16.0;
  static const plotBottom = 32.0;

  final List<MonthSpend> points;
  final int? hoveredIndex;
  final List<int> ticks;
  final String Function(int cents) axisLabel;
  final String Function(String period) monthLabel;
  final TextStyle labelStyle;
  final Color lineColor;

  static int? indexAt(double x, double width, int count) {
    final right = width - plotRight;
    if (count < 1 || x < plotLeft || x > right) {
      return null;
    }
    if (count == 1) {
      return 0;
    }
    final t = ((x - plotLeft) / (right - plotLeft)).clamp(0.0, 1.0);
    return (t * (count - 1)).round();
  }

  @override
  void paint(Canvas canvas, Size size) {
    const left = plotLeft;
    const right = plotRight;
    const top = plotTop;
    const bottom = plotBottom;
    if (size.width < left + right + 40 || size.height < top + bottom + 40 || points.isEmpty || ticks.length < 2) {
      return;
    }
    final plot = Rect.fromLTRB(left, top, size.width - right, size.height - bottom);
    final minCents = ticks.first;
    final maxCents = ticks.last;
    final grid = Paint()
      ..color = const Color(0xFFE2D9CB)
      ..strokeWidth = 1;
    for (final tick in ticks) {
      final y = _y(plot, tick, minCents, maxCents);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      final label = TextPainter(
        text: TextSpan(text: axisLabel(tick), style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: left - 6);
      label.paint(canvas, Offset(0, y - label.height / 2));
    }
    if (minCents < 0 && maxCents > 0) {
      final zeroY = _y(plot, 0, minCents, maxCents);
      canvas.drawLine(
        Offset(plot.left, zeroY),
        Offset(plot.right, zeroY),
        Paint()
          ..color = const Color(0xFF8A8A8A)
          ..strokeWidth = 1.2,
      );
    }
    final path = Path();
    final area = Path();
    Offset? first;
    Offset? last;
    for (var i = 0; i < points.length; i++) {
      final point = _point(plot, i, points[i].amountCents, minCents, maxCents);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
        area.moveTo(point.dx, plot.bottom);
        area.lineTo(point.dx, point.dy);
        first = point;
      } else {
        path.lineTo(point.dx, point.dy);
        area.lineTo(point.dx, point.dy);
      }
      last = point;
    }
    if (last != null && first != null) {
      area.lineTo(last.dx, plot.bottom);
      area.close();
      canvas.drawPath(area, Paint()..color = lineColor.withValues(alpha: 0.18));
      canvas.drawPath(
        path,
        Paint()
          ..color = lineColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round,
      );
    }
    final skip = points.length > 12 ? (points.length / 8).ceil() : 1;
    for (var i = 0; i < points.length; i++) {
      if (i != 0 && i != points.length - 1 && i % skip != 0) {
        continue;
      }
      final point = _point(plot, i, points[i].amountCents, minCents, maxCents);
      final label = TextPainter(
        text: TextSpan(text: monthLabel(points[i].period), style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(point.dx - label.width / 2, plot.bottom + 4));
    }
    if (hoveredIndex != null && hoveredIndex! >= 0 && hoveredIndex! < points.length) {
      final point = _point(plot, hoveredIndex!, points[hoveredIndex!].amountCents, minCents, maxCents);
      canvas.drawCircle(point, 5, Paint()..color = lineColor);
    }
  }

  Offset _point(Rect plot, int index, int cents, int minCents, int maxCents) {
    final x = points.length == 1
        ? plot.left + plot.width / 2
        : plot.left + plot.width * (index / (points.length - 1));
    return Offset(x, _y(plot, cents, minCents, maxCents));
  }

  double _y(Rect plot, int cents, int minCents, int maxCents) {
    final span = (maxCents - minCents).clamp(1, 1 << 62);
    return plot.bottom - plot.height * ((cents - minCents) / span);
  }

  @override
  bool shouldRepaint(covariant _NetWorthPainter oldDelegate) {
    return oldDelegate.points != points || oldDelegate.hoveredIndex != hoveredIndex || oldDelegate.ticks != ticks;
  }
}

String _axisMoney(int cents) {
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  if (abs >= 100000000000) {
    return '$sign\$${_compactUnits(abs, 100000000000, 'B')}';
  }
  if (abs >= 100000000) {
    return '$sign\$${_compactUnits(abs, 100000000, 'M')}';
  }
  if (abs >= 100000) {
    return '$sign\$${_compactUnits(abs, 100000, 'k')}';
  }
  final text = formatCents(abs);
  final body = text.endsWith('.00') ? text.substring(0, text.length - 3) : text;
  return '$sign\$$body';
}

String _compactUnits(int absCents, int unitCents, String suffix) {
  final whole = absCents ~/ unitCents;
  final tenth = ((absCents % unitCents) * 10) ~/ unitCents;
  if (tenth == 0 || whole >= 100) {
    return '$whole$suffix';
  }
  return '$whole.$tenth$suffix';
}

int _niceStep(int target) {
  if (target <= 100) {
    return 100;
  }
  var mag = 1;
  var n = target;
  while (n >= 10) {
    n ~/= 10;
    mag *= 10;
  }
  final first = target ~/ mag;
  if (first <= 1) {
    return mag;
  }
  if (first <= 2) {
    return 2 * mag;
  }
  if (first <= 5) {
    return 5 * mag;
  }
  return 10 * mag;
}

int _floorToStep(int value, int step) {
  if (value >= 0) {
    return (value ~/ step) * step;
  }
  if (value % step == 0) {
    return value;
  }
  return (value ~/ step) * step - step;
}

int _ceilToStep(int value, int step) {
  if (value <= 0) {
    return (value ~/ step) * step;
  }
  if (value % step == 0) {
    return value;
  }
  return (value ~/ step) * step + step;
}

List<int> _ticksFromRange(int lo, int hi) {
  if (hi < lo) {
    final swap = lo;
    lo = hi;
    hi = swap;
  }
  if (lo == hi) {
    hi += 100;
  }
  var step = _niceStep(((hi - lo + 3) ~/ 4).clamp(1, 1 << 62));
  var start = _floorToStep(lo, step);
  var end = _ceilToStep(hi, step);
  if (start == end) {
    end += step;
  }
  var ticks = [for (var value = start; value <= end; value += step) value];
  while (ticks.length > 7) {
    step *= 2;
    start = _floorToStep(lo, step);
    end = _ceilToStep(hi, step);
    if (start == end) {
      end += step;
    }
    ticks = [for (var value = start; value <= end; value += step) value];
  }
  return ticks;
}

List<int> _axisTicks(int maxCents) {
  if (maxCents <= 0) {
    return const [0, 100];
  }
  return _ticksFromRange(0, maxCents);
}

class _SpendComparePainter extends CustomPainter {
  _SpendComparePainter({
    required this.thisMonth,
    required this.lastMonth,
    required this.days,
    required this.throughDay,
    this.hoveredDay,
    required this.maxCents,
    required this.ticks,
    required this.axisLabel,
    required this.dayLabel,
    required this.highlightLabel,
    required this.labelStyle,
    required this.thisMonthColor,
    required this.lastMonthColor,
  });

  static const plotLeft = 64.0;
  static const plotRight = 16.0;
  static const plotTop = 20.0;
  static const plotBottom = 32.0;

  final List<int> thisMonth;
  final List<int> lastMonth;
  final int days;
  final int throughDay;
  final int? hoveredDay;
  final int maxCents;
  final List<int> ticks;
  final String Function(int cents) axisLabel;
  final String Function(int day) dayLabel;
  final String highlightLabel;
  final TextStyle labelStyle;
  final Color thisMonthColor;
  final Color lastMonthColor;

  static int? dayAt(double x, double width, int days) {
    final right = width - plotRight;
    if (days < 1 || x < plotLeft || x > right) {
      return null;
    }
    if (days == 1) {
      return 1;
    }
    final t = ((x - plotLeft) / (right - plotLeft)).clamp(0.0, 1.0);
    return (t * (days - 1)).round() + 1;
  }

  @override
  void paint(Canvas canvas, Size size) {
    const left = plotLeft;
    const right = plotRight;
    const top = plotTop;
    const bottom = plotBottom;
    if (size.width < left + right + 40 || size.height < top + bottom + 40) {
      return;
    }
    final plot = Rect.fromLTRB(left, top, size.width - right, size.height - bottom);
    final grid = Paint()
      ..color = const Color(0xFFE2D9CB)
      ..strokeWidth = 1;
    for (final tick in ticks) {
      final y = _y(plot, tick);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      final label = TextPainter(
        text: TextSpan(text: axisLabel(tick), style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: left - 6);
      label.paint(canvas, Offset(0, y - label.height / 2));
    }
    _drawSeries(
      canvas,
      plot,
      lastMonth,
      lastMonth.length < days ? lastMonth.length : days,
      lastMonthColor,
      fill: false,
    );
    _drawSeries(canvas, plot, thisMonth, throughDay, thisMonthColor, fill: true);
    if (hoveredDay != null) {
      final x = _x(plot, hoveredDay!);
      canvas.drawLine(
        Offset(x, plot.top),
        Offset(x, plot.bottom),
        Paint()
          ..color = const Color(0xFF1B2430).withValues(alpha: 0.28)
          ..strokeWidth = 1,
      );
    }
    if (throughDay > 0) {
      final point = _point(plot, throughDay, thisMonth[throughDay - 1]);
      canvas.drawCircle(point, 5, Paint()..color = thisMonthColor);
      canvas.drawCircle(point, 3, Paint()..color = Colors.white);
      final badge = TextPainter(
        text: TextSpan(
          text: highlightLabel,
          style: labelStyle.copyWith(color: thisMonthColor, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      var badgeX = point.dx + 8;
      if (badgeX + badge.width > plot.right) {
        badgeX = point.dx - badge.width - 8;
      }
      badge.paint(canvas, Offset(badgeX, point.dy - badge.height - 6));
    }
    for (var day = 5; day <= days; day += 5) {
      final x = _x(plot, day);
      final label = TextPainter(
        text: TextSpan(text: dayLabel(day), style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(x - label.width / 2, plot.bottom + 8));
    }
  }

  void _drawSeries(Canvas canvas, Rect plot, List<int> values, int count, Color color, {required bool fill}) {
    if (count <= 0 || values.isEmpty) {
      return;
    }
    final path = Path()..moveTo(_x(plot, 1), _y(plot, values[0]));
    final end = count < values.length ? count : values.length;
    for (var i = 2; i <= end; i++) {
      path.lineTo(_x(plot, i), _y(plot, values[i - 1]));
    }
    if (fill) {
      final area = Path.from(path)
        ..lineTo(_x(plot, end), plot.bottom)
        ..lineTo(_x(plot, 1), plot.bottom)
        ..close();
      canvas.drawPath(area, Paint()..color = color.withValues(alpha: 0.28));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
  }

  double _x(Rect plot, int day) {
    if (days <= 1) {
      return plot.left;
    }
    return plot.left + (plot.width * (day - 1) / (days - 1));
  }

  double _y(Rect plot, int cents) {
    return plot.bottom - plot.height * (cents / maxCents).clamp(0, 1);
  }

  Offset _point(Rect plot, int day, int cents) => Offset(_x(plot, day), _y(plot, cents));

  @override
  bool shouldRepaint(covariant _SpendComparePainter oldDelegate) {
    return oldDelegate.thisMonth != thisMonth ||
        oldDelegate.lastMonth != lastMonth ||
        oldDelegate.throughDay != throughDay ||
        oldDelegate.hoveredDay != hoveredDay ||
        oldDelegate.maxCents != maxCents;
  }
}

class BudgetScreen extends StatefulWidget {
  const BudgetScreen({super.key, required this.store});

  final BudgetStore store;

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen> {
  var _mode = 0;
  var _slice = 0;
  String? _seenPeriod;

  BudgetStore get store => widget.store;

  @override
  Widget build(BuildContext context) {
    final type = store.fileSettings?.budgetType;
    final typeLabel = budgetTypes[type] ?? '50/30/20 Hybrid';
    final summary = store.summary;
    final period = store.period;
    if (_seenPeriod != period) {
      _seenPeriod = period;
      _slice = 0;
    }
    final days = daysInPeriod(period);
    final weekCount = (days / 7).ceil();
    if (_mode == 1 && _slice >= weekCount) {
      _slice = 0;
    }
    if (_mode == 2 && _slice >= days) {
      _slice = 0;
    }
    final slice = _sliceRange(days);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
      children: [
        _header(context),
        if (summary == null)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: _Empty(text: 'No summary yet.'),
          )
        else if (!_isHybrid(type))
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: _Empty(text: 'Choose 50/30/20 Hybrid in Budget Settings.'),
          )
        else ...[
          const SizedBox(height: 26),
          _summaryCards(context, summary),
          if (summary.rules.isNotEmpty) ...[
            const SizedBox(height: 18),
            _allocationPanel(context, summary, typeLabel),
          ],
          const SizedBox(height: 18),
          _categoryToolbar(context, summary, period, slice, days),
          if (_mode != 0) ...[
            const SizedBox(height: 12),
            _periodPicker(context, period, days, weekCount),
          ],
          const SizedBox(height: 15),
          _categoryTable(context, summary, period, slice, days),
          if (_mode != 0)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Text(
                'Week and day planned amounts are a calendar-day share of the monthly plan. Actuals use transactions in the selected dates.',
                style: TextStyle(fontSize: 12, height: 1.7, color: Color(0xFF788491)),
              ),
            ),
        ],
      ],
    );
  }

  ({int startDay, int endDay}) _sliceRange(int days) {
    if (_mode == 1) {
      final startDay = _slice * 7 + 1;
      return (startDay: startDay, endDay: (startDay + 6).clamp(1, days));
    }
    if (_mode == 2) {
      final day = _slice + 1;
      return (startDay: day, endDay: day);
    }
    return (startDay: 1, endDay: days);
  }

  Widget _header(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Budget',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.9,
                    ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Monthly overview & category breakdown',
                style: TextStyle(color: Color(0xFF75818E), fontSize: 13),
              ),
            ],
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).cardTheme.color ?? Colors.white,
            border: Border.all(color: const Color(0xFFDFE5E9)),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Previous month',
                onPressed: () => store.setPeriod(shiftPeriod(store.period, -1)),
                icon: const Icon(Icons.chevron_left),
              ),
              SizedBox(
                width: 148,
                child: Text(
                  formatPeriodLong(store.period),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: () => store.setPeriod(shiftPeriod(store.period, 1)),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaryCards(BuildContext context, MonthSummary summary) {
    final savingsRule = summary.rules.where((rule) => rule.role == 'savings').firstOrNull;
    final savingsActual = savingsRule?.actualCents ?? 0;
    final savingsPlanned = savingsRule?.plannedCents ?? 0;
    final after = summary.incomeCents - summary.outflowsCents - savingsActual;
    final cards = [
      _SummarySpec(
        'Income',
        summary.incomeCents,
        'Monthly take-home',
        Icons.trending_up,
        const Color(0xFFE5F5ED),
        const Color(0xFF087857),
      ),
      _SummarySpec(
        'Expenses',
        summary.outflowsCents,
        'Needs and wants',
        Icons.trending_down,
        const Color(0xFFFDECEE),
        const Color(0xFFC6424B),
      ),
      _SummarySpec(
        'Savings',
        savingsRule == null ? null : savingsActual,
        savingsRule == null ? 'No savings goal' : 'of \$${formatCents(savingsPlanned)} goal',
        Icons.savings_outlined,
        const Color(0xFFF1EBF8),
        const Color(0xFF8B64AF),
      ),
      _SummarySpec(
        'After savings',
        after,
        'Income − expenses − savings',
        Icons.account_balance_wallet_outlined,
        const Color(0xFFEDF2F7),
        const Color(0xFF57708E),
        emphasizeNegative: true,
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth < 680
            ? 1
            : constraints.maxWidth < 1050
                ? 2
                : 4;
        const gap = 15.0;
        final width = (constraints.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final spec in cards)
              SizedBox(width: width, child: _summaryCard(context, spec)),
          ],
        );
      },
    );
  }

  Widget _summaryCard(BuildContext context, _SummarySpec spec) {
    final negative = spec.emphasizeNegative && (spec.cents ?? 0) < 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: spec.iconBg,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(spec.icon, size: 18, color: spec.iconColor),
                ),
                const SizedBox(width: 9),
                Text(
                  spec.title,
                  style: const TextStyle(color: Color(0xFF65717E), fontSize: 13, fontWeight: FontWeight.w500),
                ),
              ],
            ),
            const SizedBox(height: 15),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                spec.cents == null ? '—' : '\$${formatCents(spec.cents!)}',
                maxLines: 1,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      letterSpacing: -1,
                      color: negative ? const Color(0xFFC6424B) : null,
                    ),
              ),
            ),
            const SizedBox(height: 7),
            Text(spec.subtitle, style: const TextStyle(color: Color(0xFF768290), fontSize: 15)),
          ],
        ),
      ),
    );
  }

  Widget _allocationPanel(BuildContext context, MonthSummary summary, String typeLabel) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 19, 22, 19),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Monthly allocation',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEDF3F1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    typeLabel.contains('/') ? typeLabel.replaceAll('/', ' / ') : typeLabel,
                    style: const TextStyle(color: Color(0xFF327563), fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 12,
                child: Row(
                  children: [
                    for (var i = 0; i < summary.rules.length; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      Expanded(
                        flex: _allocationFlex(summary.rules[i]),
                        child: ColoredBox(color: _bucketColor(summary.rules[i].name, summary.rules[i].role)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 15),
            Wrap(
              spacing: 30,
              runSpacing: 8,
              children: [
                for (final rule in summary.rules)
                  Text.rich(
                    TextSpan(
                      style: const TextStyle(fontSize: 15, color: Color(0xFF65717E)),
                      children: [
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Container(
                            width: 11,
                            height: 11,
                            margin: const EdgeInsets.only(right: 7),
                            decoration: BoxDecoration(
                              color: _bucketColor(rule.name, rule.role),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                        TextSpan(text: '${rule.name} ${_percentOfIncome(rule.plannedCents, summary.incomeCents)}% '),
                        TextSpan(
                          text: '\$${formatCents(rule.plannedCents)}',
                          style: const TextStyle(color: Color(0xFF2E3B48), fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  int _allocationFlex(SummaryRule rule) {
    final saved = _allocation(rule.categoryId);
    if (saved?.percentBps != null && saved!.percentBps! > 0) {
      return saved.percentBps!.clamp(1, 10000);
    }
    final income = store.summary?.incomeCents ?? 0;
    if (income > 0 && rule.plannedCents > 0) {
      return ((rule.plannedCents * 1000) ~/ income).clamp(1, 1000);
    }
    return 1;
  }

  Widget _categoryToolbar(
    BuildContext context,
    MonthSummary summary,
    String period,
    ({int startDay, int endDay}) slice,
    int days,
  ) {
    final range = _rangeLabel(period, slice, days);
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Budget categories',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(letterSpacing: -0.4, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(range, style: const TextStyle(color: Color(0xFF75818E), fontSize: 13)),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(
              onPressed: () {
                final parents = summary.rules.map((rule) => rule.categoryId).toList();
                final allOpen = parents.every((id) => store.expandedBudgetCategories[id] ?? false);
                setState(() {
                  for (final id in parents) {
                    store.expandedBudgetCategories[id] = !allOpen;
                  }
                });
              },
              child: Text(
                summary.rules.every((rule) => store.expandedBudgetCategories[rule.categoryId] ?? false) ? 'Collapse all' : 'Expand all',
                style: const TextStyle(color: Color(0xFF146B59), fontWeight: FontWeight.w600, fontSize: 12),
              ),
            ),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Month')),
                ButtonSegment(value: 1, label: Text('Week')),
                ButtonSegment(value: 2, label: Text('Day')),
              ],
              selected: {_mode},
              onSelectionChanged: (next) => setState(() {
                _mode = next.first;
                _slice = 0;
              }),
            ),
          ],
        ),
      ],
    );
  }

  String _rangeLabel(String period, ({int startDay, int endDay}) slice, int days) {
    if (_mode == 0) {
      return formatPeriodLong(period);
    }
    final short = formatMonthShortName(period);
    final year = period.split('-').first;
    if (slice.startDay == slice.endDay) {
      return '$short ${slice.startDay}, $year · 1 day';
    }
    final span = slice.endDay - slice.startDay + 1;
    return '$short ${slice.startDay} – $short ${slice.endDay}, $year · $span days';
  }

  Widget _periodPicker(BuildContext context, String period, int days, int weekCount) {
    final short = formatMonthShortName(period);
    if (_mode == 1) {
      return Wrap(
        spacing: 7,
        runSpacing: 7,
        children: [
          for (var i = 0; i < weekCount; i++)
            FilledButton.tonal(
              style: FilledButton.styleFrom(
                backgroundColor: _slice == i ? const Color(0xFF146B59) : Colors.white,
                foregroundColor: _slice == i ? Colors.white : const Color(0xFF202D39),
                side: BorderSide(color: _slice == i ? const Color(0xFF146B59) : const Color(0xFFDFE5E9)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                textStyle: const TextStyle(fontSize: 12),
              ),
              onPressed: () => setState(() => _slice = i),
              child: Text('Week ${i + 1} · $short ${i * 7 + 1}–${((i + 1) * 7).clamp(1, days)}'),
            ),
        ],
      );
    }
    return Row(
      children: [
        IconButton(
          onPressed: _slice == 0 ? null : () => setState(() => _slice -= 1),
          icon: const Icon(Icons.chevron_left),
        ),
        DropdownButton<int>(
          value: _slice,
          onChanged: (value) {
            if (value != null) {
              setState(() => _slice = value);
            }
          },
          items: [
            for (var i = 0; i < days; i++)
              DropdownMenuItem(value: i, child: Text(formatWeekdayDate(period, i + 1))),
          ],
        ),
        IconButton(
          onPressed: _slice == days - 1 ? null : () => setState(() => _slice += 1),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }

  Widget _categoryTable(
    BuildContext context,
    MonthSummary summary,
    String period,
    ({int startDay, int endDay}) slice,
    int days,
  ) {
    final rows = _tableRows(summary, period, slice, days);
    if (rows.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: Text('No budget data for this month.')),
        ),
      );
    }
    var mains = 0;
    var subs = 0;
    for (final row in rows) {
      if (row.parent) {
        mains += 1;
      } else {
        subs += 1;
      }
    }
    const categoryWidth = 400.0;
    const metricsMinWidth = 760.0;
    const headerHeight = 44.0;
    double rowHeight(_BudgetTableRow row) {
      if (!row.parent) {
        return 68.0;
      }
      if (row.carryoverLabel != null && row.remainingLabel != null) {
        return 128.0;
      }
      return row.remainingLabel == null ? 80.0 : 108.0;
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final remaining = (constraints.maxWidth - categoryWidth).clamp(0.0, double.infinity);
              final metricsWidth = remaining < metricsMinWidth ? metricsMinWidth : remaining;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: categoryWidth,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        border: Border(right: BorderSide(color: Color(0xFFE6EAEE))),
                      ),
                      child: Column(
                        children: [
                          SizedBox(height: headerHeight, child: _tableHeaderCategory()),
                          for (final row in rows)
                            SizedBox(height: rowHeight(row), child: _tableCategoryCell(context, row)),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: metricsWidth,
                        child: Column(
                          children: [
                            SizedBox(height: headerHeight, child: _tableHeaderMetrics()),
                            for (final row in rows)
                              SizedBox(height: rowHeight(row), child: _tableMetricsCell(context, row)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$mains main categor${mains == 1 ? 'y' : 'ies'} · $subs subcategor${subs == 1 ? 'y' : 'ies'}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF75818E)),
                  ),
                ),
                const Icon(Icons.circle, size: 9, color: Color(0xFF2B9D79)),
                const SizedBox(width: 6),
                const Text('Met / within budget', style: TextStyle(fontSize: 12, color: Color(0xFF75818E))),
                const SizedBox(width: 16),
                const Icon(Icons.circle, size: 9, color: Color(0xFFDC616A)),
                const SizedBox(width: 6),
                const Text('Over budget / below goal', style: TextStyle(fontSize: 12, color: Color(0xFF75818E))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static const _metricsHeaderStyle = TextStyle(
    fontSize: 11,
    color: Color(0xFF74808F),
    fontWeight: FontWeight.w600,
    letterSpacing: 0.25,
  );

  Widget _tableHeaderCategory() {
    return const ColoredBox(
      color: Color(0xFFFAFBFC),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: EdgeInsets.only(left: 22),
          child: Text('Category', style: _metricsHeaderStyle),
        ),
      ),
    );
  }

  Widget _tableHeaderMetrics() {
    return const ColoredBox(
      color: Color(0xFFFAFBFC),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            Expanded(child: Align(alignment: Alignment.centerRight, child: Text('% of month', style: _metricsHeaderStyle))),
            Expanded(child: Align(alignment: Alignment.centerRight, child: Text('Planned', style: _metricsHeaderStyle))),
            Expanded(child: Align(alignment: Alignment.centerRight, child: Text('Actual', style: _metricsHeaderStyle))),
            Expanded(child: Align(alignment: Alignment.centerRight, child: Text('Remaining', style: _metricsHeaderStyle))),
            Expanded(flex: 2, child: Align(alignment: Alignment.centerRight, child: Text('Progress', style: _metricsHeaderStyle))),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: EdgeInsets.only(right: 14),
                  child: Text('Status', style: _metricsHeaderStyle),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tableCategoryCell(BuildContext context, _BudgetTableRow row) {
    return Material(
      color: row.parent ? Colors.white : const Color(0xFFFBFCFD),
      child: InkWell(
        onTap: row.onOpen ?? row.onToggle,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: row.parent ? Colors.white : const Color(0xFFFBFCFD),
            border: const Border(bottom: BorderSide(color: Color(0xFFEDF0F3))),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
            child: Row(
              children: [
                if (row.parent && row.onToggle != null)
                  Icon(row.expanded ? Icons.expand_more : Icons.chevron_right, size: 18, color: const Color(0xFF758392))
                else if (row.parent)
                  const SizedBox(width: 18)
                else
                  Container(
                    width: 17,
                    height: 19,
                    margin: const EdgeInsets.only(right: 6, top: 2),
                    decoration: const BoxDecoration(
                      border: Border(
                        left: BorderSide(color: Color(0xFFD5DDE4)),
                        bottom: BorderSide(color: Color(0xFFD5DDE4)),
                      ),
                    ),
                  ),
                if (row.parent) ...[
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: row.color.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(row.icon, size: 19, color: row.color),
                  ),
                  const SizedBox(width: 11),
                ],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: row.parent ? FontWeight.w600 : FontWeight.w500,
                          fontSize: row.parent ? 17.5 : 16.25,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        row.subtitle,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.75, color: Color(0xFF7B8794)),
                      ),
                      if (row.carryoverLabel != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          row.carryoverLabel!,
                          softWrap: true,
                          style: const TextStyle(fontSize: 13.75, color: Color(0xFF7B8794)),
                        ),
                      ],
                      if (row.remainingLabel != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          row.remainingLabel!,
                          softWrap: true,
                          style: const TextStyle(fontSize: 13.75, color: Color(0xFF7B8794)),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tableMetricsCell(BuildContext context, _BudgetTableRow row) {
    final leftover = row.savings ? row.remainingCents <= 0 : row.remainingCents >= 0;
    final remainingColor = leftover ? const Color(0xFF087857) : const Color(0xFFC6424B);
    final statusColor = row.met ? const Color(0xFF087857) : const Color(0xFFC6424B);
    final fill = row.plannedCents <= 0 ? (row.actualCents > 0 ? 1.0 : 0.0) : (row.actualCents / row.plannedCents).clamp(0.0, 1.0);
    final pct = row.plannedCents <= 0 ? (row.actualCents > 0 ? 100.0 : 0.0) : row.actualCents * 100 / row.plannedCents;
    return Material(
      color: row.parent ? Colors.white : const Color(0xFFFBFCFD),
      child: InkWell(
        onTap: row.onOpen ?? row.onToggle,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: row.parent ? Colors.white : const Color(0xFFFBFCFD),
            border: const Border(bottom: BorderSide(color: Color(0xFFEDF0F3))),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text('${row.monthPercent}%'),
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text('\$${formatCents(row.plannedCents)}'),
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text('\$${formatCents(row.actualCents)}'),
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(formatDollars(row.remainingCents), style: TextStyle(color: remainingColor, fontWeight: FontWeight.w600)),
                        if (row.savings)
                          const Text('to save', style: TextStyle(fontSize: 10, color: Color(0xFF7B8794))),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${pct.toStringAsFixed(1)}%', style: const TextStyle(fontSize: 11, color: Color(0xFF6C7986))),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: SizedBox(
                            height: 6,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                const ColoredBox(color: Color(0xFFE8EDF0)),
                                FractionallySizedBox(
                                  widthFactor: fill,
                                  alignment: Alignment.centerLeft,
                                  child: ColoredBox(color: row.met ? const Color(0xFF2B9D79) : const Color(0xFFDC616A)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                        decoration: BoxDecoration(
                          color: row.met ? const Color(0xFFE5F5ED) : const Color(0xFFFDECEE),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              row.met ? Icons.check : Icons.error_outline,
                              size: 13,
                              color: statusColor,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                row.status,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: statusColor, fontWeight: FontWeight.w600, fontSize: 11),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<_BudgetTableRow> _tableRows(
    MonthSummary summary,
    String period,
    ({int startDay, int endDay}) slice,
    int days,
  ) {
    final fraction = (slice.endDay - slice.startDay + 1) / days;
    final start = _dateOn(period, slice.startDay);
    final endExclusive = _dateAfter(period, slice.endDay);
    final rows = <_BudgetTableRow>[];
    for (final rule in summary.rules) {
      final nested = summary.envelopes.where((line) => line.budgetCategoryId == rule.categoryId).toList();
      final expanded = store.expandedBudgetCategories[rule.categoryId] ?? false;
      final plannedMonth = rule.plannedCents;
      final rawCarryover = rule.role == 'savings' ? null : rule.carryoverCents;
      final carryover = (rawCarryover == null || rawCarryover < 0) ? 0 : rawCarryover;
      final availableMonth = plannedMonth + carryover;
      final planned = _mode == 0 ? plannedMonth : (plannedMonth * fraction).round();
      final available = _mode == 0 ? availableMonth : (availableMonth * fraction).round();
      final actual = _mode == 0 ? rule.actualCents : _ruleActual(rule, nested, start, endExclusive);
      final left = rule.unallocatedCents;
      final subtitle =
          '${_roleLabel(rule.role)}${nested.isNotEmpty ? ' · ${nested.length} ${nested.length == 1 ? 'subcategory' : 'subcategories'}' : ''}';
      rows.add(
        _lineRow(
          name: rule.name,
          role: rule.role,
          subtitle: subtitle,
          carryoverLabel: rawCarryover != null ? 'Rollover ${formatDollars(carryover)}' : null,
          remainingLabel: left != null ? 'Unassigned ${formatDollars(left)}' : null,
          plannedMonth: plannedMonth,
          planned: planned,
          available: available,
          actual: actual,
          income: summary.incomeCents,
          parent: true,
          expanded: expanded,
          onToggle: nested.isEmpty
              ? null
              : () => setState(() => store.expandedBudgetCategories[rule.categoryId] = !expanded),
        ),
      );
      if (nested.isNotEmpty && expanded) {
        for (final line in nested) {
          final childPlannedMonth = line.thisMonthCents;
          final childAvailable = line.totalCents;
          final childPlanned = _mode == 0 ? childAvailable : (childAvailable * fraction).round();
          final childActual = _mode == 0
              ? line.actualCents
              : (rule.role == 'savings'
                  ? _categoryKindActual({line.categoryId}, 'transfer', start, endExclusive)
                  : _expenseActual({line.categoryId}, start, endExclusive));
          rows.add(
            _lineRow(
              name: line.name,
              role: rule.role,
              subtitle: _roleLabel(rule.role),
              plannedMonth: childPlannedMonth,
              planned: childPlanned,
              actual: childActual,
              income: summary.incomeCents,
              parent: false,
            ),
          );
        }
      }
    }
    _addUncategorizedRows(rows, start, endExclusive);
    return rows;
  }

  void _addUncategorizedRows(List<_BudgetTableRow> rows, String start, String endExclusive) {
    const key = '_uncategorized';
    final items = store.transactions.where((tx) {
      if (tx.kind != 'expense' || tx.categoryId != null) {
        return false;
      }
      return tx.postedOn.compareTo(start) >= 0 && tx.postedOn.compareTo(endExclusive) < 0;
    }).toList()
      ..sort((a, b) => a.postedOn.compareTo(b.postedOn));
    var expenseCents = 0;
    for (final tx in items) {
      expenseCents += tx.amountCents;
    }
    final expanded = store.expandedBudgetCategories.putIfAbsent(key, () => items.isNotEmpty);
    rows.add(
      _lineRow(
        name: 'Uncategorized',
        role: 'spending',
        subtitle: items.isEmpty
            ? 'Expenses with no category'
            : _countLabel(items.length, 'expense'),
        remainingLabel: null,
        plannedMonth: 0,
        planned: 0,
        actual: expenseCents,
        income: 0,
        parent: true,
        expanded: expanded,
        onToggle: items.isEmpty
            ? null
            : () => setState(() => store.expandedBudgetCategories[key] = !expanded),
        metOverride: items.isEmpty,
        statusOverride: items.isEmpty ? 'Clear' : 'Needs category',
      ),
    );
    if (items.isNotEmpty && expanded) {
      for (final tx in items) {
        rows.add(
          _lineRow(
            name: tx.payee,
            role: 'spending',
            subtitle: 'Expense · ${tx.postedOn}',
            plannedMonth: 0,
            planned: 0,
            actual: tx.amountCents,
            income: 0,
            parent: false,
            metOverride: false,
            statusOverride: 'Needs category',
            onOpen: () => _openEditTransaction(context, store, tx),
          ),
        );
      }
    }
  }

  String _countLabel(int count, String noun) {
    if (count == 1) {
      return '1 $noun';
    }
    return '$count ${noun}s';
  }

  _BudgetTableRow _lineRow({
    required String name,
    required String role,
    required String subtitle,
    String? carryoverLabel,
    String? remainingLabel,
    required int plannedMonth,
    required int planned,
    int? available,
    required int actual,
    required int income,
    required bool parent,
    bool expanded = true,
    VoidCallback? onToggle,
    VoidCallback? onOpen,
    bool? metOverride,
    String? statusOverride,
  }) {
    final savings = role == 'savings' || role == 'debt_paydown';
    final budgeted = available ?? planned;
    final remaining = budgeted - actual;
    final vsPlan = planned - actual;
    final met = metOverride ?? (savings ? vsPlan <= 0 : vsPlan >= 0);
    final status = statusOverride ??
        (savings
            ? (met ? 'Goal met' : '${formatDollars(vsPlan.abs())} short')
            : (met ? 'Within budget' : '${formatDollars(-vsPlan)} over'));
    return _BudgetTableRow(
      name: name,
      subtitle: subtitle,
      carryoverLabel: carryoverLabel,
      remainingLabel: remainingLabel,
      parent: parent,
      expanded: expanded,
      onToggle: onToggle,
      onOpen: onOpen,
      color: _bucketColor(name, role),
      icon: _bucketIcon(name, role),
      monthPercent: _percentOfIncome(plannedMonth, income),
      plannedCents: planned,
      budgetedCents: budgeted,
      actualCents: actual,
      remainingCents: remaining,
      met: met,
      savings: savings,
      status: status,
    );
  }

  int _ruleActual(SummaryRule rule, List<EnvelopeLine> nested, String start, String endExclusive) {
    if (rule.role == 'savings') {
      return _savingsActual(start, endExclusive);
    }
    if (rule.role == 'debt_paydown') {
      return _debtActual(start, endExclusive);
    }
    final ids = {rule.categoryId, ...nested.map((line) => line.categoryId)};
    return _expenseActual(ids, start, endExclusive);
  }

  int _expenseActual(Set<String> ids, String start, String endExclusive) {
    return _categoryKindActual(ids, 'expense', start, endExclusive);
  }

  int _categoryKindActual(Set<String> ids, String kind, String start, String endExclusive) {
    var sum = 0;
    for (final tx in store.transactions) {
      if (tx.kind != kind) {
        continue;
      }
      final categoryId = tx.categoryId;
      if (categoryId == null || !ids.contains(categoryId)) {
        continue;
      }
      if (tx.postedOn.compareTo(start) >= 0 && tx.postedOn.compareTo(endExclusive) < 0) {
        sum += tx.amountCents;
      }
    }
    return sum;
  }

  int _savingsActual(String start, String endExclusive) {
    var sum = 0;
    for (final tx in store.transactions) {
      if (tx.kind != 'transfer') {
        continue;
      }
      final destId = tx.counterpartyAccountId;
      if (destId == null) {
        continue;
      }
      final dest = store.accounts.where((account) => account.id == destId).firstOrNull;
      if (dest == null || !dest.isSavingsLike) {
        continue;
      }
      if (tx.postedOn.compareTo(start) >= 0 && tx.postedOn.compareTo(endExclusive) < 0) {
        sum += tx.amountCents;
      }
    }
    return sum;
  }

  int _debtActual(String start, String endExclusive) {
    var sum = 0;
    for (final tx in store.transactions) {
      if (tx.kind != 'debt_payment') {
        continue;
      }
      if (tx.postedOn.compareTo(start) >= 0 && tx.postedOn.compareTo(endExclusive) < 0) {
        sum += tx.amountCents;
      }
    }
    return sum;
  }

  String _dateOn(String period, int day) {
    final parts = period.split('-');
    return '${parts[0]}-${parts[1]}-${day.toString().padLeft(2, '0')}';
  }

  String _dateAfter(String period, int day) {
    final parts = period.split('-');
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final next = DateTime(year, month, day).add(const Duration(days: 1));
    return '${next.year}-${next.month.toString().padLeft(2, '0')}-${next.day.toString().padLeft(2, '0')}';
  }

  String _percentOfIncome(int planned, int income) {
    if (income <= 0) {
      return '0';
    }
    final value = planned * 10000 / income;
    final rounded = value.round();
    return _formatPercent(rounded);
  }

  AllocationRule? _allocation(String categoryId) {
    for (final rule in store.allocations) {
      if (rule.categoryId == categoryId) {
        return rule;
      }
    }
    return null;
  }
}

class _SummarySpec {
  const _SummarySpec(
    this.title,
    this.cents,
    this.subtitle,
    this.icon,
    this.iconBg,
    this.iconColor, {
    this.emphasizeNegative = false,
  });

  final String title;
  final int? cents;
  final String subtitle;
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final bool emphasizeNegative;
}

class _BudgetTableRow {
  const _BudgetTableRow({
    required this.name,
    required this.subtitle,
    this.carryoverLabel,
    this.remainingLabel,
    required this.parent,
    required this.expanded,
    required this.onToggle,
    this.onOpen,
    required this.color,
    required this.icon,
    required this.monthPercent,
    required this.plannedCents,
    required this.budgetedCents,
    required this.actualCents,
    required this.remainingCents,
    required this.met,
    required this.savings,
    required this.status,
  });

  final String name;
  final String subtitle;
  final String? carryoverLabel;
  final String? remainingLabel;
  final bool parent;
  final bool expanded;
  final VoidCallback? onToggle;
  final VoidCallback? onOpen;
  final Color color;
  final IconData icon;
  final String monthPercent;
  final int plannedCents;
  final int budgetedCents;
  final int actualCents;
  final int remainingCents;
  final bool met;
  final bool savings;
  final String status;
}

Color _bucketColor(String name, String role) {
  switch (name.trim().toLowerCase()) {
    case 'needs':
      return const Color(0xFF22866F);
    case 'wants':
      return const Color(0xFF7797CC);
    case 'savings':
      return const Color(0xFFAA8BC8);
    case 'uncategorized':
      return const Color(0xFF8A7A5A);
    default:
      return role == 'savings' ? const Color(0xFFAA8BC8) : const Color(0xFF57708E);
  }
}

IconData _bucketIcon(String name, String role) {
  switch (name.trim().toLowerCase()) {
    case 'needs':
      return Icons.home_outlined;
    case 'wants':
      return Icons.shopping_bag_outlined;
    case 'savings':
      return Icons.savings_outlined;
    case 'uncategorized':
      return Icons.label_off_outlined;
    default:
      if (role == 'savings') {
        return Icons.savings_outlined;
      }
      if (role == 'debt_paydown') {
        return Icons.credit_card;
      }
      return Icons.category_outlined;
  }
}

const _roles = {
  'spending': 'Spending',
  'savings': 'Savings',
  'debt_paydown': 'Debt paydown',
};

String _roleLabel(String role) => _roles[role] ?? role;

class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key, required this.store});

  final BudgetStore store;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: () => _add(context),
            icon: const Icon(Icons.add),
            label: const Text('Account'),
          ),
        ),
        const SizedBox(height: 12),
        if (store.accounts.isEmpty)
          const _Empty(text: 'Add a checking account, a card, or a loan.')
        else
          ...store.accounts.map((account) {
            final utilization = _creditUtilizationLine(account);
            final kind = _accountKindLabel(account.kind);
            final closed = account.closed ? ' · Closed' : '';
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: InkWell(
                onTap: () => _edit(context, account),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(account.name, style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: 4),
                            Text(account.kind == 'crypto' ? '$kind · Savings$closed' : '$kind$closed'),
                            if (account.kind == 'crypto' && account.cryptoAmount != null) ...[
                              const SizedBox(height: 4),
                              Text('Amount ${account.cryptoAmount}'),
                            ],
                            if (utilization != null) ...[
                              const SizedBox(height: 4),
                              Text(utilization),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        formatDollars(account.balanceCents),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }

  Future<void> _add(BuildContext context) async {
    final saved = await showDialog<_AddAccountResult>(
      context: context,
      builder: (context) => _AddAccountDialog(store: store),
    );
    if (saved == null) {
      return;
    }
    await store.addAccount(
      saved.name,
      saved.kind,
      saved.openingCents,
      creditLimitCents: saved.creditLimitCents,
      categoryId: saved.categoryId,
      cryptoAmount: saved.cryptoAmount,
    );
  }

  Future<void> _edit(BuildContext context, Account account) async {
    final saved = await showDialog<_AccountEditResult>(
      context: context,
      builder: (context) => _EditAccountDialog(store: store, account: account),
    );
    if (saved == null) {
      return;
    }
    if (saved.action == 'save' && saved.payload != null) {
      await store.updateAccount(account.id, saved.payload!);
      return;
    }
    if (saved.action == 'remove') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Remove ${account.name}?'),
          content: const Text(
            'If this account has transactions, it is closed instead of deleted. Closed accounts stay in net worth and history.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
          ],
        ),
      );
      if (confirmed == true) {
        await store.removeAccount(account.id);
      }
      return;
    }
    if (saved.action == 'reopen') {
      await store.updateAccount(account.id, {'closed': false});
    }
  }
}

class _NewCategoryResult {
  const _NewCategoryResult(this.name, this.parentId);

  final String name;
  final String? parentId;
}

class _NewCategoryDialog extends StatefulWidget {
  const _NewCategoryDialog({required this.buckets});

  final List<(String, String)> buckets;

  @override
  State<_NewCategoryDialog> createState() => _NewCategoryDialogState();
}

class _NewCategoryDialogState extends State<_NewCategoryDialog> {
  late final TextEditingController _name;
  String? _parentId;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController();
    _parentId = widget.buckets.isEmpty ? null : widget.buckets.first.$1;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add() {
    final text = _name.text.trim();
    if (text.isEmpty) {
      return;
    }
    if (widget.buckets.isNotEmpty && _parentId == null) {
      return;
    }
    Navigator.pop(context, _NewCategoryResult(text, _parentId));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New category'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name')),
            if (widget.buckets.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownMenu<String>(
                initialSelection: _parentId,
                label: const Text('Under'),
                expandedInsets: EdgeInsets.zero,
                dropdownMenuEntries: [
                  for (final bucket in widget.buckets)
                    DropdownMenuEntry(value: bucket.$1, label: bucket.$2),
                ],
                onSelected: (value) => setState(() => _parentId = value),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _add, child: const Text('Add')),
      ],
    );
  }
}

class _AddAccountResult {
  const _AddAccountResult({
    required this.name,
    required this.kind,
    required this.openingCents,
    this.creditLimitCents,
    this.categoryId,
    this.cryptoAmount,
  });

  final String name;
  final String kind;
  final int openingCents;
  final int? creditLimitCents;
  final String? categoryId;
  final String? cryptoAmount;
}

class _AddAccountDialog extends StatefulWidget {
  const _AddAccountDialog({required this.store});

  final BudgetStore store;

  @override
  State<_AddAccountDialog> createState() => _AddAccountDialogState();
}

class _AddAccountDialogState extends State<_AddAccountDialog> {
  final _name = TextEditingController();
  final _opening = TextEditingController();
  final _amount = TextEditingController();
  final _limit = TextEditingController();
  var _kind = 'checking';
  String? _categoryId;
  String? _openingError;
  String? _amountError;
  String? _limitError;

  @override
  void dispose() {
    _name.dispose();
    _opening.dispose();
    _amount.dispose();
    _limit.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      return;
    }
    final openingCents = parseMoneyField(_opening.text, emptyIsZero: true);
    if (openingCents == null) {
      setState(() => _openingError = _moneyCentsError);
      return;
    }
    if (_kind == 'crypto' && parseCryptoAmount(_amount.text) == null) {
      setState(() => _amountError = 'Enter how much crypto you hold.');
      return;
    }
    int? limitCents;
    if (_kind == 'credit') {
      final text = _limit.text.trim();
      if (text.isNotEmpty) {
        limitCents = parseDollars(text);
        if (limitCents == null || limitCents <= 0) {
          setState(() => _limitError = _moneyCentsError);
          return;
        }
      }
    }
    Navigator.pop(
      context,
      _AddAccountResult(
        name: name,
        kind: _kind,
        openingCents: openingCents,
        creditLimitCents: limitCents,
        categoryId: _kind == 'loan' ? _categoryId : null,
        cryptoAmount: _kind == 'crypto' ? parseCryptoAmount(_amount.text) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New account'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name')),
            const SizedBox(height: 12),
            _accountKindMenu(
              value: _kind,
              onSelected: (value) => setState(() {
                _kind = value;
                if (_kind != 'loan') {
                  _categoryId = null;
                }
              }),
            ),
            const SizedBox(height: 12),
            _MoneyField(
              controller: _opening,
              label: _kind == 'crypto' ? 'Value' : 'Balance',
              errorText: _openingError,
              onChanged: (_) => setState(() => _openingError = null),
            ),
            if (_kind == 'crypto') ...[
              const SizedBox(height: 12),
              TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Amount',
                  errorText: _amountError,
                  helperText: 'Counts as savings.',
                ),
                onChanged: (_) => setState(() => _amountError = null),
              ),
            ],
            if (_kind == 'credit') ...[
              const SizedBox(height: 12),
              _MoneyField(
                controller: _limit,
                label: 'Credit limit',
                errorText: _limitError,
                onChanged: (_) => setState(() => _limitError = null),
              ),
            ],
            if (_kind == 'loan') ...[
              const SizedBox(height: 12),
              _loanCategoryMenu(
                store: widget.store,
                value: _categoryId,
                onSelected: (value) => setState(() => _categoryId = value),
              ),
            ],
          ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ],
    );
  }
}

class _AccountEditResult {
  const _AccountEditResult(this.action, [this.payload]);

  final String action;
  final Map<String, dynamic>? payload;
}

class _EditAccountDialog extends StatefulWidget {
  const _EditAccountDialog({required this.store, required this.account});

  final BudgetStore store;
  final Account account;

  @override
  State<_EditAccountDialog> createState() => _EditAccountDialogState();
}

class _EditAccountDialogState extends State<_EditAccountDialog> {
  late final TextEditingController _name;
  late final TextEditingController _opening;
  late final TextEditingController _limit;
  late final TextEditingController _amount;
  late String _kind;
  String? _categoryId;
  String? _openingError;
  String? _amountError;
  String? _limitError;

  @override
  void initState() {
    super.initState();
    final account = widget.account;
    _name = TextEditingController(text: account.name);
    _opening = TextEditingController(text: formatCents(account.balanceCents));
    _limit = TextEditingController(
      text: account.creditLimitCents == null ? '' : formatCents(account.creditLimitCents!),
    );
    _amount = TextEditingController(text: account.cryptoAmount ?? '');
    _kind = account.kind;
    _categoryId = account.categoryId;
  }

  @override
  void dispose() {
    _name.dispose();
    _opening.dispose();
    _limit.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      return;
    }
    final balanceCents = parseMoneyField(_opening.text, emptyIsZero: true);
    if (balanceCents == null) {
      setState(() => _openingError = _moneyCentsError);
      return;
    }
    final openingCents =
        widget.account.openingBalanceCents + (balanceCents - widget.account.balanceCents);
    final payload = <String, dynamic>{
      'name': name,
      'kind': _kind,
      'opening_balance_cents': openingCents,
    };
    if (_kind == 'credit') {
      final text = _limit.text.trim();
      if (text.isEmpty) {
        payload['credit_limit_cents'] = null;
      } else {
        final cents = parseDollars(text);
        if (cents == null || cents <= 0) {
          setState(() => _limitError = _moneyCentsError);
          return;
        }
        payload['credit_limit_cents'] = cents;
      }
    } else {
      payload['credit_limit_cents'] = null;
    }
    payload['category_id'] = _kind == 'loan' ? _categoryId : null;
    if (_kind == 'crypto') {
      final amount = parseCryptoAmount(_amount.text);
      if (amount != null) {
        payload['crypto_amount'] = amount;
      } else if (widget.account.kind != 'crypto') {
        payload['crypto_amount'] = '0';
      }
    } else {
      payload['crypto_amount'] = null;
    }
    Navigator.pop(context, _AccountEditResult('save', payload));
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    return AlertDialog(
      title: const Text('Edit account'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _accountKindMenu(
              value: _kind,
              onSelected: (value) => setState(() {
                _kind = value;
                if (_kind != 'loan') {
                  _categoryId = null;
                }
              }),
            ),
            const SizedBox(height: 12),
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name')),
            const SizedBox(height: 12),
            _MoneyField(
              controller: _opening,
              label: _kind == 'crypto' ? 'Value' : 'Balance',
              errorText: _openingError,
              onChanged: (_) => setState(() => _openingError = null),
            ),
            if (_kind == 'crypto') ...[
              const SizedBox(height: 12),
              TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Amount',
                  errorText: _amountError,
                  helperText: 'Counts as savings.',
                ),
                onChanged: (_) => setState(() => _amountError = null),
              ),
            ],
            if (_kind == 'credit') ...[
              const SizedBox(height: 12),
              _MoneyField(
                controller: _limit,
                label: 'Credit limit',
                errorText: _limitError,
                onChanged: (_) => setState(() => _limitError = null),
              ),
            ],
            if (_kind == 'loan') ...[
              const SizedBox(height: 12),
              _loanCategoryMenu(
                store: widget.store,
                value: _categoryId,
                onSelected: (value) => setState(() => _categoryId = value),
              ),
            ],
          ],
          ),
        ),
      ),
      actions: [
        if (account.closed)
          TextButton(
            onPressed: () => Navigator.pop(context, const _AccountEditResult('reopen')),
            child: const Text('Reopen'),
          )
        else
          TextButton(
            onPressed: () => Navigator.pop(context, const _AccountEditResult('remove')),
            child: const Text('Remove'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

String _accountKindLabel(String kind) {
  return switch (kind) {
    'checking' => 'Checking',
    'savings' => 'Savings',
    'cash' => 'Cash',
    'credit' => 'Credit card',
    'loan' => 'Loan',
    'crypto' => 'Cryptocurrency',
    _ => kind,
  };
}

Widget _accountKindMenu({
  required String value,
  required ValueChanged<String> onSelected,
}) {
  const kinds = {
    'checking': 'Checking',
    'savings': 'Savings',
    'cash': 'Cash',
    'credit': 'Credit card',
    'loan': 'Loan',
    'crypto': 'Cryptocurrency',
  };
  return DropdownButtonFormField<String>(
    key: ValueKey('account-kind-$value'),
    initialValue: kinds.containsKey(value) ? value : 'checking',
    decoration: const InputDecoration(labelText: 'Type'),
    items: [
      for (final entry in kinds.entries) DropdownMenuItem(value: entry.key, child: Text(entry.value)),
    ],
    onChanged: (id) {
      if (id != null) {
        onSelected(id);
      }
    },
  );
}

String? _creditUtilizationLine(Account account) {
  final limit = account.creditLimitCents;
  if (account.kind != 'credit' || limit == null || limit <= 0) {
    return null;
  }
  final percent = ((account.balanceCents * 100) + (limit ~/ 2)) ~/ limit;
  return 'Credit utilization $percent% · ${formatCents(account.balanceCents)} of ${formatCents(limit)}';
}

String _transactionCategoryLabel(BudgetStore store, TransactionRecord transaction) {
  return switch (transaction.kind) {
    'income' => 'Income',
    'expense' => store.nameForCategory(transaction.categoryId),
    'transfer' => transaction.categoryId == null
        ? 'Transfer'
        : 'Transfer · ${store.nameForCategory(transaction.categoryId)}',
    'debt_payment' => 'Debt payment',
    'ignore' => 'Ignored',
    _ => transaction.kind,
  };
}

bool _transactionMatches(BudgetStore store, TransactionRecord transaction, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) {
    return true;
  }
  final dest = transaction.counterpartyAccountId;
  final category = _categoryById(store, transaction.categoryId);
  final haystack = [
    transaction.payee,
    transaction.note,
    transaction.kind,
    transaction.postedOn,
    formatCents(transaction.amountCents),
    store.nameForAccount(transaction.accountId),
    if (dest != null) store.nameForAccount(dest),
    _transactionCategoryLabel(store, transaction),
    if (category != null) category.name,
    if (category?.budgetCategoryId != null) store.nameForCategory(category!.budgetCategoryId),
    for (final rule in store.allocations)
      if (_transactionInParent(store, transaction, rule.categoryId)) rule.name,
    if (transaction.needsCategory) 'uncategorized needs category',
  ].join(' ').toLowerCase();
  return haystack.contains(needle);
}

Category? _categoryById(BudgetStore store, String? id) {
  if (id == null) {
    return null;
  }
  return store.categories.where((category) => category.id == id).firstOrNull;
}

Set<String> _idsUnderParent(BudgetStore store, String parentId) {
  return {
    parentId,
    for (final category in store.categories)
      if (category.budgetCategoryId == parentId) category.id,
  };
}

bool _transactionInParent(BudgetStore store, TransactionRecord transaction, String parentId) {
  final ids = _idsUnderParent(store, parentId);
  if (transaction.categoryId != null && ids.contains(transaction.categoryId)) {
    return true;
  }
  final rule = store.allocations.where((item) => item.categoryId == parentId).firstOrNull;
  if (rule?.role != 'savings' || transaction.kind != 'transfer') {
    return false;
  }
  final dest = store.accounts.where((account) => account.id == transaction.counterpartyAccountId).firstOrNull;
  return dest?.isSavingsLike ?? false;
}

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key, required this.store});

  final BudgetStore store;

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  final _search = TextEditingController();
  final _selected = <String>{};
  var _uncategorizedOnly = false;
  String? _parentFilterId;
  var _selecting = false;
  int? _selectAnchor;

  BudgetStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    store.addListener(_onStore);
    _search.addListener(_onQuery);
  }

  @override
  void dispose() {
    store.removeListener(_onStore);
    _search.removeListener(_onQuery);
    _search.dispose();
    super.dispose();
  }

  void _onStore() {
    if (mounted) {
      setState(() {
        _selected.removeWhere((id) => !store.transactions.any((tx) => tx.id == id));
      });
    }
  }

  void _onQuery() => setState(() {});

  void _toggleSelectAll(List<String> visibleIds) {
    setState(() {
      final allSelected = visibleIds.isNotEmpty && visibleIds.every(_selected.contains);
      if (allSelected) {
        _selected.removeAll(visibleIds);
      } else {
        _selected.addAll(visibleIds);
      }
      _selectAnchor = visibleIds.isEmpty ? null : 0;
    });
  }

  void _onSelect(int index, List<TransactionRecord> rows, {required bool toggle}) {
    setState(() {
      if (HardwareKeyboard.instance.isShiftPressed && _selectAnchor != null) {
        final start = math.min(_selectAnchor!, index);
        final end = math.max(_selectAnchor!, index);
        for (var i = start; i <= end; i++) {
          _selected.add(rows[i].id);
        }
      } else if (toggle) {
        final id = rows[index].id;
        if (!_selected.remove(id)) {
          _selected.add(id);
        }
        _selectAnchor = index;
      } else {
        _selected
          ..clear()
          ..add(rows[index].id);
        _selectAnchor = index;
      }
    });
  }

  Future<void> _changeSelected(BuildContext context, List<TransactionRecord> rows) async {
    final chosen = rows.where((tx) => _selected.contains(tx.id)).toList();
    if (chosen.isEmpty) {
      return;
    }
    final result = await showDialog<_BulkChangeResult>(
      context: context,
      builder: (context) => _BulkChangeDialog(store: store, count: chosen.length),
    );
    if (result == null) {
      return;
    }
    final targets = [
      for (final tx in chosen)
        if (result.kind != 'transfer' || tx.accountId != result.destId) tx.id,
    ];
    if (targets.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Those transactions cannot use that transfer destination.')),
        );
      }
      return;
    }
    await store.patchTransactions(targets, {
      'kind': result.kind,
      'category_id': _transferCategoryId(store, result.kind, result.destId, result.categoryId),
      'counterparty_account_id': result.kind == 'transfer' ? result.destId : null,
    });
    if (!mounted) {
      return;
    }
    setState(() => _selected.clear());
    if (store.error != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(store.error!)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim();
    var rows = store.transactions;
    if (_uncategorizedOnly) {
      rows = rows.where((tx) => tx.needsCategory).toList();
    }
    if (_parentFilterId != null) {
      rows = rows.where((tx) => _transactionInParent(store, tx, _parentFilterId!)).toList();
    }
    if (query.isNotEmpty) {
      rows = rows.where((tx) => _transactionMatches(store, tx, query)).toList();
    }
    final visibleIds = [for (final tx in rows) tx.id];
    final allVisibleSelected = visibleIds.isNotEmpty && visibleIds.every(_selected.contains);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).cardTheme.color ?? Colors.white,
                border: Border.all(color: const Color(0xFFDFE5E9)),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Previous month',
                    onPressed: () => store.setPeriod(shiftPeriod(store.period, -1)),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  SizedBox(
                    width: 148,
                    child: Text(
                      formatPeriodLong(store.period),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next month',
                    onPressed: () => store.setPeriod(shiftPeriod(store.period, 1)),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
            const Spacer(),
            if (_selecting) ...[
              TextButton(
                onPressed: visibleIds.isEmpty ? null : () => _toggleSelectAll(visibleIds),
                child: Text(allVisibleSelected ? 'Clear all' : 'Select all'),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: _selected.isEmpty ? null : () => _changeSelected(context, rows),
                icon: const Icon(Icons.tune),
                label: Text(_selected.isEmpty ? 'Change' : 'Change (${_selected.length})'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => setState(() {
                  _selecting = false;
                  _selected.clear();
                  _selectAnchor = null;
                }),
                child: const Text('Done'),
              ),
              const SizedBox(width: 8),
            ] else ...[
              FilledButton.tonalIcon(
                onPressed: rows.isEmpty
                    ? null
                    : () => setState(() {
                          _selecting = true;
                          _selected.clear();
                          _selectAnchor = null;
                        }),
                icon: const Icon(Icons.checklist),
                label: const Text('Recategorize'),
              ),
              const SizedBox(width: 8),
            ],
            FilledButton.tonalIcon(
              onPressed: () => _addRule(context),
              icon: const Icon(Icons.event_repeat),
              label: const Text('Rule'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: () => _addTransaction(context),
              icon: const Icon(Icons.add),
              label: const Text('Transaction'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _search,
          textCapitalization: TextCapitalization.none,
          autocorrect: false,
          enableSuggestions: false,
          spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
          decoration: InputDecoration(
            labelText: 'Search transactions',
            hintText: 'Payee, uncategorized, amount, account, category, date, or note',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    onPressed: _search.clear,
                    icon: const Icon(Icons.clear),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                avatar: const Icon(Icons.label_off_outlined, size: 18),
                label: const Text('Uncategorized'),
                selected: _uncategorizedOnly,
                onSelected: (selected) => setState(() {
                  _uncategorizedOnly = selected;
                  if (selected) {
                    _parentFilterId = null;
                  }
                }),
              ),
              for (final rule in store.allocations)
                FilterChip(
                  label: Text(rule.name),
                  selected: _parentFilterId == rule.categoryId,
                  onSelected: (selected) => setState(() {
                    _parentFilterId = selected ? rule.categoryId : null;
                    if (selected) {
                      _uncategorizedOnly = false;
                    }
                  }),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (store.transactions.isEmpty && !_uncategorizedOnly && query.isEmpty)
          const _Empty(text: 'No transactions in this month.')
        else if (rows.isEmpty)
          _Empty(
            text: _uncategorizedOnly && query.isEmpty
                ? 'No uncategorized transactions this month.'
                : _parentFilterId != null && query.isEmpty
                    ? 'No transactions in that category this month.'
                    : query.isNotEmpty
                    ? 'No matching transactions this month.'
                    : 'No transactions in this month.',
          )
        else
          ...rows.asMap().entries.map((entry) {
            final index = entry.key;
            final transaction = entry.value;
            final checked = _selected.contains(transaction.id);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              color: _selecting && checked ? const Color(0xFFEEF6FF) : null,
              child: Padding(
                padding: EdgeInsets.fromLTRB(_selecting ? 4 : 16, 4, 4, 4),
                child: Row(
                  children: [
                    if (_selecting)
                      Checkbox(
                        value: checked,
                        onChanged: (_) => _onSelect(index, rows, toggle: true),
                      ),
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          if (_selecting) {
                            _onSelect(
                              index,
                              rows,
                              toggle: !HardwareKeyboard.instance.isShiftPressed,
                            );
                            return;
                          }
                          _openEditTransaction(context, store, transaction);
                        },
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 4, horizontal: _selecting ? 8 : 0),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(transaction.payee, overflow: TextOverflow.ellipsis),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${transaction.postedOn} · ${_transactionCategoryLabel(store, transaction)} · ${store.nameForAccount(transaction.accountId)}',
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 160),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerRight,
                                  child: Text(
                                    formatCents(transaction.amountCents),
                                    maxLines: 1,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Delete',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => store.removeTransaction(transaction.id),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
            );
          }),
        const SizedBox(height: 24),
        Text('Recurring rules', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (store.rules.isEmpty)
          const Text('A rule posts a transaction on each due date so you do not re-enter it.')
        else
          ...store.rules.map(
            (rule) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(rule.payee),
              subtitle: Text(
                '${rule.active ? '' : 'Paused · '}${rule.kind} · ${rule.cadence} · next ${rule.nextOn}',
              ),
              onTap: () => _editRule(context, rule),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(formatCents(rule.amountCents)),
                  Switch(
                    value: rule.active,
                    onChanged: (value) => store.setRecurringActive(rule.id, value),
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _deleteRule(context, rule),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _addTransaction(BuildContext context) async {
    final openAccounts = store.accounts.where((account) => !account.closed).toList();
    if (openAccounts.isEmpty) {
      _needAccount(context);
      return;
    }
    final payee = TextEditingController();
    final amount = TextEditingController();
    final note = TextEditingController();
    var kind = 'expense';
    var accountId = openAccounts.first.id;
    String? categoryId;
    String? otherId = openAccounts.length > 1 ? openAccounts[1].id : null;
    var date = todayIso();
    String? formError;
    void alignAccounts() {
      final from = _fromAccounts(store, kind);
      if (from.isNotEmpty && !from.any((account) => account.id == accountId)) {
        accountId = from.first.id;
      }
      otherId = _alignedDestId(
        store: store,
        kind: kind,
        accountId: accountId,
        categoryId: categoryId,
        otherId: otherId,
      );
    }

    alignAccounts();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('New transaction'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _kindMenu(
                  value: kind,
                  onSelected: (value) => setLocal(() {
                    kind = value;
                    categoryId = null;
                    formError = null;
                    alignAccounts();
                  }),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: payee,
                  textCapitalization: TextCapitalization.none,
                  autocorrect: false,
                  enableSuggestions: false,
                  spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
                  decoration: const InputDecoration(labelText: 'Payee'),
                ),
                const SizedBox(height: 12),
                _MoneyField(controller: amount, label: 'Amount'),
                const SizedBox(height: 12),
                _accountMenu(
                  label: switch (kind) {
                    'debt_payment' => 'Pay From',
                    'transfer' => 'Transfer From',
                    _ => 'Account',
                  },
                  value: accountId,
                  accounts: _fromAccounts(store, kind),
                  onSelected: (value) => setLocal(() {
                    accountId = value;
                    alignAccounts();
                  }),
                ),
                if (kind == 'transfer' || kind == 'debt_payment') ...[
                  const SizedBox(height: 12),
                  _accountMenu(
                    label: kind == 'debt_payment' ? 'Pay To Account' : 'Transfer To',
                    value: otherId,
                    accounts: _toAccounts(store, kind).where((account) => account.id != accountId).toList(),
                    onSelected: (value) => setLocal(() {
                      otherId = value;
                      categoryId = _alignedSavingsCategory(store, value, categoryId);
                    }),
                  ),
                  if (kind == 'transfer') _savingsTransferHint(context),
                ],
                if (kind == 'transfer' && _destIsSavingsLike(store, otherId)) ...[
                  const SizedBox(height: 12),
                  _savingsGoalMenu(
                    store: store,
                    value: categoryId,
                    onSelected: (value) => setLocal(() => categoryId = value),
                  ),
                ],
                if (kind == 'expense') ...[
                  const SizedBox(height: 12),
                  _groupedCategoryMenu(
                    store: store,
                    value: categoryId,
                    onSelected: (value) => setLocal(() {
                      categoryId = value;
                      alignAccounts();
                    }),
                  ),
                ],
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(date),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      initialDate: DateTime.tryParse(date) ?? DateTime.now(),
                    );
                    if (picked != null) {
                      final month = picked.month.toString().padLeft(2, '0');
                      final day = picked.day.toString().padLeft(2, '0');
                      setLocal(() => date = '${picked.year}-$month-$day');
                    }
                  },
                ),
                TextField(controller: note, decoration: const InputDecoration(labelText: 'Note')),
                if (formError != null) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(formError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final cents = parseDollars(amount.text);
                if (payee.text.trim().isEmpty) {
                  setLocal(() => formError = 'Enter a payee.');
                  return;
                }
                if (cents == null || cents <= 0) {
                  setLocal(() => formError = 'Enter an amount, like 12.50.');
                  return;
                }
                if (_fromAccounts(store, kind).isEmpty) {
                  setLocal(() => formError = 'No account can post this type of transaction.');
                  return;
                }
                if ((kind == 'transfer' || kind == 'debt_payment') && otherId == null) {
                  setLocal(() => formError = 'Pick a destination account.');
                  return;
                }
                Navigator.pop(context, true);
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    final cents = parseDollars(amount.text);
    final matchingCategory =
        categoryId != null && _transactionCategories(store, kind).any((category) => category.id == categoryId);
    final canSave = saved == true &&
        payee.text.trim().isNotEmpty &&
        cents != null &&
        cents > 0 &&
        (kind != 'income' || _fromAccounts(store, kind).isNotEmpty) &&
        ((kind != 'transfer' && kind != 'debt_payment') || otherId != null) &&
        (kind != 'expense' || matchingCategory || categoryId == null);
    if (canSave) {
      final payload = <String, dynamic>{
        'account_id': accountId,
        'posted_on': date,
        'payee': payee.text.trim(),
        'amount_cents': cents,
        'kind': kind,
        'category_id': kind == 'expense'
            ? (matchingCategory ? categoryId : null)
            : _transferCategoryId(store, kind, otherId, categoryId),
        'counterparty_account_id': kind == 'transfer' || kind == 'debt_payment' || kind == 'expense' ? otherId : null,
        'note': note.text,
      };
      if (kind == 'debt_payment') {
        payload['funding_account_id'] = accountId;
        payload['debt_account_id'] = otherId;
      }
      await store.addTransaction(payload);
    }
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      payee.dispose();
      amount.dispose();
      note.dispose();
    });
  }

  Future<void> _addRule(BuildContext context) async {
    if (store.accounts.where((account) => !account.closed).isEmpty) {
      _needAccount(context);
      return;
    }
    final payee = TextEditingController();
    final amount = TextEditingController();
    var kind = 'expense';
    var cadence = 'monthly';
    var accountId = store.accounts.firstWhere((account) => !account.closed).id;
    String? categoryId;
    String? otherId = store.accounts.where((account) => !account.closed && account.id != accountId).firstOrNull?.id;
    var date = todayIso();
    void alignAccounts() {
      final from = _fromAccounts(store, kind);
      if (from.isNotEmpty && !from.any((account) => account.id == accountId)) {
        accountId = from.first.id;
      }
      otherId = _alignedDestId(
        store: store,
        kind: kind,
        accountId: accountId,
        categoryId: categoryId,
        otherId: otherId,
      );
    }

    alignAccounts();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Recurring rule'),
        content: StatefulBuilder(
          builder: (context, setLocal) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _kindMenu(
                  value: kind,
                  onSelected: (value) => setLocal(() {
                    kind = value;
                    categoryId = null;
                    alignAccounts();
                  }),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: payee,
                  textCapitalization: TextCapitalization.none,
                  autocorrect: false,
                  enableSuggestions: false,
                  spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
                  decoration: const InputDecoration(labelText: 'Payee'),
                ),
                const SizedBox(height: 12),
                _MoneyField(controller: amount, label: 'Amount'),
                const SizedBox(height: 12),
                _accountMenu(
                  label: switch (kind) {
                    'debt_payment' => 'Pay From',
                    'transfer' => 'Transfer From',
                    _ => 'Account',
                  },
                  value: accountId,
                  accounts: _fromAccounts(store, kind),
                  onSelected: (value) => setLocal(() {
                    accountId = value;
                    alignAccounts();
                  }),
                ),
                if (kind == 'transfer' || kind == 'debt_payment') ...[
                  const SizedBox(height: 12),
                  _accountMenu(
                    label: kind == 'debt_payment' ? 'Pay To Account' : 'Transfer To',
                    value: otherId,
                    accounts: _toAccounts(store, kind).where((account) => account.id != accountId).toList(),
                    onSelected: (value) => setLocal(() {
                      otherId = value;
                      categoryId = _alignedSavingsCategory(store, value, categoryId);
                    }),
                  ),
                  if (kind == 'transfer') _savingsTransferHint(context),
                ],
                if (kind == 'transfer' && _destIsSavingsLike(store, otherId)) ...[
                  const SizedBox(height: 12),
                  _savingsGoalMenu(
                    store: store,
                    value: categoryId,
                    onSelected: (value) => setLocal(() => categoryId = value),
                  ),
                ],
                if (kind == 'expense') ...[
                  const SizedBox(height: 12),
                  _groupedCategoryMenu(
                    store: store,
                    value: categoryId,
                    onSelected: (value) => setLocal(() {
                      categoryId = value;
                      alignAccounts();
                    }),
                  ),
                ],
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: cadence,
                  decoration: const InputDecoration(labelText: 'Cadence'),
                  items: const [
                    DropdownMenuItem(value: 'daily', child: Text('Daily')),
                    DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                    DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                  ],
                  onChanged: (value) => setLocal(() => cadence = value ?? 'monthly'),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('First due $date'),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      initialDate: DateTime.tryParse(date) ?? DateTime.now(),
                    );
                    if (picked != null) {
                      final month = picked.month.toString().padLeft(2, '0');
                      final day = picked.day.toString().padLeft(2, '0');
                      setLocal(() => date = '${picked.year}-$month-$day');
                    }
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );
    final cents = parseDollars(amount.text);
    final matchingCategory =
        categoryId != null && _transactionCategories(store, kind).any((category) => category.id == categoryId);
    final canSave = saved == true &&
        payee.text.trim().isNotEmpty &&
        cents != null &&
        cents > 0 &&
        (kind != 'income' || _fromAccounts(store, kind).isNotEmpty) &&
        ((kind != 'transfer' && kind != 'debt_payment') || otherId != null) &&
        (kind != 'expense' || matchingCategory || categoryId == null);
    if (canSave) {
      await store.addRecurring({
        'payee': payee.text.trim(),
        'account_id': accountId,
        'amount_cents': cents,
        'kind': kind,
        'cadence': cadence,
        'next_on': date,
        'category_id': kind == 'expense'
            ? (matchingCategory ? categoryId : null)
            : _transferCategoryId(store, kind, otherId, categoryId),
        'counterparty_account_id': kind == 'transfer' || kind == 'debt_payment' || kind == 'expense' ? otherId : null,
      });
    }
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      payee.dispose();
      amount.dispose();
    });
  }

  Future<void> _editRule(BuildContext context, RecurringRule rule) async {
    final payee = TextEditingController(text: rule.payee);
    final amount = TextEditingController(text: formatCents(rule.amountCents));
    var kind = rule.kind;
    var cadence = rule.cadence;
    var accountId = rule.accountId;
    String? categoryId = rule.categoryId;
    String? otherId = rule.counterpartyAccountId;
    var nextOn = rule.nextOn;
    var applyFrom = todayIso();
    void alignAccounts() {
      final from = _fromAccounts(store, kind);
      if (from.isNotEmpty && !from.any((account) => account.id == accountId)) {
        accountId = from.first.id;
      }
      otherId = _alignedDestId(
        store: store,
        kind: kind,
        accountId: accountId,
        categoryId: categoryId,
        otherId: otherId,
      );
    }

    alignAccounts();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit recurring rule'),
        content: StatefulBuilder(
          builder: (context, setLocal) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _kindMenu(
                  value: kind,
                  onSelected: (value) => setLocal(() {
                    kind = value;
                    categoryId = null;
                    alignAccounts();
                  }),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: payee,
                  textCapitalization: TextCapitalization.none,
                  autocorrect: false,
                  enableSuggestions: false,
                  spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
                  decoration: const InputDecoration(labelText: 'Payee'),
                ),
                const SizedBox(height: 12),
                _MoneyField(controller: amount, label: 'Amount'),
                const SizedBox(height: 12),
                _accountMenu(
                  label: switch (kind) {
                    'debt_payment' => 'Pay From',
                    'transfer' => 'Transfer From',
                    _ => 'Account',
                  },
                  value: accountId,
                  accounts: _fromAccounts(store, kind),
                  onSelected: (value) => setLocal(() {
                    accountId = value;
                    alignAccounts();
                  }),
                ),
                if (kind == 'transfer' || kind == 'debt_payment') ...[
                  const SizedBox(height: 12),
                  _accountMenu(
                    label: kind == 'debt_payment' ? 'Pay To Account' : 'Transfer To',
                    value: otherId,
                    accounts: _toAccounts(store, kind).where((account) => account.id != accountId).toList(),
                    onSelected: (value) => setLocal(() {
                      otherId = value;
                      categoryId = _alignedSavingsCategory(store, value, categoryId);
                    }),
                  ),
                  if (kind == 'transfer') _savingsTransferHint(context),
                ],
                if (kind == 'transfer' && _destIsSavingsLike(store, otherId)) ...[
                  const SizedBox(height: 12),
                  _savingsGoalMenu(
                    store: store,
                    value: categoryId,
                    onSelected: (value) => setLocal(() => categoryId = value),
                  ),
                ],
                if (kind == 'expense') ...[
                  const SizedBox(height: 12),
                  _groupedCategoryMenu(
                    store: store,
                    value: categoryId,
                    onSelected: (value) => setLocal(() {
                      categoryId = value;
                      alignAccounts();
                    }),
                  ),
                ],
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: cadence,
                  decoration: const InputDecoration(labelText: 'Cadence'),
                  items: const [
                    DropdownMenuItem(value: 'daily', child: Text('Daily')),
                    DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                    DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                  ],
                  onChanged: (value) => setLocal(() => cadence = value ?? 'monthly'),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Next due $nextOn'),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      initialDate: DateTime.tryParse(nextOn) ?? DateTime.now(),
                    );
                    if (picked != null) {
                      final month = picked.month.toString().padLeft(2, '0');
                      final day = picked.day.toString().padLeft(2, '0');
                      setLocal(() => nextOn = '${picked.year}-$month-$day');
                    }
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Apply from $applyFrom'),
                  subtitle: const Text(
                    'If this date is before today, posted occurrences on or after it are updated to match.',
                  ),
                  trailing: const Icon(Icons.event),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      initialDate: DateTime.tryParse(applyFrom) ?? DateTime.now(),
                    );
                    if (picked != null) {
                      final month = picked.month.toString().padLeft(2, '0');
                      final day = picked.day.toString().padLeft(2, '0');
                      setLocal(() => applyFrom = '${picked.year}-$month-$day');
                    }
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );
    final cents = parseDollars(amount.text);
    final matchingCategory =
        categoryId != null && _transactionCategories(store, kind).any((category) => category.id == categoryId);
    final canSave = saved == true &&
        payee.text.trim().isNotEmpty &&
        cents != null &&
        cents > 0 &&
        (kind != 'income' || _fromAccounts(store, kind).isNotEmpty) &&
        ((kind != 'transfer' && kind != 'debt_payment') || otherId != null) &&
        (kind != 'expense' || matchingCategory || categoryId == null);
    if (canSave) {
      await store.updateRecurring(rule.id, {
        'payee': payee.text.trim(),
        'account_id': accountId,
        'amount_cents': cents,
        'kind': kind,
        'cadence': cadence,
        'next_on': nextOn,
        'apply_from': applyFrom,
        'active': rule.active,
        'category_id': kind == 'expense'
            ? (matchingCategory ? categoryId : null)
            : _transferCategoryId(store, kind, otherId, categoryId),
        'counterparty_account_id': kind == 'transfer' || kind == 'debt_payment' || kind == 'expense' ? otherId : null,
      });
    }
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      payee.dispose();
      amount.dispose();
    });
  }

  Future<void> _deleteRule(BuildContext context, RecurringRule rule) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${rule.payee}?'),
        content: const Text('Posted transactions from this rule stay in the ledger.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed == true) {
      await store.removeRecurring(rule.id);
    }
  }
}

class BanksScreen extends StatefulWidget {
  const BanksScreen({super.key, required this.store});

  final BudgetStore store;

  @override
  State<BanksScreen> createState() => _BanksScreenState();
}

class _BanksScreenState extends State<BanksScreen> {
  ImportResult? _connectResult;
  String? _connectError;

  BudgetStore get store => widget.store;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'Paste a SimpleFIN Bridge setup token. The server claims it once, stores the access URL, and imports transactions. Credentials stay on the server.',
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(onPressed: () => _simplefin(context), child: const Text('Add SimpleFIN')),
        ),
        if (_connectResult != null) ...[
          const SizedBox(height: 12),
          Text('Added ${_connectResult!.added}. Skipped ${_connectResult!.skipped}.'),
          ..._connectResult!.errors.map((error) => Text(error)),
        ],
        if (_connectError != null) ...[
          const SizedBox(height: 12),
          Text(_connectError!),
        ],
        const SizedBox(height: 16),
        if (store.connections.isEmpty)
          const _Empty(text: 'No bank connections yet.')
        else
          ...store.connections.map((connection) => _ConnectionTile(store: store, connection: connection)),
      ],
    );
  }

  Future<void> _simplefin(BuildContext context) async {
    final label = TextEditingController(text: 'SimpleFIN');
    final token = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('SimpleFIN'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: label, decoration: const InputDecoration(labelText: 'Label')),
            const SizedBox(height: 12),
            TextField(
              controller: token,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Setup token',
                helperText: 'From SimpleFIN Bridge. Used once.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );
    if (saved == true && token.text.trim().isNotEmpty) {
      setState(() {
        _connectError = null;
        _connectResult = null;
      });
      try {
        final result = await store.addSimplefin(label.text.trim(), token.text.trim());
        if (mounted) {
          setState(() => _connectResult = result);
        }
      } catch (err) {
        if (mounted) {
          setState(() => _connectError = err.toString());
        }
      }
    }
    label.dispose();
    token.dispose();
  }
}

class _ConnectionTile extends StatefulWidget {
  const _ConnectionTile({required this.store, required this.connection});

  final BudgetStore store;
  final BankConnection connection;

  @override
  State<_ConnectionTile> createState() => _ConnectionTileState();
}

class _ConnectionTileState extends State<_ConnectionTile> {
  ImportResult? _result;
  String? _error;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        title: Text(widget.connection.label),
        subtitle: Text(
          _error ??
              (_result == null
                  ? widget.connection.provider
                  : 'Added ${_result!.added}. Skipped ${_result!.skipped}.'),
        ),
        trailing: FilledButton(
          onPressed: _busy
              ? null
              : () async {
                  setState(() {
                    _busy = true;
                    _error = null;
                  });
                  try {
                    final result = await widget.store.sync(widget.connection.id);
                    setState(() => _result = result);
                  } catch (err) {
                    setState(() => _error = err.toString());
                  } finally {
                    setState(() => _busy = false);
                  }
                },
          child: Text(_busy ? 'Syncing' : 'Sync'),
        ),
      ),
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.store});

  final BudgetStore store;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String? _type;
  List<_RuleDraft> _rules = [];
  Map<String, bool> _carry = {};
  Map<String, TextEditingController> _nestedAmounts = {};
  Map<String, String> _nestedErrors = {};
  var _saving = false;
  var _dirty = false;
  var _loadedPeriod = '';

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_onStore);
    _load(widget.store.fileSettings?.budgetType);
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStore);
    _disposeRules(_rules);
    _disposeNestedAmounts(_nestedAmounts);
    super.dispose();
  }

  void _onStore() {
    if (!mounted || _saving) {
      return;
    }
    final periodChanged = widget.store.period != _loadedPeriod;
    if (_dirty && !periodChanged) {
      return;
    }
    if (_dirty && periodChanged) {
      setState(() {
        _loadedPeriod = widget.store.period;
        _replaceNestedAmounts();
      });
      return;
    }
    final previous = _rules;
    setState(() => _load(widget.store.fileSettings?.budgetType));
    _disposeRulesLater(previous);
  }

  void _load(String? type) {
    final saved = widget.store.fileSettings?.budgetType;
    _type = 'fifty_thirty_twenty_envelope';
    _loadedPeriod = widget.store.period;
    _rules = _rulesFor(_type, saved);
    _carry = _carryFor(_type, saved);
    _replaceNestedAmounts();
  }

  int _thisMonthCents(String categoryId) {
    for (final line in widget.store.summary?.envelopes ?? const <EnvelopeLine>[]) {
      if (line.categoryId == categoryId) {
        return line.thisMonthCents;
      }
    }
    return 0;
  }

  void _replaceNestedAmounts() {
    final previous = _nestedAmounts;
    _nestedErrors = {};
    _nestedAmounts = {
      for (final id in _carry.keys)
        id: TextEditingController(text: formatCents(_thisMonthCents(id))),
    };
    WidgetsBinding.instance.addPostFrameCallback((_) => _disposeNestedAmounts(previous));
  }

  void _disposeNestedAmounts(Map<String, TextEditingController> amounts) {
    for (final controller in amounts.values) {
      controller.dispose();
    }
  }

  List<_RuleDraft> _rulesFor(String? type, String? saved) {
    if (_isHybrid(saved) && type == saved) {
      return widget.store.allocations.map((rule) {
        final draft = _RuleDraft.fromRule(rule);
        final locked = _fixedPercentRole(draft.name.text);
        if (locked != null) {
          draft.role = locked;
        }
        return draft;
      }).toList();
    }
    final defaults = [
      _RuleDraft.named('Needs', 'spending', percent: '50'),
      _RuleDraft.named('Wants', 'spending', percent: '30'),
      _RuleDraft.named('Savings', 'savings', percent: '20'),
    ];
    for (final rule in defaults) {
      rule.categoryId = _categoryIdNamed(rule.name.text);
    }
    return defaults;
  }

  Map<String, bool> _carryFor(String? type, String? saved) {
    return {
      for (final category in widget.store.categories.where(
        (category) => category.kind == 'expense' && category.budgetCategoryId != null,
      ))
        category.id: _savingsParent(category)
            ? false
            : (_isHybrid(saved) && type == saved ? category.carryOver : true),
    };
  }

  bool _savingsParent(Category category) {
    return widget.store.allocations.any(
      (rule) => rule.categoryId == category.budgetCategoryId && rule.role == 'savings',
    );
  }

  bool _savingsRule(String? parentId) {
    return widget.store.allocations.any(
      (rule) => rule.categoryId == parentId && rule.role == 'savings',
    ) ||
        _rules.any((rule) => rule.categoryId == parentId && rule.role == 'savings');
  }

  String? _categoryIdNamed(String name) {
    final lower = name.trim().toLowerCase();
    for (final category in widget.store.categories) {
      if (category.name.toLowerCase() == lower) {
        return category.id;
      }
    }
    return null;
  }

  void _selectType(String value) {
    if (value == _type) {
      return;
    }
    final previous = _rules;
    setState(() {
      _dirty = true;
      _load(value);
    });
    _disposeRulesLater(previous);
  }

  void _disposeRules(List<_RuleDraft> rules) {
    for (final rule in rules) {
      rule.dispose();
    }
  }

  void _disposeRulesLater(List<_RuleDraft> rules) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        _disposeRules(rules);
        return;
      }
      _disposeRules(rules);
    });
  }

  Future<void> _addEnvelopeCategory({String? parentId}) async {
    final buckets = <(String, String)>[];
    if (parentId == null) {
      for (final rule in _rules) {
        if (rule.categoryId != null) {
          buckets.add((rule.categoryId!, rule.name.text.trim().isEmpty ? 'Category' : rule.name.text));
        }
      }
      if (buckets.isEmpty) {
        for (final rule in widget.store.allocations) {
          buckets.add((rule.categoryId, rule.name));
        }
      }
    }
    final result = await showDialog<_NewCategoryResult>(
      context: context,
      builder: (context) => _NewCategoryDialog(buckets: buckets),
    );
    if (result == null || !mounted) {
      return;
    }
    setState(() => _dirty = true);
    final category = await widget.store.addCategory(
      result.name,
      'expense',
      budgetCategoryId: parentId ?? result.parentId,
    );
    if (!mounted || category == null) {
      return;
    }
    setState(() {
      _carry[category.id] = !_savingsRule(parentId ?? result.parentId);
      _nestedAmounts[category.id] = TextEditingController();
    });
  }

  Future<void> _deleteEnvelopeCategory(Category category) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${category.name}?'),
        content: const Text('Spending in this category becomes uncategorized.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    final deleted = await widget.store.deleteCategory(category.id);
    if (!mounted || !deleted) {
      return;
    }
    setState(() {
      _dirty = true;
      _carry.remove(category.id);
      _nestedErrors.remove(category.id);
      _nestedAmounts.remove(category.id)?.dispose();
    });
  }

  Future<void> _save() async {
    final type = _type;
    if (type == null || _saving) {
      return;
    }
    var totalBps = 0;
    var percentsOk = true;
    for (final rule in _rules) {
      final bps = _percentToBps(rule.percent.text);
      if (bps == null) {
        percentsOk = false;
        break;
      }
      totalBps += bps;
    }
    if (!percentsOk || totalBps != 10000) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          content: const Text('Percentages have to add up to 100%'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK')),
          ],
        ),
      );
      return;
    }
    final rules = <Map<String, dynamic>>[];
    for (final rule in _rules) {
      rules.add({
        'category_id': rule.categoryId,
        'name': rule.name.text,
        'role': _fixedPercentRole(rule.name.text) ?? rule.role,
        'percent_bps': _percentToBps(rule.percent.text),
        'amount_cents': null,
        'account_ids': <String>[],
      });
    }
    final nestedPlans = <String, int>{};
    if (_nestedAmounts.isNotEmpty) {
      final errors = <String, String>{};
      for (final entry in _nestedAmounts.entries) {
        final cents = parseDollars(entry.value.text);
        if (cents == null || cents < 0) {
          errors[entry.key] = 'A nested category must have a budget amount.';
        } else {
          nestedPlans[entry.key] = cents;
        }
      }
      if (errors.isNotEmpty) {
        setState(() => _nestedErrors = errors);
        return;
      }
    }
    setState(() => _saving = true);
    var saved = await widget.store.saveBudgetSettings(type: type, rules: rules, carryOver: _carry);
    if (saved && nestedPlans.isNotEmpty) {
      await widget.store.savePlans(nestedPlans);
      saved = widget.store.error == null;
    }
    if (!mounted) {
      return;
    }
    final previous = _rules;
    setState(() {
      _saving = false;
      if (saved) {
        _dirty = false;
        _load(widget.store.fileSettings?.budgetType);
      }
    });
    if (saved) {
      _disposeRulesLater(previous);
    } else {
      final message = widget.store.error ?? 'Budget settings could not be saved.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = _type;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        DropdownMenu<String>(
          key: ValueKey(widget.store.fileSettings?.budgetType ?? type),
          initialSelection: type,
          label: const Text('Budget type'),
          expandedInsets: EdgeInsets.zero,
          dropdownMenuEntries: [
            for (final entry in budgetTypes.entries) DropdownMenuEntry<String>(value: entry.key, label: entry.value),
          ],
          onSelected: (value) {
            if (value != null) {
              _selectType(value);
            }
          },
        ),
        if (widget.store.error != null) ...[
          const SizedBox(height: 12),
          Text(widget.store.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 16),
        const Text('Percentages have to add up to 100%.'),
        const SizedBox(height: 8),
        _periodRow(),
        Text(
          'Nested category amounts are saved for ${formatPeriod(widget.store.period)}. A month with no saved amounts uses the previous month.',
        ),
        const SizedBox(height: 8),
        for (final rule in _rules) ...[
          _ruleCard(rule),
          ..._nestedUnder(rule),
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: type == null || _saving ? null : _save,
            child: Text(_saving ? 'Saving' : 'Save'),
          ),
        ),
      ],
    );
  }

  Widget _periodRow() {
    return Row(
      children: [
        IconButton(
          tooltip: 'Previous month',
          onPressed: () => widget.store.setPeriod(shiftPeriod(widget.store.period, -1)),
          icon: const Icon(Icons.chevron_left),
        ),
        Text(formatPeriod(widget.store.period), style: Theme.of(context).textTheme.headlineSmall),
        IconButton(
          tooltip: 'Next month',
          onPressed: () => widget.store.setPeriod(shiftPeriod(widget.store.period, 1)),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }

  List<Widget> _nestedUnder(_RuleDraft rule) {
    final parentId = rule.categoryId;
    return [
      for (final category in widget.store.categories.where(
        (category) => _carry.containsKey(category.id) && category.budgetCategoryId == parentId,
      ))
        Padding(
          padding: const EdgeInsets.only(left: 24),
          child: _nestedCategoryCard(category),
        ),
      Padding(
        padding: const EdgeInsets.only(left: 24, bottom: 16),
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: parentId == null ? null : () => _addEnvelopeCategory(parentId: parentId),
            icon: const Icon(Icons.add),
            label: const Text('Add category'),
          ),
        ),
      ),
    ];
  }

  Widget _nestedCategoryCard(Category category) {
    return Card(
      margin: const EdgeInsets.only(top: 8, bottom: 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(category.name, style: Theme.of(context).textTheme.titleMedium),
                ),
                IconButton(
                  tooltip: 'Delete ${category.name}',
                  onPressed: () => _deleteEnvelopeCategory(category),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_nestedAmounts[category.id] != null)
              _MoneyField(
                controller: _nestedAmounts[category.id]!,
                label: 'Budget amount',
                errorText: _nestedErrors[category.id],
                onChanged: (_) => setState(() {
                  _dirty = true;
                  _nestedErrors.remove(category.id);
                }),
              ),
            if (!_savingsParent(category))
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Rollover'),
                value: _carry[category.id] ?? false,
                onChanged: (value) => setState(() {
                  _dirty = true;
                  _carry[category.id] = value;
                }),
              ),
          ],
        ),
      ),
    );
  }

  Widget _ruleCard(_RuleDraft rule) {
    final lockedRole = _fixedPercentRole(rule.name.text);
    if (lockedRole != null) {
      rule.role = lockedRole;
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: rule.name,
              decoration: const InputDecoration(labelText: 'Category'),
              onChanged: (_) => setState(() {
                _dirty = true;
                final next = _fixedPercentRole(rule.name.text);
                if (next != null) {
                  rule.role = next;
                  rule.accounts.clear();
                }
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: rule.percent,
              decoration: const InputDecoration(labelText: 'Percentage'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() => _dirty = true),
            ),
          ],
        ),
      ),
    );
  }
}

class _RuleDraft {
  _RuleDraft({
    this.categoryId,
    required String name,
    required this.role,
    required String percent,
    required String amount,
    required this.usePercent,
    Set<String>? accounts,
  }) : name = TextEditingController(text: name),
       percent = TextEditingController(text: percent),
       amount = TextEditingController(text: amount),
       accounts = accounts ?? <String>{};

  String? categoryId;
  final TextEditingController name;
  String role;
  final TextEditingController percent;
  final TextEditingController amount;
  bool usePercent;
  final Set<String> accounts;

  factory _RuleDraft.named(String name, String role, {required String percent}) {
    return _RuleDraft(name: name, role: role, percent: percent, amount: '', usePercent: true);
  }

  factory _RuleDraft.fromRule(AllocationRule rule) {
    return _RuleDraft(
      categoryId: rule.categoryId,
      name: rule.name,
      role: rule.role,
      percent: rule.percentBps == null ? '' : _formatPercent(rule.percentBps!),
      amount: rule.amountCents == null ? '' : formatCents(rule.amountCents!),
      usePercent: rule.percentBps != null,
      accounts: rule.accountIds.toSet(),
    );
  }

  void dispose() {
    name.dispose();
    percent.dispose();
    amount.dispose();
  }
}

String _formatPercent(int bps) {
  final whole = bps ~/ 100;
  final fraction = bps % 100;
  if (fraction == 0) {
    return '$whole';
  }
  if (fraction % 10 == 0) {
    return '$whole.${fraction ~/ 10}';
  }
  return '$whole.${fraction.toString().padLeft(2, '0')}';
}

int? _percentToBps(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final parts = trimmed.split('.');
  if (parts.length > 2 || parts.first.isEmpty || !RegExp(r'^\d+$').hasMatch(parts.first)) {
    return null;
  }
  if (parts.length == 2 && (parts[1].isEmpty || parts[1].length > 2 || !RegExp(r'^\d+$').hasMatch(parts[1]))) {
    return null;
  }
  final whole = int.parse(parts.first);
  final fraction = parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0;
  return whole * 100 + fraction;
}

Future<void> _openViewTransaction(
  BuildContext context,
  BudgetStore store,
  TransactionRecord transaction,
) async {
  final kindLabel = switch (transaction.kind) {
    'income' => 'Income',
    'transfer' => 'Transfer',
    'debt_payment' => 'Debt payment',
    'ignore' => 'Ignored',
    _ => 'Expense',
  };
  final accountLabel = switch (transaction.kind) {
    'debt_payment' => 'Pay From',
    'transfer' => 'Transfer From',
    _ => 'Account',
  };
  final other = transaction.counterpartyAccountId;
  final shouldEdit = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Transaction'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _transactionDetail('Type', kindLabel),
            _transactionDetail('Payee', transaction.payee),
            _transactionDetail('Amount', '\$${formatCents(transaction.amountCents)}'),
            _transactionDetail(accountLabel, store.nameForAccount(transaction.accountId)),
            if (transaction.kind == 'transfer' || transaction.kind == 'debt_payment')
              _transactionDetail(
                transaction.kind == 'debt_payment' ? 'Pay To Account' : 'Transfer To',
                other == null ? '—' : store.nameForAccount(other),
              ),
            if (transaction.kind == 'expense')
              _transactionDetail('Category', store.nameForCategory(transaction.categoryId)),
            _transactionDetail('Date', transaction.postedOn),
            if (transaction.note.trim().isNotEmpty) _transactionDetail('Note', transaction.note),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Close')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Edit')),
      ],
    ),
  );
  if (shouldEdit == true && context.mounted) {
    await _openEditTransaction(context, store, transaction);
  }
}

Widget _transactionDetail(String label, String value) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF5F6368))),
        const SizedBox(height: 2),
        SelectableText(value),
      ],
    ),
  );
}

class _BulkChangeResult {
  const _BulkChangeResult({required this.kind, this.categoryId, this.destId});

  final String kind;
  final String? categoryId;
  final String? destId;
}

class _BulkChangeDialog extends StatefulWidget {
  const _BulkChangeDialog({required this.store, required this.count});

  final BudgetStore store;
  final int count;

  @override
  State<_BulkChangeDialog> createState() => _BulkChangeDialogState();
}

class _BulkChangeDialogState extends State<_BulkChangeDialog> {
  var _kind = 'expense';
  String? _categoryId;
  String? _destId;

  void _align() {
    if (_kind == 'expense') {
      if (!_isExpenseLeaf(widget.store, _categoryId)) {
        _categoryId = null;
      }
      _destId = null;
    } else if (_kind == 'transfer') {
      final dests = _toAccounts(widget.store, _kind);
      if (dests.isEmpty) {
        _destId = null;
      } else if (_destId == null || !dests.any((account) => account.id == _destId)) {
        _destId = dests.first.id;
      }
      _categoryId = _alignedSavingsCategory(widget.store, _destId, _categoryId);
    } else {
      _categoryId = null;
      _destId = null;
    }
  }

  bool get _canApply {
    if (_kind == 'expense') {
      return _isExpenseLeaf(widget.store, _categoryId);
    }
    if (_kind == 'transfer') {
      return _destId != null;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Change ${widget.count} transactions'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _kindMenu(
              value: _kind,
              onSelected: (value) => setState(() {
                _kind = value;
                _align();
              }),
            ),
            if (_kind == 'ignore') ...[
              const SizedBox(height: 8),
              Text(
                'Does not count as spending and does not change the account balance.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (_kind == 'expense') ...[
              const SizedBox(height: 12),
              _groupedCategoryMenu(
                store: widget.store,
                value: _categoryId,
                onSelected: (id) => setState(() {
                  _categoryId = id;
                  _align();
                }),
              ),
            ],
            if (_kind == 'transfer') ...[
              const SizedBox(height: 12),
              _accountMenu(
                label: 'Transfer To',
                value: _destId,
                accounts: _toAccounts(widget.store, _kind),
                onSelected: (id) => setState(() {
                  _destId = id;
                  _categoryId = _alignedSavingsCategory(widget.store, id, _categoryId);
                }),
              ),
              _savingsTransferHint(context),
              if (_destIsSavingsLike(widget.store, _destId)) ...[
                const SizedBox(height: 12),
                _savingsGoalMenu(
                  store: widget.store,
                  value: _categoryId,
                  onSelected: (id) => setState(() => _categoryId = id),
                ),
              ],
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _canApply
              ? () => Navigator.pop(
                    context,
                    _BulkChangeResult(kind: _kind, categoryId: _categoryId, destId: _destId),
                  )
              : null,
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _EditTransactionResult {
  const _EditTransactionResult({
    required this.payee,
    required this.date,
    required this.note,
    required this.kind,
    required this.categoryId,
    required this.counterpartyAccountId,
    this.matchRule,
  });

  final String payee;
  final String date;
  final String note;
  final String kind;
  final String? categoryId;
  final String? counterpartyAccountId;
  final String? matchRule;
}

class _EditTransactionDialog extends StatefulWidget {
  const _EditTransactionDialog({required this.store, required this.transaction});

  final BudgetStore store;
  final TransactionRecord transaction;

  @override
  State<_EditTransactionDialog> createState() => _EditTransactionDialogState();
}

class _EditTransactionDialogState extends State<_EditTransactionDialog> {
  late final TextEditingController _payee;
  late final TextEditingController _note;
  late String _date;
  late String _kind;
  late String? _categoryId;
  late String? _otherId;
  var _addRule = false;
  late final TextEditingController _matchRule;

  @override
  void initState() {
    super.initState();
    final transaction = widget.transaction;
    _payee = TextEditingController(text: transaction.payee);
    _note = TextEditingController(text: transaction.note);
    _date = transaction.postedOn;
    _kind = transaction.kind;
    _categoryId = transaction.categoryId;
    _otherId = transaction.counterpartyAccountId;
    _matchRule = TextEditingController(text: _suggestedMatchRule(transaction.payee));
    _alignAccounts();
  }

  @override
  void dispose() {
    _payee.dispose();
    _note.dispose();
    _matchRule.dispose();
    super.dispose();
  }

  void _alignAccounts() {
    _otherId = _alignedDestId(
      store: widget.store,
      kind: _kind,
      accountId: widget.transaction.accountId,
      categoryId: _kind == 'expense' ? _categoryId : null,
      otherId: _otherId,
      currentDestId: widget.transaction.counterpartyAccountId,
    );
    if (_kind == 'expense') {
      if (!_isExpenseLeaf(widget.store, _categoryId)) {
        _categoryId = null;
      }
    } else if (_kind == 'transfer') {
      _categoryId = _alignedSavingsCategory(widget.store, _otherId, _categoryId);
    } else {
      _categoryId = null;
    }
  }

  void _save() {
    final payee = _payee.text.trim();
    if (payee.isEmpty) {
      return;
    }
    if ((_kind == 'transfer' || _kind == 'debt_payment') && _otherId == null) {
      return;
    }
    if (_kind == 'expense' && _categoryId != null && !_isExpenseLeaf(widget.store, _categoryId)) {
      return;
    }
    Navigator.pop(
      context,
      _EditTransactionResult(
        payee: payee,
        date: _date,
        note: _note.text,
        kind: _kind,
        categoryId: _kind == 'expense'
            ? _categoryId
            : _transferCategoryId(widget.store, _kind, _otherId, _categoryId),
        counterpartyAccountId: _kind == 'transfer' || _kind == 'debt_payment' ? _otherId : null,
        matchRule: _addRule && _matchRule.text.trim().isNotEmpty ? _matchRule.text.trim() : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final transaction = widget.transaction;
    final needsDest = _kind == 'transfer' || _kind == 'debt_payment';
    final destAccounts = _editDestAccounts(widget.store, transaction, _kind);
    return AlertDialog(
      title: const Text('Edit transaction'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_transactionSummary(widget.store, transaction)),
            const SizedBox(height: 12),
            _kindMenu(
              value: _kind,
              onSelected: (value) => setState(() {
                _kind = value;
                if (value == 'expense') {
                  _categoryId = widget.transaction.categoryId;
                }
                _alignAccounts();
              }),
            ),
            if (_kind == 'ignore') ...[
              const SizedBox(height: 4),
              Text(
                'Does not count as spending and does not change the account balance.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _payee,
              textCapitalization: TextCapitalization.none,
              autocorrect: false,
              enableSuggestions: false,
              spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
              decoration: const InputDecoration(labelText: 'Payee'),
            ),
            if (needsDest) ...[
              const SizedBox(height: 12),
              _accountMenu(
                label: _kind == 'debt_payment' ? 'Pay To Account' : 'Transfer To',
                value: _otherId,
                accounts: destAccounts,
                onSelected: (value) => setState(() {
                  _otherId = value;
                  _categoryId = _alignedSavingsCategory(widget.store, value, _categoryId);
                }),
              ),
              const SizedBox(height: 4),
              Text(
                'If SimpleFIN imported both sides, delete the matching deposit so it is not counted twice.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_kind == 'transfer') _savingsTransferHint(context),
            ],
            if (_kind == 'transfer' && _destIsSavingsLike(widget.store, _otherId)) ...[
              const SizedBox(height: 12),
              _savingsGoalMenu(
                store: widget.store,
                value: _categoryId,
                onSelected: (value) => setState(() => _categoryId = value),
              ),
            ],
            if (_kind == 'expense') ...[
              const SizedBox(height: 12),
              _groupedCategoryMenu(
                store: widget.store,
                value: _categoryId,
                onSelected: (value) => setState(() {
                  _categoryId = value;
                  _alignAccounts();
                }),
              ),
            ],
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_date),
              trailing: const Icon(Icons.calendar_today),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                  initialDate: DateTime.tryParse(_date) ?? DateTime.now(),
                );
                if (picked != null) {
                  final month = picked.month.toString().padLeft(2, '0');
                  final day = picked.day.toString().padLeft(2, '0');
                  setState(() => _date = '${picked.year}-$month-$day');
                }
              },
            ),
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Note')),
            const SizedBox(height: 12),
            if (!_addRule)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _addRule = true),
                  child: const Text('Add rule'),
                ),
              )
            else
              TextField(
                controller: _matchRule,
                textCapitalization: TextCapitalization.none,
                autocorrect: false,
                enableSuggestions: false,
                spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
                decoration: const InputDecoration(
                  labelText: 'Payee contains',
                  helperText: 'Example: Coinbase. Later imports that contain this text get the same type and category.',
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: (needsDest && _otherId == null) ||
                  (_kind == 'expense' &&
                      _categoryId != null &&
                      !_isExpenseLeaf(widget.store, _categoryId))
              ? null
              : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

Future<void> _openEditTransaction(
  BuildContext context,
  BudgetStore store,
  TransactionRecord transaction,
) async {
  final result = await showDialog<_EditTransactionResult>(
    context: context,
    builder: (context) => _EditTransactionDialog(store: store, transaction: transaction),
  );
  if (result == null) {
    return;
  }
  await store.updateTransaction(transaction.id, {
    'payee': result.payee,
    'posted_on': result.date,
    'note': result.note,
    'kind': result.kind,
    'category_id': result.categoryId,
    'counterparty_account_id': result.counterpartyAccountId,
    if (result.matchRule != null) 'match_rule': result.matchRule,
  });
  if (!context.mounted || store.error != null) {
    return;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Applied to similar payees.')),
  );
}

List<Account> _editDestAccounts(BudgetStore store, TransactionRecord transaction, String kind) {
  final dests = _toAccounts(store, kind).where((account) => account.id != transaction.accountId).toList();
  final currentId = transaction.counterpartyAccountId;
  if (currentId == null || dests.any((account) => account.id == currentId)) {
    return dests;
  }
  for (final account in store.accounts) {
    if (account.id == currentId) {
      dests.insert(0, account);
      break;
    }
  }
  return dests;
}

String? _alignedDestId({
  required BudgetStore store,
  required String kind,
  required String accountId,
  String? categoryId,
  required String? otherId,
  String? currentDestId,
}) {
  final _ = categoryId;
  if (kind == 'transfer' || kind == 'debt_payment') {
    final to = _toAccounts(store, kind).where((account) => account.id != accountId).toList();
    if (currentDestId != null && !to.any((account) => account.id == currentDestId)) {
      for (final account in store.accounts) {
        if (account.id == currentDestId) {
          to.insert(0, account);
          break;
        }
      }
    }
    if (to.isEmpty) {
      return null;
    }
    if (otherId == null || !to.any((account) => account.id == otherId)) {
      return to.first.id;
    }
    return otherId;
  }
  return null;
}

String _suggestedMatchRule(String payee) {
  final match = RegExp(r"[A-Za-z][A-Za-z']+").firstMatch(payee);
  return match?.group(0) ?? '';
}

String _transactionSummary(BudgetStore store, TransactionRecord transaction) {
  final kind = switch (transaction.kind) {
    'income' => 'Income',
    'transfer' => 'Transfer',
    'debt_payment' => 'Debt payment',
    'ignore' => 'Ignored',
    _ => 'Expense',
  };
  final account = store.nameForAccount(transaction.accountId);
  final other = transaction.counterpartyAccountId;
  final where = transaction.kind == 'debt_payment' && other != null
      ? 'from $account to ${store.nameForAccount(other)}'
      : other == null
          ? account
          : '$account to ${store.nameForAccount(other)}';
  return '${formatCents(transaction.amountCents)} · $kind · $where';
}

List<Account> _fromAccounts(BudgetStore store, String kind) {
  return store.accounts.where((account) {
    if (account.closed) {
      return false;
    }
    return switch (kind) {
      'income' => account.acceptsIncome,
      'debt_payment' => account.isFunding,
      'transfer' => !account.isDebt,
      _ => true,
    };
  }).toList();
}

List<Account> _toAccounts(BudgetStore store, String kind) {
  return store.accounts.where((account) {
    if (account.closed) {
      return false;
    }
    return switch (kind) {
      'debt_payment' => account.isDebt,
      'transfer' => !account.isDebt,
      _ => true,
    };
  }).toList();
}

Widget _kindMenu({
  required String value,
  required ValueChanged<String> onSelected,
}) {
  final kinds = <String, String>{
    'expense': 'Expense',
    'income': 'Income',
    'transfer': 'Transfer',
    if (value == 'debt_payment') 'debt_payment': 'Debt payment',
    'ignore': 'Ignore',
  };
  return DropdownButtonFormField<String>(
    key: ValueKey('kind-$value'),
    initialValue: value,
    decoration: const InputDecoration(labelText: 'Type'),
    items: [
      for (final entry in kinds.entries) DropdownMenuItem(value: entry.key, child: Text(entry.value)),
    ],
    onChanged: (id) {
      if (id != null) {
        onSelected(id);
      }
    },
  );
}

Widget _savingsTransferHint(BuildContext context) {
  return Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(
      'A transfer to savings or crypto counts toward Savings. Pick a savings subcategory to show it on that budget line.',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

bool _destIsSavingsLike(BudgetStore store, String? destId) {
  if (destId == null) {
    return false;
  }
  return store.accounts.any((account) => account.id == destId && account.isSavingsLike);
}

List<Category> _savingsGoalCategories(BudgetStore store) {
  final parents = store.allocations.where((rule) => rule.role == 'savings').map((rule) => rule.categoryId).toSet();
  return store.categories
      .where(
        (category) =>
            category.kind == 'expense' &&
            !category.hidden &&
            category.budgetCategoryId != null &&
            parents.contains(category.budgetCategoryId),
      )
      .toList();
}

bool _isSavingsGoalCategory(BudgetStore store, String? id) {
  if (id == null) {
    return false;
  }
  return _savingsGoalCategories(store).any((category) => category.id == id);
}

String? _suggestedSavingsCategory(BudgetStore store, String? destId) {
  final dest = store.accounts.where((account) => account.id == destId).firstOrNull;
  if (dest == null || !dest.isSavingsLike) {
    return null;
  }
  final name = dest.name.trim().toLowerCase();
  final matches = _savingsGoalCategories(store).where((category) => category.name.trim().toLowerCase() == name);
  if (matches.length == 1) {
    return matches.first.id;
  }
  return null;
}

String? _alignedSavingsCategory(BudgetStore store, String? destId, String? current) {
  if (!_destIsSavingsLike(store, destId)) {
    return null;
  }
  if (_isSavingsGoalCategory(store, current)) {
    return current;
  }
  return _suggestedSavingsCategory(store, destId);
}

String? _transferCategoryId(BudgetStore store, String kind, String? destId, String? categoryId) {
  if (kind == 'expense') {
    return categoryId;
  }
  if (kind == 'transfer' && _destIsSavingsLike(store, destId) && _isSavingsGoalCategory(store, categoryId)) {
    return categoryId;
  }
  return null;
}

Widget _savingsGoalMenu({
  required BudgetStore store,
  required String? value,
  required ValueChanged<String?> onSelected,
}) {
  final goals = _savingsGoalCategories(store);
  if (goals.isEmpty) {
    return const Text('Add a subcategory under Savings to track this transfer on the budget.');
  }
  final selected = goals.any((category) => category.id == value) ? value! : '';
  return DropdownButtonFormField<String>(
    key: ValueKey('savings-goal-$selected'),
    initialValue: selected,
    decoration: const InputDecoration(labelText: 'Savings category'),
    items: [
      const DropdownMenuItem(value: '', child: Text('Savings (unspecified)')),
      for (final category in goals) DropdownMenuItem(value: category.id, child: Text(category.name)),
    ],
    onChanged: (id) {
      if (id == null || id.isEmpty) {
        onSelected(null);
      } else {
        onSelected(id);
      }
    },
  );
}

class _CategorySection {
  const _CategorySection(this.title, this.categories);

  final String title;
  final List<Category> categories;
}

List<_CategorySection> _expenseCategoryGroups(BudgetStore store) {
  final sections = <_CategorySection>[];
  final used = <String>{};
  for (final rule in store.allocations) {
    used.add(rule.categoryId);
    final children = store.categories
        .where(
          (category) =>
              category.kind == 'expense' &&
              !category.hidden &&
              category.budgetCategoryId == rule.categoryId,
        )
        .toList();
    for (final child in children) {
      used.add(child.id);
    }
    if (rule.role != 'spending') {
      continue;
    }
    if (children.isNotEmpty) {
      sections.add(_CategorySection(rule.name, children));
    }
  }
  final other = store.categories
      .where((category) => category.kind == 'expense' && !category.hidden && !used.contains(category.id))
      .toList();
  if (other.isNotEmpty) {
    sections.add(_CategorySection('Other', other));
  }
  return sections;
}

bool _isExpenseLeaf(BudgetStore store, String? id) {
  if (id == null) {
    return false;
  }
  return _transactionCategories(store, 'expense').any((category) => category.id == id);
}

Widget _loanCategoryMenu({
  required BudgetStore store,
  required String? value,
  required ValueChanged<String?> onSelected,
}) {
  final leaves = _transactionCategories(store, 'expense');
  final selected = value != null && leaves.any((category) => category.id == value) ? value : '';
  return DropdownButtonFormField<String>(
    key: ValueKey('loan-category-$selected'),
    initialValue: selected,
    decoration: const InputDecoration(labelText: 'Counts toward'),
    items: [
      const DropdownMenuItem(value: '', child: Text('None')),
      for (final category in leaves) DropdownMenuItem(value: category.id, child: Text(category.name)),
    ],
    onChanged: (id) {
      if (id == null || id.isEmpty) {
        onSelected(null);
      } else {
        onSelected(id);
      }
    },
  );
}

void _needAccount(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Add an account on the Accounts tab first.')),
  );
}

Widget _groupedCategoryMenu({
  required BudgetStore store,
  required String? value,
  required ValueChanged<String?> onSelected,
}) {
  final sections = _expenseCategoryGroups(store);
  final leafIds = {for (final section in sections) for (final category in section.categories) category.id};
  if (value != null && !leafIds.contains(value)) {
    for (final category in store.categories) {
      if (category.id == value && category.kind == 'expense' && !leafIds.contains(category.id)) {
        sections.add(_CategorySection('Other', [category]));
        leafIds.add(category.id);
        break;
      }
    }
  }
  final selected = leafIds.contains(value) ? value! : '';
  return DropdownButtonFormField<String>(
    key: ValueKey('category-$selected-${leafIds.join()}'),
    initialValue: selected,
    decoration: const InputDecoration(labelText: 'Category'),
    items: [
      const DropdownMenuItem(value: '', child: Text('Uncategorized')),
      for (final section in sections) ...[
        DropdownMenuItem(
          enabled: false,
          value: '__header-${section.title}',
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(section.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                const Divider(height: 8),
              ],
            ),
          ),
        ),
        for (final category in section.categories)
          DropdownMenuItem(
            value: category.id,
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Text(category.name),
            ),
          ),
      ],
    ],
    onChanged: (id) {
      if (id == null || id.isEmpty) {
        onSelected(null);
      } else if (!id.startsWith('__header-')) {
        onSelected(id);
      }
    },
  );
}

Widget _accountMenu({
  required String label,
  required String? value,
  required List<Account> accounts,
  required ValueChanged<String> onSelected,
}) {
  if (accounts.isEmpty) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Text('No $label accounts.'),
    );
  }
  final selected = accounts.any((account) => account.id == value) ? value : accounts.first.id;
  return DropdownButtonFormField<String>(
    key: ValueKey('$label-$selected-${accounts.map((account) => account.id).join()}'),
    initialValue: selected,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final account in accounts) DropdownMenuItem(value: account.id, child: Text(account.name)),
    ],
    onChanged: (id) {
      if (id != null) {
        onSelected(id);
      }
    },
  );
}

List<Category> _transactionCategories(BudgetStore store, String kind) {
  if (kind != 'expense') {
    return const [];
  }
  return [
    for (final section in _expenseCategoryGroups(store)) ...section.categories,
  ];
}

const _moneyCentsError = 'Use dollars and cents, like 0.00';

class _MoneyField extends StatelessWidget {
  const _MoneyField({
    required this.controller,
    required this.label,
    this.errorText,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final String? errorText;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        hintText: '0.00',
        errorText: errorText,
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      inputFormatters: const [MoneyCentsFormatter()],
      onChanged: onChanged,
    );
  }
}

class TransactionRulesScreen extends StatefulWidget {
  const TransactionRulesScreen({super.key, required this.store});

  final BudgetStore store;

  @override
  State<TransactionRulesScreen> createState() => _TransactionRulesScreenState();
}

class _TransactionRulesScreenState extends State<TransactionRulesScreen> {
  List<PayeeRule> _rules = [];
  var _loading = true;
  var _busy = false;

  BudgetStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final rules = await store.listPayeeRules();
      if (!mounted) {
        return;
      }
      setState(() {
        _rules = rules;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() => _loading = false);
    }
  }

  String _kindLabel(String kind) {
    return switch (kind) {
      'income' => 'Income',
      'transfer' => 'Transfer',
      'debt_payment' => 'Debt payment',
      'ignore' => 'Ignore',
      _ => 'Expense',
    };
  }

  String _subtitle(PayeeRule rule) {
    final kind = _kindLabel(rule.kind);
    final parts = <String>[kind];
    if (rule.kind == 'expense') {
      parts.add(rule.categoryName ?? 'Uncategorized');
    }
    if (rule.destAccountName != null) {
      parts.add(rule.destAccountName!);
    }
    return parts.join(' · ');
  }

  Future<void> _delete(PayeeRule rule) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${rule.matchText}?'),
        content: const Text('Later imports that contain this text will not get this type or category automatically.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    await store.deletePayeeRule(rule.id);
    await _reload();
    if (mounted) {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          'When a payee contains the match text, new and similar transactions get this type and category. The longest match wins.',
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 24),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_rules.isEmpty)
          const Text('No transaction rules yet. Add one when you save a transaction.')
        else
          for (final rule in _rules)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(rule.matchText),
              subtitle: Text(_subtitle(rule)),
              trailing: IconButton(
                tooltip: 'Delete ${rule.matchText}',
                onPressed: _busy ? null : () => _delete(rule),
                icon: const Icon(Icons.delete_outline),
              ),
            ),
      ],
    );
  }
}

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, required this.store});

  final BudgetStore store;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  List<BackupCopy> _copies = [];
  var _loading = true;
  var _busy = false;

  BudgetStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final copies = await store.listBackups();
      if (!mounted) {
        return;
      }
      setState(() {
        _copies = copies;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() => _loading = false);
    }
  }

  Future<void> _backupNow() async {
    setState(() => _busy = true);
    await store.backupNow();
    await _reload();
    if (mounted) {
      setState(() => _busy = false);
    }
  }

  Future<void> _restore(BackupCopy copy) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore backup?'),
        content: Text('Replace the current budget with the copy from ${copy.label}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restore')),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    await store.restoreBackup(copy.id);
    await _reload();
    if (mounted) {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = store.fileSettings?.lastBackupOn;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          last == null ? 'No backup has been written yet.' : 'Last backup: $last',
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: _busy ? null : _backupNow,
            child: Text(_busy ? 'Working' : 'Back up now'),
          ),
        ),
        const SizedBox(height: 24),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_copies.isEmpty)
          const Text('No copies yet.')
        else
          for (final copy in _copies)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(copy.current ? '${copy.label} (today)' : copy.label),
              subtitle: Text('${copy.bytes} bytes'),
              trailing: TextButton(
                onPressed: _busy ? null : () => _restore(copy),
                child: const Text('Restore'),
              ),
            ),
      ],
    );
  }
}

class VisualSettingsScreen extends StatelessWidget {
  const VisualSettingsScreen({super.key, required this.store});

  final BudgetStore store;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text('Text size', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text('Multiplies every font from the original size.'),
            const SizedBox(height: 16),
            SegmentedButton<double>(
              segments: const [
                ButtonSegment(value: 1, label: Text('1×')),
                ButtonSegment(value: 2, label: Text('2×')),
              ],
              selected: {store.textScale},
              onSelectionChanged: (value) => store.setTextScale(value.first),
            ),
          ],
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
    );
  }
}
