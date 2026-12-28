#!/usr/bin/env python3
"""
Collects daily Starlux (JX) actual departure/arrival records from Taiwan MOTC
TDX official Air FIDS API (TPE & RMQ) and merges them into monthly static JSON
files under `web/data/flight_status/YYYY-MM.json` for shared client reads.

Supports 100+ concurrent SkyWorker users at $0 cost:
- Only 4 TDX API calls per run (TPE/RMQ Departure + Arrival, filtered to JX)
- Clients read the static monthly JSON from GitHub Pages with zero API keys
"""

from __future__ import annotations

import argparse
import datetime as dt
import gzip
import json
import os
import pathlib
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

TDX_TOKEN_URL = (
    "https://tdx.transportdata.tw/auth/realms/TDXConnect/protocol/openid-connect/token"
)
TDX_FIDS_BASE = "https://tdx.transportdata.tw/api/basic/v2/Air/FIDS/Airport"
DEFAULT_OUTPUT_DIR = pathlib.Path("web/data/flight_status")
DEFAULT_SUMMARY_PATH = pathlib.Path("tdx_status_summary.md")
DEFAULT_AIRPORTS = ("TPE", "RMQ")
STARLUX_IATA = "JX"

AIRCRAFT_MAP = {
    "A359": "A350-900",
    "A35K": "A350-1000",
    "A339": "A330-900neo",
    "A21N": "A321neo",
    "359": "A350-900",
    "351": "A350-1000",
    "339": "A330-900neo",
    "32Q": "A321neo",
}


def normalize_starlux_code(airline_id: str, raw_number: str) -> str:
    airline = (airline_id or STARLUX_IATA).strip().upper()
    num = re.sub(r"\s+", "", (raw_number or "").strip().upper())
    if num.startswith(airline):
        num = num[len(airline) :]
    digits = re.sub(r"\D", "", num)
    if not digits:
        return ""
    # Pad Starlux flight numbers to 3 digits (e.g., "1" -> "JX001", "800" -> "JX800")
    padded = str(int(digits)).zfill(3)
    return f"{airline}{padded}"


def normalize_aircraft(raw: str) -> str:
    cleaned = (raw or "").strip().upper()
    if not cleaned:
        return ""
    return AIRCRAFT_MAP.get(cleaned, cleaned)


def parse_tdx_datetime(raw: str) -> dt.datetime | None:
    text = (raw or "").strip()
    if not text:
        return None
    text = text.replace(" ", "T")
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        parsed = dt.datetime.fromisoformat(text)
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=dt.timezone(dt.timedelta(hours=8)))
        return parsed
    except ValueError:
        return None


def classify_tdx_status(
    direction: str,
    remark: str,
    actual_dt: dt.datetime | None,
    delay_min: int | None,
) -> str:
    r = (remark or "").strip().upper()
    if any(k in r for k in ("CANCEL", "取消")):
        return "cancelled"
    if actual_dt is not None:
        return "arrived" if direction == "Arrival" else "departed"
    if any(k in r for k in ("ARRIVED", "已到", "抵達", "到達")):
        return "arrived"
    if any(k in r for k in ("DEPARTED", "已離", "已飛", "起飛")):
        return "departed"
    if (delay_min is not None and delay_min > 15) or any(
        k in r for k in ("DELAY", "延誤", "時間更改")
    ):
        return "delayed"
    return "scheduled"


def get_tdx_access_token(client_id: str, client_secret: str, timeout: int = 20) -> str:
    body = urllib.parse.urlencode(
        {
            "grant_type": "client_credentials",
            "client_id": client_id,
            "client_secret": client_secret,
        }
    ).encode("utf-8")
    req = urllib.request.Request(
        TDX_TOKEN_URL,
        data=body,
        headers={
            "Content-Type": "application/x-www-form-urlencoded",
            "User-Agent": "SkyWorker-TDX-Collector/1.0",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    token = str(data.get("access_token") or "").strip()
    if not token:
        raise RuntimeError(f"TDX token response missing access_token: {data}")
    return token


def fetch_tdx_fids(
    access_token: str,
    direction: str,
    airport: str,
    airline_iata: str = STARLUX_IATA,
    timeout: int = 30,
) -> list[dict[str, Any]]:
    params = urllib.parse.urlencode(
        {
            "$filter": f"AirlineID eq '{airline_iata}'",
            "$format": "JSON",
        }
    )
    url = f"{TDX_FIDS_BASE}/{direction}/{airport}?{params}"
    req = urllib.request.Request(
        url,
        headers={
            "Authorization": f"Bearer {access_token}",
            "Accept": "application/json",
            "Accept-Encoding": "gzip",
            "User-Agent": "SkyWorker-TDX-Collector/1.0",
        },
        method="GET",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read()
        if resp.headers.get("Content-Encoding", "").lower() == "gzip":
            raw = gzip.decompress(raw)
        parsed = json.loads(raw.decode("utf-8"))
    if isinstance(parsed, list):
        return [item for item in parsed if isinstance(item, dict)]
    return []


def parse_tdx_fids_records(
    records: list[dict[str, Any]],
    direction: str,
    airport: str,
    airline_iata: str = STARLUX_IATA,
) -> list[dict[str, Any]]:
    """Normalizes TDX Departure/Arrival FIDS items into compact status records."""
    out: list[dict[str, Any]] = []
    airport_upper = airport.strip().upper()
    airline_upper = airline_iata.strip().upper()

    for item in records:
        if str(item.get("AirlineID") or "").strip().upper() != airline_upper:
            continue
        code = normalize_starlux_code(airline_upper, str(item.get("FlightNumber") or ""))
        if not code:
            continue

        flight_date = str(item.get("FlightDate") or "").strip()[:10]
        if not re.match(r"^\d{4}-\d{2}-\d{2}$", flight_date):
            continue

        origin = str(item.get("DepartureAirportID") or "").strip().upper()
        dest = str(item.get("ArrivalAirportID") or "").strip().upper()
        if direction == "Departure" and not origin:
            origin = airport_upper
        if direction == "Arrival" and not dest:
            dest = airport_upper

        if direction == "Departure":
            sched_raw = str(item.get("ScheduleDepartureTime") or "").strip()
            actual_raw = str(item.get("ActualDepartureTime") or "").strip()
            est_raw = str(item.get("EstimatedDepartureTime") or "").strip()
            remark = str(item.get("DepartureRemark") or "").strip()
        else:
            sched_raw = str(item.get("ScheduleArrivalTime") or "").strip()
            actual_raw = str(item.get("ActualArrivalTime") or "").strip()
            est_raw = str(item.get("EstimatedArrivalTime") or "").strip()
            remark = str(item.get("ArrivalRemark") or "").strip()

        sched_dt = parse_tdx_datetime(sched_raw)
        actual_dt = parse_tdx_datetime(actual_raw)
        est_dt = parse_tdx_datetime(est_raw)

        delay_min: int | None = None
        if sched_dt is not None and actual_dt is not None:
            diff = int(round((actual_dt - sched_dt).total_seconds() / 60))
            if -120 <= diff <= 1440:
                delay_min = diff
        elif sched_dt is not None and est_dt is not None:
            diff = int(round((est_dt - sched_dt).total_seconds() / 60))
            if -120 <= diff <= 1440:
                delay_min = diff

        status = classify_tdx_status(direction, remark, actual_dt, delay_min)
        aircraft = normalize_aircraft(str(item.get("AircraftType") or ""))

        rec: dict[str, Any] = {
            "date": flight_date,
            "code": code,
            "origin": origin,
            "destination": dest,
            "status": status,
        }
        if direction == "Departure":
            if sched_raw:
                rec["schedDep"] = sched_raw
            if actual_raw:
                rec["actDep"] = actual_raw
        else:
            if sched_raw:
                rec["schedArr"] = sched_raw
            if actual_raw:
                rec["actArr"] = actual_raw
        if delay_min is not None:
            rec["delayMin"] = delay_min
        if remark:
            rec["remark"] = remark
        if aircraft:
            rec["aircraft"] = aircraft

        out.append(rec)

    return out


def merge_records_into_month_store(
    existing_flights: dict[str, dict[str, Any]],
    new_records: list[dict[str, Any]],
) -> tuple[dict[str, dict[str, Any]], list[dict[str, Any]]]:
    """Merges new FIDS records into a month map keyed by 'YYYY-MM-DD|JX800'.

    Returns `(ordered_flights, changed_items)` where each changed item has
    `{"action": "added" | "updated", "record": <merged_dict>}`.
    """
    merged = {k: dict(v) for k, v in existing_flights.items()}
    changed_actions: dict[str, str] = {}

    status_rank = {
        "scheduled": 1,
        "delayed": 2,
        "departed": 3,
        "arrived": 4,
        "cancelled": 5,
    }

    for rec in new_records:
        key = f"{rec['date']}|{rec['code']}"
        prev = merged.get(key)
        if prev is None:
            merged[key] = dict(rec)
            changed_actions.setdefault(key, "added")
            continue

        updated = dict(prev)
        for field in (
            "origin",
            "destination",
            "schedDep",
            "actDep",
            "schedArr",
            "actArr",
            "remark",
            "aircraft",
        ):
            val = rec.get(field)
            if val:
                updated[field] = val

        # Update delayMin whenever new actual time is present or delayMin was unset
        if "delayMin" in rec and (
            rec.get("actDep") or rec.get("actArr") or "delayMin" not in updated
        ):
            updated["delayMin"] = rec["delayMin"]

        # Never downgrade status from arrived/departed back to scheduled
        prev_rank = status_rank.get(str(prev.get("status") or ""), 0)
        new_rank = status_rank.get(str(rec.get("status") or ""), 0)
        if new_rank >= prev_rank:
            updated["status"] = rec["status"]

        if updated != prev:
            merged[key] = updated
            if key not in existing_flights:
                changed_actions[key] = "added"
            else:
                changed_actions[key] = "updated"

    # Keep deterministic key ordering for minimal git diffs
    ordered = {k: merged[k] for k in sorted(merged.keys())}
    changed_items = [
        {"action": action, "record": ordered[k]}
        for k, action in changed_actions.items()
        if k in ordered
    ]
    return ordered, changed_items


def _short_time_str(raw: str) -> str:
    text = (raw or "").strip()
    if not text:
        return ""
    m = re.search(r"(\d{2}:\d{2})", text)
    return m.group(1) if m else text


def _format_delay_cell(delay_min: Any) -> str:
    if not isinstance(delay_min, (int, float)):
        return "—"
    val = int(delay_min)
    if val > 15:
        return f"🔴 **+{val} 分**"
    if val > 0:
        return f"🟡 +{val} 分"
    if val == 0:
        return "🟢 0 分"
    return f"🟢 {val} 分"


def render_changed_flights_table(
    month_label: str,
    changed_items: list[dict[str, Any]],
) -> list[str]:
    """Renders a GitHub Summary Markdown table sorted by delayMin descending."""
    if not changed_items:
        return [f"### 📋 `{month_label}.json` 本次無新增或修改紀錄", ""]

    sorted_items = sorted(
        changed_items,
        key=lambda item: (
            -(
                int(item["record"]["delayMin"])
                if isinstance(item["record"].get("delayMin"), (int, float))
                else -999999
            ),
            str(item["record"].get("date") or ""),
            str(item["record"].get("code") or ""),
        ),
    )

    added_cnt = sum(1 for i in changed_items if i["action"] == "added")
    updated_cnt = len(changed_items) - added_cnt

    lines = [
        f"### 📋 `{month_label}.json` 本次異動明細（新增 {added_cnt} 筆／修改 {updated_cnt} 筆，依 Delay 由高到低排序）",
        "",
        "| 異動 | 日期 | 航班 | 航線 | 表定 | 實際 | Delay | 狀態／備註 | 機型 |",
        "| :---: | :--- | :--- | :--- | :---: | :---: | :---: | :--- | :--- |",
    ]
    for item in sorted_items:
        rec = item["record"]
        action_badge = "🆕 新增" if item["action"] == "added" else "✏️ 修改"
        date_str = str(rec.get("date") or "")
        code_str = str(rec.get("code") or "")
        route_str = f"{rec.get('origin', '')} → {rec.get('destination', '')}"

        # Show departure or arrival scheduled/actual time cleanly
        sched_dep = _short_time_str(str(rec.get("schedDep") or ""))
        act_dep = _short_time_str(str(rec.get("actDep") or ""))
        sched_arr = _short_time_str(str(rec.get("schedArr") or ""))
        act_arr = _short_time_str(str(rec.get("actArr") or ""))

        if sched_dep or act_dep:
            sched_col = f"出發 {sched_dep}" if sched_dep else "—"
            act_col = f"出發 {act_dep}" if act_dep else "—"
        elif sched_arr or act_arr:
            sched_col = f"抵達 {sched_arr}" if sched_arr else "—"
            act_col = f"抵達 {act_arr}" if act_arr else "—"
        else:
            sched_col = "—"
            act_col = "—"

        delay_col = _format_delay_cell(rec.get("delayMin"))
        status_raw = str(rec.get("status") or "")
        remark_raw = str(rec.get("remark") or "").replace("|", "／")
        status_col = f"{status_raw} ({remark_raw})" if remark_raw else status_raw
        aircraft_col = str(rec.get("aircraft") or "—")

        lines.append(
            f"| {action_badge} | {date_str} | `{code_str}` | {route_str} | {sched_col} | {act_col} | {delay_col} | {status_col} | {aircraft_col} |"
        )

    lines.append("")
    return lines


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Collect Taiwan MOTC TDX Starlux actual flight status into monthly JSON"
    )
    parser.add_argument("--output-dir", type=pathlib.Path, default=DEFAULT_OUTPUT_DIR)
    parser.add_argument("--summary-path", type=pathlib.Path, default=DEFAULT_SUMMARY_PATH)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    client_id = os.environ.get("TDX_CLIENT_ID", "").strip()
    client_secret = os.environ.get("TDX_CLIENT_SECRET", "").strip()
    if not client_id or not client_secret:
        print(
            "ERROR: 尚未設定 TDX_CLIENT_ID 或 TDX_CLIENT_SECRET Secret。\n"
            "請先於台灣交通部 TDX 平台 (https://tdx.transportdata.tw/) 免費註冊會員並取得 API 金鑰，"
            "再加入 GitHub Repository Secrets。",
            file=sys.stderr,
        )
        return 2

    token = get_tdx_access_token(client_id, client_secret)
    all_records: list[dict[str, Any]] = []

    for airport in DEFAULT_AIRPORTS:
        for direction in ("Departure", "Arrival"):
            try:
                raw_items = fetch_tdx_fids(token, direction=direction, airport=airport)
                parsed = parse_tdx_fids_records(
                    raw_items, direction=direction, airport=airport
                )
                all_records.extend(parsed)
                print(
                    f"  [TDX] {airport} {direction} -> {len(parsed)} {STARLUX_IATA} flights",
                    flush=True,
                )
            except urllib.error.HTTPError as e:
                body = e.read().decode("utf-8", errors="ignore")[:250]
                print(
                    f"  [warn] TDX {airport} {direction} HTTP {e.code}: {body}",
                    file=sys.stderr,
                    flush=True,
                )

    if not all_records:
        print("No Starlux FIDS records returned from TDX.", flush=True)
        return 0

    # Group records by YYYY-MM
    by_month: dict[str, list[dict[str, Any]]] = {}
    for rec in all_records:
        ym = rec["date"][:7]
        by_month.setdefault(ym, []).append(rec)

    args.output_dir.mkdir(parents=True, exist_ok=True)
    now_utc = dt.datetime.now(dt.timezone.utc)
    now_iso = now_utc.strftime("%Y-%m-%dT%H:%M:%SZ")
    now_tw = (now_utc + dt.timedelta(hours=8)).strftime("%Y-%m-%d %H:%M (UTC+8)")
    summary_lines = [
        "## 🛫 TDX 星宇實際起降紀錄同步報告",
        "",
        f"- **同步時間**：`{now_tw}`（UTC `{now_iso}`）",
        f"- **本次抓回航班筆數**：{len(all_records)} 筆（TPE / RMQ）",
        "",
    ]

    total_changed = 0
    detail_sections: list[str] = []
    for ym, recs in sorted(by_month.items()):
        month_file = args.output_dir / f"{ym}.json"
        existing_flights: dict[str, dict[str, Any]] = {}
        if month_file.exists():
            try:
                existing_doc = json.loads(month_file.read_text(encoding="utf-8"))
                raw_flights = existing_doc.get("flights")
                if isinstance(raw_flights, dict):
                    existing_flights = raw_flights
            except Exception:
                existing_flights = {}

        merged_flights, changed_items = merge_records_into_month_store(
            existing_flights, recs
        )
        changed = len(changed_items)
        added_cnt = sum(1 for i in changed_items if i["action"] == "added")
        updated_cnt = changed - added_cnt
        total_changed += changed
        summary_lines.append(
            f"- **`{ym}.json`**：累計 {len(merged_flights)} 筆航班紀錄（本次新增 {added_cnt} 筆／修改 {updated_cnt} 筆）"
        )
        detail_sections.extend(render_changed_flights_table(ym, changed_items))

        if not args.dry_run and changed > 0:
            doc = {
                "month": ym,
                "source": "TDX (MOTC Taiwan)",
                "updatedAt": now_iso,
                "flights": merged_flights,
            }
            month_file.write_text(
                json.dumps(doc, ensure_ascii=False, indent=2) + "\n",
                encoding="utf-8",
            )

    summary_lines.append("")
    summary_lines.extend(detail_sections)

    summary_text = "\n".join(summary_lines) + "\n"
    args.summary_path.write_text(summary_text, encoding="utf-8")
    print("\n" + summary_text, flush=True)

    if args.dry_run:
        print("[dry-run] No files written.")
    elif total_changed == 0:
        print("No changes to monthly flight status files.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
