#!/usr/bin/env python3
"""
Plan A: Monthly manual OTA flight-code updater using Gemini API.

Designed to stay safely inside Gemini free-tier rate limits:
- Splits commercial flights into batches (default: 20 flights/batch)
- Waits `delay_seconds` (default: 10s) between batches
- Retries gracefully on HTTP 429/503 and falls back across Flash models
- Validates time formats strictly so malformed AI output never corrupts JSON
- Writes a Markdown diff summary for GitHub Pull Request human review
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import pathlib
import re
import sys
import time
import urllib.error
import urllib.request
from typing import Any

DEFAULT_OTA_PATH = pathlib.Path("web/data/flight_codes.json")
DEFAULT_ASSET_PATH = pathlib.Path("assets/default_flight_codes.json")
DEFAULT_SUMMARY_PATH = pathlib.Path("ota_update_summary.md")

MODEL_CHAIN = [
    "gemini-2.5-flash",
    "gemini-2.0-flash",
    "gemini-2.5-flash-lite",
]

TIME_RE = re.compile(r"^\d{2}:\d{2}(\([+-][12]\))?$")
UPDATABLE_FIELDS = (
    "start_time",
    "end_time",
    "duration",
    "origin_terminal",
    "destination_terminal",
    "notes",
)


def is_commercial_flight(entry: dict[str, Any]) -> bool:
    if entry.get("is_all_day"):
        return False
    origin = str(entry.get("origin") or "").strip()
    dest = str(entry.get("destination") or "").strip()
    code = str(entry.get("code") or "").strip().upper()
    return bool(code and origin and dest)


def validate_time_value(value: str) -> bool:
    return bool(TIME_RE.match(value.strip()))


def build_batch_prompt(batch: list[dict[str, Any]], season: str) -> str:
    compact = [
        {
            "code": item.get("code", ""),
            "airline": item.get("airline", ""),
            "origin": item.get("origin", ""),
            "origin_terminal": item.get("origin_terminal", ""),
            "destination": item.get("destination", ""),
            "destination_terminal": item.get("destination_terminal", ""),
            "start_time": item.get("start_time", ""),
            "end_time": item.get("end_time", ""),
            "duration": item.get("duration", ""),
            "notes": item.get("notes", ""),
        }
        for item in batch
    ]
    today = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%d")
    season_hint = f"（目標季別：{season}）" if season else ""
    return (
        f"今天是 {today}{season_hint}。請查核以下航班目前的最新時刻表、航廈與主要執飛機型。\n"
        "請只回傳「確定有異動」的航班（若時間、航廈、機型都與輸入一致，或查無可靠公開資料，請不要列入）。\n"
        "格式規範：\n"
        "1. 僅回傳純 JSON 陣列（不要加 markdown 圍欄以外的說明文字），若全部無異動請回傳 []。\n"
        "2. 每筆物件只包含：\n"
        '   {"code": "JX800", "start_time": "08:30", "end_time": "12:40", "duration": "3小時10分鐘", '
        '"origin_terminal": "1", "destination_terminal": "2", "notes": "機型：A350-900｜...", "reason": "夏季班表調整"}\n'
        "3. start_time 與 end_time 必須為 24 小時制 HH:MM，跨日可加 (+1) 或 (+2)（例如 05:40(+2)）。\n"
        "4. 只填寫有變動且確定正確的欄位，沒有變動的欄位可省略。\n\n"
        f"待查核航班清單：\n{json.dumps(compact, ensure_ascii=False)}"
    )


def extract_json_array(text: str) -> list[dict[str, Any]]:
    cleaned = text.strip()
    fence = re.search(r"```(?:json)?\s*([\s\S]*?)```", cleaned)
    if fence:
        cleaned = fence.group(1).strip()
    start = cleaned.find("[")
    end = cleaned.rfind("]")
    if start == -1 or end == -1 or end < start:
        return []
    parsed = json.loads(cleaned[start : end + 1])
    if not isinstance(parsed, list):
        return []
    return [item for item in parsed if isinstance(item, dict)]


def call_gemini(
    api_key: str,
    prompt: str,
    use_google_search: bool,
    timeout: int = 60,
) -> list[dict[str, Any]]:
    last_error: Exception | None = None
    search_modes = [True, False] if use_google_search else [False]

    for model in MODEL_CHAIN:
        for with_search in search_modes:
            url = (
                f"https://generativelanguage.googleapis.com/v1beta/models/"
                f"{model}:generateContent?key={api_key}"
            )
            payload: dict[str, Any] = {
                "contents": [{"parts": [{"text": prompt}]}],
                "generationConfig": {"temperature": 0.1},
            }
            if with_search:
                payload["tools"] = [{"google_search": {}}]

            data = json.dumps(payload).encode("utf-8")
            req = urllib.request.Request(
                url,
                data=data,
                headers={"Content-Type": "application/json"},
                method="POST",
            )

            for attempt in range(2):
                try:
                    with urllib.request.urlopen(req, timeout=timeout) as resp:
                        body = json.loads(resp.read().decode("utf-8"))
                    candidates = body.get("candidates") or []
                    if not candidates:
                        return []
                    parts = (candidates[0].get("content") or {}).get("parts") or []
                    text = "\n".join(
                        p.get("text", "") for p in parts if isinstance(p, dict)
                    )
                    return extract_json_array(text)
                except urllib.error.HTTPError as e:
                    err_body = ""
                    try:
                        err_body = e.read().decode("utf-8", errors="ignore")[:300]
                    except Exception:
                        pass
                    last_error = RuntimeError(
                        f"{model} (search={with_search}) HTTP {e.code}: {err_body}"
                    )
                    if e.code in (429, 503):
                        if attempt == 0:
                            print(
                                f"  [rate-limit] {model} HTTP {e.code}, waiting 15s before retry...",
                                file=sys.stderr,
                            )
                            time.sleep(15)
                            continue
                        break  # Try without search or next model
                    if e.code == 404:
                        break  # Try next model
                    break
                except Exception as e:
                    last_error = e
                    break

    raise RuntimeError(f"All Gemini models failed for batch: {last_error}")


def apply_verified_updates(
    codes: list[dict[str, Any]],
    suggestions: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    by_code = {
        str(item.get("code") or "").strip().upper(): item for item in codes
    }
    changes: list[dict[str, Any]] = []

    for suggestion in suggestions:
        code_key = str(suggestion.get("code") or "").strip().upper()
        if not code_key or code_key not in by_code:
            continue
        target = by_code[code_key]
        field_diffs: list[tuple[str, str, str]] = []

        for field in UPDATABLE_FIELDS:
            if field not in suggestion:
                continue
            raw_new = suggestion[field]
            if raw_new is None:
                continue
            new_val = str(raw_new).strip()
            if not new_val:
                continue
            if field in ("start_time", "end_time") and not validate_time_value(new_val):
                print(
                    f"  [skip invalid time] {code_key}.{field} = {new_val!r}",
                    file=sys.stderr,
                )
                continue
            old_val = str(target.get(field) or "").strip()
            if new_val != old_val:
                target[field] = new_val
                field_diffs.append((field, old_val, new_val))

        if field_diffs:
            changes.append(
                {
                    "code": code_key,
                    "route": f"{target.get('origin', '')} → {target.get('destination', '')}",
                    "diffs": field_diffs,
                    "reason": str(suggestion.get("reason") or "").strip(),
                }
            )

    return changes


def render_summary_markdown(
    old_version: int,
    new_version: int,
    season: str,
    checked_count: int,
    changes: list[dict[str, Any]],
) -> str:
    lines = [
        f"## ✈️ 航班代碼庫每月定期核對報告（v{old_version} → v{new_version}）",
        "",
        f"- **季別標記**：`{season or '未指定'}`",
        f"- **核對航班數**：{checked_count} 班",
        f"- **偵測到異動**：{len(changes)} 班",
        "",
    ]
    if not changes:
        lines.append("本次核對未發現航班時刻、航廈或機型異動。")
        return "\n".join(lines) + "\n"

    lines.extend(
        [
            "### 異動明細（請人工確認後再 Merge）",
            "",
            "| 航班 | 航線 | 欄位 | 舊值 | 新值 | 備註 |",
            "| :--- | :--- | :--- | :--- | :--- | :--- |",
        ]
    )
    for ch in changes:
        reason = ch["reason"].replace("|", "／")
        for idx, (field, old_v, new_v) in enumerate(ch["diffs"]):
            code_col = ch["code"] if idx == 0 else ""
            route_col = ch["route"] if idx == 0 else ""
            reason_col = reason if idx == 0 else ""
            lines.append(
                f"| `{code_col}` | {route_col} | `{field}` | {old_v or '—'} | **{new_v}** | {reason_col} |"
            )

    lines.extend(
        [
            "",
            "> Merge 此 PR 後，GitHub Pages 會自動發佈新版 `data/flight_codes.json`，所有 iOS / Android / Web 裝置將在下次開啟（或手動點「檢查更新」）時自動套用，且會保留使用者自訂的代碼。",
        ]
    )
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description="Update SkyWorker OTA flight codes via Gemini")
    parser.add_argument("--ota-path", type=pathlib.Path, default=DEFAULT_OTA_PATH)
    parser.add_argument("--asset-path", type=pathlib.Path, default=DEFAULT_ASSET_PATH)
    parser.add_argument("--summary-path", type=pathlib.Path, default=DEFAULT_SUMMARY_PATH)
    parser.add_argument("--season", default="", help="Optional season label, e.g. 2027-S")
    parser.add_argument("--batch-size", type=int, default=20)
    parser.add_argument("--delay-seconds", type=int, default=10)
    parser.add_argument("--no-google-search", action="store_true")
    parser.add_argument("--sync-bundled-asset", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    api_key = os.environ.get("GEMINI_API_KEY", "").strip()
    if not api_key:
        print(
            "ERROR: GEMINI_API_KEY secret is not set. Please add it in GitHub Repo Settings -> Secrets and variables -> Actions.",
            file=sys.stderr,
        )
        return 2

    manifest = json.loads(args.ota_path.read_text(encoding="utf-8"))
    codes: list[dict[str, Any]] = manifest.get("codes", [])
    if len(codes) < 10:
        print(f"ERROR: Unexpectedly small flight code list ({len(codes)}).", file=sys.stderr)
        return 1

    old_version = int(manifest.get("version") or 0)
    season = args.season.strip() or str(manifest.get("season") or "")
    commercial = [c for c in codes if is_commercial_flight(c)]
    batch_size = max(5, min(args.batch_size, 30))
    delay_seconds = max(0, args.delay_seconds)
    total_batches = (len(commercial) + batch_size - 1) // batch_size

    print(
        f"Checking {len(commercial)} commercial flights in {total_batches} batches "
        f"(batch_size={batch_size}, delay={delay_seconds}s, search={not args.no_google_search})..."
    )

    all_suggestions: list[dict[str, Any]] = []
    for idx in range(total_batches):
        start = idx * batch_size
        batch = commercial[start : start + batch_size]
        print(f"[Batch {idx + 1}/{total_batches}] Checking {len(batch)} flights...")
        prompt = build_batch_prompt(batch, season)
        try:
            suggestions = call_gemini(
                api_key=api_key,
                prompt=prompt,
                use_google_search=not args.no_google_search,
            )
            print(f"  -> {len(suggestions)} suggested updates")
            all_suggestions.extend(suggestions)
        except Exception as e:
            print(f"  -> Batch {idx + 1} failed (continuing safely): {e}", file=sys.stderr)

        if idx < total_batches - 1 and delay_seconds > 0:
            print(f"  Waiting {delay_seconds}s to respect Gemini free-tier rate limits...")
            time.sleep(delay_seconds)

    changes = apply_verified_updates(codes, all_suggestions)
    today_ver = int(dt.datetime.now(dt.timezone.utc).strftime("%Y%m%d"))
    new_version = max(today_ver, old_version + 1) if changes else old_version

    summary_md = render_summary_markdown(
        old_version=old_version,
        new_version=new_version,
        season=season,
        checked_count=len(commercial),
        changes=changes,
    )
    args.summary_path.write_text(summary_md, encoding="utf-8")
    print("\n" + summary_md)

    if args.dry_run:
        print("[dry-run] No JSON files modified.")
        return 0

    if not changes:
        print("No flight changes detected; leaving JSON untouched.")
        return 0

    manifest["version"] = new_version
    manifest["season"] = season
    manifest["updatedAt"] = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    manifest["codes"] = codes
    args.ota_path.write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"Updated {args.ota_path} to version {new_version} ({len(changes)} flights changed).")

    if args.sync_bundled_asset:
        args.asset_path.write_text(
            json.dumps(codes, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        print(f"Synced bundled asset {args.asset_path}.")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
