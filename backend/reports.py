"""Read-only cash flow reports. Ledger days already use the Vilnius calendar."""
from calendar import monthrange
from datetime import date, timedelta


def bounds(day, period):
    if period == 'week':
        start = day - timedelta(days=day.weekday())
        return start, start + timedelta(days=6)
    if period == 'month':
        return day.replace(day=1), day.replace(day=monthrange(day.year, day.month)[1])
    if period == 'year':
        return date(day.year, 1, 1), date(day.year, 12, 31)
    raise ValueError('Unknown report period')


def summary(connection, start, end, encode):
    totals = {'expense': {}, 'income': {}}
    count = 0
    # Stream individual amounts to avoid overflowing SQLite's signed SUM.
    for kind, category, amount in connection.execute("""
        SELECT kind, category, amount_cents FROM entries
        WHERE day BETWEEN ? AND ? AND kind IN ('income', 'expense')
    """, (start.isoformat(), end.isoformat())):
        bucket = totals[kind]
        bucket[category] = bucket.get(category, 0) + amount
        count += 1
    income = sum(totals['income'].values())
    expense = sum(totals['expense'].values())
    return {
        'start': start.isoformat(), 'end': end.isoformat(), 'count': count,
        'income_cents': encode(income), 'expense_cents': encode(expense),
        'net_cents': encode(income - expense),
        'reserve_suggestion_cents': encode((income + 2) // 5),
        'breakdown': {
            kind: [{'category': name, 'amount_cents': encode(value)}
                   for name, value in sorted(items.items(), key=lambda item: (-item[1], item[0]))]
            for kind, items in totals.items()
        },
    }


def report(connection, day, period, encode):
    start, end = bounds(day, period)
    previous = bounds(start - timedelta(days=1), period)
    return {
        'currency': 'EUR', 'period': period,
        'current': summary(connection, start, end, encode),
        'previous': summary(connection, *previous, encode),
    }
