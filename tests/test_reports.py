from datetime import date
import pytest
from fastapi.testclient import TestClient
from backend.main import create_app, api_cents
from backend.reports import bounds, summary


@pytest.fixture
def client(tmp_path):
    with TestClient(create_app(tmp_path / 'reports.sqlite3')) as c:
        for name in ['Alpha', 'Beta']:
            assert c.post('/api/accounts', json={'name': name, 'opening_cents': 6000}).is_success
        yield c


def test_cross_year_week_and_adjustments(client):
    def post(day, amount, kind, category, target=None):
        response = client.post('/api/entries', json=dict(
            day=day, kind=kind, amount_cents=amount, account_id=1,
            category=category, target_id=target))
        assert response.is_success, response.text
    post('2024-12-29', 700, 'expense', 'Food')
    post('2024-12-30', 1003, 'income', 'Salary')
    post('2025-01-01', 102, 'expense', 'Food')
    post('2025-01-02', 20, 'transfer', '', 2)
    post('2025-01-05', 13, 'expense', 'Food')
    post('2025-01-06', 800, 'income', 'Salary')
    url = '/api/report?period=week&day=2025-01-01'
    r = client.get(url)
    assert r.headers['Cache-Control'] == 'no-store'
    data = r.json()
    assert data['previous']['expense_cents'] == 700
    current = data['current']
    assert current['count'] == 3 and current['net_cents'] == 888
    assert current['reserve_suggestion_cents'] == 201
    assert current['breakdown']['expense'] == [{'category':'Food','amount_cents':115}]
    assert client.delete('/api/entries/3?revision=1').is_success
    assert client.get(url).json()['current']['expense_cents'] == 13
    assert client.get('/api/report?period=year&day=2025-01-01').json()['current']['net_cents'] == 787
    assert client.get('/api/report?period=month&day=2025-01-01').json()['previous']['net_cents'] == 303


@pytest.mark.parametrize('query', ['period=day', 'period=week&day=2024-02-31',
    'period=year&day=0001-01-01', 'period=week&day=20241231', 'period=month&day='])
def test_bad_request(client, query):
    assert client.get('/api/report?' + query).status_code == 422


def test_empty_and_demo_guard(client):
    path = '/api/report?period=month&day=2024-02-01'
    assert client.get(path, headers={'X-Dimal-Mode':'demo'}).status_code == 409
    current = client.get(path).json()['current']
    assert current['end'] == '2024-02-29'
    assert current['count'] == current['net_cents'] == 0


def test_exact_large_totals():
    class Rows:
        def execute(self, *_):
            return [('expense', 'Food', 2**53), ('expense', 'Food', 1)]
    data = summary(Rows(), *bounds(date(2024, 1, 1), 'year'), api_cents)
    assert data['net_cents'] == '-9007199254740993'
