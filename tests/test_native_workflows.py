from fastapi.testclient import TestClient

from backend.demo import seed_demo
from backend.main import create_app


def test_demo_mode_isolation_and_rename(tmp_path):
    demo = create_app(tmp_path / 'demo.sqlite3', demo=True)
    normal = create_app(tmp_path / 'normal.sqlite3')
    seed_demo(demo)
    with TestClient(normal) as live, TestClient(demo) as sample:
        headers = {'X-Dimal-Mode': 'demo'}
        assert live.post('/api/accounts', json={'name':'Sample'}, headers=headers).status_code == 409
        assert live.get('/api/state').json()['accounts'] == []
        initial = sample.get('/api/state', headers=headers).json()
        assert len(initial['entries']) == 4 and len(initial['goals']) == 1
        assert sample.put('/api/accounts/1/name', json={'name':'Updated'}, headers=headers).status_code == 200
        assert sample.put('/api/accounts/1/name', json={'name':'Резерв'}, headers=headers).status_code == 409
        state = sample.get('/api/state').json()
        assert state['balance_cents'] == initial['balance_cents']
        assert state['accounts'][0]['name'] == 'Updated'
