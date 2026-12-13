import 'package:material_ui/material_ui.dart';

import 'ledger.dart';
import 'overview.dart' show categoryNames;

class CashReport extends StatefulWidget {
  const CashReport({
    super.key,
    required this.ru,
    required this.anchor,
    required this.send,
  });

  final bool ru;
  final String anchor;
  final Future<Json> Function(String, String, [Json?]) send;

  @override
  State<CashReport> createState() => _CashReportState();
}

class _CashReportState extends State<CashReport> {
  late DateTime day;
  late Future<Json> result;
  String period = 'month';

  String t(String en, String ru) => widget.ru ? ru : en;

  @override
  void initState() {
    super.initState();
    day = DateTime.parse(widget.anchor);
    result = load();
  }

  Future<Json> load() async {
    final date = day.toIso8601String().split('T').first;
    final data = await widget.send('GET', '/api/report?period=$period&day=$date');
    if (data['currency'] != 'EUR' || data['period'] != period) {
      throw const FormatException('Unexpected report');
    }
    return data;
  }

  void change(String next, DateTime date) {
    setState(() {
      period = next;
      day = date;
      result = load();
    });
  }

  void shift(int step) {
    final next = switch (period) {
      'year' => DateTime(day.year + step),
      'month' => DateTime(day.year, day.month + step),
      _ => DateTime(day.year, day.month, day.day + step * 7),
    };
    if (next.year >= 2 && next.year <= 9998) change(period, next);
  }

  Widget line(String name, Object? amount) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 16,
      children: [
        Text(name),
        Text(money(cents(amount), widget.ru)),
      ],
    ),
  );

  Widget summary(Json data) {
    final current = data['current'] as Json;
    final previous = data['previous'] as Json;
    String range(Json row) => "${row['start']} – ${row['end']}";
    final delta = cents(current['net_cents']) - cents(previous['net_cents']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(range(current), style: Theme.of(context).textTheme.titleMedium),
        if (current['count'] == 0)
          Text(t('No income or expenses.', 'Нет доходов и расходов.')),
        line(t('Income', 'Доходы'), current['income_cents']),
        line(t('Expenses', 'Расходы'), current['expense_cents']),
        line(t('Net cash flow', 'Чистый поток'), current['net_cents']),
        line(t('Suggested reserve (20%)', 'Рекомендуемый резерв (20%)'),
            current['reserve_suggestion_cents']),
        const Divider(),
        Text(t('Previous period', 'Прошлый период')),
        Text(range(previous)),
        line(t('Income', 'Доходы'), previous['income_cents']),
        line(t('Expenses', 'Расходы'), previous['expense_cents']),
        line(t('Net cash flow', 'Чистый поток'), previous['net_cents']),
        line(t('Change in net cash flow', 'Изменение потока'), delta.toString()),
        for (final kind in ['expense', 'income'])
          if ((current['breakdown'][kind] as List).isNotEmpty) ...[
            const Divider(),
            Text(kind == 'expense'
                ? t('Expenses by category', 'Статьи расходов')
                : t('Income sources', 'Источники дохода')),
            for (final row in (current['breakdown'][kind] as List).cast<Json>())
              line(
                widget.ru
                    ? categoryNames[row['category']] ?? row['category'] as String
                    : row['category'] as String,
                row['amount_cents'],
              ),
          ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final periods = {
      'week': t('Week', 'Неделя'),
      'month': t('Month', 'Месяц'),
      'year': t('Year', 'Год'),
    };
    return AlertDialog(
      title: Text(t('Cash flow reports', 'Отчёты')),
      scrollable: true,
      content: SizedBox(
        width: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final item in periods.entries)
                  ChoiceChip(
                    selected: period == item.key,
                    label: Text(item.value),
                    onSelected: (_) => change(item.key, day),
                  ),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                IconButton(
                  tooltip: t('Previous', 'Назад'),
                  onPressed: () => shift(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                TextButton(
                  onPressed: () => change(period, DateTime.parse(widget.anchor)),
                  child: Text(t('Today', 'Сегодня')),
                ),
                IconButton(
                  tooltip: t('Next', 'Вперёд'),
                  onPressed: () => shift(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            FutureBuilder<Json>(
              future: result,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError || !snapshot.hasData) {
                  return TextButton(
                    onPressed: () => change(period, day),
                    child: Text(t('Report unavailable. Retry',
                        'Отчёт недоступен. Повторить')),
                  );
                }
                return summary(snapshot.data!);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('Close', 'Закрыть')),
        ),
      ],
    );
  }
}
