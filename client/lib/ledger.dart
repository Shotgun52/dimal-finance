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
  final int id;
  final String name;
  final BigInt balance;
  Wallet(Json row)
    : id = row['id'],
      name = row['name'],
      balance = cents(row['balance_cents']);
}

class Posting {
  final int account;
  final int? target;
  final String kind, day, category, note;
  final BigInt amount;
  Posting(Json row)
    : account = row['account_id'],
      target = row['target_id'],
      kind = row['kind'],
      day = row['day'],
      category = row['category'],
      note = row['note'],
      amount = cents(row['amount_cents']);
}

class Ledger {
  final BigInt balance, income, expense;
  final String month;
  final List<Wallet> accounts;
  final List<Posting> entries;
  final Map<String, BigInt> categories;
  Ledger(Json data)
    : balance = cents(data['balance_cents']),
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

Future<Ledger> fetchLedger() async {
  const port = int.fromEnvironment('DIMAL_PORT', defaultValue: 8000);
  final client = HttpClient();
  client.findProxy = (_) => 'DIRECT';
  client.connectionTimeout = const Duration(seconds: 4);
  try {
    Future<Ledger> read() async {
      final req = await client.getUrl(
        Uri.http('127.0.0.1:$port', '/api/state'),
      );
      req.followRedirects = false;
      final response = await req.close();
      if (response.statusCode != 200) throw const HttpException('Unavailable');
      return Ledger(
        jsonDecode(await response.transform(utf8.decoder).join()) as Json,
      );
    }

    return await read().timeout(const Duration(seconds: 10));
  } finally {
    client.close(force: true);
  }
}
