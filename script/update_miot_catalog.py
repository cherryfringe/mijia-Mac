#!/usr/bin/env python3
"""Build the bundled released MIoT-Spec-V2 catalog.

The official instance index is small, but each full instance definition can be
several kilobytes. Each payload is compressed independently so the Swift app
can index every model and expand only the selected model at runtime.
"""

from __future__ import annotations

import argparse
import base64
import json
import sys
import urllib.parse
import urllib.request
import zlib
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

INDEX_URL = "https://miot-spec.org/miot-spec-v2/instances?status=released"
INSTANCE_URL = "https://miot-spec.org/miot-spec-v2/instance?type="
USER_AGENT = "MijiaLocal-MIoTCatalog/1.0"


def compress_for_apple(data: bytes) -> bytes:
    compressor = zlib.compressobj(level=9, method=zlib.DEFLATED, wbits=-15)
    return compressor.compress(data) + compressor.flush()


def fetch_json(url: str) -> object:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.loads(response.read())


def fetch_entry(item: dict[str, object], attempts: int = 3) -> dict[str, object]:
    type_name = str(item["type"])
    url = INSTANCE_URL + urllib.parse.quote(type_name, safe="")
    last_error: Exception | None = None
    for _ in range(attempts):
        try:
            spec = fetch_json(url)
            compact = json.dumps(spec, ensure_ascii=False, separators=(",", ":")).encode()
            payload = base64.b64encode(compress_for_apple(compact)).decode("ascii")
            return {
                "model": str(item["model"]),
                "type": type_name,
                "version": int(item.get("version", 0)),
                "timestamp": int(item.get("ts", 0)),
                "payload": payload,
            }
        except Exception as error:
            last_error = error
    raise RuntimeError(f"{type_name}: {last_error}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output",
        default="Resources/miot-catalog.json.zlib",
        help="output catalog path",
    )
    parser.add_argument("--workers", type=int, default=20)
    args = parser.parse_args()

    root = fetch_json(INDEX_URL)
    if not isinstance(root, dict) or not isinstance(root.get("instances"), list):
        raise RuntimeError("official MIoT instance index has an unexpected shape")

    # Keep the newest published version for each model. The MIoT contract
    # requires higher versions to contain lower-version definitions, and this
    # avoids bundling duplicate payloads for common models.
    latest: dict[str, dict[str, object]] = {}
    for raw in root["instances"]:
        if not isinstance(raw, dict):
            continue
        model = str(raw.get("model", "")).strip().lower()
        type_name = str(raw.get("type", "")).strip()
        if not model or not type_name:
            continue
        candidate = {
            "model": model,
            "type": type_name,
            "version": int(raw.get("version", 0)),
            "ts": int(raw.get("ts", 0)),
        }
        current = latest.get(model)
        candidate_key = (
            int(candidate["version"]),
            int(candidate["ts"]),
            str(candidate["type"]),
        )
        current_key = (
            int(current["version"]),
            int(current["ts"]),
            str(current["type"]),
        ) if current is not None else None
        if current is None or candidate_key > current_key:
            latest[model] = candidate

    items = sorted(latest.values(), key=lambda item: (str(item["model"]), str(item["type"])))
    print(f"Fetching {len(items)} released MIoT models...", file=sys.stderr)
    entries: list[dict[str, object]] = []
    failures: list[str] = []
    with ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
        futures = {pool.submit(fetch_entry, item): item for item in items}
        for index, future in enumerate(as_completed(futures), start=1):
            item = futures[future]
            try:
                entries.append(future.result())
            except Exception as error:
                failures.append(str(error))
            if index % 250 == 0 or index == len(items):
                print(f"  {index}/{len(items)}", file=sys.stderr)

    if failures:
        preview = "\n".join(failures[:10])
        raise RuntimeError(f"{len(failures)} MIoT models failed:\n{preview}")

    entries.sort(key=lambda item: (str(item["model"]), str(item["type"])))
    catalog = {
        "schemaVersion": 1,
        "source": INDEX_URL,
        "instances": entries,
    }
    compact = json.dumps(catalog, ensure_ascii=False, separators=(",", ":")).encode()
    encoded = compress_for_apple(compact)
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(encoded)
    print(
        f"Wrote {output} ({len(encoded):,} bytes compressed, "
        f"{len(compact):,} bytes expanded)",
        file=sys.stderr,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
