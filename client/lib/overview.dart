import 'package:material_ui/material_ui.dart';

import 'ledger.dart';
import 'design.dart';

const categoryNames = {
  'English lessons': 'Уроки английского',
  'IT services': 'ИТ-услуги',
  'Salary': 'Зарплата',
  'Gifts': 'Подарки',
  'Other income': 'Другой доход',
  'Food': 'Еда',
  'Transport': 'Транспорт',
  'Housing': 'Жильё',
  'Education': 'Образование',
  'Entertainment': 'Развлечения',
  'Subscriptions': 'Подписки',
  'Health': 'Здоровье',
  'Shopping': 'Покупки',
  'Other expense': 'Другие расходы',
  'Transfer': 'Перевод',
};

class Overview extends StatefulWidget {
  const Overview({
    super.key,
    required this.data,
    required this.ru,
    required this.section,
    required this.onWallet,
    required this.onEntry,
  });
  final Ledger data;
  final bool ru;
  final int section;
  final ValueChanged<Wallet> onWallet;
  final ValueChanged<Posting> onEntry;
  @override
  State<Overview> createState() => _OverviewState();
}

class _OverviewState extends State<Overview> {
  Ledger get data => widget.data;
  bool get ru => widget.ru;
  int get section => widget.section;
  String query = '', filter = 'all';
  String t(String en, String russian) => ru ? russian : en;
  String label(String s) => ru ? (categoryNames[s] ?? s) : s;
  Widget heading(String s) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Text(
      s,
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
    ),
  );
  Widget empty(IconData icon, String title, String detail) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
    child: Column(
      children: [
        Icon(icon, size: 30, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
  Widget accounts() => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(t('Accounts', 'Счета')),
        if (data.accounts.isEmpty)
          empty(
            Icons.account_balance_wallet_outlined,
            t('No accounts yet.', 'Счетов пока нет.'),
            t(
              'Add an account to start tracking your ledger.',
              'Добавьте счёт, чтобы начать вести учёт.',
            ),
          ),
        for (final a in data.accounts)
          ListTile(
            onTap: () => widget.onWallet(a),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: Text(a.name),
            subtitle: Text(money(a.balance, ru)),
            trailing: Icon(
              Icons.edit_outlined,
              size: 20,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    ),
  );
  Widget activity() => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(
          section == 0
              ? t('Recent activity', 'Последние операции')
              : t('Operations for the month', 'Операции за месяц'),
        ),
        if (data.entries.isEmpty)
          empty(
            Icons.receipt_long_outlined,
            t('No operations this month.', 'За месяц операций нет.'),
            t(
              'Add income, an expense or a transfer to see it here.',
              'Добавьте доход, расход или перевод — операция появится здесь.',
            ),
          ),
        if (section == 2) ...[
          TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              labelText: t('Search this month', 'Поиск за месяц'),
              hintText: t(
                'Account, category or note',
                'Счёт, категория или комментарий',
              ),
            ),
            onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in {
                'all': t('All', 'Все'),
                'income': t('Income', 'Доходы'),
                'expense': t('Expenses', 'Расходы'),
                'transfer': t('Transfers', 'Переводы'),
              }.entries)
                ChoiceChip(
                  label: Text(f.value),
                  selected: filter == f.key,
                  onSelected: (_) => setState(() => filter = f.key),
                ),
            ],
          ),
          if (data.entries.isNotEmpty && filtered.isEmpty)
            empty(
              Icons.search_off_outlined,
              t('No matching transactions', 'Совпадений нет'),
              t(
                'Try another search or transaction type.',
                'Измените запрос или тип операции.',
              ),
            )
          else
            const SizedBox(height: 8),
        ],
        for (final e in (section == 0 ? data.entries.take(5) : filtered))
          Builder(
            builder: (context) {
              final names = {for (final a in data.accounts) a.id: a.name};
              final transfer = e.kind == 'transfer',
                  expense = e.kind == 'expense';
              return ListTile(
                onTap: e.id == null ? null : () => widget.onEntry(e),
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  transfer
                      ? Icons.swap_horiz
                      : expense
                      ? Icons.north_east
                      : Icons.south_west,
                ),
                title: Text(
                  label(e.category),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    e.day,
                    transfer
                        ? '${names[e.account]} → ${names[e.target]}'
                        : names[e.account],
                    if (e.note.isNotEmpty) e.note,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  '${transfer
                      ? ''
                      : expense
                      ? '−'
                      : '+'}${money(e.amount, ru)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              );
            },
          ),
      ],
    ),
  );
  Widget history() {
    final days = <String, BigInt>{};
    if (data.today != null &&
        data.accounts.isNotEmpty &&
        data.accounts.every((a) => a.openingDay != null)) {
      var balance = data.balance;
      final today = DateTime.parse('${data.today}T00:00:00Z');
      for (var i = 0; i < 7; i++) {
        final day = today
            .subtract(Duration(days: i))
            .toIso8601String()
            .substring(0, 10);
        if (!day.startsWith(data.month) ||
            data.accounts.any((a) => a.openingDay!.compareTo(day) > 0)) {
          break;
        }
        days[day] = balance;
        for (final e in data.entries.where((e) => e.day == day)) {
          if (e.kind == 'income') {
            balance -= e.amount;
          }
          if (e.kind == 'expense') {
            balance += e.amount;
          }
        }
      }
    }
    final values = days.entries.toList().reversed.toList();
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading(t('Closing balances', 'Остатки на конец дня')),
          if (values.length < 2)
            Text(
              t(
                'History needs dated accounts and at least two recorded calendar days.',
                'Для истории нужны даты открытия счетов и хотя бы два календарных дня.',
              ),
            )
          else
            LayoutBuilder(
              builder: (context, c) {
                final min = values
                    .map((p) => p.value)
                    .reduce((a, b) => a < b ? a : b);
                final max = values
                    .map((p) => p.value)
                    .reduce((a, b) => a > b ? a : b);
                return Column(
                  children: [
                    SizedBox(
                      width: c.maxWidth,
                      height: 64,
                      child: CustomPaint(
                        painter: _BalanceLine([
                          for (final p in values)
                            if (max == min)
                              0.5
                            else
                              ((p.value - min) *
                                          BigInt.from(10000) ~/
                                          (max - min))
                                      .toInt() /
                                  10000,
                        ], Theme.of(context).colorScheme.primary),
                      ),
                    ),
                    Wrap(
                      spacing: 16,
                      runSpacing: 4,
                      children: [
                        for (final p in values)
                          Text('${p.key.substring(5)} · ${money(p.value, ru)}'),
                      ],
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget chart(BuildContext context) {
    final parts = data.categories.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading(t('Spending by category', 'Расходы по категориям')),
          if (parts.isEmpty)
            Text(
              t('No expenses this month.', 'В этом месяце расходов пока нет.'),
            ),
          for (final part in parts)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(label(part.key))),
                      Text(money(part.value, ru)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: data.expense == BigInt.zero
                        ? 0
                        : (part.value * BigInt.from(10000) ~/ data.expense)
                                  .toInt() /
                              10000,
                    minHeight: 7,
                    borderRadius: BorderRadius.circular(8),
                    semanticsLabel: label(part.key),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  List<Posting> get filtered => data.entries
      .where(
        (e) =>
            (filter == 'all' || filter == e.kind) &&
            [
              e.day,
              e.note,
              label(e.category),
              for (final a in data.accounts)
                if (a.id == e.account || a.id == e.target) a.name,
            ].join(' ').toLowerCase().contains(query),
      )
      .toList();

  @override
  Widget build(BuildContext context) {
    if (section == 1) return accounts();
    if (section == 2) return activity();
    final hero = Panel(
      color: const Color(0xff183c39),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white, fontFamily: 'Segoe UI'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.account_balance_outlined,
                  color: mint,
                  size: 19,
                ),
                const SizedBox(width: 10),
                Text(t('Total balance', 'Общий баланс')),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              money(data.balance, ru),
              style: const TextStyle(
                fontSize: 40,
                letterSpacing: -1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              t('Across all accounts', 'На всех счетах'),
              style: const TextStyle(color: Color(0xffb7d9cd)),
            ),
          ],
        ),
      ),
    );
    Widget metric(String s, BigInt amount, IconData icon) => Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 10),
          Text(s),
          Text(
            money(amount, ru),
            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
    final income = metric(t('Income', 'Доходы'), data.income, Icons.south_west);
    final expense = metric(
      t('Expenses', 'Расходы'),
      data.expense,
      Icons.north_east,
    );
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth > 680;
        Widget pair(Widget a, Widget b) => wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: a),
                  const SizedBox(width: 14),
                  Expanded(child: b),
                ],
              )
            : Column(children: [a, const SizedBox(height: 14), b]);
        return Column(
          children: [
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: hero),
                  const SizedBox(width: 12),
                  Expanded(flex: 3, child: income),
                  const SizedBox(width: 12),
                  Expanded(flex: 3, child: expense),
                ],
              )
            else ...[
              hero,
              const SizedBox(height: 12),
              pair(income, expense),
            ],
            const SizedBox(height: 14),
            pair(chart(context), accounts()),
            const SizedBox(height: 14),
            history(),
            const SizedBox(height: 14),
            activity(),
          ],
        );
      },
    );
  }
}

class _BalanceLine extends CustomPainter {
  _BalanceLine(this.points, this.color);
  final List<double> points;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final x = i * size.width / (points.length - 1),
          y = 4 + (1 - points[i]) * (size.height - 8);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_BalanceLine old) => true;
}
