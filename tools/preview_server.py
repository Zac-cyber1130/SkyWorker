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
    # Seed a demo published roster so users can immediately test subscribing with SKY-DEMO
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


def _run_ai_analysis(year: int, month: int, events: List[Dict[str, Any]], api_key: str) -> Dict[str, Any]:
    stats = _compute_monthly_stats(year, month, events)
    ac_text = (
        "、".join(f"{k}（{v}）" for k, v in stats["aircraftFormatted"].items())
        if stats["aircraftFormatted"]
        else "尚未於備註標註機型"
    )
    dest_text = "、".join(stats["destinations"]) if stats["destinations"] else "無"

    local_summary = (
        "【本機基礎統計預覽（至「設定 ➔ 連接 AI」填入 Google Gemini API Key 可啟用 AI 深度分析）】\n"
        f"• 飛行狀況：本月共 {stats['flightDays']} 天飛行日（合計 {stats['flightLegs']} 個去回程航段）、{stats['offDays']} 天休假、{stats['dutyStandbyDays']} 天地面/待命勤務。\n"
        f"• 外站時數：共 {stats['formattedLayoverHours']}（航點：{dest_text}）。\n"
        f"• 飛行時數：依去回程實際航段累計 {stats['formattedFlightHours']}。\n"
        f"• 執飛機型時數：{ac_text}。"
    )

    if not api_key.strip():
        return {"stats": stats, "usedGemini": False, "summaryText": local_summary}

    roster_lines = "\n".join(
        f"{e.get('dateKey')}: {e.get('code')} | {e.get('title')} | 時長:{e.get('duration', '')} | {e.get('notes', '')}"
        for e in events
    )
    prompt = (
        f"你是一位專業航空組員班表分析師。請根據以下 {year} 年 {month} 月完整去回程班表，用繁體中文條列分析四個面向：\n"
        "1. 飛行狀況（飛航密度、去回程節奏、長短程比例、休假分布與體力負荷）\n"
        "2. 外站天數（跨日過夜天數與主要外站）\n"
        "3. 飛行時數（去回程總飛時與節奏建議）\n"
        "4. 飛行機型種類（依各機型累積執飛時數分析）\n\n"
        f"初步統計：飛行 {stats['flightDays']} 天（{stats['flightLegs']} 航段）、休假 {stats['offDays']} 天、待命/行政 {stats['dutyStandbyDays']} 天、"
        f"外站 {stats['layoverDays']} 天、累計飛時 {stats['formattedFlightHours']}、機型時數 {ac_text}。\n\n"
        f"班表明細：\n{roster_lines or '（本月尚無匯入行程）'}"
    )

    url = (
        "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key="
        + urllib.parse.quote(api_key.strip())
    )
    body = json.dumps({"contents": [{"parts": [{"text": prompt}]}]}).encode("utf-8")
    req = urllib.request.Request(
        url, data=body, headers={"Content-Type": "application/json"}, method="POST"
    )
    try:
        with urllib.request.urlopen(req, timeout=25) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        text = (
            data.get("candidates", [{}])[0]
            .get("content", {})
            .get("parts", [{}])[0]
            .get("text", "")
            .strip()
        )
        return {
            "stats": stats,
            "usedGemini": True,
            "summaryText": text or local_summary,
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
            self._send_json({"error": "Sample image not found"}, status=404)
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
            if not img_path or not img_path.exists():
                self._send_json({"error": "Sample image not found"}, status=404)
                return
            t0 = time.time()
            try:
                result = parse_roster_image(str(img_path))
                result["elapsedMs"] = int((time.time() - t0) * 1000)
                result["imageUrl"] = f"/api/sample-image/{name}"
                result["fileName"] = name
                self._send_json(result)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=500)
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

        if path == "/api/share/publish":
            invite_code = str(payload.get("inviteCode", "")).strip().upper()
            owner_name = str(payload.get("ownerName", "我的飛行班表")).strip() or "我的飛行班表"
            events = payload.get("events", [])
            if not invite_code:
                self._send_json({"error": "Missing inviteCode"}, status=400)
                return
            store = _load_cloud_store()
            record = {
                "inviteCode": invite_code,
                "ownerName": owner_name,
                "updatedAt": datetime.now(timezone.utc).isoformat(),
                "events": events,
            }
            store[invite_code] = record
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
