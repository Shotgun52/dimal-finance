const { spawn } = require('node:child_process');
const { existsSync, mkdirSync } = require('node:fs');
const { dirname, join, resolve } = require('node:path');
const { test: base, expect } = require('@playwright/test');

const root = resolve(__dirname, '../..');
const localPython = process.platform === 'win32'
  ? join(root, '.venv', 'Scripts', 'python.exe')
  : join(root, '.venv', 'bin', 'python');
const python = process.env.DIMAL_TEST_PYTHON || (existsSync(localPython) ? localPython : 'python');

const test = base.extend({
  baseURL: async ({}, use, testInfo) => {
    const database = testInfo.outputPath('test.sqlite3');
    mkdirSync(dirname(database), { recursive: true });
    const server = spawn(python, [
      '-m', 'uvicorn', 'backend.main:get_app', '--factory', '--host', '127.0.0.1', '--port', '0', '--no-access-log', '--no-use-colors',
    ], {
      cwd: root,
      env: { ...process.env, DIMAL_DB: database },
      stdio: ['ignore', 'ignore', 'pipe'],
      windowsHide: true,
    });
    const closed = new Promise(resolve => server.once('close', resolve));
    let output = '';
    let readyTimeout;
    try {
      const url = await new Promise((resolve, reject) => {
        readyTimeout = setTimeout(() => reject(new Error('Local app did not start.\n' + output)), 15000);
        server.stderr.setEncoding('utf8');
        server.stderr.on('data', chunk => {
          output += chunk;
          const running = output.match(/Uvicorn running on (http:\/\/127\.0\.0\.1:\d+)/);
          if (running) resolve(running[1]);
        });
        server.once('error', reject);
        closed.then(code => reject(new Error(`Local app exited with code ${code}.\n${output}`)));
      });
      clearTimeout(readyTimeout);
      await use(url);
    } finally {
      clearTimeout(readyTimeout);
      if (server.pid && server.exitCode === null && server.signalCode === null) {
        server.kill();
      }
      await closed;
    }
  },
});

module.exports = { test, expect };
