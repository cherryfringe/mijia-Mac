#!/usr/bin/env python3
"""Extract Xiaomi miIO tokens from a local backup/database file.

The macOS app sends only a user-selected path and an optional Android-backup
password over stdin. Tokens are returned in the short-lived JSON response and
are written to the macOS Keychain by the app; this bridge never stores them.
"""

from __future__ import annotations

import json
import logging
import os
import sys
import tempfile
from typing import Any, Dict, List, Optional


def _text(value: Any) -> str:
    return "" if value is None else str(value)


def _record(device: Any) -> Dict[str, str]:
    return {
        "name": _text(getattr(device, "name", "")),
        "model": _text(getattr(device, "model", "")),
        "ip": _text(getattr(device, "ip", "")),
        "token": _text(getattr(device, "token", "")),
        "mac": _text(getattr(device, "mac", "")),
    }


def _read_database(path: str) -> List[Dict[str, str]]:
    from miio.extract_tokens import BackupDatabaseReader

    reader = BackupDatabaseReader()
    return [_record(device) for device in reader.read_tokens(path)]


def _read_android_backup(path: str, password: Optional[str]) -> List[Dict[str, str]]:
    from android_backup import AndroidBackup
    from miio.extract_tokens import BackupDatabaseReader

    database_path: Optional[str] = None
    reader = BackupDatabaseReader()
    try:
        with AndroidBackup(path, stream=False) as backup:
            archive = backup.read_data(password)
            member = archive.extractfile("apps/com.xiaomi.smarthome/db/miio2.db")
            if member is None:
                raise FileNotFoundError("米家数据库不在此 Android 备份中")
            with tempfile.NamedTemporaryFile(prefix="mijia-miio-", suffix=".db", delete=False) as temp:
                temp.write(member.read())
                database_path = temp.name
        return [_record(device) for device in reader.read_tokens(database_path)]
    finally:
        if database_path:
            try:
                os.unlink(database_path)
            except OSError:
                pass


def main() -> int:
    try:
        request = json.load(sys.stdin)
        path = _text(request.get("path"))
        if not path or not os.path.isfile(path):
            raise FileNotFoundError("所选文件不存在或不是普通文件")

        password_value = request.get("password")
        password = None if password_value in (None, "") else _text(password_value)
        if path.lower().endswith(".ab"):
            devices = _read_android_backup(path, password)
        else:
            devices = _read_database(path)

        print(json.dumps({"ok": True, "devices": devices}, ensure_ascii=False))
        return 0
    except Exception as error:
        # Do not include exception text: backup parsers can echo paths or
        # database content. The app shows a generic actionable message.
        print(json.dumps({"ok": False, "error": type(error).__name__}, ensure_ascii=False))
        return 1


if __name__ == "__main__":
    logging.disable(logging.CRITICAL)
    raise SystemExit(main())
