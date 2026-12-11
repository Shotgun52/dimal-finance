"""Launch the native client with a disposable loopback-only sample ledger."""
import argparse
from datetime import timedelta
from pathlib import Path
import socket
import subprocess
from tempfile import TemporaryDirectory
from threading import Thread
import time

from fastapi.testclient import TestClient
import uvicorn

from backend.main import ROOT, create_app, local_today


def seed_demo(app):
    today = local_today()
    with TestClient(app) as client:
        for name, opening in [('Основной', 128000), ('Резерв', 42000)]:
            client.post('/api/accounts', json={'name': name, 'opening_cents': opening,
                        'opening_day': (today - timedelta(days=40)).isoformat()}).raise_for_status()
        for ago, kind, amount, category, note in [
            (2, 'income', 95700, 'Salary', 'Оплата проекта'),
            (1, 'expense', 4650, 'Food', 'Продукты на неделю'),
            (0, 'expense', 1250, 'Transport', 'Проездной'),
            (0, 'transfer', 15000, 'Transfer', 'Пополнение резерва'),
        ]:
            client.post('/api/entries', json={'account_id': 1, 'kind': kind, 'amount_cents': amount,
                        'category': category, 'target_id': 2 if kind == 'transfer' else None,
                        'day': (today - timedelta(days=min(today.day - 1, ago))).isoformat(),
                        'note': note}).raise_for_status()
        client.post('/api/goals', json={'name': 'Финансовая подушка', 'target_cents': 200000,
                    'saved_cents': 57000}).raise_for_status()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--empty', action='store_true')
    args = parser.parse_args()
    executable = ROOT / 'client/build/windows/x64/runner/Release/dimal_finance.exe'
    with TemporaryDirectory(prefix='dimal-demo-') as directory, socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        app = create_app(Path(directory) / 'demo.sqlite3', demo=True)
        if not args.empty:
            seed_demo(app)
        server = uvicorn.Server(uvicorn.Config(app, access_log=False))
        worker = Thread(target=server.run, kwargs={'sockets': [sock]})
        worker.start()
        try:
            while not server.started:
                if not worker.is_alive():
                    raise RuntimeError('Demo server failed to start')
                time.sleep(0.05)
            subprocess.run([str(executable), f'--demo-port={sock.getsockname()[1]}'], check=True)
        finally:
            server.should_exit = True
            worker.join()


if __name__ == '__main__':
    main()
