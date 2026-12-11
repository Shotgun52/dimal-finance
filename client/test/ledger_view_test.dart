import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dimal_finance/ledger.dart';
import 'package:dimal_finance/main.dart';

void main() {
  testWidgets(
    'Displays server totals, expense categories and transfer direction',
    (tester) async {
      final ledger = Ledger({
        'month': '2025-01',
        'currency': 'EUR',
        'balance_cents': 12500,
        'income_cents': 3000,
        'expense_cents': 500,
        'categories': {'Food': 500},
        'accounts': [
          {'id': 1, 'name': 'Demo A', 'balance_cents': 8000},
          {'id': 2, 'name': 'Demo B', 'balance_cents': 4500},
        ],
        'entries': [
          {
            'account_id': 1,
            'target_id': 2,
            'kind': 'transfer',
            'day': '2025-01-20',
            'category': 'Transfer',
            'note': '',
            'amount_cents': 4500,
          },
        ],
      });
      await tester.pumpWidget(FinanceApp(load: () async => ledger));
      await tester.pumpAndSettle();
      expect(find.text('125,00 €'), findsOneWidget);
      expect(find.text('30,00 €'), findsOneWidget);
      expect(find.text('Еда'), findsOneWidget);
      await tester.tap(find.text('Операции').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Demo A → Demo B'), findsOneWidget);
      expect(find.text('45,00 €'), findsOneWidget);
    },
  );

  testWidgets('Search text and type filters narrow the transaction list', (
    tester,
  ) async {
    final ledger = Ledger({
      'month': '2025-01',
      'currency': 'EUR',
      'balance_cents': 12500,
      'income_cents': 3000,
      'expense_cents': 500,
      'categories': {'Food': 500},
      'accounts': [
        {'id': 1, 'name': 'Demo A', 'balance_cents': 8000},
        {'id': 2, 'name': 'Demo B', 'balance_cents': 4500},
      ],
      'entries': [
        {
          'account_id': 1,
          'kind': 'income',
          'day': '2025-01-10',
          'category': 'Salary',
          'note': 'Consulting',
          'amount_cents': 3000,
        },
        {
          'account_id': 1,
          'kind': 'expense',
          'day': '2025-01-11',
          'category': 'Food',
          'note': 'Groceries',
          'amount_cents': 500,
        },
      ],
    });
    await tester.pumpWidget(FinanceApp(load: () async => ledger));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Операции').last);
    await tester.pumpAndSettle();
    expect(find.text('Зарплата'), findsOneWidget);
    expect(find.text('Еда'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'groceries');
    await tester.pumpAndSettle();
    expect(find.text('Еда'), findsOneWidget);
    expect(find.text('Зарплата'), findsNothing);

    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text('Доходы'));
    await tester.pumpAndSettle();
    expect(find.text('Зарплата'), findsOneWidget);
    expect(find.text('Еда'), findsNothing);
  });
}
