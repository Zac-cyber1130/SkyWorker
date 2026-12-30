#!/usr/bin/env python3
"""
Automated Starlux (JX) OTA flight-code updater backed by real aviation
schedule APIs (AeroDataBox via RapidAPI and/or AirLabs).

Free-tier friendly design:
- AeroDataBox (RapidAPI, 200 free req/mo): fetches 24h departures + arrivals
  for Starlux hubs (TPE, RMQ) in just 4 API calls total (2 x 12h windows each),
  filtering airline IATA == "JX".
- AirLabs (1,000 free req/mo, no credit card): fetches /api/v9/routes and
  /api/v9/schedules for airline_iata=JX in just 2-3 API calls total.
- Never deletes existing codes; preserves Chinese route descriptions while
  updating scheduled times, day offsets (+1/+2), flight durations, terminals,
  and aircraft models.
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import pathlib
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

DEFAULT_OTA_PATH = pathlib.Path("web/data/flight_codes.json")
DEFAULT_ASSET_PATH = pathlib.Path("assets/default_flight_codes.json")
DEFAULT_SUMMARY_PATH = pathlib.Path("ota_update_summary.md")

STARLUX_IATA = "JX"
DEFAULT_HUBS = ("TPE", "RMQ")
TIME_RE = re.compile(r"^\d{2}:\d{2}(\([+-][12]\))?$")


def _flight_alias_key(code: str) -> str:
    """Normalizes 'JX001', 'JX 1', 'jx01' -> 'JX1' for reliable matching."""
    cleaned = re.sub(r"\s+", "", code.strip().upper())
    m = re.match(r"^([A-Z0-9]{2})0*(\d+)$", cleaned)
    if not m:
        return cleaned
    return f"{m.group(1)}{int(m.group(2))}"


def format_duration_zh(minutes: int) -> str:
    if minutes <= 0 or minutes > 30 * 60:
        return ""
    h, m = divmod(minutes, 60)
    return f"{h}小時{m:02d}分鐘"


def parse_iso_datetime(raw: str) -> dt.datetime | None:
    text = (raw or "").strip()
    if not text:
        return None
    text = text.replace(" ", "T")
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        return dt.datetime.fromisoformat(text)
    except ValueError:
        return None


def format_local_time_with_offset(
    dep_dt: dt.datetime | None,
    arr_dt: dt.datetime | None,
) -> tuple[str, str]:
    if dep_dt is None or arr_dt is None:
        return "", ""
    start_str = dep_dt.strftime("%H:%M")
    end_hm = arr_dt.strftime("%H:%M")
    day_diff = (arr_dt.date() - dep_dt.date()).days
    if day_diff in (1, 2):
        end_str = f"{end_hm}(+{day_diff})"
    elif day_diff in (-1, -2):
        end_str = f"{end_hm}({day_diff})"
    else:
        end_str = end_hm
    return start_str, end_str


STARLUX_VALID_FLEET = {
    "A321neo",
    "A330-900neo",
    "A350-900",
    "A350-1000",
}


def normalize_aircraft_label(raw_model: str, airline_iata: str = STARLUX_IATA) -> str:
    text = (raw_model or "").strip()
    if not text:
        return ""
    # Shorten "Airbus A350-900" -> "A350-900", "Airbus A321neo" -> "A321neo"
    text = re.sub(r"^(Airbus|Boeing)\s+", "", text, flags=re.IGNORECASE).strip()
    # Map common ICAO/short forms
    mapping = {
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
    mapped = mapping.get(text.upper(), text)
    if airline_iata.strip().upper() == STARLUX_IATA and mapped not in STARLUX_VALID_FLEET:
        return ""
    return mapped


def update_aircraft_in_notes(existing_notes: str, aircraft: str) -> str:
    aircraft = normalize_aircraft_label(aircraft)
    if not aircraft:
        return existing_notes
    if not existing_notes.strip():
        return f"機型：{aircraft}"
    if re.search(r"機型：[^｜|\n]+", existing_notes):
        return re.sub(r"機型：[^｜|\n]+", f"機型：{aircraft}", existing_notes, count=1)
    return f"機型：{aircraft}｜{existing_notes}"


def _http_get_json(
    url: str,
    headers: dict[str, str] | None = None,
    timeout: int = 30,
) -> Any:
    req = urllib.request.Request(
        url,
        headers={
            "Accept": "application/json",
            "User-Agent": "SkyWorker-OTA-Updater/1.0",
            **(headers or {}),
        },
        method="GET",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


# ---------------------------------------------------------------------------
# Provider 1: AeroDataBox (RapidAPI)
# ---------------------------------------------------------------------------


def parse_aerodatabox_response(
    payload: dict[str, Any],
    hub_iata: str,
    airline_iata: str = STARLUX_IATA,
) -> dict[str, dict[str, str]]:
    """Extracts normalized schedule updates keyed by alias (e.g. 'JX1')."""
    updates: dict[str, dict[str, str]] = {}
    airline_upper = airline_iata.strip().upper()
    hub_upper = hub_iata.strip().upper()

    def process_list(items: list[Any], direction: str) -> None:
        for item in items:
            if not isinstance(item, dict):
                continue
            if item.get("codeshareStatus") == "IsCodeshared":
                continue
            airline = item.get("airline") or {}
            if str(airline.get("iata") or "").strip().upper() != airline_upper:
                continue
            raw_number = str(item.get("number") or "").strip()
            if not raw_number:
                continue
            alias = _flight_alias_key(raw_number)

            dep = item.get("departure") or {}
            arr = item.get("arrival") or {}
            dep_airport = str((dep.get("airport") or {}).get("iata") or "").strip().upper()
            arr_airport = str((arr.get("airport") or {}).get("iata") or "").strip().upper()
            if direction == "departures" and not dep_airport:
                dep_airport = hub_upper
            if direction == "arrivals" and not arr_airport:
                arr_airport = hub_upper

            dep_sched = dep.get("scheduledTime") or {}
            arr_sched = arr.get("scheduledTime") or {}
            dep_local = parse_iso_datetime(str(dep_sched.get("local") or ""))
            arr_local = parse_iso_datetime(str(arr_sched.get("local") or ""))
            dep_utc = parse_iso_datetime(str(dep_sched.get("utc") or ""))
            arr_utc = parse_iso_datetime(str(arr_sched.get("utc") or ""))

            start_time, end_time = format_local_time_with_offset(dep_local, arr_local)
            duration_str = ""
            if dep_utc and arr_utc:
                mins = int(round((arr_utc - dep_utc).total_seconds() / 60))
                duration_str = format_duration_zh(mins)
            elif dep_local and arr_local and dep_local.tzinfo and arr_local.tzinfo:
                mins = int(round((arr_local - dep_local).total_seconds() / 60))
                duration_str = format_duration_zh(mins)

            record: dict[str, str] = updates.get(alias, {})
            if dep_airport:
                record["origin"] = dep_airport
            if arr_airport:
                record["destination"] = arr_airport
            if start_time and TIME_RE.match(start_time):
                record["start_time"] = start_time
            if end_time and TIME_RE.match(end_time):
                record["end_time"] = end_time
            if duration_str:
                record["duration"] = duration_str
            dep_term = str(dep.get("terminal") or "").strip()
            arr_term = str(arr.get("terminal") or "").strip()
            if dep_term:
                record["origin_terminal"] = dep_term
            if arr_term:
                record["destination_terminal"] = arr_term
            aircraft_model = str((item.get("aircraft") or {}).get("model") or "").strip()
            if aircraft_model:
                record["aircraft"] = normalize_aircraft_label(aircraft_model)
            record["source"] = "AeroDataBox"
            updates[alias] = record

    process_list(payload.get("departures") or [], "departures")
    process_list(payload.get("arrivals") or [], "arrivals")
    return updates


def fetch_aerodatabox_schedules(
    rapidapi_key: str,
    target_date: dt.date,
    hubs: tuple[str, ...] = DEFAULT_HUBS,
    airline_iata: str = STARLUX_IATA,
) -> dict[str, dict[str, str]]:
    headers = {
        "X-RapidAPI-Key": rapidapi_key,
        "X-RapidAPI-Host": "aerodatabox.p.rapidapi.com",
    }
    windows = [
        (f"{target_date.isoformat()}T00:00", f"{target_date.isoformat()}T11:59"),
        (f"{target_date.isoformat()}T12:00", f"{target_date.isoformat()}T23:59"),
    ]
    merged: dict[str, dict[str, str]] = {}
    calls = 0

    for hub in hubs:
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
                data = _http_get_json(url, headers=headers)
                calls += 1
                if isinstance(data, dict):
                    parsed = parse_aerodatabox_response(
                        data, hub_iata=hub, airline_iata=airline_iata
                    )
                    for alias, rec in parsed.items():
                        merged.setdefault(alias, {}).update(rec)
                print(
                    f"  [AeroDataBox] {hub} {w_start[-5:]}-{w_end[-5:]} -> total {len(merged)} {airline_iata} flights",
                    flush=True,
                )
            except urllib.error.HTTPError as e:
                body = e.read().decode("utf-8", errors="ignore")[:250]
                raise RuntimeError(
                    f"AeroDataBox HTTP {e.code} on {hub} ({w_start}): {body}"
                ) from e

    print(f"[AeroDataBox] Completed in {calls} API calls ({len(merged)} flights).", flush=True)
    return merged


# ---------------------------------------------------------------------------
# Provider 2: AirLabs (Free 1,000 req/mo, no credit card)
# ---------------------------------------------------------------------------


def parse_airlabs_records(
    records: list[Any],
    airline_iata: str = STARLUX_IATA,
) -> dict[str, dict[str, str]]:
    updates: dict[str, dict[str, str]] = {}
    airline_upper = airline_iata.strip().upper()

    for item in records:
        if not isinstance(item, dict):
            continue
        if str(item.get("airline_iata") or "").strip().upper() != airline_upper:
            continue
        # Skip codeshare marketed flights operated by another carrier
        cs_airline = str(item.get("cs_airline_iata") or "").strip().upper()
        if cs_airline and cs_airline != airline_upper:
            continue

        flight_iata = str(item.get("flight_iata") or "").strip()
        if not flight_iata:
            num = str(item.get("flight_number") or "").strip()
            flight_iata = f"{airline_upper}{num}" if num else ""
        if not flight_iata:
            continue
        alias = _flight_alias_key(flight_iata)

        record = updates.get(alias, {})
        dep_iata = str(item.get("dep_iata") or "").strip().upper()
        arr_iata = str(item.get("arr_iata") or "").strip().upper()
        if dep_iata:
            record["origin"] = dep_iata
        if arr_iata:
            record["destination"] = arr_iata

        raw_dep_time = str(item.get("dep_time") or "").strip()
        raw_arr_time = str(item.get("arr_time") or "").strip()
        dep_dt = parse_iso_datetime(raw_dep_time) if len(raw_dep_time) >= 16 else None
        arr_dt = parse_iso_datetime(raw_arr_time) if len(raw_arr_time) >= 16 else None

        if dep_dt and arr_dt:
            start_str, end_str = format_local_time_with_offset(dep_dt, arr_dt)
            if start_str:
                record["start_time"] = start_str
            if end_str:
                record["end_time"] = end_str
        else:
            # /routes returns "HH:MM" without date
            if re.match(r"^\d{2}:\d{2}$", raw_dep_time):
                record["start_time"] = raw_dep_time
            if re.match(r"^\d{2}:\d{2}$", raw_arr_time):
                record["end_time_hm_only"] = raw_arr_time

        raw_dur = item.get("duration")
        if isinstance(raw_dur, (int, float)) and raw_dur > 0:
            dur_str = format_duration_zh(int(round(raw_dur)))
            if dur_str:
                record["duration"] = dur_str

        dep_term = item.get("dep_terminal") or item.get("dep_terminals")
        arr_term = item.get("arr_terminal") or item.get("arr_terminals")
        if isinstance(dep_term, list) and dep_term:
            dep_term = dep_term[0]
        if isinstance(arr_term, list) and arr_term:
            arr_term = arr_term[0]
        if dep_term and str(dep_term).strip():
            record["origin_terminal"] = str(dep_term).strip()
        if arr_term and str(arr_term).strip():
            record["destination_terminal"] = str(arr_term).strip()

        aircraft = str(item.get("aircraft_icao") or "").strip()
        if aircraft:
            record["aircraft"] = normalize_aircraft_label(aircraft)

        record["source"] = "AirLabs"
        updates[alias] = record

    return updates


def fetch_airlabs_schedules(
    api_key: str,
    airline_iata: str = STARLUX_IATA,
    expected_codes: list[dict[str, Any]] | None = None,
    hubs: tuple[str, ...] = DEFAULT_HUBS,
) -> dict[str, dict[str, str]]:
    merged: dict[str, dict[str, str]] = {}
    calls = 0

    def query_airlabs(endpoint: str, extra_params: dict[str, str], label: str) -> None:
        nonlocal calls
        params = urllib.parse.urlencode(
            {
                "airline_iata": airline_iata,
                "api_key": api_key,
                **extra_params,
            }
        )
        url = f"https://airlabs.co/api/v9/{endpoint}?{params}"
        try:
            data = _http_get_json(url)
            calls += 1
        except urllib.error.HTTPError as e:
            body = e.read().decode("utf-8", errors="ignore")[:250]
            raise RuntimeError(f"AirLabs /{endpoint} ({label}) HTTP {e.code}: {body}") from e

        if isinstance(data, dict) and data.get("error"):
            err_msg = data["error"].get("message") or str(data["error"])
            print(
                f"  [AirLabs] /{endpoint} ({label}) API error: {err_msg}",
                file=sys.stderr,
                flush=True,
            )
            return

        resp_list = data.get("response") if isinstance(data, dict) else []
        if isinstance(resp_list, list):
            parsed = parse_airlabs_records(resp_list, airline_iata=airline_iata)
            for alias, rec in parsed.items():
                merged.setdefault(alias, {}).update(rec)
            print(
                f"  [AirLabs] /{endpoint} ({label}) -> {len(resp_list)} rows, total {len(merged)} flights",
                flush=True,
            )

    # 1. Hub-filtered /routes queries stay under AirLabs free-tier 50-row cap
    for hub in hubs:
        query_airlabs("routes", {"dep_iata": hub}, f"dep={hub}")
        query_airlabs("routes", {"arr_iata": hub}, f"arr={hub}")

    # 2. Smart gap-filler: if any expected flights (e.g. LAX/ONT/SFO/SEA/PHX
    #    return legs like JX001) were still truncated by codeshares in arr=TPE,
    #    query their origin airport directly (each has only 1-2 JX flights).
    if expected_codes:
        missing_origins: list[str] = []
        seen_origins = set(hubs)
        for entry in expected_codes:
            if entry.get("is_all_day"):
                continue
            code_str = str(entry.get("code") or "").strip().upper()
            origin = str(entry.get("origin") or "").strip().upper()
            if not code_str or not origin or origin in seen_origins:
                continue
            if _flight_alias_key(code_str) not in merged:
                seen_origins.add(origin)
                missing_origins.append(origin)

        # Prioritize long-haul US/Canada origins first, cap at 12 extra calls
        priority_origins = {"LAX", "ONT", "SFO", "SEA", "PHX", "YVR", "JFK"}
        missing_origins.sort(key=lambda a: (0 if a in priority_origins else 1, a))
        for origin in missing_origins[:12]:
            query_airlabs("routes", {"dep_iata": origin}, f"gap dep={origin}")

    # 3. Live /schedules enriches /routes with exact dates (+1/+2), terminals & aircraft
    query_airlabs("schedules", {}, "live")

    print(f"[AirLabs] Completed in {calls} API calls ({len(merged)} flights).", flush=True)
    return merged


# ---------------------------------------------------------------------------
# Merge & Summary
# ---------------------------------------------------------------------------


def apply_schedule_updates(
    codes: list[dict[str, Any]],
    fetched: dict[str, dict[str, str]],
) -> list[dict[str, Any]]:
    changes: list[dict[str, Any]] = []

    for entry in codes:
        if entry.get("is_all_day"):
            continue
        code_str = str(entry.get("code") or "").strip().upper()
        origin = str(entry.get("origin") or "").strip().upper()
        dest = str(entry.get("destination") or "").strip().upper()
        if not code_str or not origin or not dest:
            continue

        alias = _flight_alias_key(code_str)
        rec = fetched.get(alias)
        if not rec:
            continue

        # Safety guard: only apply if route matches existing origin/destination
        rec_origin = rec.get("origin", "").upper()
        rec_dest = rec.get("destination", "").upper()
        if rec_origin and rec_origin != origin:
            continue
        if rec_dest and rec_dest != dest:
            continue

        diffs: list[tuple[str, str, str]] = []

        # Resolve end_time: prefer full date-aware end_time; otherwise preserve existing (+1/+2) suffix
        new_end = rec.get("end_time", "")
        if not new_end and rec.get("end_time_hm_only"):
            old_end = str(entry.get("end_time") or "").strip()
            suffix_m = re.search(r"(\([+-][12]\))$", old_end)
            suffix = suffix_m.group(1) if suffix_m else ""
            new_end = f"{rec['end_time_hm_only']}{suffix}"

        field_candidates = {
            "start_time": rec.get("start_time", ""),
            "end_time": new_end,
            "duration": rec.get("duration", ""),
            "origin_terminal": rec.get("origin_terminal", ""),
            "destination_terminal": rec.get("destination_terminal", ""),
        }

        for field, new_val in field_candidates.items():
            new_val = (new_val or "").strip()
            if not new_val:
                continue
            if field in ("start_time", "end_time") and not TIME_RE.match(new_val):
                continue
            old_val = str(entry.get(field) or "").strip()
            if new_val != old_val:
                entry[field] = new_val
                diffs.append((field, old_val, new_val))

        aircraft = rec.get("aircraft", "").strip()
        if aircraft:
            old_notes = str(entry.get("notes") or "").strip()
            new_notes = update_aircraft_in_notes(old_notes, aircraft)
            if new_notes != old_notes:
                entry["notes"] = new_notes
                diffs.append(("notes", old_notes, new_notes))

        if diffs:
            changes.append(
                {
                    "code": code_str,
                    "route": f"{origin} → {dest}",
                    "diffs": diffs,
                    "source": rec.get("source", "API"),
                }
            )

    return changes


def render_summary_markdown(
    old_version: int,
    new_version: int,
    season: str,
    providers_used: list[str],
    fetched_count: int,
    changes: list[dict[str, Any]],
) -> str:
    lines = [
        f"## ✈️ 星宇航班時刻表自動同步報告（v{old_version} → v{new_version}）",
        "",
        f"- **資料來源**：{', '.join(providers_used)}",
        f"- **季別標記**：`{season or '未指定'}`",
        f"- **API 抓回星宇航班數**：{fetched_count} 班",
        f"- **偵測到時刻／航廈／機型異動**：{len(changes)} 班",
        "",
    ]
    if not changes:
        lines.append("本次比對未發現航班異動，代碼庫已與最新時刻一致。")
        return "\n".join(lines) + "\n"

    lines.extend(
        [
            "### 異動明細",
            "",
            "| 航班 | 航線 | 欄位 | 舊值 | 新值 | 來源 |",
            "| :--- | :--- | :--- | :--- | :--- | :--- |",
        ]
    )
    for ch in changes:
        for idx, (field, old_v, new_v) in enumerate(ch["diffs"]):
            code_col = ch["code"] if idx == 0 else ""
            route_col = ch["route"] if idx == 0 else ""
            src_col = ch["source"] if idx == 0 else ""
            lines.append(
                f"| `{code_col}` | {route_col} | `{field}` | {old_v or '—'} | **{new_v}** | {src_col} |"
            )

    lines.extend(
        [
            "",
            "> 更新至 `main` 後，GitHub Pages 會自動發佈新版 `data/flight_codes.json`，所有 iOS / Android / Web App 下次開啟或手動點「檢查更新」即會自動熱更新（並保留使用者自訂代碼）。",
        ]
    )
    return "\n".join(lines) + "\n"


def infer_iata_season(date_obj: dt.date) -> str:
    # IATA Summer: late March to late October; Winter: late October to late March
    if 4 <= date_obj.month <= 9 or (date_obj.month == 3 and date_obj.day >= 25):
        return f"{date_obj.year}-S"
    return f"{date_obj.year}-W"


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Sync SkyWorker OTA flight_codes.json from AeroDataBox / AirLabs"
    )
    parser.add_argument("--ota-path", type=pathlib.Path, default=DEFAULT_OTA_PATH)
    parser.add_argument("--asset-path", type=pathlib.Path, default=DEFAULT_ASSET_PATH)
    parser.add_argument("--summary-path", type=pathlib.Path, default=DEFAULT_SUMMARY_PATH)
    parser.add_argument("--season", default="", help="Optional season label, e.g. 2027-S")
    parser.add_argument("--sync-bundled-asset", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    aerodatabox_key = os.environ.get("AERODATABOX_RAPIDAPI_KEY", "").strip()
    airlabs_key = os.environ.get("AIRLABS_API_KEY", "").strip()

    if not aerodatabox_key and not airlabs_key:
        print(
            "ERROR: 請先在 GitHub Secrets 設定至少一組免費航班 API Key：\n"
            "  - AIRLABS_API_KEY（AirLabs 免費 1,000 次/月，免信用卡）\n"
            "  - 或 AERODATABOX_RAPIDAPI_KEY（RapidAPI AeroDataBox 免費 200 次/月）",
            file=sys.stderr,
        )
        return 2

    manifest = json.loads(args.ota_path.read_text(encoding="utf-8"))
    codes: list[dict[str, Any]] = manifest.get("codes", [])
    if len(codes) < 10:
        print(f"ERROR: Unexpectedly small flight code list ({len(codes)}).", file=sys.stderr)
        return 1

    # Use Taiwan local date (UTC+8) for TPE/RMQ schedule windows
    tw_today = (dt.datetime.now(dt.timezone.utc) + dt.timedelta(hours=8)).date()
    old_version = int(manifest.get("version") or 0)
    season = args.season.strip() or infer_iata_season(tw_today)

    fetched: dict[str, dict[str, str]] = {}
    providers_used: list[str] = []
    errors: list[str] = []

    if airlabs_key:
        try:
            airlabs_data = fetch_airlabs_schedules(
                airlabs_key,
                expected_codes=codes,
            )
            for alias, rec in airlabs_data.items():
                fetched.setdefault(alias, {}).update(rec)
            providers_used.append("AirLabs")
        except Exception as e:
            errors.append(str(e))
            print(f"[warn] AirLabs fetch failed: {e}", file=sys.stderr, flush=True)

    if aerodatabox_key:
        try:
            adb_data = fetch_aerodatabox_schedules(aerodatabox_key, target_date=tw_today)
            # AeroDataBox includes exact UTC durations & aircraft models, so let it enrich/override
            for alias, rec in adb_data.items():
                fetched.setdefault(alias, {}).update(rec)
            providers_used.append("AeroDataBox")
        except Exception as e:
            errors.append(str(e))
            print(f"[warn] AeroDataBox fetch failed: {e}", file=sys.stderr, flush=True)

    if not providers_used:
        print("ERROR: All configured flight schedule APIs failed:\n" + "\n".join(errors), file=sys.stderr)
        return 1

    changes = apply_schedule_updates(codes, fetched)
    today_ver = int(tw_today.strftime("%Y%m%d"))
    new_version = max(today_ver, old_version + 1) if changes else old_version

    summary_md = render_summary_markdown(
        old_version=old_version,
        new_version=new_version,
        season=season,
        providers_used=providers_used,
        fetched_count=len(fetched),
        changes=changes,
    )
    args.summary_path.write_text(summary_md, encoding="utf-8")
    print("\n" + summary_md, flush=True)

    if args.dry_run:
        print("[dry-run] No JSON files modified.")
        return 0

    if not changes:
        print("No flight schedule changes detected; leaving JSON untouched.")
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
