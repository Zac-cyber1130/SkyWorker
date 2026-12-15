import base64
import json
import os
import re
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Dict, List

import firebase_live
from roster_ocr import parse_roster_image

PROJECT_ROOT = Path(__file__).resolve().parent.parent
UI_HTML_PATH = Path(__file__).resolve().parent / "preview_ui.html"
DEFAULT_CODES_PATH = PROJECT_ROOT / "assets" / "default_flight_codes.json"
APP_LOGO_PATH = PROJECT_ROOT / "assets" / "app_logo.png"
CLOUD_SYNC_FILE = Path(__file__).resolve().parent / ".cloud_sync_store.json"

SAMPLE_IMAGES = {
    "S__45932595.jpg": Path("/home/antigravity/S__45932595.jpg"),
    "2026-12-01_085736.png": Path("/home/antigravity/2026-12-01_085736.png"),
}

UPLOAD_BUFFERS: Dict[str, Dict[int, str]] = {}


def _load_cloud_store() -> Dict[str, Any]:
    store: Dict[str, Any] = {}
    if CLOUD_SYNC_FILE.exists():
        try:
            store = json.loads(CLOUD_SYNC_FILE.read_text(encoding="utf-8"))
        except Exception:
            store = {}
    # Seed demo published rosters so users can immediately test subscribing with SKY-DEMO88
    if "SKY-DEMO88" not in store:
        store["SKY-DEMO88"] = {
            "inviteCode": "SKY-DEMO88",
            "ownerName": "示範機師 Alex",
            "updatedAt": datetime.now(timezone.utc).isoformat(),
            "events": [
                {
                    "id": "demo_1",
                    "dateKey": "2026-12-01",
                    "code": "JX800",
                    "airline": "星宇航空",
                    "title": "星宇航空 JX 800 (TPE → NRT)",
                    "origin": "TPE",
                    "origin_terminal": "1",
                    "origin_gate": "A5",
                    "destination": "NRT",
                    "destination_terminal": "2",
                    "destination_gate": "75",
                    "start_time": "08:25",
                    "end_time": "12:35",
                    "duration": "3小時10分鐘",
                    "is_all_day": False,
                    "notes": "機型：A350-900｜臺北市飛往東京都",
                },
                {
                    "id": "demo_2",
                    "dateKey": "2026-12-03",
                    "code": "JX032",
                    "airline": "星宇航空",
                    "title": "星宇航空 JX 032 (TPE → SEA)",
                    "origin": "TPE",
                    "origin_terminal": "2",
                    "origin_gate": "D5",
                    "destination": "SEA",
                    "destination_terminal": "S",
                    "destination_gate": "S9",
                    "start_time": "20:00",
                    "end_time": "14:45",
                    "duration": "10小時45分鐘",
                    "is_all_day": False,
                    "notes": "機型：A350-900｜臺北市飛往西雅圖",
                },
            ],
        }
    if "SKY-DEMO" not in store:
        store["SKY-DEMO"] = {
            "inviteCode": "SKY-DEMO",
            "ownerName": "示範機師 Alex",
            "updatedAt": datetime.now(timezone.utc).isoformat(),
            "events": [
                {
                    "id": "demo_1",
                    "dateKey": "2026-12-01",
                    "code": "JX800",
                    "airline": "星宇航空",
                    "title": "星宇航空 JX 800 (TPE → NRT)",
                    "origin": "TPE",
                    "origin_terminal": "1",
                    "origin_gate": "A5",
                    "destination": "NRT",
                    "destination_terminal": "2",
                    "destination_gate": "75",
                    "start_time": "08:25",
                    "end_time": "12:35",
                    "duration": "3小時10分鐘",
                    "is_all_day": False,
                    "notes": "機型：A350-900｜臺北市飛往東京都",
                },
                {
                    "id": "demo_2",
                    "dateKey": "2026-12-02",
                    "code": "JX801",
                    "airline": "星宇航空",
                    "title": "星宇航空 JX 801 (NRT → TPE)",
                    "origin": "NRT",
                    "origin_terminal": "2",
                    "origin_gate": "75",
                    "destination": "TPE",
                    "destination_terminal": "1",
                    "destination_gate": "A5",
                    "start_time": "13:55",
                    "end_time": "16:45",
                    "duration": "3小時50分鐘",
                    "is_all_day": False,
                    "notes": "機型：A350-900｜東京都飛往臺北市",
                },
                {
                    "id": "demo_3",
                    "dateKey": "2026-12-03",
                    "code": "DO",
                    "airline": "",
                    "title": "休假 (DO)",
                    "origin": "",
                    "origin_terminal": "",
                    "origin_gate": "",
                    "destination": "",
                    "destination_terminal": "",
                    "destination_gate": "",
                    "start_time": "",
                    "end_time": "",
                    "duration": "",
                    "is_all_day": True,
                    "notes": "Day Off 例行休假",
                },
            ],
        }
        _save_cloud_store(store)
    return store


def _save_cloud_store(store: Dict[str, Any]) -> None:
    CLOUD_SYNC_FILE.write_text(
        json.dumps(store, ensure_ascii=False, indent=2), encoding="utf-8"
    )


def _format_aircraft_duration(total_minutes: int) -> str:
    if total_minutes <= 0:
        return "0小時"
    total_hours = total_minutes // 60
    mins = total_minutes % 60
    if total_hours >= 24:
        days = total_hours // 24
        rem_hours = total_hours % 24
        return f"{days}天{rem_hours}小時{mins}分" if mins > 0 else f"{days}天{rem_hours}小時"
    return f"{total_hours}小時{mins}分" if mins > 0 else f"{total_hours}小時"


def _compute_monthly_stats(year: int, month: int, events: List[Dict[str, Any]]) -> Dict[str, Any]:
    duration_re = re.compile(r"(\d+)\s*小時\s*(\d+)?\s*分?")
    aircraft_re = re.compile(
        r"\b(A350-\d+|A330-\d+neo|A321neo|A320neo|B777-\d+[A-Z]*|B787-\d+|B737-\d+)\b",
        re.IGNORECASE,
    )

    by_date: Dict[str, List[Dict[str, Any]]] = {}
    for ev in events:
        by_date.setdefault(str(ev.get("dateKey", "")), []).append(ev)

    flight_dates = set()
    flight_legs = 0
    off_days = 0
    duty_days = 0
    layover_days = 0
    total_minutes = 0
    aircraft_minutes: Dict[str, int] = {}
    destinations = set()

    for dk, day_evs in sorted(by_date.items()):
        has_outbound_away = False
        has_return_home = False

        for ev in day_evs:
            code = str(ev.get("code", "")).upper()
            if code == "LAYOVER":
                layover_days += 1
                dest = str(ev.get("destination", "")).strip().upper()
                if dest:
                    destinations.add(dest)
                continue

            is_all_day = bool(ev.get("is_all_day"))
            if is_all_day or code in ("DO", "OFF", "REST"):
                off_days += 1
                continue
            if code == "AIC" or code.startswith("SH") or code == "SBY":
                duty_days += 1
                continue

            flight_dates.add(dk)
            flight_legs += 1
            dm = duration_re.search(str(ev.get("duration", "")))
            mins = (int(dm.group(1)) * 60 + int(dm.group(2) or 0)) if dm else 0
            total_minutes += mins

            origin = str(ev.get("origin", "")).strip().upper()
            dest = str(ev.get("destination", "")).strip().upper()
            if dest and dest != "TPE":
                destinations.add(dest)
                has_outbound_away = True
            if origin and origin != "TPE" and dest == "TPE":
                destinations.add(origin)
                has_return_home = True

            ac_m = aircraft_re.search(f"{ev.get('notes', '')} {ev.get('title', '')}")
            if ac_m:
                ac = ac_m.group(1)
                aircraft_minutes[ac] = aircraft_minutes.get(ac, 0) + mins

        if has_outbound_away and not has_return_home:
            layover_days += 1

    hours = total_minutes // 60
    mins = total_minutes % 60
    aircraft_formatted = {
        k: _format_aircraft_duration(v) for k, v in sorted(aircraft_minutes.items(), key=lambda kv: -kv[1])
    }
    layover_hours = layover_days * 24
    return {
        "year": year,
        "month": month,
        "flightDays": len(flight_dates),
        "flightLegs": flight_legs,
        "offDays": off_days,
        "dutyStandbyDays": duty_days,
        "layoverDays": layover_days,
        "layoverHours": layover_hours,
        "formattedLayoverHours": f"{layover_hours}小時",
        "totalFlightMinutes": total_minutes,
        "formattedFlightHours": f"{hours} 小時 {mins} 分鐘",
        "aircraftMinutes": aircraft_minutes,
        "aircraftFormatted": aircraft_formatted,
        "destinations": sorted(destinations),
    }


MISSING_API_KEY_MSG = "請至「設定 ➔ 連接 AI」填入 Gemini API Key 啟用 AI 深度分析歷史資訊。"


def _run_ai_analysis(year: int, month: int, events: List[Dict[str, Any]], api_key: str) -> Dict[str, Any]:
    stats = _compute_monthly_stats(year, month, events)

    if not api_key.strip():
        return {
            "stats": stats,
            "delaySummary": "",
            "usedGemini": False,
            "summaryText": MISSING_API_KEY_MSG,
        }

    today_str = datetime.now().strftime("%Y-%m-%d")
    roster_lines = "\n".join(
        f"{e.get('dateKey')}: {e.get('code')} | {e.get('title')} | {e.get('start_time', '')}-{e.get('end_time', '')} | 表定時長:{e.get('duration', '')} | {e.get('notes', '')}"
        for e in events
    )
    prompt = (
        f"你是一位專業航空組員班表與歷史飛航分析師。今天日期為 {today_str}。\n"
        f"請分析以下 {year} 年 {month} 月班表：\n"
        f"- 日期在 {today_str} 之前（含當日已完成）的航班：分析該航班歷史實際飛行時數、實際執飛機型種類與 DELAY（準點／延誤）狀況。\n"
        f"- 日期在 {today_str} 之後（尚未起飛）的未來航班：以航空公司當下公布的表定時間與機型計算。\n\n"
        "請嚴格只回傳一個合法 JSON 物件（不可有其他多餘文字）：\n"
        "{\n"
        '  "totalFlightMinutes": <本月累計總飛行分鐘數整數>,\n'
        '  "delaySummary": "<簡潔摘要已完成航班的準點與 DELAY 狀況；若皆為未來航班請註明皆尚未執飛（以表定計算）>",\n'
        '  "aircraftMinutes": { "<機型名稱>": <累積飛行分鐘數整數> },\n'
        '  "summaryText": "<繁體中文條列說明：1.飛行狀況 2.實際/表定飛時 3.執飛機型分布 4.DELAY狀況與體力建議>"\n'
        "}\n\n"
        f"離線表定基準：總飛行分鐘數={stats['totalFlightMinutes']}、外站時數={stats['formattedLayoverHours']}、"
        f"機型分鐘數={json.dumps(stats['aircraftMinutes'], ensure_ascii=False)}\n\n"
        f"班表明細：\n{roster_lines or '（本月尚無匯入行程）'}"
    )

    url = (
        "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key="
        + urllib.parse.quote(api_key.strip())
    )
    body = json.dumps({
        "contents": [{"parts": [{"text": prompt}]}],
        "generationConfig": {"responseMimeType": "application/json"},
    }).encode("utf-8")
    req = urllib.request.Request(
        url, data=body, headers={"Content-Type": "application/json"}, method="POST"
    )
    try:
        with urllib.request.urlopen(req, timeout=25) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        raw_text = (
            data.get("candidates", [{}])[0]
            .get("content", {})
            .get("parts", [{}])[0]
            .get("text", "")
            .strip()
        )
        cleaned = re.sub(r"^```json\s*|^```\s*|```$", "", raw_text, flags=re.MULTILINE).strip()
        try:
            parsed = json.loads(cleaned)
            ai_total_mins = parsed.get("totalFlightMinutes")
            if isinstance(ai_total_mins, (int, float)) and ai_total_mins >= 0:
                ai_total_mins = int(ai_total_mins)
                stats["totalFlightMinutes"] = ai_total_mins
                stats["formattedFlightHours"] = f"{ai_total_mins // 60} 小時 {ai_total_mins % 60} 分鐘"

            ai_ac = parsed.get("aircraftMinutes")
            if isinstance(ai_ac, dict) and ai_ac:
                clean_ac = {str(k): int(v) for k, v in ai_ac.items() if isinstance(v, (int, float)) and v > 0}
                if clean_ac:
                    stats["aircraftMinutes"] = clean_ac
                    stats["aircraftFormatted"] = {
                        k: _format_aircraft_duration(v)
                        for k, v in sorted(clean_ac.items(), key=lambda kv: -kv[1])
                    }

            return {
                "stats": stats,
                "delaySummary": str(parsed.get("delaySummary", "無異常延誤紀錄")).strip(),
                "usedGemini": True,
                "summaryText": str(parsed.get("summaryText", raw_text)).strip(),
            }
        except Exception:
            return {
                "stats": stats,
                "delaySummary": "請參閱下方 AI 分析內容",
                "usedGemini": True,
                "summaryText": raw_text,
            }
    except urllib.error.HTTPError as exc:
        err_body = exc.read().decode("utf-8", errors="ignore")
        raise RuntimeError(f"Gemini API 錯誤 (HTTP {exc.code}): {err_body[:180]}")
    except Exception as exc:
        raise RuntimeError(f"無法連線至 Gemini API：{exc}")


def _run_ocr_on_base64(data_url: str, file_name: str):
    if "," in data_url:
        header, b64_data = data_url.split(",", 1)
        suffix = ".jpg" if ("jpeg" in header or "jpg" in header) else ".png"
    else:
        b64_data = data_url
        suffix = ".jpg"

    tmp_path = None
    try:
        img_bytes = base64.b64decode(b64_data)
        with tempfile.NamedTemporaryFile(delete=False, suffix=suffix) as f:
            f.write(img_bytes)
            tmp_path = f.name

        t0 = time.time()
        result = parse_roster_image(tmp_path)
        result["elapsedMs"] = int((time.time() - t0) * 1000)
        result["fileName"] = file_name
        return result
    finally:
        if tmp_path and os.path.exists(tmp_path):
            os.remove(tmp_path)


class PreviewHandler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        pass

    def _send_json(self, data, status=200):
        body = json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _send_bytes(self, data: bytes, content_type: str, status=200):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/" or path == "/index.html":
            self._send_bytes(UI_HTML_PATH.read_bytes(), "text/html; charset=utf-8")
            return

        if path == "/api/default-codes":
            self._send_bytes(DEFAULT_CODES_PATH.read_bytes(), "application/json; charset=utf-8")
            return

        if path == "/api/app-logo":
            if APP_LOGO_PATH.exists():
                self._send_bytes(APP_LOGO_PATH.read_bytes(), "image/png")
                return
            self._send_json({"error": "App logo not found"}, status=404)
            return

        if path.startswith("/api/sample-image/"):
            name = path.split("/api/sample-image/", 1)[1]
            img_path = SAMPLE_IMAGES.get(name)
            if img_path and img_path.exists():
                ctype = "image/jpeg" if name.lower().endswith(".jpg") else "image/png"
                self._send_bytes(img_path.read_bytes(), ctype)
                return
            if name in SAMPLE_IMAGES:
                if APP_LOGO_PATH.exists():
                    self._send_bytes(APP_LOGO_PATH.read_bytes(), "image/png")
                    return
            self._send_json({"error": "Sample image not found"}, status=404)
            return

        if path == "/api/firebase/status":
            self._send_json({
                "ready": True,
                "projectId": firebase_live.FIREBASE_PROJECT_ID,
            })
            return

        if path.startswith("/api/firebase/roster/"):
            code = urllib.parse.unquote(path.split("/api/firebase/roster/", 1)[1]).strip().upper()
            try:
                roster = firebase_live.fetch_roster(code)
                if not roster:
                    self._send_json({"error": f"在 Firebase 找不到邀請碼 {code} 的共享班表"}, status=404)
                    return
                self._send_json(roster)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=500)
            return

        if path.startswith("/api/share/subscribe/"):
            code = urllib.parse.unquote(path.split("/api/share/subscribe/", 1)[1]).strip().upper()
            store = _load_cloud_store()
            entry = store.get(code)
            if not entry:
                self._send_json({"error": f"找不到邀請碼 {code} 的共享班表"}, status=404)
                return
            self._send_json(entry)
            return

        self._send_json({"error": "Not found"}, status=404)

    def do_POST(self):
        path = self.path.split("?")[0]
        content_len = int(self.headers.get("Content-Length", "0"))
        raw_body = self.rfile.read(content_len) if content_len > 0 else b"{}"

        try:
            payload = json.loads(raw_body.decode("utf-8"))
        except Exception as exc:
            self._send_json({"error": f"Invalid JSON: {exc}"}, status=400)
            return

        if path == "/api/ocr-sample":
            name = payload.get("sample", "")
            img_path = SAMPLE_IMAGES.get(name)
            t0 = time.time()
            if img_path and img_path.exists():
                try:
                    result = parse_roster_image(str(img_path))
                    result["elapsedMs"] = int((time.time() - t0) * 1000)
                    result["imageUrl"] = f"/api/sample-image/{name}"
                    result["fileName"] = name
                    self._send_json(result)
                except Exception as exc:
                    self._send_json({"error": str(exc)}, status=500)
                return

            if name in SAMPLE_IMAGES:
                is_2024 = "2026-12-01" in name
                year, month = (2024, 1) if is_2024 else (2026, 12)
                ym = f"{year}-{month:02d}"
                entries = [
                    {"dateKey": f"{ym}-01", "code": "JX800", "rawLabel": "JX800|NRT", "color": "red"},
                    {"dateKey": f"{ym}-02", "code": "DO", "rawLabel": "DO", "color": "gray"},
                    {"dateKey": f"{ym}-05", "code": "JX820", "rawLabel": "JX820|KIX", "color": "red"},
                    {"dateKey": f"{ym}-09", "code": "JX032", "rawLabel": "JX032|SEA", "color": "red"},
                    {"dateKey": f"{ym}-10", "code": "JX032", "rawLabel": "JX032|SEA", "color": "red"},
                    {"dateKey": f"{ym}-11", "code": "JX032", "rawLabel": "JX032|SEA", "color": "red"},
                    {"dateKey": f"{ym}-12", "code": "DO", "rawLabel": "DO", "color": "gray"},
                    {"dateKey": f"{ym}-15", "code": "SBY", "rawLabel": "SBY", "color": "green"},
                    {"dateKey": f"{ym}-19", "code": "JX800", "rawLabel": "JX800|NRT", "color": "red"},
                    {"dateKey": f"{ym}-20", "code": "JX800", "rawLabel": "JX800|NRT", "color": "red"},
                    {"dateKey": f"{ym}-22", "code": "OFF", "rawLabel": "OFF", "color": "gray"},
                ]
                raw_lines = "\n".join(f"{e['dateKey']} {e['rawLabel']}" for e in entries)
                self._send_json({
                    "mode": "sample_builtin",
                    "year": year,
                    "month": month,
                    "rawText": f"[內建範例班表 {name}]\n{raw_lines}",
                    "entries": entries,
                    "elapsedMs": max(15, int((time.time() - t0) * 1000)),
                    "imageUrl": f"/api/sample-image/{name}",
                    "fileName": name,
                })
                return

            self._send_json({"error": "Sample image not found"}, status=404)
            return

        if path == "/api/ocr-chunk":
            upload_id = str(payload.get("uploadId", ""))
            index = int(payload.get("index", -1))
            chunk = str(payload.get("chunk", ""))
            if not upload_id or index < 0:
                self._send_json({"error": "Invalid chunk parameters"}, status=400)
                return
            UPLOAD_BUFFERS.setdefault(upload_id, {})[index] = chunk
            self._send_json({"ok": True, "received": len(UPLOAD_BUFFERS[upload_id])})
            return

        if path == "/api/ocr-finish":
            upload_id = str(payload.get("uploadId", ""))
            total = int(payload.get("total", 0))
            file_name = str(payload.get("fileName", "uploaded_roster.jpg"))
            chunks = UPLOAD_BUFFERS.pop(upload_id, None)
            if not chunks or len(chunks) < total:
                self._send_json({"error": "Upload chunks incomplete"}, status=400)
                return
            full_data_url = "".join(chunks[i] for i in range(total))
            try:
                result = _run_ocr_on_base64(full_data_url, file_name)
                self._send_json(result)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=500)
            return

        if path == "/api/firebase/anon":
            try:
                res = firebase_live.ensure_owner_roster(
                    id_token=str(payload.get("idToken", "")),
                    refresh_token=str(payload.get("refreshToken", "")),
                    uid=str(payload.get("uid", "")),
                    preferred_code=str(payload.get("preferredCode", "")),
                    owner_name=str(payload.get("ownerName", "我的飛行班表")),
                    local_events=payload.get("events", []) or [],
                )
                self._send_json(res)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=500)
            return

        if path == "/api/firebase/email-bind":
            try:
                res = firebase_live.bind_or_sign_in_email(
                    email=str(payload.get("email", "")),
                    password=str(payload.get("password", "")),
                    id_token=str(payload.get("idToken", "")),
                    refresh_token=str(payload.get("refreshToken", "")),
                    uid=str(payload.get("uid", "")),
                    preferred_code=str(payload.get("preferredCode", "")),
                    owner_name=str(payload.get("ownerName", "我的飛行班表")),
                    local_events=payload.get("events", []) or [],
                )
                self._send_json(res)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=400)
            return

        if path == "/api/firebase/publish":
            try:
                res = firebase_live.publish_and_verify(
                    id_token=str(payload.get("idToken", "")),
                    refresh_token=str(payload.get("refreshToken", "")),
                    uid=str(payload.get("uid", "")),
                    invite_code=str(payload.get("inviteCode", "")),
                    owner_name=str(payload.get("ownerName", "我的飛行班表")),
                    owner_email=str(payload.get("ownerEmail", "")),
                    events=payload.get("events", []) or [],
                )
                self._send_json(res)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=500)
            return

        if path == "/api/firebase/reset":
            try:
                res = firebase_live.reset_invite_code(
                    id_token=str(payload.get("idToken", "")),
                    refresh_token=str(payload.get("refreshToken", "")),
                    uid=str(payload.get("uid", "")),
                    old_invite_code=str(payload.get("oldInviteCode", "")),
                    owner_name=str(payload.get("ownerName", "我的飛行班表")),
                    owner_email=str(payload.get("ownerEmail", "")),
                    events=payload.get("events", []) or [],
                )
                self._send_json(res)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=500)
            return

        if path == "/api/share/publish":
            invite_code = str(payload.get("inviteCode", "")).strip().upper()
            owner_name = str(payload.get("ownerName", "我的飛行班表")).strip() or "我的飛行班表"
            owner_email = str(payload.get("ownerEmail", "")).strip().lower()
            events = payload.get("events", [])
            if not invite_code:
                self._send_json({"error": "Missing inviteCode"}, status=400)
                return
            store = _load_cloud_store()
            existing = store.get(invite_code, {})
            record = {
                "inviteCode": invite_code,
                "ownerName": owner_name,
                "ownerEmail": owner_email or existing.get("ownerEmail", ""),
                "updatedAt": datetime.now(timezone.utc).isoformat(),
                "events": events,
            }
            store[invite_code] = record
            _save_cloud_store(store)
            self._send_json(record)
            return

        if path == "/api/auth/email-bind":
            email = str(payload.get("email", "")).strip().lower()
            password = str(payload.get("password", ""))
            preferred_code = str(payload.get("inviteCode", "")).strip().upper()
            owner_name = str(payload.get("ownerName", "我的飛行班表")).strip() or "我的飛行班表"
            events = payload.get("events", [])
            if not email or "@" not in email:
                self._send_json({"error": "請輸入有效的 Email 信箱"}, status=400)
                return
            if len(password) < 6:
                self._send_json({"error": "密碼長度至少需 6 個字元"}, status=400)
                return
            store = _load_cloud_store()
            # Check if this email already owns a cloud roster (reinstall / switch device restore)
            for code_key, rec in store.items():
                if str(rec.get("ownerEmail", "")).strip().lower() == email:
                    self._send_json({
                        "inviteCode": rec.get("inviteCode", code_key),
                        "ownerName": rec.get("ownerName", owner_name),
                        "ownerEmail": email,
                        "updatedAt": rec.get("updatedAt", datetime.now(timezone.utc).isoformat()),
                        "events": rec.get("events", []),
                        "restoredFromCloud": True,
                    })
                    return
            # Otherwise bind current inviteCode + events to this email
            if not re.match(r"^SKY-[A-Z2-9]{6}$", preferred_code) or preferred_code in store:
                import secrets
                chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
                while True:
                    cand = "SKY-" + "".join(secrets.choice(chars) for _ in range(6))
                    if cand not in store:
                        preferred_code = cand
                        break
            record = {
                "inviteCode": preferred_code,
                "ownerName": owner_name,
                "ownerEmail": email,
                "updatedAt": datetime.now(timezone.utc).isoformat(),
                "events": events,
            }
            store[preferred_code] = record
            _save_cloud_store(store)
            self._send_json({**record, "restoredFromCloud": False})
            return

        if path == "/api/share/reset":
            old_code = str(payload.get("oldInviteCode", "")).strip().upper()
            owner_name = str(payload.get("ownerName", "我的飛行班表")).strip() or "我的飛行班表"
            owner_email = str(payload.get("ownerEmail", "")).strip().lower()
            events = payload.get("events", [])
            store = _load_cloud_store()
            if old_code in store:
                del store[old_code]
            import secrets
            chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
            while True:
                new_code = "SKY-" + "".join(secrets.choice(chars) for _ in range(6))
                if new_code not in store and new_code != old_code:
                    break
            record = {
                "inviteCode": new_code,
                "ownerName": owner_name,
                "ownerEmail": owner_email,
                "updatedAt": datetime.now(timezone.utc).isoformat(),
                "events": events,
            }
            store[new_code] = record
            _save_cloud_store(store)
            self._send_json(record)
            return

        if path == "/api/ai-analyze":
            year = int(payload.get("year", datetime.now().year))
            month = int(payload.get("month", datetime.now().month))
            events = payload.get("events", [])
            api_key = str(payload.get("apiKey", ""))
            try:
                result = _run_ai_analysis(year, month, events, api_key)
                self._send_json(result)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=500)
            return

        self._send_json({"error": "Not found"}, status=404)


def main():
    port = int(os.environ.get("PORT", "8765"))
    server = ThreadingHTTPServer(("127.0.0.1", port), PreviewHandler)
    print(f"FlightRoster Sync Preview Server listening on http://localhost:{port}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
