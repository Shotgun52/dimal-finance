const { readFile } = require('node:fs/promises');
const { test, expect } = require('./fixtures.cjs');

test('previews a backup, restores only on confirmation, and exports the recovered ledger', async ({ page, request }) => {
  const backup = {
    schema_version: 1,
    accounts: [{ id: 4, name: 'Резервный счёт', opening_cents: 9050 }],
    entries: [],
    goals: [{ id: 1, name: 'Резерв', target_cents: 25000, saved_cents: 2500 }],
  };
  await page.goto('/');
  await page.locator('#restore').click();
  const dialog = page.getByRole('dialog', { name: 'Восстановление из файла' });
  const restore = dialog.getByRole('button', { name: 'Восстановить', exact: true });
  const file = dialog.getByLabel('Резервная копия JSON');
  await expect(restore).toBeDisabled();
  await file.setInputFiles({
    name: 'invalid.json',
    mimeType: 'application/json',
    buffer: Buffer.from('{'),
  });
  await expect(dialog.getByRole('alert')).toHaveText('Файл не содержит корректный JSON.');
  await expect(restore).toBeDisabled();

  const upload = { name: 'dimal-backup.json', mimeType: 'application/json', buffer: Buffer.from(JSON.stringify(backup)) };
  await file.setInputFiles(upload);
  await expect(dialog.getByText('Записи истории')).toBeVisible();
  await expect(restore).toBeEnabled();
  const before = await request.get('/api/state');
  expect((await before.json()).accounts).toEqual([]);
  await restore.click();
  await expect(dialog).toBeHidden();
  await expect(page.locator('#backupStatus')).toHaveText('Резервная копия восстановлена.');
  await expect(page.locator('#balance')).toHaveText(/90,50\s*€/);

  await page.locator('#restore').click();
  await file.setInputFiles(upload);
  await expect(dialog.getByRole('alert')).toHaveText('Восстановление доступно только в пустой базе.');
  await expect(restore).toBeDisabled();
  await page.keyboard.press('Escape');

  const downloadReady = page.waitForEvent('download');
  await page.locator('#export').click();
  const download = await downloadReady;
  const exported = JSON.parse(await readFile(await download.path(), 'utf8'));
  expect(exported).toMatchObject({
    schema_version: 2,
    currency: 'EUR',
    accounts: [{ id: 4, name: 'Резервный счёт', opening_cents: 9050, opening_day: null }],
    goals: backup.goals,
    entry_history: [],
  });
});
