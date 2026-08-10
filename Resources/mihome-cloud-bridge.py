#!/usr/bin/env python3
"""Read Xiaomi cloud devices from an already authenticated QR session.

The macOS app owns the QR login. This small bridge only receives the temporary
session fields over stdin and reuses the Python micloud request implementation
for the device-list API, then emits one JSON object on stdout.
"""

from __future__ import annotations

import json
import sys
import time
from typing import Any, Optional

from micloud import miutils


def _text(value: Any) -> str:
    if value is None:
        return ""
    return str(value)


def _json_scalar(value: str) -> Any:
    try:
        return int(value)
    except (TypeError, ValueError):
        return value


def _usable_token(value: Any) -> bool:
    token = _text(value).strip().lower()
    if len(token) != 32 or any(character not in "0123456789abcdef" for character in token):
        return False
    return token not in {"0" * 32, "f" * 32}


def _usable_ip(value: Any) -> bool:
    ip = _text(value).strip()
    return bool(ip) and ip != "0.0.0.0"


def _merge_device(current: Optional[dict[str, str]], candidate: dict[str, str]) -> dict[str, str]:
    if current is None:
        return candidate

    merged = dict(current)
    for key in ("name", "description", "model", "locale"):
        if not _text(merged.get(key)) and _text(candidate.get(key)):
            merged[key] = candidate[key]

    if not _usable_ip(merged.get("ip")) and _usable_ip(candidate.get("ip")):
        merged["ip"] = candidate["ip"]

    current_token = _text(merged.get("token"))
    candidate_token = _text(candidate.get("token"))
    if _usable_token(candidate_token) and not _usable_token(current_token):
        merged["token"] = candidate_token
    elif not current_token and candidate_token:
        merged["token"] = candidate_token

    return merged


def _timezone() -> str:
    offset = time.strftime("%z")
    if len(offset) == 5 and offset[0] in "+-":
        return f"GMT{offset[0]}{offset[1:3]}:{offset[3:5]}"
    return "GMT+08:00"


class CloudReader:
    def __init__(self, session_data: dict[str, Any]) -> None:
        import requests

        self.user_id = _text(session_data.get("userID"))
        self.ssecurity = _text(session_data.get("ssecurity"))
        self.service_token = _text(session_data.get("serviceToken"))
        self.session = requests.Session()
        self.session.headers.update(
            {
                "Accept-Encoding": "identity",
                "x-xiaomi-protocal-flag-cli": "PROTOCAL-HTTP2",
                "content-type": "application/x-www-form-urlencoded",
                "MIOT-ENCRYPT-ALGORITHM": "ENCRYPT-RC4",
            }
        )
        self.session.cookies.update(
            {
                "userId": self.user_id,
                "yetAnotherServiceToken": self.service_token,
                "serviceToken": self.service_token,
                "locale": "en_GB",
                "timezone": _timezone(),
                "is_daylight": str(time.daylight),
                "dst_offset": str(time.localtime().tm_isdst * 60 * 60 * 1000),
                "channel": "MI_APP_STORE",
            }
        )

    def api(self, region: str, path: str, payload: dict[str, Any]) -> Any:
        host = "api.io.mi.com" if region == "cn" else f"{region}.api.io.mi.com"
        url = f"https://{host}/app{path}"
        params = {"data": json.dumps(payload, ensure_ascii=False, separators=(",", ":"))}
        nonce = miutils.gen_nonce()
        signed_nonce = miutils.signed_nonce(self.ssecurity, nonce)
        encoded = miutils.generate_enc_params(
            url, "POST", signed_nonce, nonce, params, self.ssecurity
        )
        response = self.session.post(url, data=encoded, timeout=20)
        if response.status_code != 200:
            raise RuntimeError(f"HTTP {response.status_code}")
        plaintext = miutils.decrypt_rc4(
            miutils.signed_nonce(self.ssecurity, encoded["_nonce"]), response.text
        )
        result = json.loads(plaintext)
        code = result.get("code") if isinstance(result, dict) else None
        if code not in (None, 0, "0"):
            raise RuntimeError(f"API code {code}")
        return result

    def legacy_devices(self, region: str) -> list[dict[str, Any]]:
        response = self.api(
            region,
            "/home/device_list",
            {
                "getVirtualModel": True,
                "getHuamiDevices": 1,
                "get_split_device": False,
                "support_smart_home": True,
            },
        )
        return ((response or {}).get("result") or {}).get("list") or []

    def v2_devices(self, region: str) -> list[dict[str, Any]]:
        homes: list[tuple[str, str]] = []
        home_response = self.api(
            region,
            "/v2/homeroom/gethome",
            {
                "fg": True,
                "fetch_share": True,
                "fetch_share_dev": True,
                "limit": 300,
                "app_ver": 7,
            },
        )
        for home in ((home_response or {}).get("result") or {}).get("homelist") or []:
            home_id = _text(home.get("id"))
            if home_id:
                homes.append((home_id, self.user_id))

        count_response = self.api(
            region,
            "/v2/user/get_device_cnt",
            {"fetch_own": True, "fetch_share": True},
        )
        for family in (
            (((count_response or {}).get("result") or {}).get("share") or {}).get(
                "share_family"
            )
            or []
        ):
            home_id = _text(family.get("home_id"))
            owner = _text(family.get("home_owner"))
            if home_id and owner:
                homes.append((home_id, owner))

        devices: list[dict[str, Any]] = []
        seen: set[str] = set()
        for home_id, owner in homes:
            response = self.api(
                region,
                "/v2/home/home_device_list",
                {
                    "home_owner": _json_scalar(owner),
                    "home_id": _json_scalar(home_id),
                    "limit": 200,
                    "get_split_device": True,
                    "support_smart_home": True,
                },
            )
            for device in ((response or {}).get("result") or {}).get("device_info") or []:
                did = _text(device.get("did"))
                if did and did not in seen:
                    seen.add(did)
                    devices.append(device)
        return devices


def normalize(device: dict[str, Any], region: str) -> dict[str, str]:
    return {
        "id": _text(device.get("did")),
        "name": _text(device.get("name")) or "米家设备",
        "description": _text(device.get("desc") or device.get("description")),
        "model": _text(device.get("model")),
        "ip": _text(
            device.get("localip")
            or device.get("localIP")
            or device.get("local_ip")
            or device.get("ip")
        ),
        "token": _text(device.get("token")),
        "locale": region,
    }


def main() -> int:
    try:
        input_data = json.load(sys.stdin)
        reader = CloudReader(input_data)

        # The same authenticated transport is also used for MIoT status and
        # control requests. Keeping this mode in the bridge avoids subtle
        # differences between requests' form encoding and the native URLSession
        # fallback while retaining the app's cloud-only design.
        if _text(input_data.get("operation")) == "api":
            region = _text(input_data.get("region")) or "cn"
            path = _text(input_data.get("path"))
            payload = input_data.get("payload")
            if not path.startswith("/") or not isinstance(payload, dict):
                raise ValueError("invalid cloud API request")
            result = reader.api(region, path, payload)
            print(json.dumps({"ok": True, "result": result}, ensure_ascii=False))
            return 0

        selected = _text(input_data.get("locale")) or "all"
        regions = ["cn", "sg", "tw", "de", "us", "ru", "i2"] if selected == "all" else [selected]

        devices_by_id: dict[str, dict[str, str]] = {}
        reports: list[str] = []
        for region in regions:
            successful_requests = 0
            region_device_ids: set[str] = set()
            legacy_rows: list[dict[str, str]] = []
            try:
                legacy_devices = reader.legacy_devices(region)
                successful_requests += 1
                legacy_rows = [normalize(device, region) for device in legacy_devices]
                for row in legacy_rows:
                    if row["id"]:
                        region_device_ids.add(row["id"])
                        devices_by_id[row["id"]] = _merge_device(
                            devices_by_id.get(row["id"]), row
                        )
            except Exception:
                pass

            # Only pay for the newer home/room calls when the legacy response
            # is absent or missing model metadata. Local IP/token availability
            # is not part of the cloud-only control decision.
            needs_richer_data = not legacy_rows or any(
                not _text(row.get("model")) for row in legacy_rows
            )
            if needs_richer_data:
                fetchers = (reader.v2_devices,)
            else:
                fetchers = ()

            for fetch in fetchers:
                try:
                    devices = fetch(region)
                    successful_requests += 1
                except Exception:
                    continue
                for device in devices:
                    row = normalize(device, region)
                    if row["id"]:
                        region_device_ids.add(row["id"])
                        devices_by_id[row["id"]] = _merge_device(
                            devices_by_id.get(row["id"]), row
                        )
            if successful_requests:
                reports.append(f"{region}: {len(region_device_ids)} 台")
            else:
                reports.append(f"{region}: 请求失败")

        rows = sorted(devices_by_id.values(), key=lambda item: item["name"])
        print(json.dumps({"ok": True, "devices": rows, "regions": reports}, ensure_ascii=False))
        return 0
    except Exception as error:  # keep stderr/stdout free of credentials
        detail = _text(error).replace("\n", " ")[:160]
        print(
            json.dumps(
                {"ok": False, "error": type(error).__name__, "detail": detail},
                ensure_ascii=False,
            )
        )
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
