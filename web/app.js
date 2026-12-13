'use strict';

const $ = id => document.getElementById(id);
const currency = 'EUR';
const currencyFormatter = new Intl.NumberFormat('ru-RU', { style: 'currency', currency });
const integerFormatter = new Intl.NumberFormat('ru-RU');
const vilniusDate = new Intl.DateTimeFormat('sv-SE', {
  timeZone: 'Europe/Vilnius', year: 'numeric', month: '2-digit', day: '2-digit',
});
const monthFormatter = new Intl.DateTimeFormat('ru-RU', { month: 'long', year: 'numeric', timeZone: 'UTC' });
const auditTimeFormatter = new Intl.DateTimeFormat('ru-RU', {
  dateStyle: 'medium', timeStyle: 'short', timeZone: 'Europe/Vilnius',
});
const pageSize = 25;
const maximumAmount = 10_000_000_000n;
const maximumBackupBytes = 16 * 1024 * 1024;

const categories = {
  'English lessons': 'Уроки английского', 'IT services': 'IT-услуги', Salary: 'Зарплата',
  Gifts: 'Подарки', 'Other income': 'Другой доход', Food: 'Еда', Transport: 'Транспорт',
  Housing: 'Жильё', Education: 'Образование', Entertainment: 'Развлечения',
  Subscriptions: 'Подписки', Health: 'Здоровье', Shopping: 'Покупки',
  'Other expense': 'Другие расходы', Transfer: 'Перевод',
};
const kinds = [['expense', 'Расход'], ['income', 'Доход'], ['transfer', 'Перевод']];
const errorMessages = new Map([
  ['Name cannot be empty', 'Введите название.'],
  ['Account name already exists', 'Счёт с таким названием уже есть.'],
  ['Account ID limit reached', 'Достигнут предел количества счетов.'],
  ['Goal ID limit reached', 'Достигнут предел количества целей.'],
  ['Expected YYYY-MM', 'Выберите месяц в формате ГГГГ-ММ.'],
  ['Expected YYYY-MM-DD', 'Проверьте дату.'],
  ['Invalid text encoding', 'Проверьте символы в тексте.'],
  ['Choose two different accounts', 'Выберите два разных счёта.'],
  ['Invalid category or destination', 'Проверьте категорию и счёт назначения.'],
  ['Future transactions are not supported', 'Дата операции не может быть позже сегодняшней.'],
  ['Future opening dates are not supported', 'Дата открытия не может быть позже сегодняшней.'],
  ['Entry date cannot precede account opening', 'Дата операции не может быть раньше даты открытия счёта.'],
  ['Invalid account or transfer', 'Проверьте счета операции.'],
  ['Entry was changed. Refresh and try again', 'Операцию уже изменили. Закройте форму и обновите список.'],
  ['Entry ID limit reached', 'Достигнут предел количества операций.'],
  ['Entry revision limit reached', 'Достигнут предел изменений этой операции.'],
  ['Entry history ID limit reached', 'Достигнут предел количества записей в истории.'],
  ['Entry not found', 'Операция недоступна. Обновите список.'],
  ['Goal not found', 'Цель недоступна. Обновите данные.'],
  ['Cross-origin writes blocked', 'Изменения доступны только в локальном приложении.'],
  ['Backup must be JSON', 'Выберите резервную копию JSON.'],
  ['Backup exceeds 16 MiB', 'Размер резервной копии не должен превышать 16 МиБ.'],
  ['Invalid backup JSON', 'Файл не содержит корректный JSON.'],
  ['Unsupported backup version or currency', 'Версия или валюта резервной копии не поддерживается.'],
  ['Invalid backup records', 'Проверьте формат записей в резервной копии.'],
  ['Restore requires an empty database', 'Восстановление доступно только в пустой базе.'],
  ['Database is busy; try again', 'База занята. Повторите попытку.'],
  ['Ledger is busy. Try again shortly', 'База занята. Повторите попытку.'],
]);

let state;
let accountNames = new Map();
let overviewRequest = 0;
let entryRequest = 0;
let entryOffset = 0;
let searchQuery = '';
let modalContext;

function element(tag, text = '', className = '') {
  const node = document.createElement(tag);
  node.textContent = text;
  if (className) node.className = className;
  return node;
}

function actionButton(text, handler, className = 'secondary') {
  const node = element('button', text, className);
  node.type = 'button';
  node.addEventListener('click', handler);
  return node;
}

function categoryLabel(name) {
  return Object.hasOwn(categories, name) ? categories[name] : name;
}

function localDay() {
  const parts = Object.fromEntries(vilniusDate.formatToParts().map(part => [part.type, part.value]));
  return [parts.year, parts.month, parts.day].join('-');
}

function today() {
  return state?.today || localDay();
}

function dateLabel(day) {
  return day.split('-').reverse().join('.');
}

function minorUnits(value) {
  if (typeof value === 'string' || typeof value === 'bigint' || Number.isSafeInteger(value)) {
    return BigInt(value);
  }
  throw Error('Для этой суммы превышена точность отображения.');
}

function euro(value) {
  const cents = minorUnits(value);
  const fraction = String(cents < 0n ? -(cents % 100n) : cents % 100n).padStart(2, '0');
  const whole = cents / 100n;
  const displayWhole = whole === 0n && cents < 0n ? -0 : whole;
  return currencyFormatter.formatToParts(displayWhole)
    .map(part => part.type === 'fraction' ? fraction : part.value).join('');
}

function amountInput(value) {
  const cents = minorUnits(value);
  const magnitude = cents < 0n ? -cents : cents;
  const fraction = String(magnitude % 100n).padStart(2, '0');
  return (cents < 0n ? '-' : '') + String(magnitude / 100n) + ',' + fraction;
}

function parseAmount(value) {
  const amount = String(value).trim().replace(',', '.');
  if (!/^-?\d+(\.\d{1,2})?$/.test(amount)) {
    throw Error('Введите сумму с точностью до двух знаков после запятой.');
  }
  const sign = amount.startsWith('-') ? -1n : 1n;
  const [whole, fraction = ''] = amount.replace(/^-/, '').split('.');
  const cents = sign * (BigInt(whole) * 100n + BigInt(fraction.padEnd(2, '0')));
  if (cents < -maximumAmount || cents > maximumAmount) throw Error('Сумма превышает допустимый предел.');
  return Number(cents);
}

function progress(value, max, label) {
  const bar = document.createElement('progress');
  bar.max = Math.max(1, Number(max));
  bar.value = Math.min(Number(value), bar.max);
  bar.setAttribute('aria-label', label);
  return bar;
}

function responseError(detail, status) {
  const matches = Array.isArray(detail) ? detail : [{ msg: detail }];
  for (const { msg, loc, type } of matches) {
    const knownError = typeof msg === 'string' && errorMessages.get(msg.replace(/^Value error, /, ''));
    if (knownError) return knownError;
    const field = loc?.at(-1);
    if (field?.endsWith?.('_cents')) return 'Проверьте сумму и допустимый диапазон.';
    if (field === 'day' || field === 'opening_day') return 'Проверьте дату.';
    if (field === 'name' || field === 'note') return 'Проверьте длину текста.';
    if (type === 'missing') return 'Заполните обязательные поля.';
  }
  return status >= 500 ? 'Сервер не смог обработать запрос. Повторите попытку.' : 'Запрос не выполнен. Проверьте данные.';
}

async function request(path, method = 'GET', data) {
  let response;
  try {
    response = await fetch('/api/' + path, {
      method,
      headers: data === undefined ? undefined : { 'Content-Type': 'application/json' },
      body: data instanceof Blob || data === undefined ? data : JSON.stringify(data),
    });
  } catch {
    throw Error('Связь с локальным сервером потеряна. Повторите попытку.');
  }
  if (!response.ok) {
    const payload = await response.json().catch(() => ({}));
    throw Error(responseError(payload.detail, response.status));
  }
  return response;
}

async function api(path, method, data) {
  const response = await request(path, method, data);
  return response.json().catch(() => {
    throw Error('Сервер вернул данные в неожиданном формате. Повторите попытку.');
  });
}

function status(message, isError = false, canRetry = false) {
  $('status').dataset.error = String(isError);
  $('status').textContent = message;
  $('retry').hidden = !canRetry;
}

function renderOverview() {
  const values = {
    balance: euro(state.balance_cents), income: euro(state.income_cents),
    expense: euro(state.expense_cents), reserve: euro(state.reserve_suggestion_cents),
    net: 'Чистый поток · ' + euro(minorUnits(state.income_cents) - minorUnits(state.expense_cents)),
  };
  for (const [id, value] of Object.entries(values)) $(id).textContent = value;

  const expenses = Object.entries(state.categories).sort((a, b) => {
    const difference = minorUnits(b[1]) - minorUnits(a[1]);
    return difference > 0n ? 1 : difference < 0n ? -1 : 0;
  });
  const breakdown = $('categories');
  breakdown.replaceChildren();
  if (!expenses.length) breakdown.append(element('p', 'В этом месяце пока нет расходов.', 'empty'));
  for (const [name, value] of expenses) {
    const label = categoryLabel(name);
    const line = element('div', '', 'line');
    line.append(element('span', label), element('strong', euro(value), 'money'));
    breakdown.append(line, progress(value, state.expense_cents, 'Доля расходов в категории «' + label + '»'));
  }

  accountNames = new Map(state.accounts.map(account => [account.id, account.name]));
  const accounts = $('accountList');
  accounts.replaceChildren();
  if (!state.accounts.length) accounts.append(element('p', 'Добавьте первый счёт для учёта операций.', 'empty'));
  for (const account of state.accounts) {
    const card = element('article', '', 'mini');
    const balanceStyle = minorUnits(account.balance_cents) < 0n ? 'money negative' : 'money';
    card.append(element('h3', account.name), element('strong', euro(account.balance_cents), balanceStyle));
    if (account.opening_day) card.append(element('small', 'Дата открытия · ' + dateLabel(account.opening_day)));
    accounts.append(card);
  }

  const goals = $('goalList');
  goals.replaceChildren();
  if (!state.goals.length) goals.append(element('p', 'Добавьте цель и укажите сумму накоплений.', 'empty'));
  for (const goal of state.goals) {
    const card = element('article', '', 'mini');
    const title = element('h3', goal.name);
    title.id = 'goal-title-' + goal.id;
    const update = actionButton('Обновить', () => goalForm(goal));
    update.dataset.goalId = goal.id;
    update.setAttribute('aria-describedby', title.id);
    card.append(
      title, element('strong', euro(goal.saved_cents), 'money'),
      element('small', 'из ' + euro(goal.target_cents)),
      progress(goal.saved_cents, goal.target_cents, 'Прогресс цели «' + goal.name + '»'),
      update,
    );
    goals.append(card);
  }
}

function accountLabel(entry) {
  const source = accountNames.get(entry.account_id) || 'Счёт ' + entry.account_id;
  if (!entry.target_id) return source;
  const destination = accountNames.get(entry.target_id) || 'Счёт ' + entry.target_id;
  return source + ' → ' + destination;
}

function entryAmount(entry) {
  if (entry.kind === 'expense') return euro(-minorUnits(entry.amount_cents));
  return (entry.kind === 'income' ? '+' : '↔ ') + euro(entry.amount_cents);
}

function entryActions(entry) {
  const actions = element('div', '', 'actions');
  const history = actionButton('История', () => historyDialog(entry), 'tertiary');
  history.dataset.action = 'history';
  actions.append(history);
  if (!entry.voided_at) {
    const edit = actionButton('Изменить', () => entryForm(entry), 'tertiary');
    const voidEntry = actionButton('Аннулировать', () => voidDialog(entry), 'tertiary');
    edit.dataset.action = 'edit';
    voidEntry.dataset.action = 'void';
    actions.prepend(edit);
    actions.append(voidEntry);
  }
  return actions;
}

function renderEntries(page) {
  const list = $('entryList');
  const previous = document.activeElement;
  const activeId = previous.closest('[data-entry-id]')?.dataset.entryId;
  const action = previous.dataset.action;
  list.replaceChildren();
  for (const entry of page.entries) {
    const row = element('li', '', 'entry');
    row.dataset.entryId = entry.id;
    const description = element('div', '', 'description');
    description.id = 'entry-description-' + entry.id;
    description.append(
      element('strong', categoryLabel(entry.category)),
      element('small', dateLabel(entry.day) + (entry.note ? ' · ' + entry.note : '')),
    );
    const valueStyle = entry.kind === 'income' ? 'positive' : entry.kind === 'expense' ? 'negative' : '';
    const actions = entryActions(entry);
    for (const action of actions.children) action.setAttribute('aria-describedby', description.id);
    row.append(
      description, element('span', accountLabel(entry), 'accountname muted'),
      element('strong', entryAmount(entry), 'amount money ' + valueStyle), actions,
    );
    list.append(row);
  }

  const label = $('entryResults');
  if (page.total) {
    const start = integerFormatter.format(page.offset + 1);
    const end = integerFormatter.format(page.offset + page.entries.length);
    label.textContent = start + '–' + end + ' из ' + integerFormatter.format(page.total);
  } else if (searchQuery) {
    label.textContent = 'По этому запросу операций нет.';
  } else {
    label.textContent = $('entryStatus').value === 'voided' ? 'Аннулированных операций за месяц нет.' : 'Операций за этот месяц пока нет.';
  }
  $('entryPrev').disabled = page.offset === 0;
  $('entryNext').disabled = page.offset + page.entries.length >= page.total;

  if (activeId && action) {
    const replacement = list.querySelector('[data-entry-id="' + activeId + '"] [data-action="' + action + '"]');
    (replacement || $('entriesHeading')).focus({ preventScroll: true });
  }
}

async function loadEntries() {
  if (!validMonth()) return;
  const sequence = ++entryRequest;
  const month = $('month').value;
  const list = $('entryList');
  const label = $('entryResults');
  const previous = document.activeElement;
  const pageButtons = [$('entryPrev'), $('entryNext')];
  $('entryPeriod').textContent = monthFormatter.format(new Date(month + '-01T00:00:00Z'));
  list.setAttribute('aria-busy', 'true');
  for (const button of pageButtons) button.setAttribute('aria-disabled', 'true');
  label.dataset.error = 'false';
  label.textContent = 'Загружаем операции…';
  $('entryRetry').hidden = true;
  const filters = { month, limit: pageSize, offset: entryOffset, status: $('entryStatus').value };
  try {
    const page = searchQuery
      ? await api('entries/search', 'POST', { ...filters, q: searchQuery })
      : await api('entries?' + new URLSearchParams(filters));
    if (sequence !== entryRequest || month !== $('month').value) return;
    if (entryOffset && entryOffset >= page.total) {
      entryOffset = page.total ? Math.floor((page.total - 1) / pageSize) * pageSize : 0;
      return loadEntries();
    }
    renderEntries(page);
    if (pageButtons.includes(previous) && previous.disabled &&
        [previous, document.body].includes(document.activeElement)) {
      label.focus({ preventScroll: true });
    }
  } catch (error) {
    if (sequence !== entryRequest || month !== $('month').value) return;
    list.replaceChildren();
    label.dataset.error = 'true';
    label.textContent = error.message;
    $('entryPrev').disabled = $('entryNext').disabled = true;
    $('entryRetry').hidden = false;
  } finally {
    if (sequence === entryRequest) {
      list.setAttribute('aria-busy', 'false');
      for (const button of pageButtons) button.removeAttribute('aria-disabled');
    }
  }
}

function validMonth() {
  const input = $('month');
  return input.validity.valid && /^\d{4}-(0[1-9]|1[0-2])$/.test(input.value);
}

function clearMonth(message) {
  for (const id of ['income', 'expense', 'reserve']) $(id).textContent = '—';
  for (const id of ['net', 'categories', 'entryList', 'entryPeriod']) $(id).replaceChildren();
  $('entryResults').dataset.error = 'false';
  $('entryResults').textContent = message;
  $('entryPrev').disabled = $('entryNext').disabled = true;
  $('entryRetry').hidden = true;
}

async function refresh(message = '') {
  const month = $('month').value;
  const sequence = ++overviewRequest;
  if (!validMonth()) {
    $('overview').setAttribute('aria-busy', 'false');
    clearMonth('Выберите месяц для просмотра операций.');
    status('Укажите месяц в формате ГГГГ-ММ.', true);
    return;
  }
  $('overview').setAttribute('aria-busy', 'true');
  if (state?.month !== month) clearMonth('Загружаем операции…');
  status(message || 'Обновляем данные…');
  try {
    const overview = await api('state?month=' + encodeURIComponent(month) + '&include_entries=false');
    if (sequence !== overviewRequest) return;
    const previousGoal = document.activeElement.dataset.goalId;
    state = overview;
    renderOverview();
    if (!$("reportDay").value) $("reportDay").value = today();
    void loadReport();
    if (previousGoal) {
      $('goalList').querySelector('[data-goal-id="' + previousGoal + '"]')?.focus({ preventScroll: true });
    }
    $('newEntry').disabled = $('newEntry2').disabled = false;
    status(message);
    await loadEntries();
  } catch (error) {
    if (sequence !== overviewRequest) return;
    if (state?.month !== month) {
      clearMonth('Данные за выбранный месяц недоступны.');
    }
    status(error.message, true, true);
  } finally {
    if (sequence === overviewRequest) $('overview').setAttribute('aria-busy', 'false');
  }
}

function setOptions(select, options, selected) {
  select.replaceChildren();
  for (const [value, label] of options) {
    const option = element('option', label);
    option.value = value;
    select.append(option);
  }
  if (options.some(([value]) => value === selected)) select.value = selected;
}

function field(name, label, type, value = '', options = {}) {
  const wrapper = element('label', label);
  const control = document.createElement(type === 'select' ? 'select' : 'input');
  control.name = name;
  control.dataset.label = label;
  control.required = options.required !== false;
  if (type === 'select') {
    setOptions(control, options.values || [], value);
  } else {
    control.type = type;
    if (type !== 'file') control.value = value;
  }
  if (options.id) control.id = options.id;
  if (options.maxLength) control.maxLength = options.maxLength;
  if (options.max) control.max = options.max;
  if (options.inputMode) control.inputMode = options.inputMode;
  if (options.accept) control.accept = options.accept;
  wrapper.append(control);
  $('fields').append(wrapper);
  return control;
}

function amountField(name, label, cents) {
  return field(name, label, 'text', cents === undefined ? '' : amountInput(cents), {
    inputMode: 'decimal', maxLength: 18,
  });
}

function updateModal() {
  $('save').hidden = !modalContext.onSubmit;
  $('save').disabled = modalContext.busy || !modalContext.ready;
  $('save').textContent = modalContext.busy ? modalContext.pendingLabel : modalContext.submitLabel;
  $('close').disabled = modalContext.busy;
  $('form').setAttribute('aria-busy', String(modalContext.busy));
}

function openModal({
  title, render, onSubmit, submitLabel = 'Сохранить', pendingLabel = 'Сохраняем…',
  success = '', danger = false, ready = true,
}) {
  modalContext = { onSubmit, submitLabel, pendingLabel, success, ready, busy: false };
  $('formTitle').textContent = title;
  $('formError').replaceChildren();
  $('fields').replaceChildren();
  $('save').className = danger ? 'danger' : 'primary';
  render();
  updateModal();
  $('modal').showModal();
  const first = $('fields').querySelector('input, select') || $('formTitle');
  first.focus();
  return modalContext;
}

function accountForm() {
  openModal({
    title: 'Новый счёт',
    render() {
      field('name', 'Название', 'text', '', { maxLength: 60 });
      amountField('opening', 'Начальный баланс, €', 0);
      field('opening_day', 'Дата открытия', 'date', today(), { max: today() });
    },
    onSubmit: data => api('accounts', 'POST', {
      currency, name: data.name, opening_cents: parseAmount(data.opening), opening_day: data.opening_day,
    }),
    success: 'Счёт добавлен.',
  });
}

function entryForm(entry) {
  if (!state) return;
  if (!state.accounts.length) {
    accountForm();
    return;
  }
  openModal({
    title: entry ? 'Исправление операции' : 'Новая операция',
    render() {
      const kind = field('kind', 'Тип', 'select', entry?.kind || 'expense', { values: kinds });
      amountField('amount', 'Сумма, €', entry?.amount_cents);
      const accounts = state.accounts.map(account => [String(account.id), account.name]);
      const source = field('account', 'Счёт', 'select', String(entry?.account_id ?? accounts[0][0]), { values: accounts });
      const destination = field('target', 'Счёт назначения', 'select');
      const category = field('category', 'Категория', 'select');
      const date = field('day', 'Дата', 'date', entry?.day || today(), { max: today() });
      field('note', 'Комментарий', 'text', entry?.note || '', { required: false, maxLength: 300 });

      function updateDateRange() {
        const dates = state.accounts.filter(account => {
          return String(account.id) === source.value || (kind.value === 'transfer' && String(account.id) === destination.value);
        }).map(account => account.opening_day).filter(Boolean);
        date.min = dates.sort().at(-1) || '';
      }

      function updateFields() {
        const transfer = kind.value === 'transfer';
        const destinationValue = destination.value || String(entry?.target_id ?? '');
        const categoryValue = category.value || entry?.category;
        destination.parentElement.hidden = destination.disabled = !transfer;
        category.parentElement.hidden = category.disabled = transfer;
        setOptions(destination, accounts.filter(([id]) => id !== source.value), destinationValue);
        const categoryOptions = state.category_options[kind.value] || [];
        setOptions(category, categoryOptions.map(name => [name, categoryLabel(name)]), categoryValue);
        updateDateRange();
      }

      kind.addEventListener('change', updateFields);
      source.addEventListener('change', updateFields);
      destination.addEventListener('change', updateDateRange);
      updateFields();
    },
    onSubmit(data) {
      const payload = {
        currency, kind: data.kind, amount_cents: parseAmount(data.amount), account_id: Number(data.account),
        target_id: data.kind === 'transfer' ? Number(data.target) : null,
        category: data.category || '', day: data.day, note: data.note || '',
      };
      if (entry) payload.revision = entry.revision;
      return api(entry ? 'entries/' + entry.id : 'entries', entry ? 'PUT' : 'POST', payload);
    },
    success: data => (entry ? 'Операция исправлена за ' : 'Операция добавлена за ') + dateLabel(data.day) + '.',
  });
}

function goalForm(goal) {
  openModal({
    title: goal ? 'Обновить цель' : 'Новая цель',
    render() {
      field('name', 'Название', 'text', goal?.name || '', { maxLength: 80 });
      amountField('target', 'Цель, €', goal?.target_cents);
      amountField('saved', 'Уже накоплено, €', goal?.saved_cents ?? 0);
    },
    onSubmit: data => api(goal ? 'goals/' + goal.id : 'goals', goal ? 'PUT' : 'POST', {
      currency, name: data.name, target_cents: parseAmount(data.target), saved_cents: parseAmount(data.saved),
    }),
    success: goal ? 'Цель обновлена.' : 'Цель добавлена.',
  });
}

function snapshotSummary(entry) {
  const details = [dateLabel(entry.day), categoryLabel(entry.category), entryAmount(entry), accountLabel(entry)];
  if (entry.note) details.push(entry.note);
  return details.join(' · ');
}

function voidDialog(entry) {
  openModal({
    title: 'Аннулировать операцию?',
    render() {
      $('fields').append(
        element('p', snapshotSummary(entry), 'snapshot'),
        element('p', 'Балансы пересчитаются, а исходная запись сохранится в истории.'),
      );
    },
    onSubmit: () => api('entries/' + entry.id + '?revision=' + entry.revision, 'DELETE'),
    submitLabel: 'Аннулировать',
    pendingLabel: 'Аннулируем…',
    success: 'Операция аннулирована.',
    danger: true,
  });
}

async function historyDialog(entry) {
  const loading = element('p', 'Загружаем историю…');
  loading.setAttribute('role', 'status');
  const context = openModal({
    title: 'История операции',
    render: () => $('fields').append(loading),
  });
  try {
    const { history } = await api('entries/' + entry.id + '/history');
    if (context !== modalContext || !$('modal').open) return;
    if (!history.length) {
      loading.textContent = 'Исправлений ещё не было.';
      return;
    }
    const list = element('ul', '', 'history-list');
    for (const change of [...history].reverse()) {
      const row = element('li');
      const time = element('time', auditTimeFormatter.format(new Date(change.recorded_at)));
      time.dateTime = change.recorded_at;
      row.append(
        element('h3', change.action === 'void' ? 'Аннулирование' : 'Исправление'),
        time, snapshotLine('Было', change.before),
      );
      if (change.after) row.append(snapshotLine('Стало', change.after));
      list.append(row);
    }
    loading.replaceWith(list);
  } catch (error) {
    if (context === modalContext && $('modal').open) {
      loading.remove();
      $('formError').textContent = error.message;
    }
  }
}

function snapshotLine(label, entry) {
  const line = element('p');
  line.append(element('strong', label + ' · '), document.createTextNode(snapshotSummary(entry)));
  return line;
}

async function downloadBackup() {
  $('export').disabled = true;
  $('backupStatus').replaceChildren();
  try {
    const payload = await (await request('export')).blob();
    const url = URL.createObjectURL(payload);
    const link = document.createElement('a');
    link.href = url;
    link.download = 'dimal-finance-' + today() + '.json';
    document.body.append(link);
    link.click();
    link.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  } catch (error) {
    $('backupStatus').dataset.error = 'true';
    $('backupStatus').textContent = error.message;
  } finally {
    $('export').disabled = false;
  }
}

function restoreForm() {
  $('backupStatus').replaceChildren();
  let selectedFile;
  let input;
  const preview = element('div');
  preview.setAttribute('aria-live', 'polite');
  const context = openModal({
    title: 'Восстановление из файла',
    render() {
      $('fields').append(element('p', 'Выберите экспорт Dimal Finance. Проверьте состав копии перед восстановлением.'));
      input = field('backup_file', 'Резервная копия JSON', 'file', '', {
        id: 'backupFile', accept: '.json,application/json',
      });
      $('fields').append(preview);
    },
    onSubmit: () => api('restore', 'POST', selectedFile),
    submitLabel: 'Восстановить',
    pendingLabel: 'Восстанавливаем…',
    success() {
      $('backupStatus').dataset.error = 'false';
      $('backupStatus').textContent = 'Резервная копия восстановлена.';
      return '';
    },
    ready: false,
  });
  let previewRequest = 0;
  input.addEventListener('change', async () => {
    const sequence = ++previewRequest;
    const file = input.files[0];
    selectedFile = undefined;
    context.ready = false;
    updateModal();
    preview.replaceChildren();
    $('formError').replaceChildren();
    if (!file) return;
    if (file.size > maximumBackupBytes) {
      $('formError').textContent = errorMessages.get('Backup exceeds 16 MiB');
      return;
    }
    preview.textContent = 'Проверяем резервную копию…';
    try {
      const result = await api('restore/preview', 'POST', file);
      if (modalContext !== context || !$('modal').open || sequence !== previewRequest) return;
      const summary = element('dl', '', 'backup-summary');
      const labels = [['accounts', 'Счета'], ['entries', 'Операции'], ['goals', 'Цели'], ['entry_history', 'Записи истории']];
      for (const [key, label] of labels) {
        summary.append(element('dt', label), element('dd', integerFormatter.format(result.counts[key])));
      }
      preview.replaceChildren(summary);
      if (result.can_restore) {
        selectedFile = file;
        context.ready = true;
        updateModal();
      } else {
        $('formError').textContent = errorMessages.get('Restore requires an empty database');
      }
    } catch (error) {
      if (modalContext !== context || !$('modal').open || sequence !== previewRequest) return;
      preview.replaceChildren();
      $('formError').textContent = error.message;
    }
  });
}

function validationError(control) {
  if (control.name === 'target' && control.tagName === 'SELECT') return 'Для перевода нужны два разных счёта.';
  if (control.validity.valueMissing) return 'Заполните поле «' + control.dataset.label + '».';
  if (control.type === 'date') return 'Укажите дату в доступном диапазоне.';
  return 'Проверьте поле «' + control.dataset.label + '».';
}

$('form').addEventListener('submit', async event => {
  event.preventDefault();
  const context = modalContext;
  if (!context?.onSubmit || !context.ready || context.busy) return;
  const invalid = $('fields').querySelector(':invalid');
  if (invalid) {
    $('formError').textContent = validationError(invalid);
    invalid.focus();
    return;
  }
  const data = Object.fromEntries(new FormData(event.currentTarget));
  context.busy = true;
  const controls = $('fields').querySelectorAll('input:enabled, select:enabled');
  for (const control of controls) control.disabled = true;
  $('formError').replaceChildren();
  updateModal();
  try {
    await context.onSubmit(data);
    $('modal').close();
    const success = typeof context.success === 'function' ? context.success(data) : context.success;
    await refresh(success);
  } catch (error) {
    $('formError').textContent = error.message;
  } finally {
    context.busy = false;
    for (const control of controls) control.disabled = false;
    if (modalContext === context) updateModal();
  }
});

$('close').addEventListener('click', () => $('modal').close());
$('modal').addEventListener('cancel', event => {
  if (modalContext?.busy) event.preventDefault();
});
$('modal').addEventListener('close', () => {
  if (!$('modal').open) modalContext = undefined;
});
$('newAccount').addEventListener('click', accountForm);
$('newEntry').addEventListener('click', () => entryForm());
$('newEntry2').addEventListener('click', () => entryForm());
$('newGoal').addEventListener('click', () => goalForm());
$('export').addEventListener('click', downloadBackup);
$('restore').addEventListener('click', restoreForm);
$('retry').addEventListener('click', () => refresh());

function applyEntryFilters() {
  searchQuery = $('entrySearch').value.trim();
  entryOffset = 0;
  loadEntries();
}

$('entryFilters').addEventListener('submit', event => {
  event.preventDefault();
  applyEntryFilters();
});
$('entryStatus').addEventListener('change', applyEntryFilters);
$('entrySearch').addEventListener('input', () => {
  if (!$('entrySearch').value && searchQuery) applyEntryFilters();
});
$('entryPrev').addEventListener('click', () => {
  if ($('entryPrev').getAttribute('aria-disabled') === 'true') return;
  entryOffset = Math.max(0, entryOffset - pageSize);
  loadEntries();
});
$('entryNext').addEventListener('click', () => {
  if ($('entryNext').getAttribute('aria-disabled') === 'true') return;
  entryOffset += pageSize;
  loadEntries();
});
$('entryRetry').addEventListener('click', loadEntries);
$('month').addEventListener('change', () => {
  entryOffset = 0;
  refresh();
});

$('month').value = localDay().slice(0, 7);
refresh();

let reportSequence = 0;
const reportDate = iso => iso.split('-').reverse().join('.');
const reportRange = p => reportDate(p.start) + ' – ' + reportDate(p.end);

async function loadReport() {
  const requestId = ++reportSequence;
  const body = $('reportBody');
  const date = $('reportDay');
  if (!date.checkValidity()) {
    body.textContent = 'Укажите дату внутри нужного периода.';
    return;
  }
  body.textContent = 'Загружаем отчёт…';
  try {
    const params = new URLSearchParams({ period: $('reportPeriod').value, day: date.value });
    const { current, previous, currency } = await api('report?' + params);
    if (requestId !== reportSequence) return;
    if (currency !== 'EUR') throw Error('Валюта отчёта не поддерживается.');
    const content = document.createDocumentFragment();
    content.append(element('p', reportRange(current) + ' · Операций: ' + current.count));
    if (!current.count) content.append(element('p', 'Доходов и расходов за этот период нет.', 'empty'));
    const table = element('table', '', 'cash-report');
    table.append(element('caption', 'Предыдущий период: ' + reportRange(previous)));
    const header = table.createTHead().insertRow();
    for (const label of ['Показатель', 'Выбрано', 'Ранее', 'Разница']) header.append(element('th', label));
    const rows = table.createTBody();
    for (const [label, key] of [['Доходы','income_cents'], ['Расходы','expense_cents'], ['Чистый поток','net_cents']]) {
      const row = rows.insertRow();
      const delta = minorUnits(current[key]) - minorUnits(previous[key]);
      row.append(element('th', label), element('td', euro(current[key])), element('td', euro(previous[key])),
        element('td', (delta > 0n ? '+' : '') + euro(delta)));
    }
    const wrap = element('div', '', 'report-scroll');
    wrap.tabIndex = 0;
    wrap.append(table);
    content.append(wrap, element('p', 'Резерв 20% от доходов: ' + euro(current.reserve_suggestion_cents) + ' · рекомендация без перевода денег.'));
    for (const kind of ['expense', 'income']) {
      const entries = current.breakdown[kind];
      if (!entries.length) continue;
      content.append(element('h3', kind === 'expense' ? 'Статьи расходов' : 'Источники дохода'));
      const total = minorUnits(current[kind + '_cents']);
      for (const item of entries) {
        const value = minorUnits(item.amount_cents);
        const tenths = (value * 1000n + total / 2n) / total;
        const percent = tenths / 10n + ',' + tenths % 10n + '%';
        const label = categoryLabel(item.category);
        const line = element('div', '', 'line');
        line.append(element('span', label + ' · ' + percent), element('strong', euro(value), 'money'));
        const bar = progress(tenths, 1000, label + ' · ' + percent);
        bar.className = 'share-' + kind;
        content.append(line, bar);
      }
    }
    body.replaceChildren(content);
  } catch {
    if (requestId !== reportSequence) return;
    const retry = element('button', 'Повторить', 'secondary');
    retry.addEventListener('click', loadReport);
    body.replaceChildren(element('p', 'Не удалось получить отчёт.'), retry);
  }
}
$('reportPeriod').addEventListener('change', loadReport);
$('reportDay').addEventListener('change', loadReport);
