import 'package:material_ui/material_ui.dart';

import 'dart:io';
import 'dart:convert';

import 'editor.dart';

import 'ledger.dart';
import 'design.dart';
import 'overview.dart';
import 'reports.dart';

File? preferences;
void main(List<String> args) {
  final demo = args.where((a) => a.startsWith('--demo-port=')).firstOrNull;
  if (demo != null) {
    apiPort = int.parse(demo.split('=').last);
    demoMode = true;
  }
  final dir = Platform.environment['LOCALAPPDATA'];
  if (dir != null) preferences = File('$dir/DimalFinance/preferences.json');
  runApp(const FinanceApp());
}

class FinanceApp extends StatefulWidget {
  const FinanceApp({
    super.key,
    this.load = fetchLedger,
    this.send = requestLedger,
  });
  final Future<Ledger> Function() load;
  final Future<Json> Function(String, String, [Json?]) send;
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
    try {
      final p = jsonDecode(preferences!.readAsStringSync());
      dark = p['dark'] == true;
      ru = p['ru'] == true;
    } catch (_) {}
    snapshot = widget.load();
  }

  void settings(bool language) {
    setState(() {
      if (language) {
        ru = !ru;
      } else {
        dark = !dark;
      }
    });
    final file = preferences;
    if (file != null) {
      try {
        file.parent.createSync(recursive: true);
        file.writeAsStringSync(
          jsonEncode({'ru': ru, 'dark': dark}),
          flush: true,
        );
      } on FileSystemException {
        /* The choices still apply to this session. */
      }
    }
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
                              child: Row(
                                children: [
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: mint,
                                      borderRadius: BorderRadius.all(
                                        Radius.circular(10),
                                      ),
                                    ),
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      child: Text(
                                        'D',
                                        style: TextStyle(
                                          color: ink,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 21,
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(width: 10),
                                  Text(
                                    'Dimal Finance',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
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
                            const Spacer(),
                            Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(
                                ru
                                    ? 'Локальный журнал · v0.4'
                                    : 'Local ledger · v0.4',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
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
                                onPressed: () => settings(true),
                                child: Text(ru ? 'English' : 'Русский'),
                              ),
                              IconButton(
                                tooltip: ru ? 'Сменить тему' : 'Change theme',
                                onPressed: () => settings(false),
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
                              Future<void> edit({
                                Wallet? wallet,
                                Posting? entry,
                                bool account = false,
                              }) async {
                                final saved = await showDialog<bool>(
                                  context: context,
                                  barrierDismissible: false,
                                  builder: (_) => LedgerEditor(
                                    data: data,
                                    ru: ru,
                                    account:
                                        account ||
                                        wallet != null ||
                                        data.accounts.isEmpty,
                                    wallet: wallet,
                                    entry: entry,
                                    send: widget.send,
                                  ),
                                );
                                if (saved == true && mounted) refresh();
                              }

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
                                    if (demoMode)
                                      Chip(
                                        avatar: const Icon(
                                          Icons.science_outlined,
                                        ),
                                        label: Text(
                                          ru
                                              ? 'Демонстрационные данные'
                                              : 'Demonstration data',
                                        ),
                                      ),
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 16,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${ru ? 'Отчётный месяц' : 'Reporting month'}  ·  ${data.month}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          if (desktop)
                                            FilledButton.icon(
                                              onPressed: () =>
                                                  edit(account: section == 1),
                                              icon: const Icon(Icons.add),
                                              label: Text(
                                                section == 1 ||
                                                        data.accounts.isEmpty
                                                    ? (ru
                                                          ? 'Добавить счёт'
                                                          : 'Add account')
                                                    : (ru
                                                          ? 'Новая операция'
                                                          : 'New transaction'),
                                              ),
                                            )
                                          else
                                            FilledButton(
                                              onPressed: () =>
                                                  edit(account: section == 1),
                                              child: Text(
                                                section == 1 ||
                                                        data.accounts.isEmpty
                                                    ? (ru
                                                          ? 'Добавить счёт'
                                                          : 'Add account')
                                                    : (ru
                                                          ? 'Новая операция'
                                                          : 'New transaction'),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (section == 0)
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 12),
                                        child: OutlinedButton.icon(
                                          onPressed: () => showDialog<void>(
                                            context: context,
                                            builder: (_) => CashReport(
                                              ru: ru,
                                              anchor: data.today ?? '${data.month}-01',
                                              send: widget.send,
                                            ),
                                          ),
                                          icon: const Icon(Icons.bar_chart),
                                          label: Text(ru ? 'Отчёты' : 'Reports'),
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
                                        onWallet: (w) => edit(wallet: w),
                                        onEntry: (e) => edit(entry: e),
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
