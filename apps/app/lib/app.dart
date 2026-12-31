import 'package:material_ui/material_ui.dart';

import 'screens.dart';
import 'store.dart';
import 'theme.dart';

class BudgetApp extends StatefulWidget {
  const BudgetApp({super.key, required this.store});

  final BudgetStore store;

  @override
  State<BudgetApp> createState() => _BudgetAppState();
}

class _BudgetAppState extends State<BudgetApp> with WidgetsBindingObserver {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.store.addListener(_onStore);
    widget.store.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.store.removeListener(_onStore);
    widget.store.stopEmbeddedServer();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      widget.store.stopEmbeddedServer();
    }
  }

  void _onStore() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final pages = [
      DashboardScreen(store: store),
      BudgetScreen(store: store),
      ActivityScreen(store: store),
      AccountsScreen(store: store),
      BanksScreen(store: store),
    ];
    const labels = ['Dashboard', 'Budget', 'Activity', 'Accounts', 'Banks'];
    const icons = [
      Icons.dashboard_outlined,
      Icons.calendar_month,
      Icons.receipt_long,
      Icons.account_balance_wallet,
      Icons.account_balance,
    ];
    return MaterialApp(
      title: 'CASTR Budget',
      theme: budgetTheme(),
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(store.textScale)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: Builder(
        builder: (context) => Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Image.asset(
            'assets/cast_logo.png',
            height: 32,
            fit: BoxFit.contain,
            alignment: Alignment.centerLeft,
          ),
          actions: [
            Tooltip(
              message: store.serverUp ? 'Stop the local server' : 'Start the local server',
              child: TextButton.icon(
                onPressed: store.serverBusy ? null : store.toggleServer,
                icon: Icon(
                  store.serverUp ? Icons.wifi_tethering : Icons.wifi_tethering_off,
                ),
                label: Text(store.serverUp ? 'Server up' : 'Server down'),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Settings',
              offset: const Offset(0, 40),
              onSelected: (value) {
                if (value == 'budget') {
                  _openSettingsPage(context, 'Budget Settings', SettingsScreen(store: widget.store));
                } else if (value == 'visual') {
                  _openSettingsPage(context, 'Visual Settings', VisualSettingsScreen(store: widget.store));
                } else if (value == 'rules') {
                  _openSettingsPage(context, 'Transaction Rules', TransactionRulesScreen(store: widget.store));
                } else if (value == 'backup') {
                  _openSettingsPage(context, 'Backup', BackupScreen(store: widget.store));
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'budget', child: Text('Budget Settings')),
                PopupMenuItem(value: 'visual', child: Text('Visual Settings')),
                PopupMenuItem(value: 'rules', child: Text('Transaction Rules')),
                PopupMenuItem(value: 'backup', child: Text('Backup')),
              ],
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.settings),
                    SizedBox(width: 8),
                    Text('Settings'),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 48),
          ],
        ),
        body: Column(
          children: [
            if (store.error != null)
              MaterialBanner(
                content: Text(store.error!),
                actions: [
                  TextButton(onPressed: store.refresh, child: const Text('Retry')),
                ],
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 900;
                  final page = store.loading && store.accounts.isEmpty && store.budget == null
                      ? const Center(child: CircularProgressIndicator())
                      : pages[_index];
                  if (!wide) {
                    return page;
                  }
                  return Row(
                    children: [
                      LayoutBuilder(
                        builder: (context, railConstraints) {
                          return SingleChildScrollView(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minHeight: railConstraints.maxHeight),
                              child: IntrinsicHeight(
                                child: NavigationRail(
                                  selectedIndex: _index,
                                  onDestinationSelected: (value) => setState(() => _index = value),
                                  labelType: NavigationRailLabelType.all,
                                  destinations: [
                                    for (var i = 0; i < labels.length; i++)
                                      NavigationRailDestination(
                                        icon: Icon(icons[i]),
                                        label: Text(labels[i]),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: page),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
        bottomNavigationBar: LayoutBuilder(
          builder: (context, constraints) {
            if (MediaQuery.sizeOf(context).width >= 900) {
              return const SizedBox.shrink();
            }
            return NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: (value) => setState(() => _index = value),
              labelBehavior: MediaQuery.sizeOf(context).width < 720
                  ? NavigationDestinationLabelBehavior.onlyShowSelected
                  : NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [
                for (var i = 0; i < labels.length; i++)
                  NavigationDestination(icon: Icon(icons[i]), label: labels[i]),
              ],
            );
          },
        ),
      ),
      ),
    );
  }

  void _openSettingsPage(BuildContext context, String title, Widget body) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: body,
        ),
      ),
    );
  }
}
