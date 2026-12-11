import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dimal_finance/main.dart';
import 'package:dimal_finance/ledger.dart';

void main() {
  final sample = {
    'currency': 'EUR',
    'month': '2026-01',
    'balance_cents': '9007199254740993',
    'income_cents': 0,
    'expense_cents': 0,
    'accounts': [],
    'entries': [],
    'categories': <String, dynamic>{},
  };
  test('Exact cents and currency validation', () {
    expect(money(Ledger(sample).balance, false), '€90,071,992,547,409.93');
    expect(() => Ledger({...sample, 'currency': 'USD'}), throwsFormatException);
    expect(() => cents(1.5), throwsFormatException);
  });
  testWidgets('Dashboard, language, theme and navigation', (tester) async {
    await tester.pumpWidget(FinanceApp(load: () async => Ledger(sample)));
    await tester.pumpAndSettle();
    expect(find.text('Общий баланс'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Total balance'), findsOneWidget);
    await tester.tap(find.byTooltip('Change theme'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );
    await tester.tap(find.byIcon(Icons.account_balance_wallet_outlined).last);
    await tester.pumpAndSettle();
    expect(find.text('No accounts yet.'), findsOneWidget);
  });
  testWidgets('Failed connection can be retried', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      FinanceApp(
        load: () async {
          if (attempts++ == 0) throw Exception();
          return Ledger(sample);
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(find.text('Общий баланс'), findsOneWidget);
  });

  testWidgets('Saving an account automatically refreshes the dashboard', (
    tester,
  ) async {
    var loads = 0;
    Json? sent;
    await tester.pumpWidget(
      FinanceApp(
        load: () async {
          loads++;
          return Ledger({
            ...sample,
            if (loads > 1)
              'accounts': [
                {'id': 1, 'name': 'Synthetic account', 'balance_cents': 0},
              ],
          });
        },
        send: (method, path, [body]) async {
          expect(method, 'POST');
          expect(path, '/api/accounts');
          sent = body;
          return {'id': 1};
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить счёт'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Synthetic account');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(sent!['opening_cents'], 0);
    expect(loads, 2);
    expect(find.text('Synthetic account'), findsOneWidget);
  });

  testWidgets('Theme and language survive a new app state', (tester) async {
    final directory = Directory.systemTemp.createTempSync('dimal-settings-');
    final file = File('${directory.path}/preferences.json');
    file.writeAsStringSync('{"ru":true,"dark":true}');
    preferences = file;
    addTearDown(() {
      preferences = null;
      directory.deleteSync(recursive: true);
    });
    await tester.pumpWidget(FinanceApp(load: () async => Ledger(sample)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pump();
    await tester.tap(find.byTooltip('Change theme'));
    await tester.pumpAndSettle();
    expect(file.readAsStringSync(), '{"ru":false,"dark":false}');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(FinanceApp(load: () async => Ledger(sample)));
    await tester.pumpAndSettle();
    expect(find.text('Total balance'), findsOneWidget);
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );
  });
}
