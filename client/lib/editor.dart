import 'package:material_ui/material_ui.dart';

import 'ledger.dart';
import 'overview.dart' show categoryNames;

int parseAmount(String input, {bool signed = false}) {
  final s = input.trim().replaceAll(',', '.');
  if (!RegExp(r'^-?\d+(\.\d{1,2})?$').hasMatch(s)) {
    throw const FormatException();
  }
  final parts = s.replaceFirst('-', '').split('.');
  final n =
      (BigInt.parse(parts.first) * BigInt.from(100) +
          BigInt.parse(parts.length == 2 ? parts.last.padRight(2, '0') : '0')) *
      (s.startsWith('-') ? -BigInt.one : BigInt.one);
  if (n.abs() > BigInt.from(10000000000) || (!signed && n <= BigInt.zero)) {
    throw const FormatException();
  }
  return n.toInt();
}

class LedgerEditor extends StatefulWidget {
  const LedgerEditor({
    super.key,
    required this.data,
    required this.ru,
    this.account = false,
    this.wallet,
    this.entry,
    this.send = requestLedger,
  });
  final Ledger data;
  final bool ru, account;
  final Wallet? wallet;
  final Posting? entry;
  final Future<Json> Function(String, String, [Json?]) send;
  @override
  State<LedgerEditor> createState() => _LedgerEditorState();
}

class _LedgerEditorState extends State<LedgerEditor> {
  late String kind, day, category;
  late int? source, target;
  late final TextEditingController amount, name, note;
  bool busy = false;
  String? error;
  String t(String en, String ru) => widget.ru ? ru : en;
  List<String> get categories => widget.data.options[kind] ?? [];
  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    kind = e?.kind ?? 'expense';
    day = e?.day ?? widget.data.today ?? '${widget.data.month}-01';
    source = e?.account ?? widget.data.accounts.firstOrNull?.id;
    target =
        e?.target ??
        widget.data.accounts.where((a) => a.id != source).firstOrNull?.id;
    category = e?.category ?? categories.firstOrNull ?? '';
    amount = TextEditingController(
      text: e == null
          ? (widget.account ? '0' : '')
          : '${e.amount ~/ BigInt.from(100)}.${(e.amount % BigInt.from(100)).toString().padLeft(2, '0')}',
    );
    note = TextEditingController(text: e?.note ?? '');
    name = TextEditingController(text: widget.wallet?.name ?? '');
  }

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> save([bool remove = false]) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final e = widget.entry;
      String method, path;
      Json? body;
      if (widget.account) {
        if (name.text.trim().isEmpty) {
          throw FormatException(
            t('Enter an account name', 'Введите название счёта'),
          );
        }
        method = widget.wallet == null ? 'POST' : 'PUT';
        path = widget.wallet == null
            ? '/api/accounts'
            : '/api/accounts/${widget.wallet!.id}/name';
        body = {
          'name': name.text.trim(),
          if (widget.wallet == null) ...{
            'opening_day': day,
            'opening_cents': parseAmount(amount.text, signed: true),
          },
        };
      } else if (remove) {
        method = 'DELETE';
        path = '/api/entries/${e!.id}?revision=${e.revision}';
      } else {
        if (source == null ||
            (kind == 'transfer' && (target == null || target == source))) {
          throw FormatException(
            t('Choose two different accounts', 'Выберите два разных счёта'),
          );
        }
        method = e == null ? 'POST' : 'PUT';
        path = e == null ? '/api/entries' : '/api/entries/${e.id}';
        body = {
          'kind': kind,
          'account_id': source,
          'amount_cents': parseAmount(amount.text),
          'category': kind == 'transfer' ? 'Transfer' : category,
          'target_id': kind == 'transfer' ? target : null,
          'day': day,
          'note': note.text.trim(),
          'currency': 'EUR',
          if (e != null) 'revision': e.revision,
        };
      }
      if (e != null) {
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              remove
                  ? t('Void this transaction?', 'Аннулировать операцию?')
                  : t('Save the correction?', 'Сохранить исправление?'),
            ),
            content: Text(
              remove
                  ? t(
                      'Balances will be recalculated. The audit history will keep the final snapshot.',
                      'Остатки будут пересчитаны. Последняя версия останется в истории изменений.',
                    )
                  : t(
                      'Balances will be recalculated and the previous version will be kept in the audit history.',
                      'Остатки будут пересчитаны, а прежняя версия сохранится в истории изменений.',
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(t('Cancel', 'Отмена')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(t('Confirm', 'Подтвердить')),
              ),
            ],
          ),
        );
        if (yes != true) return;
      }
      await widget.send(method, path, body);
      if (mounted) Navigator.pop(context, true);
    } on FormatException catch (e) {
      error = e.message.isEmpty
          ? t(
              'Enter an amount with up to two decimals',
              'Введите сумму с точностью до цента',
            )
          : e.message;
    } catch (e) {
      error = e.toString().contains('409')
          ? t(
              'Conflict. Check the name or refresh the ledger.',
              'Конфликт. Проверьте название или обновите данные.',
            )
          : t(
              'Check the ledger before retrying. Verify the dates and connection.',
              'Перед повтором проверьте журнал, даты и соединение.',
            );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rename = widget.wallet != null;
    Widget input(
      String title,
      TextEditingController c,
      int limit, {
      TextInputType? keyboard,
      int lines = 1,
    }) => TextField(
      controller: c,
      keyboardType: keyboard,
      maxLines: lines,
      maxLength: limit,
      decoration: InputDecoration(labelText: title, counterText: ''),
    );
    Widget select<T>(
      String title,
      T? value,
      Map<T, String> values,
      ValueChanged<T> change,
    ) => DropdownButtonFormField<T>(
      key: ValueKey([title, value, values.keys.join()].join('|')),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: title),
      items: values.entries
          .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
          .toList(),
      onChanged: (v) {
        if (v != null) setState(() => change(v));
      },
    );
    final accounts = {for (final a in widget.data.accounts) a.id: a.name};
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text(
          widget.account
              ? (rename
                    ? t('Rename account', 'Название счёта')
                    : t('New account', 'Новый счёт'))
              : (widget.entry == null
                    ? t('New transaction', 'Новая операция')
                    : t('Edit transaction', 'Исправление операции')),
        ),
        content: SizedBox(
          width: 390,
          child: SingleChildScrollView(
            child: AbsorbPointer(
              absorbing: busy,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.account)
                    input(t('Account name', 'Название счёта'), name, 60)
                  else ...[
                    select(
                      t('Type', 'Тип'),
                      kind,
                      {
                        'expense': t('Expense', 'Расход'),
                        'income': t('Income', 'Доход'),
                        'transfer': t('Transfer', 'Перевод'),
                      },
                      (v) {
                        kind = v;
                        category = categories.firstOrNull ?? '';
                      },
                    ),
                    select(t('Account', 'Счёт'), source, accounts, (v) {
                      source = v;
                      if (target == v) {
                        target = accounts.keys
                            .where((id) => id != v)
                            .firstOrNull;
                      }
                    }),
                    if (kind == 'transfer')
                      select(t('Destination', 'Счёт назначения'), target, {
                        for (final a in accounts.entries)
                          if (a.key != source) a.key: a.value,
                      }, (v) => target = v)
                    else
                      select(t('Category', 'Категория'), category, {
                        for (final c in categories)
                          c: widget.ru ? categoryNames[c] ?? c : c,
                      }, (v) => category = v),
                  ],
                  if (!rename) ...[
                    input(
                      widget.account
                          ? t('Opening balance, €', 'Начальный баланс, €')
                          : t('Amount, €', 'Сумма, €'),
                      amount,
                      25,
                      keyboard: TextInputType.numberWithOptions(
                        decimal: true,
                        signed: widget.account,
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(t('Date', 'Дата')),
                      subtitle: Text(day),
                      trailing: const Icon(Icons.calendar_today_outlined),
                      onTap: () async {
                        final last = DateTime.parse(widget.data.today ?? day);
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: DateTime.parse(day),
                          firstDate: DateTime(1),
                          lastDate: last,
                        );
                        if (picked != null && mounted) {
                          setState(
                            () =>
                                day = picked.toIso8601String().substring(0, 10),
                          );
                        }
                      },
                    ),
                  ],
                  if (!widget.account)
                    input(t('Note', 'Комментарий'), note, 300, lines: 3),
                  if (error != null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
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
        actions: [
          if (widget.entry != null)
            TextButton(
              onPressed: busy ? null : () => save(true),
              child: Text(t('Void', 'Аннулировать')),
            ),
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: Text(t('Cancel', 'Отмена')),
          ),
          FilledButton(
            onPressed: busy ? null : () => save(),
            child: Text(t('Save', 'Сохранить')),
          ),
        ],
      ),
    );
  }
}
