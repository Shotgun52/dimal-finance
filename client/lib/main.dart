import 'package:material_ui/material_ui.dart';

import 'ledger.dart';
import 'design.dart';
import 'overview.dart';

void main() => runApp(const FinanceApp());

class FinanceApp extends StatefulWidget {
  const FinanceApp({super.key, this.load = fetchLedger});
  final Future<Ledger> Function() load;
  @override
  State<FinanceApp> createState() => _FinanceAppState();
}

class _FinanceAppState extends State<FinanceApp> {
  bool dark = true, ru = true;
  int section = 0;
  late Future<Ledger> snapshot;
  @override
  void initState() {
    super.initState();
    snapshot = widget.load();
  }

  void refresh() {
    final request = widget.load();
    setState(() {
      snapshot = request;
    });
  }

  @override
  Widget build(BuildContext context) {
    final labels = ru
        ? ['Обзор', 'Счета', 'Операции']
        : ['Overview', 'Accounts', 'Activity'];
    const icons = [
      Icons.dashboard_outlined,
      Icons.account_balance_wallet_outlined,
      Icons.receipt_long_outlined,
    ];
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Dimal Finance',
      theme: financeTheme(Brightness.light),
      darkTheme: financeTheme(Brightness.dark),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: LayoutBuilder(
        builder: (context, c) {
          final desktop = c.maxWidth >= 830;
          final nav = List.generate(
            3,
            (i) =>
                NavigationDestination(icon: Icon(icons[i]), label: labels[i]),
          );
          return Scaffold(
            bottomNavigationBar: desktop
                ? null
                : NavigationBar(
                    selectedIndex: section,
                    destinations: nav,
                    onDestinationSelected: (i) => setState(() => section = i),
                  ),
            body: SafeArea(
              child: Row(
                children: [
                  if (desktop)
                    SizedBox(
                      width: 198,
                      child: Material(
                        color: Theme.of(context).colorScheme.surface,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.fromLTRB(20, 32, 12, 32),
                              child: Text(
                                'Dimal Finance',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            for (int i = 0; i < 3; i++)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 2,
                                ),
                                child: ListTile(
                                  selected: section == i,
                                  selectedTileColor: Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: .12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  leading: Icon(icons[i]),
                                  title: Text(labels[i]),
                                  onTap: () => setState(() => section = i),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  desktop ? labels[section] : 'Dimal Finance',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 23,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () => setState(() => ru = !ru),
                                child: Text(ru ? 'English' : 'Русский'),
                              ),
                              IconButton(
                                tooltip: ru ? 'Сменить тему' : 'Change theme',
                                onPressed: () => setState(() => dark = !dark),
                                icon: Icon(
                                  dark
                                      ? Icons.light_mode_outlined
                                      : Icons.dark_mode_outlined,
                                ),
                              ),
                              IconButton(
                                tooltip: ru ? 'Обновить' : 'Refresh',
                                onPressed: refresh,
                                icon: const Icon(Icons.refresh),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: FutureBuilder<Ledger>(
                            future: snapshot,
                            builder: (context, s) {
                              if (s.connectionState != ConnectionState.done) {
                                return Center(
                                  child: CircularProgressIndicator(
                                    semanticsLabel: ru ? 'Загрузка' : 'Loading',
                                  ),
                                );
                              }
                              if (s.hasError || !s.hasData) {
                                return Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.link_off, size: 36),
                                        const SizedBox(height: 16),
                                        Text(
                                          ru
                                              ? 'Не удалось загрузить данные. Проверьте локальный сервер.'
                                              : 'Could not load data. Check the local server.',
                                          textAlign: TextAlign.center,
                                        ),
                                        const SizedBox(height: 12),
                                        FilledButton(
                                          onPressed: refresh,
                                          child: Text(
                                            ru ? 'Повторить' : 'Retry',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }
                              final data = s.data!;
                              return SingleChildScrollView(
                                key: PageStorageKey(section),
                                padding: EdgeInsets.fromLTRB(
                                  desktop ? 26 : 14,
                                  4,
                                  desktop ? 26 : 14,
                                  24,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 14,
                                      ),
                                      child: Text(
                                        '${ru ? 'Отчётный месяц' : 'Reporting month'}  ·  ${data.month}',
                                      ),
                                    ),
                                    AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 200,
                                      ),
                                      child: Overview(
                                        key: ValueKey(section),
                                        data: data,
                                        ru: ru,
                                        section: section,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
