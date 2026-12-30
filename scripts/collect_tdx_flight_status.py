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
    "A350-900": "A350-900",
    "A350-941": "A350-900",
    "359": "A350-900",
    "A35K": "A350-1000",
    "A350-1000": "A350-1000",
    "A350-1041": "A350-1000",
    "351": "A350-1000",
    "A339": "A330-900neo",
    "A330-900": "A330-900neo",
    "A330-900NEO": "A330-900neo",
    "A330-941": "A330-900neo",
    "339": "A330-900neo",
    "A21N": "A321neo",
    "A321NEO": "A321neo",
    "A321-252NX": "A321neo",
    "32Q": "A321neo",
}

# Starlux (JX) operating fleet allowlist — rejects bogus upstream API values
# such as "AT76" (ATR 72-600) that Starlux does not operate.
STARLUX_VALID_FLEET = {
    "A321neo",
    "A330-900neo",
    "A350-900",
    "A350-1000",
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


def normalize_aircraft(raw: str, airline_iata: str = STARLUX_IATA) -> str:
    cleaned = re.sub(r"^(Airbus|Boeing)\s+", "", (raw or "").strip(), flags=re.IGNORECASE).strip().upper()
    if not cleaned:
        return ""
    mapped = AIRCRAFT_MAP.get(cleaned, cleaned)
    if airline_iata.strip().upper() == STARLUX_IATA and mapped not in STARLUX_VALID_FLEET:
        return ""
    return mapped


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


def _fetch_airlabs_json(
    endpoint: str,
    api_key: str,
    extra_params: dict[str, str],
    timeout: int = 25,
) -> list[dict[str, Any]]:
    params = urllib.parse.urlencode(
        {
            "airline_iata": STARLUX_IATA,
            "api_key": api_key,
            **extra_params,
        }
    )
    url = f"https://airlabs.co/api/v9/{endpoint}?{params}"
    req = urllib.request.Request(
        url,
        headers={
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
        data = json.loads(raw.decode("utf-8"))
    if isinstance(data, dict) and data.get("error"):
        err_msg = data["error"].get("message") or str(data["error"])
        print(f"  [warn] AirLabs /{endpoint} ({extra_params}) error: {err_msg}", file=sys.stderr, flush=True)
        return []
    resp_list = data.get("response") if isinstance(data, dict) else []
    if isinstance(resp_list, list):
        return [x for x in resp_list if isinstance(x, dict)]
    return []


def fetch_airlabs_live_aircraft(
    api_key: str,
    today_tw: str,
) -> dict[str, str]:
    """Fetches real assigned Starlux aircraft types from AirLabs /flights
    (live airborne radar, 1 API call per run, 100% aircraft coverage for airborne
    JX flights). Free-tier /schedules omits aircraft_icao so we skip it to save quota.
    """
    live_by_code: dict[str, str] = {}
    try:
        items = _fetch_airlabs_json("flights", api_key, {})
        for item in items:
            if str(item.get("airline_iata") or "").strip().upper() != STARLUX_IATA:
                continue
            cs = str(item.get("cs_airline_iata") or "").strip().upper()
            if cs and cs != STARLUX_IATA:
                continue
            raw_flt = str(item.get("flight_iata") or item.get("flight_number") or "").strip()
            code = normalize_starlux_code(STARLUX_IATA, raw_flt)
            if not code:
                continue
            aircraft = normalize_aircraft(
                str(item.get("aircraft_icao") or item.get("model") or ""),
                airline_iata=STARLUX_IATA,
            )
            if aircraft:
                live_by_code[code] = aircraft
        print(
            f"  [AirLabs] /flights live -> {len(items)} rows, {len(live_by_code)} with valid JX aircraft",
            flush=True,
        )
    except Exception as e:
        print(f"  [warn] AirLabs /flights failed: {e}", file=sys.stderr, flush=True)
    return live_by_code


def fetch_aerodatabox_aircraft_for_date(
    rapidapi_key: str,
    target_date: dt.date,
    hub: str = "TPE",
    timeout: int = 30,
) -> list[dict[str, Any]]:
    """Fetches full 24h TPE Starlux departures + arrivals from AeroDataBox
    (2 x 12h windows = 2 API calls/day = ~60 / 200 free req/mo) to lock in
    accurate D+1 (next-day) assigned aircraft types before departure.
    """
    headers = {
        "X-RapidAPI-Key": rapidapi_key,
        "X-RapidAPI-Host": "aerodatabox.p.rapidapi.com",
        "Accept": "application/json",
        "User-Agent": "SkyWorker-TDX-Collector/1.0",
    }
    date_str = target_date.isoformat()
    windows = [
        (f"{date_str}T00:00", f"{date_str}T11:59"),
        (f"{date_str}T12:00", f"{date_str}T23:59"),
    ]
    by_key: dict[tuple[str, str], dict[str, Any]] = {}

    for w_start, w_end in windows:
        params = urllib.parse.urlencode(
            {
                "withLeg": "true",
                "direction": "Both",
                "withCancelled": "false",
                "withCodeshared": "false",
                "withCargo": "false",
                "withPrivate": "false",
            }
        )
        url = (
            f"https://aerodatabox.p.rapidapi.com/flights/airports/iata/"
            f"{hub}/{w_start}/{w_end}?{params}"
        )
        try:
            req = urllib.request.Request(url, headers=headers, method="GET")
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                raw = resp.read()
                if resp.headers.get("Content-Encoding", "").lower() == "gzip":
                    raw = gzip.decompress(raw)
                payload = json.loads(raw.decode("utf-8"))
        except urllib.error.HTTPError as e:
            body = e.read().decode("utf-8", errors="ignore")[:200]
            print(
                f"  [warn] AeroDataBox {hub} ({w_start}) HTTP {e.code}: {body}",
                file=sys.stderr,
                flush=True,
            )
            continue
        except Exception as e:
            print(
                f"  [warn] AeroDataBox {hub} ({w_start}) failed: {e}",
                file=sys.stderr,
                flush=True,
            )
            continue

        if not isinstance(payload, dict):
            continue

        for direction_key in ("departures", "arrivals"):
            for item in payload.get(direction_key) or []:
                if not isinstance(item, dict):
                    continue
                if item.get("codeshareStatus") == "IsCodeshared":
                    continue
                airline = item.get("airline") or {}
                if str(airline.get("iata") or "").strip().upper() != STARLUX_IATA:
                    continue
                code = normalize_starlux_code(
                    STARLUX_IATA, str(item.get("number") or "")
                )
                if not code:
                    continue
                aircraft = normalize_aircraft(
                    str((item.get("aircraft") or {}).get("model") or ""),
                    airline_iata=STARLUX_IATA,
                )
                if not aircraft:
                    continue

                dep = item.get("departure") or {}
                arr = item.get("arrival") or {}
                dep_iata = str((dep.get("airport") or {}).get("iata") or "").strip().upper()
                arr_iata = str((arr.get("airport") or {}).get("iata") or "").strip().upper()
                if direction_key == "departures" and not dep_iata:
                    dep_iata = hub
                if direction_key == "arrivals" and not arr_iata:
                    arr_iata = hub

                rec = by_key.get((date_str, code)) or {
                    "date": date_str,
                    "code": code,
                    "origin": dep_iata,
                    "destination": arr_iata,
                    "status": "scheduled",
                }
                rec["aircraft"] = aircraft
                if dep_iata and not rec.get("origin"):
                    rec["origin"] = dep_iata
                if arr_iata and not rec.get("destination"):
                    rec["destination"] = arr_iata
                by_key[(date_str, code)] = rec

    print(
        f"  [AeroDataBox] {hub} {date_str} -> {len(by_key)} JX flights with valid aircraft",
        flush=True,
    )
    return list(by_key.values())


def _count_existing_aircraft_for_date(output_dir: pathlib.Path, date_str: str) -> int:
    month_file = output_dir / f"{date_str[:7]}.json"
    if not month_file.exists():
        return 0
    try:
        doc = json.loads(month_file.read_text(encoding="utf-8"))
        flights = doc.get("flights")
        if not isinstance(flights, dict):
            return 0
        prefix = f"{date_str}|"
        return sum(
            1
            for k, v in flights.items()
            if k.startswith(prefix) and isinstance(v, dict) and str(v.get("aircraft") or "").strip()
        )
    except Exception:
        return 0


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Collect Taiwan MOTC TDX Starlux actual flight status into monthly JSON"
    )
    parser.add_argument("--output-dir", type=pathlib.Path, default=DEFAULT_OUTPUT_DIR)
    parser.add_argument("--summary-path", type=pathlib.Path, default=DEFAULT_SUMMARY_PATH)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument(
        "--force-aerodatabox",
        action="store_true",
        help="Force AeroDataBox aircraft lookup for today & tomorrow regardless of hour/cache",
    )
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

    now_utc = dt.datetime.now(dt.timezone.utc)
    now_iso = now_utc.strftime("%Y-%m-%dT%H:%M:%SZ")
    now_tw_dt = now_utc + dt.timedelta(hours=8)
    now_tw = now_tw_dt.strftime("%Y-%m-%d %H:%M (UTC+8)")
    today_tw_date = now_tw_dt.date()
    today_tw = today_tw_date.isoformat()
    tomorrow_tw_date = today_tw_date + dt.timedelta(days=1)
    tomorrow_tw = tomorrow_tw_date.isoformat()

    # 1. AeroDataBox D+1 (tomorrow) aircraft assignment lookup
    #    Smart 1x/day quota guard: runs at most once per day (evening >= 20:00
    #    TW time when next-day equipment is locked, or when --force-aerodatabox
    #    is passed), using only 2 calls/day (~60 / 200 free req/mo).
    adb_key = os.environ.get("AERODATABOX_RAPIDAPI_KEY", "").strip()
    adb_aircraft_count = 0
    adb_note = "未設定 `AERODATABOX_RAPIDAPI_KEY`（略過）"
    if adb_key:
        adb_targets: list[dt.date] = []
        existing_tomorrow = _count_existing_aircraft_for_date(args.output_dir, tomorrow_tw)
        if args.force_aerodatabox or (now_tw_dt.hour >= 20 and existing_tomorrow < 10):
            adb_targets.append(tomorrow_tw_date)
        if args.force_aerodatabox:
            existing_today = _count_existing_aircraft_for_date(args.output_dir, today_tw)
            if existing_today < 20:
                adb_targets.insert(0, today_tw_date)

        if adb_targets:
            adb_records: list[dict[str, Any]] = []
            for d in adb_targets:
                adb_records.extend(fetch_aerodatabox_aircraft_for_date(adb_key, d))
            adb_aircraft_map = {
                (r["date"], r["code"]): r["aircraft"]
                for r in adb_records
                if r.get("aircraft")
            }
            existing_tdx_keys = {(r["date"], r["code"]) for r in all_records}
            for rec in all_records:
                ac = adb_aircraft_map.get((rec["date"], rec["code"]))
                if ac:
                    rec["aircraft"] = ac
                    adb_aircraft_count += 1
            for r in adb_records:
                if (r["date"], r["code"]) not in existing_tdx_keys:
                    all_records.append(r)
                    adb_aircraft_count += 1
            dates_label = ", ".join(d.isoformat() for d in adb_targets)
            adb_note = f"已補齊 {adb_aircraft_count} 筆（{dates_label}）"
        else:
            adb_note = f"今日已達節流條件（明日已有 {existing_tomorrow} 筆或非晚班時段，節省免費額度）"

    # 2. AirLabs live /flights radar (1 API call/run) catches real-time
    #    same-day aircraft swaps for currently airborne JX flights.
    airlabs_key = os.environ.get("AIRLABS_API_KEY", "").strip()
    airlabs_enriched = 0
    if airlabs_key:
        live_by_code = fetch_airlabs_live_aircraft(airlabs_key, today_tw=today_tw)
        for rec in all_records:
            if rec["date"] != today_tw:
                continue
            ac = live_by_code.get(rec["code"])
            if ac:
                rec["aircraft"] = ac
                airlabs_enriched += 1
        print(
            f"  [AirLabs] Enriched {airlabs_enriched} live today TDX records with valid JX aircraft.",
            flush=True,
        )

    # Group records by YYYY-MM
    by_month: dict[str, list[dict[str, Any]]] = {}
    for rec in all_records:
        ym = rec["date"][:7]
        by_month.setdefault(ym, []).append(rec)

    args.output_dir.mkdir(parents=True, exist_ok=True)
    summary_lines = [
        "## 🛫 TDX 星宇實際起降紀錄同步報告",
        "",
        f"- **同步時間**：`{now_tw}`（UTC `{now_iso}`）",
        f"- **本次抓回航班筆數**：{len(all_records)} 筆（TPE / RMQ）",
        f"- **AeroDataBox D+1 派飛機型**：{adb_note}",
        f"- **AirLabs 即時雷達機型補齊**：{airlabs_enriched} 筆"
        if airlabs_key
        else "- **AirLabs 即時雷達機型**：未設定 `AIRLABS_API_KEY`（略過）",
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
