from pathlib import Path
import tempfile
import os
import shutil

import pytest


def pytest_configure(config):
    # Use project-local temp directory to avoid system temp permission issues
    base_temp = Path(__file__).parent.parent / 'pytest_tmp'
    base_temp.mkdir(exist_ok=True)
    # Create a unique subdirectory manually to avoid TemporaryDirectory cleanup issues
    import uuid
    test_dir = base_temp / f'dimal-pytest-{uuid.uuid4().hex[:8]}'
    test_dir.mkdir(exist_ok=True)
    
    environment = pytest.MonkeyPatch()
    environment.setenv('DIMAL_DB', str(test_dir / 'default.sqlite3'))
    config.add_cleanup(environment.undo)
    
    # Manual cleanup function
    def cleanup():
        try:
            shutil.rmtree(test_dir, ignore_errors=True)
        except Exception:
            pass
    config.add_cleanup(cleanup)
