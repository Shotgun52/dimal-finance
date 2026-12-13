import 'package:dimal_finance/ledger.dart';
import 'package:dimal_finance/reports.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Report navigation changes the request without writing', (tester) async {
    final requests = <String>[];
    final empty = {
      'start': '2025-01-01',
      'end': '2025-01-31',
      'count': 0,
      'income_cents': 0,
      'expense_cents': 0,
      'net_cents': 0,
      'reserve_suggestion_cents': 0,
      'breakdown': {'expense': [], 'income': []},
    };
    Future<Json> send(String method, String path, [Json? body]) async {
      requests.add('$method $path');
      return {
        'currency': 'EUR',
        'period': Uri.parse(path).queryParameters['period'],
        'current': empty,
        'previous': empty,
      };
    }

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: CashReport(ru: false, anchor: '2025-01-01', send: send)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No income or expenses.'), findsOneWidget);
    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous'));
    await tester.pumpAndSettle();
    expect(requests, [
      'GET /api/report?period=month&day=2025-01-01',
      'GET /api/report?period=week&day=2025-01-01',
      'GET /api/report?period=week&day=2024-12-25',
    ]);
  });
}
