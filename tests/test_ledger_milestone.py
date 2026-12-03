from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
import sqlite3

import pytest
from fastapi.testclient import TestClient

from backend.main import MAX_SAFE_INTEGER, api_cents, create_app


DAY = '2025-02-14'
MONTH = DAY[:7]


@pytest.fixture
def client(tmp_path):
    with TestClient(create_app(tmp_path / 'ledger.sqlite3')) as client:
        yield client


def account(client, name, opening_cents=0, opening_day=None):
    response = client.post('/api/accounts', json={
        'name': name,
        'opening_cents': opening_cents,
        'opening_day': opening_day,
    })
    assert response.status_code == 201
    return response.json()['id']


def transfer(source, destination, amount=150):
    return {
        'kind': 'transfer',
        'account_id': source,
        'target_id': destination,
        'amount_cents': amount,
        'day': DAY,
    }


def add_entry(client, details):
    response = client.post('/api/entries', json=details)
    assert response.status_code == 201
    return response.json()['id']


def balances(client):
    return [row['balance_cents'] for row in client.get('/api/state', params={'month': MONTH}).json()['accounts']]


def test_transfer_correction_and_void_keep_audit_and_ledger_in_sync(client):
    source = account(client, 'Source', opening_cents=500)
    target = account(client, 'Target')
    corrected_target = account(client, 'Corrected target')
    entry_id = add_entry(client, transfer(source, target))
    assert balances(client) == [350, 150, 0]

    path = f'/api/entries/{entry_id}'
    corrected = {**transfer(source, corrected_target, 170), 'revision': 1}
    assert client.put(path, json={**corrected, 'target_id': 9999}).status_code == 422
    assert balances(client) == [350, 150, 0]
    assert client.get(path + '/history').json()['history'] == []

    response = client.put(path, json=corrected)
    assert response.status_code == 200
    assert response.json()['revision'] == 2
    assert balances(client) == [330, 0, 170]
    assert client.put(path, json=corrected).status_code == 409
    assert client.delete(path, params={'revision': 1}).status_code == 409
    assert client.put(path, json={**corrected, 'revision': 2}).json()['revision'] == 2

    assert client.delete(path, params={'revision': 2}).status_code == 200
    assert client.delete(path, params={'revision': 2}).status_code == 404
    assert balances(client) == [500, 0, 0]
    overview = client.get('/api/state', params={'month': MONTH}).json()
    assert overview['income_cents'] == overview['expense_cents'] == 0
    assert overview['entries'] == []

    correction, void = client.get(path + '/history').json()['history']
    assert [(row['action'], row['revision']) for row in (correction, void)] == [('correct', 2), ('void', 3)]
    assert correction['before']['target_id'] == target
    assert correction['after']['target_id'] == corrected_target
    assert correction['after']['amount_cents'] == 170
    assert void['before'] == correction['after']
    assert void['after'] is None
    assert void['recorded_at'].endswith('Z')
    assert client.post('/api/entries/search', json={'month': MONTH, 'status': 'voided', 'q': 'corrected'}).json()['entries'][0]['id'] == entry_id
    assert add_entry(client, transfer(source, target)) > entry_id


def test_opening_day_applies_to_both_legs_and_keeps_legacy_import_usable(client):
    source = account(client, 'Existing')
    target = account(client, 'New', opening_cents=300, opening_day=DAY)
    assert client.post('/api/accounts', json={'name': 'Future', 'opening_day': '2999-01-01'}).status_code == 422
    assert client.post('/api/accounts', json={'name': 'Malformed', 'opening_day': 0}).status_code == 422

    before_opening = {**transfer(source, target), 'day': '2025-02-13'}
    assert client.post('/api/entries', json=before_opening).status_code == 422
    assert client.post('/api/entries', json={**before_opening, 'account_id': target, 'target_id': source}).status_code == 422
    assert client.post('/api/entries', json={**transfer(source, target), 'account_id': True}).status_code == 422
    assert client.post('/api/entries', json={**transfer(source, target), 'target_id': 2 ** 80}).status_code == 422
    assert client.get(f'/api/entries/{2 ** 80}/history').status_code == 422

    add_entry(client, transfer(source, target))
    add_entry(client, {'kind': 'income', 'account_id': source, 'amount_cents': 100, 'category': 'Salary', 'day': '2020-01-01'})
    overview = client.get('/api/state', params={'month': MONTH}).json()
    assert [row['opening_day'] for row in overview['accounts']] == [None, DAY]
    assert overview['income_cents'] == 0
    assert overview['balance_cents'] == 400


def test_entry_search_filters_only_list_and_paginates_with_stable_order(client):
    source = account(client, 'НАЛИЧНЫЕ')
    target = account(client, 'Резерв')
    grocery = {'kind': 'expense', 'account_id': source, 'amount_cents': 300, 'category': 'Food', 'day': DAY}
    first = add_entry(client, {**grocery, 'note': 'Магазин 100%'})
    second = add_entry(client, {**grocery, 'note': 'Другое'})
    third = add_entry(client, transfer(source, target))
    add_entry(client, {**grocery, 'day': '2025-03-01'})

    def page(**params):
        if 'q' in params:
            response = client.post('/api/entries/search', json={'month': MONTH, **params})
        else:
            response = client.get('/api/entries', params={'month': MONTH, **params})
        assert response.status_code == 200
        return response.json()

    result = page(limit=2)
    assert result['total'] == 3
    assert [row['id'] for row in result['entries']] == [third, second]
    assert [row['id'] for row in page(limit=2, offset=2)['entries']] == [first]
    assert [row['id'] for row in page(q='ЕДА')['entries']] == [second, first]
    assert [row['id'] for row in page(q='%')['entries']] == [first]
    assert [row['id'] for row in page(q='резерв')['entries']] == [third]
    assert page(q='наличные')['total'] == 3
    assert page(offset=9)['entries'] == []
    assert client.get('/api/entries', params={'limit': 0}).status_code == 422
    assert client.get('/api/entries', params={'offset': -1}).status_code == 422
    assert client.get('/api/entries', params={'month': '2025-13'}).status_code == 422
    overview = client.get('/api/state', params={'month': MONTH, 'include_entries': 'false'}).json()
    assert overview['entries'] == []
    assert overview['expense_cents'] == 600
    assert overview['categories'] == {'Food': 600}


def test_migration_preserves_existing_rows_and_can_reopen(tmp_path):
    path = tmp_path / 'legacy.sqlite3'
    connection = sqlite3.connect(path)
    try:
        connection.executescript('''
            CREATE TABLE accounts(id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE, opening_cents INTEGER NOT NULL);
            CREATE TABLE entries(id INTEGER PRIMARY KEY, kind TEXT NOT NULL, amount_cents INTEGER NOT NULL,
                account_id INTEGER NOT NULL REFERENCES accounts(id), target_id INTEGER REFERENCES accounts(id),
                category TEXT NOT NULL, day TEXT NOT NULL, note TEXT NOT NULL);
            INSERT INTO accounts VALUES (4, 'Legacy', 1000);
            INSERT INTO entries VALUES (6, 'expense', 200, 4, NULL, 'Food', '2025-02-14', 'synthetic');
        ''')
    finally:
        connection.close()

    for _ in range(2):
        with TestClient(create_app(path)) as client:
            state = client.get('/api/state', params={'month': MONTH}).json()
            assert state['accounts'][0]['opening_day'] is None
            assert state['balance_cents'] == 800
            assert state['entries'][0]['revision'] == 1
            assert client.get('/api/entries/6/history').json()['history'] == []


def test_concurrent_transfers_and_competing_corrections(client):
    source = account(client, 'Source', opening_cents=3000)
    target = account(client, 'Target')
    details = transfer(source, target, amount=100)
    with ThreadPoolExecutor(max_workers=8) as executor:
        ids = list(executor.map(lambda _: add_entry(client, details), range(12)))
    assert len(set(ids)) == 12
    assert balances(client) == [1800, 1200]

    barrier = Barrier(2, timeout=10)
    path = f'/api/entries/{ids[0]}'

    def correct(amount):
        barrier.wait()
        return amount, client.put(path, json={**details, 'amount_cents': amount, 'revision': 1}).status_code

    with ThreadPoolExecutor(max_workers=2) as executor:
        results = list(executor.map(correct, [180, 240]))
    assert sorted(status for _, status in results) == [200, 409]
    winner = next(amount for amount, status in results if status == 200)
    assert balances(client) == [1900 - winner, 1100 + winner]
    assert len(client.get(path + '/history').json()['history']) == 1


def test_failed_audit_write_rolls_back_correction_and_void(tmp_path):
    database = tmp_path / 'ledger.sqlite3'
    app = create_app(database)
    connection = sqlite3.connect(database)
    try:
        connection.execute('''
            CREATE TRIGGER reject_audit BEFORE INSERT ON entry_history
            BEGIN SELECT RAISE(ABORT, 'synthetic write failure'); END
        ''')
        connection.commit()
    finally:
        connection.close()

    with TestClient(app, raise_server_exceptions=False) as client:
        source = account(client, 'Source', opening_cents=500)
        target = account(client, 'Target')
        entry_id = add_entry(client, transfer(source, target))
        path = f'/api/entries/{entry_id}'
        assert client.put(path, json={**transfer(source, target, 300), 'revision': 1}).status_code == 500
        assert client.delete(path, params={'revision': 1}).status_code == 500
        assert balances(client) == [350, 150]
        assert client.get(path + '/history').json()['history'] == []


def test_validation_keeps_details_without_echoing_input_or_currency_conversion(client):
    source = account(client, 'Source')
    target = account(client, 'Target')
    details = {**transfer(source, target), 'note': 'synthetic input should stay private'}
    response = client.post('/api/entries', json={**details, 'target_id': source})
    assert response.status_code == 422
    assert 'synthetic input should stay private' not in response.text
    assert set(response.json()['detail'][0]) == {'loc', 'msg', 'type'}

    assert client.post('/api/entries', json={**details, 'currency': 'USD'}).status_code == 422
    assert client.post('/api/entries', json={**details, 'currency': 'EUR'}).status_code == 201
    assert client.post('/api/accounts', content=r'{"name":"\ud800"}', headers={'Content-Type': 'application/json'}).status_code == 422


def test_lock_contention_returns_retryable_response(tmp_path, monkeypatch):
    database = tmp_path / 'ledger.sqlite3'
    app = create_app(database)
    connect = sqlite3.connect

    def short_timeout(*args, **kwargs):
        return connect(*args, **{**kwargs, 'timeout': 0.01})

    monkeypatch.setattr(sqlite3, 'connect', short_timeout)
    other_writer = connect(database)
    try:
        other_writer.execute('BEGIN IMMEDIATE')
        with TestClient(app) as client:
            response = client.post('/api/accounts', json={'name': 'Synthetic'})
            assert response.status_code == 503
            assert response.headers['Retry-After'] == '1'
    finally:
        other_writer.close()


def test_safe_money_encoding_and_id_limits(tmp_path):
    assert api_cents(MAX_SAFE_INTEGER) == MAX_SAFE_INTEGER
    assert api_cents(MAX_SAFE_INTEGER + 2) == str(MAX_SAFE_INTEGER + 2)
    assert api_cents(-MAX_SAFE_INTEGER - 2) == str(-MAX_SAFE_INTEGER - 2)

    database = tmp_path / 'ledger.sqlite3'
    app = create_app(database)
    connection = sqlite3.connect(database)
    try:
        connection.execute('INSERT INTO accounts(id,name,opening_cents) VALUES(?,?,?)', (MAX_SAFE_INTEGER, 'Synthetic', 0))
        connection.execute('INSERT INTO goals(id,name,target_cents,saved_cents) VALUES(?,?,?,?)', (MAX_SAFE_INTEGER, 'Goal', 100, 0))
        connection.commit()
    finally:
        connection.close()

    with TestClient(app) as client:
        assert client.post('/api/accounts', json={'name': 'New account'}).status_code == 409
        assert client.post('/api/goals', json={'name': 'New goal', 'target_cents': 100}).status_code == 409
