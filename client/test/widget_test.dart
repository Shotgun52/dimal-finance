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
}
