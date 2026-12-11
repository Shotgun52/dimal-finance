import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dimal_finance/ledger.dart';
import 'package:dimal_finance/editor.dart';

void main() {
  for (final remove in [false, true]) {
    testWidgets(
      'Transfer ${remove ? 'void' : 'correction'} waits for confirmation',
      (tester) async {
        final row = {
          'id': 7,
          'revision': 3,
          'account_id': 1,
          'target_id': 2,
          'kind': 'transfer',
          'amount_cents': 500,
          'day': '2025-01-03',
          'category': 'Transfer',
          'note': 'Sample',
        };
        final data = Ledger({
          'currency': 'EUR',
          'month': '2025-01',
          'today': '2025-01-05',
          'balance_cents': 0,
          'income_cents': 0,
          'expense_cents': 0,
          'categories': <String, dynamic>{},
          'entries': [row],
          'accounts': [
            for (final id in [1, 2])
              {'id': id, 'name': 'Sample $id', 'balance_cents': 0},
          ],
        });
        final calls = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => TextButton(
                  onPressed: () => showDialog<bool>(
                    context: ctx,
                    builder: (_) => LedgerEditor(
                      data: data,
                      entry: data.entries.first,
                      ru: false,
                      send: (m, p, [body]) async {
                        calls.add('$m $p');
                        if (!remove) {
                          expect(body!['revision'], 3);
                          expect(body['amount_cents'], 601);
                          expect(body['target_id'], 2);
                        }
                        return {};
                      },
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        if (!remove) {
          await tester.enterText(find.byType(TextField).first, '6.01');
        }
        await tester.tap(find.text(remove ? 'Void' : 'Save'));
        await tester.pumpAndSettle();
        expect(calls, isEmpty);
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();
        expect(calls, [
          remove ? 'DELETE /api/entries/7?revision=3' : 'PUT /api/entries/7',
        ]);
      },
    );
  }
  test('Exact decimal input', () {
    expect(parseAmount('0,01'), 1);
    expect(parseAmount('-1.25', signed: true), -125);
    expect(parseAmount('100000000.00'), 10000000000);
    expect(parseAmount('-100000000.00', signed: true), -10000000000);
    expect(parseAmount('-0.00', signed: true), 0);
    for (final invalid in ['0', '-1', '1.001', '1e3', '100000000.01']) {
      expect(() => parseAmount(invalid), throwsFormatException);
    }
  });
  testWidgets('Expense posts integer cents once during pending save', (
    tester,
  ) async {
    final data = Ledger({
      'currency': 'EUR',
      'month': '2025-01',
      'today': '2025-01-05',
      'balance_cents': 0,
      'income_cents': 0,
      'expense_cents': 0,
      'categories': <String, dynamic>{},
      'entries': [],
      'accounts': [
        {'id': 1, 'name': 'Sample', 'balance_cents': 0},
      ],
      'category_options': {
        'expense': ['Food'],
      },
    });
    final pending = Completer<Json>();
    final sent = <Json>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showDialog<bool>(
                context: ctx,
                builder: (_) => LedgerEditor(
                  data: data,
                  ru: false,
                  send: (m, p, [body]) {
                    expect(m, 'POST');
                    expect(p, '/api/entries');
                    sent.add(body!);
                    return pending.future;
                  },
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '10,07');
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    expect(sent.length, 1);
    expect(sent.single['amount_cents'], 1007);
    expect(sent.single['category'], 'Food');
    pending.complete({});
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsNothing);
  });

  for (final kind in ['income', 'transfer']) {
    testWidgets('$kind creation uses the selected category and accounts', (
      tester,
    ) async {
      final data = Ledger({
        'currency': 'EUR',
        'month': '2025-01',
        'today': '2025-01-05',
        'balance_cents': 0,
        'income_cents': 0,
        'expense_cents': 0,
        'categories': <String, dynamic>{},
        'entries': [],
        'accounts': [
          {'id': 1, 'name': 'Sample A', 'balance_cents': 0},
          {'id': 2, 'name': 'Sample B', 'balance_cents': 0},
        ],
        'category_options': {
          'expense': ['Food'],
          'income': ['Salary'],
        },
      });
      Json? sent;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showDialog<bool>(
                  context: ctx,
                  builder: (_) => LedgerEditor(
                    data: data,
                    ru: false,
                    send: (method, path, [body]) async {
                      expect(method, 'POST');
                      expect(path, '/api/entries');
                      sent = body;
                      return {};
                    },
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Type'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text(kind == 'income' ? 'Income' : 'Transfer').last,
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '12,34');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(sent!['kind'], kind);
      expect(sent!['amount_cents'], 1234);
      expect(sent!['account_id'], 1);
      expect(sent!['day'], '2025-01-05');
      if (kind == 'transfer') {
        expect(sent!['target_id'], 2);
        expect(sent!['category'], 'Transfer');
      } else {
        expect(sent!['category'], 'Salary');
        expect(sent!['target_id'], isNull);
      }
    });
  }

  for (final rename in [false, true]) {
    testWidgets(rename ? 'Account rename' : 'Account creation', (tester) async {
      final data = Ledger({
        'currency': 'EUR',
        'month': '2025-01',
        'today': '2025-01-05',
        'balance_cents': 0,
        'income_cents': 0,
        'expense_cents': 0,
        'categories': <String, dynamic>{},
        'entries': [],
        'accounts': [
          {'id': 1, 'name': 'Old name', 'balance_cents': 0},
        ],
      });
      String? method, path;
      Json? body;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showDialog<bool>(
                  context: ctx,
                  builder: (_) => LedgerEditor(
                    data: data,
                    ru: false,
                    account: true,
                    wallet: rename ? data.accounts.first : null,
                    send: (m, p, [b]) async {
                      method = m;
                      path = p;
                      body = b;
                      return {};
                    },
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, ' Synthetic ');
      if (!rename) {
        await tester.enterText(find.byType(TextField).at(1), '-12,34');
      }
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(method, rename ? 'PUT' : 'POST');
      expect(path, rename ? '/api/accounts/1/name' : '/api/accounts');
      expect(body!['name'], 'Synthetic');
      if (!rename) {
        expect(body!['opening_cents'], -1234);
        expect(body!['opening_day'], '2025-01-05');
      }
    });
  }
}
