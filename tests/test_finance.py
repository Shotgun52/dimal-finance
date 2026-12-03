import pytest
from fastapi.testclient import TestClient
from backend.main import create_app, local_today

@pytest.fixture
def client(tmp_path):
    with TestClient(create_app(tmp_path/'test.sqlite3')) as c: yield c

def account(c,name='Cash',opening=10000):
    r=c.post('/api/accounts',json={'name':name,'opening_cents':opening});assert r.status_code==201;return r.json()['id']

def entry(c,a,kind='income',amount=1500,target=None,category='English lessons',day=None):
    return c.post('/api/entries',json={'kind':kind,'amount_cents':amount,'account_id':a,'target_id':target,'category':category,'day':day or local_today().isoformat()})

def test_ledger(client):
    a=account(client);b=account(client,'Savings',0)
    assert entry(client,a).status_code==201
    assert entry(client,a,'expense',300,category='Food').status_code==201
    t=entry(client,a,'transfer',500,b,'').json()['id']
    s=client.get('/api/state').json();assert s['balance_cents']==11200;assert s['income_cents']==1500;assert s['expense_cents']==300;assert s['reserve_suggestion_cents']==300;assert [a['balance_cents'] for a in s['accounts']]==[10700,500];assert s['categories']=={'Food':300}
    assert client.delete('/api/entries/'+str(t)).status_code==200
    assert client.get('/api/state').json()['accounts'][0]['balance_cents']==11200

def test_validation(client):
    a=account(client)
    for r in [entry(client,a,amount=-1),entry(client,a,amount=1.5),entry(client,a,'transfer',100,a,''),entry(client,9999),entry(client,a,category='invalid'),entry(client,a,day='2999-01-01')]: assert r.status_code==422
    assert client.post('/api/accounts',json={'name':'Cash'}).status_code==409
    assert client.get('/api/state?month=invalid').status_code==422

def test_goals_no_balance_change(client):
    account(client)
    g={'name':'Emergency','target_cents':50000,'saved_cents':1000}
    id=client.post('/api/goals',json=g).json()['id'];g['saved_cents']=3000
    assert client.put('/api/goals/'+str(id),json=g).status_code==200
    s=client.get('/api/state').json();assert s['balance_cents']==10000;assert s['goals'][0]['saved_cents']==3000
    assert client.get('/api/export').json()['schema_version']==2

def test_period(client):
    a=account(client);entry(client,a,day='2000-01-01');s=client.get('/api/state?month=2000-01').json();assert s['income_cents']==1500;assert client.get('/api/state?month=2000-02').json()['income_cents']==0

def test_local_guards_and_ui(client):
    assert client.post('/api/accounts',json={'name':'bad'},headers={'Origin':'https://example.com'}).status_code==403
    assert client.get('/api/state',headers={'Host':'evil.test'}).status_code==400
    assert client.get('/').status_code==200;assert client.get('/app.js').status_code==200
