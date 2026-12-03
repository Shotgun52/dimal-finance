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

class Overview extends StatelessWidget {
  const Overview({
    super.key,
    required this.data,
    required this.ru,
    required this.section,
  });
  final Ledger data;
  final bool ru;
  final int section;
  String t(String en, String russian) => ru ? russian : en;
  String label(String s) => ru ? (categoryNames[s] ?? s) : s;
  Widget heading(String s) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Text(
      s,
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
    ),
  );
  Widget accounts() => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(t('Accounts', 'Счета')),
        if (data.accounts.isEmpty)
          Text(t('No accounts yet.', 'Счетов пока нет.')),
        for (final a in data.accounts)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: Text(a.name),
            subtitle: Text(money(a.balance, ru)),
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
          Text(t('No operations this month.', 'За месяц операций нет.')),
        for (final e in (section == 0 ? data.entries.take(5) : data.entries))
          Builder(
            builder: (context) {
              final names = {for (final a in data.accounts) a.id: a.name};
              final transfer = e.kind == 'transfer',
                  expense = e.kind == 'expense';
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  transfer
                      ? Icons.swap_horiz
                      : expense
                      ? Icons.north_east
                      : Icons.south_west,
                ),
                title: Text(label(e.category)),
                subtitle: Text(
                  [
                    e.day,
                    transfer
                        ? '${names[e.account]} → ${names[e.target]}'
                        : names[e.account],
                    if (e.note.isNotEmpty) e.note,
                  ].join(' · '),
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
            hero,
            const SizedBox(height: 14),
            pair(income, expense),
            const SizedBox(height: 14),
            pair(chart(context), accounts()),
            const SizedBox(height: 14),
            activity(),
          ],
        );
      },
    );
  }
}
