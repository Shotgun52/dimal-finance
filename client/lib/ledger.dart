import 'dart:convert';
import 'dart:io';

typedef Json = Map<String, dynamic>;

BigInt cents(Object? value) {
  if (value is int) return BigInt.from(value);
  if (value is String && RegExp(r'^-?[0-9]+$').hasMatch(value)) {
    return BigInt.parse(value);
  }
  throw const FormatException('Invalid amount');
}

String money(BigInt amount, bool ru) {
  final digits = amount.abs().toString().padLeft(3, '0');
  final whole = digits
      .substring(0, digits.length - 2)
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ru ? ' ' : ',');
  final fraction = digits.substring(digits.length - 2);
  final sign = amount.isNegative ? '−' : '';
  return ru ? '$sign$whole,$fraction €' : '$sign€$whole.$fraction';
}

class Wallet {
  final String? openingDay;
  final int id;
  final String name;
  final BigInt balance;
  Wallet(Json row)
    : openingDay = row['opening_day'],
      id = row['id'],
      name = row['name'],
      balance = cents(row['balance_cents']);
}

class Posting {
  final int? id;
  final int revision;
  final int account;
  final int? target;
  final String kind, day, category, note;
  final BigInt amount;
  Posting(Json row)
    : id = row['id'],
      revision = row['revision'] ?? 1,
      account = row['account_id'],
      target = row['target_id'],
      kind = row['kind'],
      day = row['day'],
      category = row['category'],
      note = row['note'],
      amount = cents(row['amount_cents']);
}

class Ledger {
  final String? today;
  final Map<String, List<String>> options;
  final BigInt balance, income, expense;
  final String month;
  final List<Wallet> accounts;
  final List<Posting> entries;
  final Map<String, BigInt> categories;
  Ledger(Json data)
    : today = data['today'],
      options = {
        for (final e in ((data['category_options'] ?? {}) as Map).entries)
          e.key: List<String>.from(e.value),
      },
      balance = cents(data['balance_cents']),
      income = cents(data['income_cents']),
      expense = cents(data['expense_cents']),
      month = data['month'],
      accounts = (data['accounts'] as List)
          .cast<Json>()
          .map(Wallet.new)
          .toList(),
      entries = (data['entries'] as List)
          .cast<Json>()
          .map(Posting.new)
          .toList(),
      categories = (data['categories'] as Json).map(
        (k, v) => MapEntry(k, cents(v)),
      ) {
    if (data['currency'] != 'EUR') {
      throw const FormatException('Unsupported currency');
    }
  }
}

int apiPort = const int.fromEnvironment('DIMAL_PORT', defaultValue: 8000);
bool demoMode = false;
Future<Ledger> fetchLedger() async =>
    Ledger(await requestLedger('GET', '/api/state'));
Future<Json> requestLedger(String method, String path, [Json? body]) async {
  final client = HttpClient();
  client.findProxy = (_) => 'DIRECT';
  client.connectionTimeout = const Duration(seconds: 4);
  try {
    Future<Json> read() async {
      final req = await client.openUrl(
        method,
        Uri.parse('http://127.0.0.1:$apiPort$path'),
      );
      req.followRedirects = false;
      req.headers.set('X-Dimal-Mode', demoMode ? 'demo' : 'normal');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final response = await req.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(response.statusCode.toString());
      }
      return jsonDecode(await response.transform(utf8.decoder).join()) as Json;
    }

    return await read().timeout(const Duration(seconds: 10));
  } finally {
    client.close(force: true);
  }
}
