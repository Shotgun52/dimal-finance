import os

from backend.main import load_local_env


def test_local_env_is_optional(tmp_path):
    assert load_local_env(tmp_path / '.env') == []


def test_local_env_parses_assignments_without_overriding_environment(tmp_path, monkeypatch):
    for name in ('DIMAL_TEST_SETTING', 'DIMAL_TEST_QUOTED', 'DIMAL_TEST_EXISTING'):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv('DIMAL_TEST_EXISTING', 'from-environment')
    env_file = tmp_path / '.env'
    env_file.write_text(
        '# comment\n'
        '\n'
        'DIMAL_TEST_SETTING=data/test.sqlite3\n'
        'DIMAL_TEST_EXISTING=must-not-win\n'
        'DIMAL_TEST_QUOTED="value with spaces"\n'
        'not a setting\n',
        encoding='utf-8',
    )

    loaded = load_local_env(env_file)

    assert loaded == ['DIMAL_TEST_SETTING', 'DIMAL_TEST_QUOTED']
    assert os.environ['DIMAL_TEST_SETTING'] == 'data/test.sqlite3'
    assert os.environ['DIMAL_TEST_QUOTED'] == 'value with spaces'
    assert os.environ['DIMAL_TEST_EXISTING'] == 'from-environment'
