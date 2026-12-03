const { test, expect } = require('./fixtures.cjs');

const accountCard = (page, name) => page.locator('#accountList article').filter({
  has: page.getByRole('heading', { name, exact: true }),
});
const accountBalance = (page, name) => accountCard(page, name).locator('.money');
const entryRow = (page, note) => page.locator('#entryList li').filter({ hasText: note });

async function dashboard(page) {
  await page.goto('/');
  await expect(page.locator('#newEntry')).toBeEnabled();
  await expect(page.locator('#entryList')).toHaveAttribute('aria-busy', 'false');
}

async function newAccount(page, name, opening) {
  await page.locator('#newAccount').click();
  const dialog = page.getByRole('dialog', { name: 'Новый счёт' });
  await expect(dialog.locator('[name="opening_day"]')).toHaveValue(/^\d{4}-\d{2}-\d{2}$/);
  await dialog.getByLabel('Название').fill(name);
  await dialog.getByLabel('Начальный баланс, €').fill(opening);
  await dialog.getByRole('button', { name: 'Сохранить' }).click();
  await expect(dialog).toBeHidden();
  await expect(accountCard(page, name)).toBeVisible();
}

async function newEntry(page, { type, amount, account, destination, category, note }) {
  await page.locator('#newEntry').click();
  const dialog = page.getByRole('dialog', { name: 'Новая операция' });
  await dialog.getByRole('combobox', { name: 'Тип', exact: true }).selectOption(type);
  await dialog.getByLabel('Сумма, €').fill(amount);
  await dialog.getByRole('combobox', { name: 'Счёт', exact: true }).selectOption({ label: account });
  if (destination) {
    await dialog.getByRole('combobox', { name: 'Счёт назначения' }).selectOption({ label: destination });
  } else {
    await dialog.getByRole('combobox', { name: 'Категория' }).selectOption(category);
  }
  await dialog.getByLabel('Комментарий').fill(note);
  await dialog.getByRole('button', { name: 'Сохранить' }).click();
  await expect(dialog).toBeHidden();
  await expect(entryRow(page, note)).toBeVisible();
}

test('accounts, cash flow, transfers and goals reconcile through the UI', async ({ page }) => {
  await dashboard(page);
  await expect(page.locator('#entryResults')).toContainText('Операций за этот месяц пока нет.');
  await newAccount(page, 'Тестовый кошелёк', '100,00');
  await newAccount(page, 'Тестовый сейф', '20,00');
  await expect(page.locator('#balance')).toHaveText(/^120,00\s*€$/);
  await expect(page.locator('#income')).toHaveText(/^0,00\s*€$/);

  await newEntry(page, {
    type: 'income', amount: '35,05', account: 'Тестовый кошелёк',
    category: 'Salary', note: 'Тестовое поступление',
  });
  await newEntry(page, {
    type: 'expense', amount: '12,30', account: 'Тестовый кошелёк',
    category: 'Food', note: 'Тестовый расход',
  });
  await newEntry(page, {
    type: 'transfer', amount: '25,40', account: 'Тестовый кошелёк',
    destination: 'Тестовый сейф', note: 'Тестовый перевод',
  });

  await expect(page.locator('#balance')).toHaveText(/^142,75\s*€$/);
  await expect(page.locator('#income')).toHaveText(/^35,05\s*€$/);
  await expect(page.locator('#expense')).toHaveText(/^12,30\s*€$/);
  await expect(page.locator('#reserve')).toHaveText(/^7,01\s*€$/);
  await expect(accountBalance(page, 'Тестовый кошелёк')).toHaveText(/^97,35\s*€$/);
  await expect(accountBalance(page, 'Тестовый сейф')).toHaveText(/^45,40\s*€$/);

  await page.locator('#newGoal').click();
  const create = page.getByRole('dialog', { name: 'Новая цель' });
  await create.getByLabel('Название').fill('Тестовая подушка');
  await create.getByLabel('Цель, €', { exact: true }).fill('500');
  await create.getByLabel('Уже накоплено, €').fill('19,99');
  await create.getByRole('button', { name: 'Сохранить' }).click();
  await expect(create).toBeHidden();

  const goal = page.locator('#goalList article').filter({ hasText: 'Тестовая подушка' });
  await expect(goal.locator('.money')).toHaveText(/^19,99\s*€$/);
  await goal.getByRole('button', { name: 'Обновить' }).click();
  const edit = page.getByRole('dialog', { name: 'Обновить цель' });
  await edit.getByLabel('Уже накоплено, €').fill('52,20');
  await edit.getByRole('button', { name: 'Сохранить' }).click();
  await expect(edit).toBeHidden();
  await expect(goal.locator('.money')).toHaveText(/^52,20\s*€$/);
  await expect(page.locator('#balance')).toHaveText(/^142,75\s*€$/);
});

test('correcting and voiding a transfer changes both accounts and retains history', async ({ page }) => {
  await dashboard(page);
  await newAccount(page, 'Тестовый источник', '60');
  await newAccount(page, 'Тестовое назначение', '0');
  await newEntry(page, {
    type: 'transfer', amount: '10', account: 'Тестовый источник',
    destination: 'Тестовое назначение', note: 'Тестовая корректировка',
  });

  const row = entryRow(page, 'Тестовая корректировка');
  await row.getByRole('button', { name: 'Изменить' }).click();
  const edit = page.getByRole('dialog', { name: 'Исправление операции' });
  await expect(edit.getByLabel('Сумма, €')).toHaveValue('10,00');
  await edit.getByLabel('Сумма, €').fill('20,25');
  await edit.getByRole('button', { name: 'Сохранить' }).click();
  await expect(edit).toBeHidden();
  await expect(row).toContainText(/20,25\s*€/);
  await expect(accountBalance(page, 'Тестовый источник')).toHaveText(/^39,75\s*€$/);
  await expect(accountBalance(page, 'Тестовое назначение')).toHaveText(/^20,25\s*€$/);

  await row.getByRole('button', { name: 'История' }).click();
  const history = page.getByRole('dialog', { name: 'История операции' });
  await expect(history.getByRole('heading', { name: 'Исправление' })).toBeVisible();
  await expect(history.locator('.history-list p').filter({ hasText: /^Было/ })).toContainText(/10,00\s*€/);
  await expect(history.locator('.history-list p').filter({ hasText: /^Стало/ })).toContainText(/20,25\s*€/);
  await history.getByRole('button', { name: 'Закрыть' }).click();

  await row.getByRole('button', { name: 'Аннулировать' }).click();
  const confirmation = page.getByRole('dialog', { name: 'Аннулировать операцию?' });
  await confirmation.getByRole('button', { name: 'Аннулировать' }).click();
  await expect(confirmation).toBeHidden();
  await expect(row).toHaveCount(0);
  await expect(accountBalance(page, 'Тестовый источник')).toHaveText(/^60,00\s*€$/);
  await expect(accountBalance(page, 'Тестовое назначение')).toHaveText(/^0,00\s*€$/);
  await expect(page.locator('#balance')).toHaveText(/^60,00\s*€$/);
  await expect(page.locator('#income')).toHaveText(/^0,00\s*€$/);
  await expect(page.locator('#expense')).toHaveText(/^0,00\s*€$/);

  await page.getByLabel('Состояние').selectOption('voided');
  await expect(row).toBeVisible();
  await expect(row.getByRole('button', { name: 'Изменить' })).toHaveCount(0);
  await row.getByRole('button', { name: 'История' }).click();
  await expect(history.getByRole('heading', { name: 'Аннулирование' })).toBeVisible();
  await expect(history.getByRole('heading', { name: 'Исправление' })).toBeVisible();
});

test('operation pagination and private search use the selected period', async ({ page, request }) => {
  const { today } = await (await request.get('/api/state')).json();
  const response = await request.post('/api/accounts', {
    data: { name: 'Тестовый счёт поиска', opening_cents: 5000, opening_day: today },
  });
  expect(response.status()).toBe(201);
  const { id } = await response.json();
  for (let index = 0; index < 26; index += 1) {
    const created = await request.post('/api/entries', {
      data: {
        kind: 'expense', amount_cents: 10, category: 'Food', account_id: id,
        day: today, note: index === 0 ? 'Точный тестовый комментарий' : 'Тестовая строка ' + index,
      },
    });
    expect(created.status()).toBe(201);
  }

  await dashboard(page);
  await expect(page.locator('#entryList li')).toHaveCount(25);
  await expect(page.locator('#entryResults')).toHaveText('1–25 из 26');
  await page.locator('#entryNext').click();
  await expect(page.locator('#entryList li')).toHaveCount(1);
  await expect(page.locator('#entryResults')).toHaveText('26–26 из 26');
  await expect(page.locator('#entryNext')).toBeDisabled();

  const search = page.locator('#entrySearch');
  await search.fill('точный');
  const searchRequest = page.waitForRequest(item => item.url().endsWith('/api/entries/search'));
  await search.press('Enter');
  const sent = await searchRequest;
  expect(sent.method()).toBe('POST');
  expect(sent.postDataJSON()).toMatchObject({ q: 'точный', offset: 0, month: today.slice(0, 7) });
  expect(new URL(sent.url()).search).toBe('');
  await expect(page.locator('#entryList li')).toHaveCount(1);
  await expect(entryRow(page, 'Точный тестовый комментарий')).toBeVisible();
  await search.clear();
  await expect(page.locator('#entryList li')).toHaveCount(25);
});

test('mobile layout, keyboard focus and localized validation', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await dashboard(page);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(390);
  await page.keyboard.press('Tab');
  await expect(page.getByRole('link', { name: 'Перейти к содержимому' })).toBeFocused();
  await page.keyboard.press('Enter');
  await expect(page.locator('#home')).toBeFocused();

  const opener = page.locator('#newAccount');
  await opener.focus();
  await page.keyboard.press('Enter');
  const dialog = page.getByRole('dialog', { name: 'Новый счёт' });
  await expect(dialog.getByLabel('Название')).toBeFocused();
  await dialog.getByRole('button', { name: 'Сохранить' }).click();
  await expect(dialog.getByRole('alert')).toHaveText('Заполните поле «Название».');
  await expect(dialog.getByLabel('Название')).toBeFocused();
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();
  await expect(opener).toBeFocused();

  await newAccount(page, 'Тестовое имя', '0');
  await opener.click();
  await dialog.getByLabel('Название').fill('Тестовое имя');
  await dialog.getByRole('button', { name: 'Сохранить' }).click();
  await expect(dialog.getByRole('alert')).toHaveText('Счёт с таким названием уже есть.');
});
