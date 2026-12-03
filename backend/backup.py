"""Versioned JSON backups for a single local ledger."""

import json
import sqlite3
from datetime import date, datetime, timedelta
from typing import Annotated, Literal

from fastapi import HTTPException, Request
from fastapi.concurrency import run_in_threadpool
from pydantic import BaseModel, ConfigDict, Field

SCHEMA_VERSION = 2
CURRENCY = "EUR"
MAX_BYTES = 16 * 1024 * 1024
RecordId = Annotated[int, Field(gt=0, le=2**53 - 1)]
Revision = Annotated[int, Field(gt=0, le=2**53 - 1)]


class Record(BaseModel):
    model_config = ConfigDict(strict=True, extra="forbid")


class AccountRecord(Record):
    id: RecordId
    name: str = Field(min_length=1, max_length=60)
    opening_cents: int
    opening_day: str | None


class EntryRecord(Record):
    id: RecordId
    kind: Literal["income", "expense", "transfer"]
    amount_cents: int
    account_id: RecordId
    target_id: RecordId | None
    category: str = Field(max_length=60)
    day: str
    note: str = Field(max_length=300)
    revision: Revision


class GoalRecord(Record):
    id: RecordId
    name: str = Field(min_length=1, max_length=80)
    target_cents: int
    saved_cents: int


class HistoryRecord(Record):
    id: RecordId
    entry_id: RecordId
    revision: Revision
    action: Literal["correct", "void"]
    recorded_at: str
    before: EntryRecord
    after: EntryRecord | None


class Backup(Record):
    schema_version: int
    currency: Literal["EUR"]
    accounts: list[AccountRecord]
    entries: list[EntryRecord]
    goals: list[GoalRecord]
    entry_history: list[HistoryRecord]


TABLES = {
    "accounts": AccountRecord,
    "entries": EntryRecord,
    "goals": GoalRecord,
    "entry_history": HistoryRecord,
}


def _unique_pairs(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("Duplicate JSON key")
        # SQLite and UTF-8 JSON require Unicode scalar values.
        key.encode("utf-8")
        if isinstance(value, str):
            value.encode("utf-8")
        result[key] = value
    return result


def _invalid_constant(_):
    raise ValueError("Invalid JSON number")


async def _read_json(request: Request):
    content_type = request.headers.get("content-type", "").split(";", 1)[0].strip().lower()
    if content_type != "application/json":
        raise HTTPException(415, "Backup must be JSON")
    body = bytearray()
    async for chunk in request.stream():
        if len(body) + len(chunk) > MAX_BYTES:
            raise HTTPException(413, "Backup exceeds 16 MiB")
        body.extend(chunk)
    return body


def _decode_backup(raw):
    try:
        data = json.loads(raw.decode("utf-8"), object_pairs_hook=_unique_pairs, parse_constant=_invalid_constant)
    except (ValueError, RecursionError):
        raise HTTPException(422, "Invalid backup JSON") from None
    if not isinstance(data, dict):
        raise HTTPException(422, "Invalid backup records")
    version = data.get("schema_version")
    if type(version) is not int or version not in (1, SCHEMA_VERSION):
        raise HTTPException(422, "Unsupported backup version or currency")
    try:
        if version == 1:
            if data.keys() != {"schema_version", "accounts", "entries", "goals"}:
                raise ValueError()
            for table, field, default in (("accounts", "opening_day", None), ("entries", "revision", 1)):
                for record in data[table]:
                    if not isinstance(record, dict) or field in record:
                        raise ValueError()
                    record[field] = default
            data.update(currency=CURRENCY, entry_history=[])
        elif data.get("currency") != CURRENCY:
            raise HTTPException(422, "Unsupported backup version or currency")
        return Backup.model_validate(data)
    except (TypeError, ValueError):
        raise HTTPException(422, "Invalid backup records") from None


def _canonical_date(value):
    parsed = date.fromisoformat(value)
    if parsed.isoformat() != value:
        raise ValueError()
    return parsed


def _validate_records(backup, today, categories, limit):
    for table in TABLES:
        records = getattr(backup, table)
        if len({record.id for record in records}) != len(records):
            raise ValueError()

    opening_days = {}
    account_names = set()
    for record in backup.accounts:
        opening = _canonical_date(record.opening_day) if record.opening_day is not None else None
        if (record.name.strip() != record.name or record.name in account_names
                or abs(record.opening_cents) > limit or (opening is not None and opening > today)):
            raise ValueError()
        opening_days[record.id] = opening
        account_names.add(record.name)

    for record in backup.goals:
        if record.name.strip() != record.name or not (0 < record.target_cents <= limit
                                                      and 0 <= record.saved_cents <= limit):
            raise ValueError()

    # Older databases used the host calendar. It could be one day ahead of Vilnius.
    latest_legacy_day = today + timedelta(days=1)

    def validate_entry(record):
        day = _canonical_date(record.day)
        accounts = [record.account_id]
        if record.kind == "transfer":
            if record.target_id is None or record.target_id == record.account_id or record.category != "Transfer":
                raise ValueError()
            accounts.append(record.target_id)
        elif record.target_id is not None or record.category not in categories[record.kind]:
            raise ValueError()
        if not (0 < record.amount_cents <= limit) or record.note.strip() != record.note:
            raise ValueError()
        openings = [opening_days[account] for account in accounts]
        latest = today if any(opening is not None for opening in openings) else latest_legacy_day
        if day > latest or any(opening is not None and day < opening for opening in openings):
            raise ValueError()

    active = {record.id: record for record in backup.entries}
    for record in active.values():
        validate_entry(record)

    history = {}
    for record in sorted(backup.entry_history, key=lambda record: (record.entry_id, record.revision)):
        moment = datetime.fromisoformat(record.recorded_at.replace("Z", "+00:00"))
        canonical = moment.isoformat(timespec="microseconds").replace("+00:00", "Z")
        if not record.recorded_at.endswith("Z") or canonical != record.recorded_at:
            raise ValueError()
        if record.before.id != record.entry_id or record.before.revision != record.revision - 1:
            raise ValueError()
        if record.entry_id in history:
            if record.before != history[record.entry_id]:
                raise ValueError()
        elif record.revision != 2:
            raise ValueError()
        validate_entry(record.before)
        if record.action == "correct":
            if record.after is None or record.after.id != record.entry_id or record.after.revision != record.revision:
                raise ValueError()
            validate_entry(record.after)
        elif record.after is not None:
            raise ValueError()
        history[record.entry_id] = record.after

    for entry_id, snapshot in history.items():
        if active.get(entry_id) != snapshot:
            raise ValueError()
    if any(entry.revision != 1 and entry.id not in history for entry in active.values()):
        raise ValueError()


def _is_empty(connection):
    return all(connection.execute(f"SELECT 1 FROM {table} LIMIT 1").fetchone() is None for table in TABLES)


def _insert_records(connection, backup):
    for table, model in TABLES.items():
        if table == "entry_history":
            continue
        columns = list(model.model_fields)
        values = (tuple(getattr(record, column) for column in columns) for record in getattr(backup, table))
        placeholders = ", ".join("?" for _ in columns)
        connection.executemany(f"INSERT INTO {table} ({', '.join(columns)}) VALUES ({placeholders})", values)
    connection.executemany(
        """INSERT INTO entry_history (id, entry_id, revision, action, recorded_at, before_json, after_json)
           VALUES (?, ?, ?, ?, ?, ?, ?)""",
        ((record.id, record.entry_id, record.revision, record.action, record.recorded_at,
          record.before.model_dump_json(), record.after.model_dump_json() if record.after is not None else None)
         for record in backup.entry_history),
    )


def register_backup_routes(app, db, local_today, categories, limit):
    @app.get("/api/export")
    def export():
        data = {"schema_version": SCHEMA_VERSION, "currency": CURRENCY}
        with db() as connection:
            connection.execute("BEGIN")
            for table in TABLES:
                data[table] = [dict(row) for row in connection.execute(f"SELECT * FROM {table} ORDER BY id")]
        for row in data["entry_history"]:
            row["before"] = json.loads(row.pop("before_json"))
            after = row.pop("after_json")
            row["after"] = json.loads(after) if after is not None else None
        return data

    def restore(raw, *, apply):
        backup = _decode_backup(raw)
        try:
            _validate_records(backup, local_today(), categories, limit)
        except (KeyError, ValueError):
            raise HTTPException(422, "Invalid backup records") from None
        try:
            with db() as connection:
                connection.execute("BEGIN IMMEDIATE" if apply else "BEGIN")
                available = _is_empty(connection)
                if apply:
                    if not available:
                        raise HTTPException(409, "Restore requires an empty database")
                    _insert_records(connection, backup)
        except sqlite3.IntegrityError:
            raise HTTPException(422, "Invalid backup records") from None
        return {
            "schema_version": backup.schema_version,
            "currency": backup.currency,
            "counts": {table: len(getattr(backup, table)) for table in TABLES},
            "can_restore": available and not apply,
        }

    @app.post("/api/restore/preview")
    async def preview(request: Request):
        return await run_in_threadpool(restore, await _read_json(request), apply=False)

    @app.post("/api/restore")
    async def apply_restore(request: Request):
        return await run_in_threadpool(restore, await _read_json(request), apply=True)
