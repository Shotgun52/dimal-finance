"""Local-only personal finance MVP. Amounts are integer EUR cents."""
from contextlib import contextmanager
from datetime import date, datetime, timezone
import json
import os
from pathlib import Path
import sqlite3
from typing import Annotated, Literal
from zoneinfo import ZoneInfo

from fastapi import FastAPI, HTTPException, Path as PathParam, Query, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import AfterValidator, BaseModel, BeforeValidator, Field, model_validator
from starlette.middleware.trustedhost import TrustedHostMiddleware

ROOT = Path(__file__).resolve().parents[1]
LIMIT = 100_000_000_00
MAX_SAFE_INTEGER = 2 ** 53 - 1
CURRENCY = 'EUR'
VILNIUS = ZoneInfo('Europe/Vilnius')
CATEGORIES = {
    'income': ['English lessons', 'IT services', 'Salary', 'Gifts', 'Other income'],
    'expense': ['Food', 'Transport', 'Housing', 'Education', 'Entertainment', 'Subscriptions', 'Health', 'Shopping', 'Other expense'],
}
CATEGORY_LABELS = {
    'English lessons': 'Уроки английского', 'IT services': 'IT-услуги',
    'Salary': 'Зарплата', 'Gifts': 'Подарки', 'Other income': 'Другой доход',
    'Food': 'Еда', 'Transport': 'Транспорт', 'Housing': 'Жильё',
    'Education': 'Образование', 'Entertainment': 'Развлечения',
    'Subscriptions': 'Подписки', 'Health': 'Здоровье', 'Shopping': 'Покупки',
    'Other expense': 'Другие расходы', 'Transfer': 'Перевод',
}
ENTRY_FIELDS = ('kind', 'amount_cents', 'account_id', 'target_id', 'category', 'day', 'note')
LedgerID = Annotated[int, Field(gt=0, le=MAX_SAFE_INTEGER, strict=True)]
RecordPath = Annotated[int, PathParam(gt=0, le=MAX_SAFE_INTEGER)]


def local_today():
    return datetime.now(VILNIUS).date()


def load_local_env(path=ROOT / '.env'):
    """Load optional local KEY=VALUE settings without overriding the environment.

    The file is git-ignored. Only plain assignments are supported, which keeps
    the local prototype free of a third-party dotenv dependency. Returns the
    names of the applied variables, never their values.
    """
    if not path.is_file():
        return []
    loaded = []
    for line in path.read_text(encoding='utf-8').splitlines():
        line = line.strip()
        if not line or line.startswith('#') or '=' not in line:
            continue
        key, _, value = line.partition('=')
        key = key.strip()
        if not key or not key.replace('_', '').isalnum() or key in os.environ:
            continue
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in ('"', "'"):
            value = value[1:-1]
        else:
            value = value.split(' #', 1)[0].strip()
        os.environ[key] = value
        loaded.append(key)
    return loaded


def iso_day(value):
    if type(value) is date:
        return value
    if isinstance(value, str):
        try:
            parsed = date.fromisoformat(value)
        except ValueError:
            pass
        else:
            if parsed.isoformat() == value:
                return parsed
    raise ValueError('Expected YYYY-MM-DD')


LocalDay = Annotated[date, BeforeValidator(iso_day)]


def utf8_text(value):
    try:
        value.encode('utf-8')
    except UnicodeEncodeError:
        raise ValueError('Invalid text encoding') from None
    return value


UserText = Annotated[str, AfterValidator(utf8_text)]


class EuroInput(BaseModel):
    currency: Literal['EUR'] = CURRENCY


class Account(EuroInput):
    name: UserText = Field(min_length=1, max_length=60)
    opening_cents: int = Field(default=0, ge=-LIMIT, le=LIMIT, strict=True)
    opening_day: LocalDay | None = None

    @model_validator(mode='after')
    def valid(self):
        if self.opening_day and self.opening_day > local_today():
            raise ValueError('Future opening dates are not supported')
        return self


class Entry(EuroInput):
    kind: Literal['income', 'expense', 'transfer']
    amount_cents: int = Field(gt=0, le=LIMIT, strict=True)
    account_id: LedgerID
    target_id: LedgerID | None = None
    category: str = Field(default='', max_length=60)
    day: LocalDay
    note: UserText = Field(default='', max_length=300)

    @model_validator(mode='after')
    def valid(self):
        if self.kind == 'transfer':
            if self.target_id is None or self.target_id == self.account_id:
                raise ValueError('Choose two different accounts')
            self.category = 'Transfer'
        elif self.target_id is not None or self.category not in CATEGORIES[self.kind]:
            raise ValueError('Invalid category or destination')
        if self.day > local_today():
            raise ValueError('Future transactions are not supported')
        return self


class EntryCorrection(Entry):
    revision: LedgerID


class EntryPage(BaseModel):
    month: str | None = None
    limit: int = Field(default=25, ge=1, le=100)
    offset: int = Field(default=0, ge=0, le=MAX_SAFE_INTEGER)
    status: Literal['active', 'voided'] = 'active'


class EntrySearch(EntryPage):
    q: UserText = Field(default='', max_length=120)


class Goal(EuroInput):
    name: UserText = Field(min_length=1, max_length=80)
    target_cents: int = Field(gt=0, le=LIMIT, strict=True)
    saved_cents: int = Field(default=0, ge=0, le=LIMIT, strict=True)


def month_bounds(month):
    if month is None:
        month = local_today().isoformat()[:7]
    try:
        start = date.fromisoformat(month + '-01')
    except ValueError:
        raise HTTPException(422, 'Expected YYYY-MM') from None
    if start.isoformat()[:7] != month:
        raise HTTPException(422, 'Expected YYYY-MM')
    return month, (start.isoformat(), month + '-31')


def rows(connection, sql, args=()):
    return [dict(row) for row in connection.execute(sql, args)]


def clean_name(name):
    name = name.strip()
    if not name:
        raise HTTPException(422, 'Name cannot be empty')
    return name


def api_cents(amount):
    # JSON clients that use IEEE-754 numbers need exact decimal text beyond this range.
    return amount if -MAX_SAFE_INTEGER <= amount <= MAX_SAFE_INTEGER else str(amount)


def migrate(connection):
    connection.execute('BEGIN IMMEDIATE')
    version = connection.execute('PRAGMA user_version').fetchone()[0]
    if version > 1:
        raise RuntimeError('This SQLite schema requires a newer version of Dimal Finance')
    if version == 1:
        return

    connection.execute('''
        CREATE TABLE IF NOT EXISTS accounts(
            id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE, opening_cents INTEGER NOT NULL
        )
    ''')
    connection.execute('''
        CREATE TABLE IF NOT EXISTS entries(
            id INTEGER PRIMARY KEY, kind TEXT NOT NULL CHECK(kind IN ('income','expense','transfer')),
            amount_cents INTEGER NOT NULL CHECK(amount_cents>0),
            account_id INTEGER NOT NULL REFERENCES accounts(id), target_id INTEGER REFERENCES accounts(id),
            category TEXT NOT NULL, day TEXT NOT NULL, note TEXT NOT NULL,
            CHECK((kind='transfer' AND target_id IS NOT NULL AND target_id<>account_id)
                OR (kind<>'transfer' AND target_id IS NULL))
        )
    ''')
    connection.execute('''
        CREATE TABLE IF NOT EXISTS goals(
            id INTEGER PRIMARY KEY, name TEXT NOT NULL,
            target_cents INTEGER NOT NULL CHECK(target_cents>0), saved_cents INTEGER NOT NULL CHECK(saved_cents>=0)
        )
    ''')
    connection.execute('ALTER TABLE accounts ADD COLUMN opening_day TEXT')
    connection.execute('ALTER TABLE entries ADD COLUMN revision INTEGER NOT NULL DEFAULT 1 CHECK(revision>=1)')
    connection.execute('''
        CREATE TABLE entry_history(
            id INTEGER PRIMARY KEY, entry_id INTEGER NOT NULL, revision INTEGER NOT NULL CHECK(revision>=2),
            action TEXT NOT NULL CHECK(action IN ('correct','void')), recorded_at TEXT NOT NULL,
            before_json TEXT NOT NULL, after_json TEXT, UNIQUE(entry_id,revision),
            CHECK((action='correct' AND after_json IS NOT NULL) OR (action='void' AND after_json IS NULL))
        )
    ''')
    connection.execute('CREATE INDEX IF NOT EXISTS entries_day ON entries(day)')
    connection.execute('CREATE INDEX entries_account ON entries(account_id)')
    connection.execute('CREATE INDEX entries_target ON entries(target_id)')
    connection.execute('''
        CREATE INDEX entry_history_voided_day
        ON entry_history(json_extract(before_json, '$.day'), entry_id) WHERE action='void'
    ''')
    connection.execute('PRAGMA user_version = 1')


def entry_values(connection, entry):
    account_ids = (entry.account_id,) if entry.target_id is None else (entry.account_id, entry.target_id)
    placeholders = ', '.join('?' for _ in account_ids)
    accounts = rows(connection, f'SELECT opening_day FROM accounts WHERE id IN ({placeholders})', account_ids)
    if len(accounts) != len(account_ids):
        raise HTTPException(422, 'Invalid account or transfer')
    day = entry.day.isoformat()
    if any(account['opening_day'] and day < account['opening_day'] for account in accounts):
        raise HTTPException(422, 'Entry date cannot precede account opening')
    return entry.kind, entry.amount_cents, entry.account_id, entry.target_id, entry.category, day, entry.note.strip()


def current_entry(connection, entry_id, revision):
    entry = connection.execute('SELECT * FROM entries WHERE id=?', (entry_id,)).fetchone()
    if entry is None:
        raise HTTPException(404, 'Entry not found')
    if revision is not None and revision != entry['revision']:
        raise HTTPException(409, 'Entry was changed. Refresh and try again')
    return dict(entry)


def record_change(connection, before, after):
    action = 'correct' if after is not None else 'void'
    timestamp = datetime.now(timezone.utc).isoformat(timespec='microseconds').replace('+00:00', 'Z')
    result = connection.execute('''
        INSERT INTO entry_history(entry_id, revision, action, recorded_at, before_json, after_json)
        SELECT ?, ?, ?, ?, ?, ? WHERE NOT EXISTS(SELECT 1 FROM entry_history WHERE id >= ?)
    ''', (
        before['id'], before['revision'] + 1, action, timestamp,
        json.dumps(before, ensure_ascii=False), json.dumps(after, ensure_ascii=False) if after is not None else None,
        MAX_SAFE_INTEGER,
    ))
    if not result.rowcount:
        raise HTTPException(409, 'Entry history ID limit reached')


VOIDED_ENTRIES = '''(
    SELECT entry_id AS id, recorded_at AS voided_at, %s
    FROM entry_history WHERE action='void'
)''' % ', '.join(f"json_extract(before_json, '$.{field}') AS {field}" for field in (*ENTRY_FIELDS, 'revision'))

def create_app(db_path=None, *, demo=False):
    load_local_env()
    path = Path(db_path or os.environ.get('DIMAL_DB', ROOT / 'data' / 'finance.sqlite3'))
    path.parent.mkdir(parents=True, exist_ok=True)

    @contextmanager
    def db():
        con = sqlite3.connect(path, timeout=10)
        con.row_factory = sqlite3.Row
        con.execute('PRAGMA foreign_keys=ON')
        con.create_function('dimal_casefold', 1, lambda value: (value or '').casefold())
        con.create_function('dimal_category_label', 1, lambda category: CATEGORY_LABELS.get(category, ''))
        try:
            with con:
                yield con
        finally:
            con.close()

    with db() as c:
        migrate(c)
    app=FastAPI(title='Dimal Finance',version='0.4.0',docs_url='/api/docs',redoc_url=None,openapi_url='/api/openapi.json')
    app.add_middleware(TrustedHostMiddleware,allowed_hosts=['localhost','127.0.0.1','[::1]','testserver'])

    @app.exception_handler(RequestValidationError)
    async def validation_error(_request, exception):
        details = [{key: error[key] for key in ('loc', 'msg', 'type')} for error in exception.errors()]
        return JSONResponse({'detail': details}, status_code=422)

    @app.exception_handler(sqlite3.OperationalError)
    async def sqlite_contention(_request, exception):
        code = getattr(exception, 'sqlite_errorcode', 0)
        if (code & 0xFF) not in (sqlite3.SQLITE_BUSY, sqlite3.SQLITE_LOCKED):
            raise exception
        return JSONResponse({'detail': 'Ledger is busy. Try again shortly'}, status_code=503, headers={'Retry-After': '1'})

    @app.middleware('http')
    async def local_guard(request:Request,call_next):
        mode = request.headers.get('x-dimal-mode')
        if mode and mode != ('demo' if demo else 'normal'):
            return JSONResponse({'detail':'Database mode mismatch'},status_code=409)
        if request.method not in ('GET','HEAD','OPTIONS'):
            origin=request.headers.get('origin')
            if origin and origin != str(request.base_url).rstrip('/'):
                return JSONResponse({'detail':'Cross-origin writes blocked'},status_code=403)
        response=await call_next(request)
        response.headers['Cache-Control']='no-store'
        response.headers['X-Content-Type-Options']='nosniff'
        response.headers['Referrer-Policy']='no-referrer'
        response.headers['Content-Security-Policy']="default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'self'; form-action 'self'"
        return response
    @app.get('/api/report')
    def financial_report(period: Literal['week', 'month', 'year'], day: str | None = None):
        from backend.reports import report
        try:
            anchor = local_today() if day is None else iso_day(day)
            if not 2 <= anchor.year <= 9998:
                raise ValueError
        except ValueError:
            raise HTTPException(422, 'Invalid report date') from None
        with db() as c:
            c.execute('BEGIN')
            return report(c, anchor, period, api_cents)

    @app.get('/api/state')
    def state(month: str | None = None, include_entries: bool = True):
        today = local_today().isoformat()
        month, bounds = month_bounds(today[:7] if month is None else month)
        with db() as c:
            c.execute('BEGIN')
            accounts = rows(c, '''
                SELECT a.*,
                    COALESCE((SELECT SUM(CASE WHEN e.kind='income' THEN e.amount_cents ELSE -e.amount_cents END)
                              FROM entries e WHERE e.account_id=a.id), 0) AS posted_cents,
                    COALESCE((SELECT SUM(e.amount_cents) FROM entries e WHERE e.target_id=a.id), 0) AS inbound_cents
                FROM accounts a ORDER BY a.id
            ''')
            entries = rows(c, 'SELECT * FROM entries WHERE day BETWEEN ? AND ? ORDER BY day DESC,id DESC', bounds) if include_entries else []
            goals = rows(c, 'SELECT * FROM goals ORDER BY id')
            monthly_activity = rows(c, '''
                SELECT kind, category, SUM(amount_cents) AS amount_cents
                FROM entries WHERE day BETWEEN ? AND ? AND kind IN ('income', 'expense')
                GROUP BY kind, category
            ''', bounds)
        balance = 0
        for account in accounts:
            account_balance = account['opening_cents'] + account.pop('posted_cents') + account.pop('inbound_cents')
            balance += account_balance
            account['balance_cents'] = api_cents(account_balance)
        income = sum(row['amount_cents'] for row in monthly_activity if row['kind'] == 'income')
        categories = {row['category']: row['amount_cents'] for row in monthly_activity if row['kind'] == 'expense'}
        return {
            'currency': CURRENCY, 'today': today, 'month': month,
            'accounts': accounts, 'entries': entries, 'goals': goals,
            'balance_cents': api_cents(balance), 'income_cents': api_cents(income),
            'expense_cents': api_cents(sum(categories.values())), 'reserve_suggestion_cents': api_cents((income + 2) // 5),
            'categories': {category: api_cents(amount) for category, amount in categories.items()},
            'category_options': CATEGORIES,
        }

    @app.put('/api/accounts/{id}/name')
    def rename_account(id: RecordPath, account: Account):
        try:
            with db() as c:
                if not c.execute('UPDATE accounts SET name=? WHERE id=?', (clean_name(account.name), id)).rowcount:
                    raise HTTPException(404, 'Account not found')
        except sqlite3.IntegrityError:
            raise HTTPException(409, 'Account name already exists') from None
        return {'ok': True}

    @app.post('/api/accounts', status_code=201)
    def add_account(account: Account):
        day = account.opening_day.isoformat() if account.opening_day else None
        try:
            with db() as c:
                result = c.execute('''
                    INSERT INTO accounts(name,opening_cents,opening_day)
                    SELECT ?,?,? WHERE NOT EXISTS(SELECT 1 FROM accounts WHERE id >= ?)
                ''', (clean_name(account.name), account.opening_cents, day, MAX_SAFE_INTEGER))
                if not result.rowcount:
                    raise HTTPException(409, 'Account ID limit reached')
        except sqlite3.IntegrityError:
            raise HTTPException(409, 'Account name already exists') from None
        return {'id': result.lastrowid}

    def entries_page(page: EntryPage, search=''):
        _, bounds = month_bounds(page.month)
        source = 'entries' if page.status == 'active' else VOIDED_ENTRIES
        query = f'FROM {source} AS e'
        filters = 'WHERE e.day BETWEEN ? AND ?'
        params = bounds
        search = search.strip().casefold()
        if search:
            query += ' LEFT JOIN accounts AS a ON a.id=e.account_id LEFT JOIN accounts AS t ON t.id=e.target_id'
            filters += ''' AND (
                instr(dimal_casefold(a.name), ?) > 0 OR instr(dimal_casefold(t.name), ?) > 0
                OR instr(dimal_casefold(e.note), ?) > 0 OR instr(dimal_casefold(e.category), ?) > 0
                OR instr(dimal_casefold(dimal_category_label(e.category)), ?) > 0
            )'''
            params += (search,) * 5
        with db() as c:
            c.execute('BEGIN')
            total = c.execute(f'SELECT COUNT(*) {query} {filters}', params).fetchone()[0]
            entries = rows(c, f'SELECT e.* {query} {filters} ORDER BY e.day DESC, e.id DESC LIMIT ? OFFSET ?', (
                *params, page.limit, page.offset,
            ))
        return {'currency': CURRENCY, 'entries': entries, 'total': total, 'limit': page.limit, 'offset': page.offset}

    @app.get('/api/entries')
    def list_entries(page: Annotated[EntryPage, Query()]):
        return entries_page(page)

    @app.post('/api/entries/search')
    def search_entries(search: EntrySearch):
        return entries_page(search, search.q)

    @app.post('/api/entries', status_code=201)
    def add_entry(entry: Entry):
        with db() as c:
            c.execute('BEGIN IMMEDIATE')
            values = entry_values(c, entry)
            # A voided entry ID remains reserved for its audit history.
            latest = c.execute('''
                SELECT MAX(COALESCE((SELECT MAX(id) FROM entries), 0),
                           COALESCE((SELECT MAX(entry_id) FROM entry_history), 0))
            ''').fetchone()[0]
            if latest >= MAX_SAFE_INTEGER:
                raise HTTPException(409, 'Entry ID limit reached')
            entry_id = latest + 1
            c.execute('INSERT INTO entries(id,kind,amount_cents,account_id,target_id,category,day,note) VALUES(?,?,?,?,?,?,?,?)', (
                entry_id, *values,
            ))
        return {'id': entry_id}

    @app.put('/api/entries/{id}')
    def correct_entry(id: RecordPath, entry: EntryCorrection):
        with db() as c:
            c.execute('BEGIN IMMEDIATE')
            before = current_entry(c, id, entry.revision)
            values = entry_values(c, entry)
            if values == tuple(before[field] for field in ENTRY_FIELDS):
                return {'ok': True, 'revision': before['revision']}
            revision = before['revision'] + 1
            if revision >= MAX_SAFE_INTEGER:
                raise HTTPException(409, 'Entry revision limit reached')
            c.execute('''
                UPDATE entries SET kind=?,amount_cents=?,account_id=?,target_id=?,category=?,day=?,note=?,revision=? WHERE id=?
            ''', (*values, revision, id))
            after = {'id': id, **dict(zip(ENTRY_FIELDS, values)), 'revision': revision}
            record_change(c, before, after)
        return {'ok': True, 'revision': revision}

    @app.delete('/api/entries/{id}')
    def delete_entry(id: RecordPath, revision: Annotated[int | None, Query(ge=1, le=MAX_SAFE_INTEGER)] = None):
        with db() as c:
            c.execute('BEGIN IMMEDIATE')
            before = current_entry(c, id, revision)
            if before['revision'] >= MAX_SAFE_INTEGER:
                raise HTTPException(409, 'Entry revision limit reached')
            c.execute('DELETE FROM entries WHERE id=?', (id,))
            record_change(c, before, None)
        return {'ok': True}

    @app.get('/api/entries/{id}/history')
    def entry_history(id: RecordPath):
        with db() as c:
            c.execute('BEGIN')
            history = rows(c, '''
                SELECT entry_id, revision, action, recorded_at, before_json, after_json
                FROM entry_history WHERE entry_id=? ORDER BY revision
            ''', (id,))
            if not history:
                current_entry(c, id, None)
        for event in history:
            event['before'] = json.loads(event.pop('before_json'))
            after = event.pop('after_json')
            event['after'] = json.loads(after) if after is not None else None
        return {'currency': CURRENCY, 'history': history}

    @app.post('/api/goals', status_code=201)
    def add_goal(goal: Goal):
        with db() as c:
            result = c.execute('''
                INSERT INTO goals(name,target_cents,saved_cents)
                SELECT ?,?,? WHERE NOT EXISTS(SELECT 1 FROM goals WHERE id >= ?)
            ''', (clean_name(goal.name), goal.target_cents, goal.saved_cents, MAX_SAFE_INTEGER))
            if not result.rowcount:
                raise HTTPException(409, 'Goal ID limit reached')
        return {'id': result.lastrowid}

    @app.put('/api/goals/{id}')
    def update_goal(id: RecordPath, goal: Goal):
        with db() as c:
            result = c.execute('UPDATE goals SET name=?,target_cents=?,saved_cents=? WHERE id=?', (
                clean_name(goal.name), goal.target_cents, goal.saved_cents, id,
            ))
            if not result.rowcount:
                raise HTTPException(404, 'Goal not found')
        return {'ok': True}

    from backend.backup import register_backup_routes
    register_backup_routes(app, db, local_today, CATEGORIES, LIMIT)
    app.mount('/', StaticFiles(directory=ROOT / 'web', html=True), name='web')
    return app

def get_app():
    """Lazily create the default app instance."""
    return create_app()


if __name__ == '__main__':
    import uvicorn
    uvicorn.run('backend.main:get_app', factory=True, host='127.0.0.1', port=8000, log_level='info')

