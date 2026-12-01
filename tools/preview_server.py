import base64
import json
import os
import tempfile
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Dict

from roster_ocr import parse_roster_image

PROJECT_ROOT = Path(__file__).resolve().parent.parent
UI_HTML_PATH = Path(__file__).resolve().parent / "preview_ui.html"
DEFAULT_CODES_PATH = PROJECT_ROOT / "assets" / "default_flight_codes.json"

SAMPLE_IMAGES = {
    "S__45932595.jpg": Path("/home/antigravity/S__45932595.jpg"),
    "2026-12-01_085736.png": Path("/home/antigravity/2026-12-01_085736.png"),
}

# In-memory buffer for chunked uploads (avoids proxy per-request body size limits)
UPLOAD_BUFFERS: Dict[str, Dict[int, str]] = {}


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
            html = UI_HTML_PATH.read_bytes()
            self._send_bytes(html, "text/html; charset=utf-8")
            return

        if path == "/api/default-codes":
            raw = DEFAULT_CODES_PATH.read_bytes()
            self._send_bytes(raw, "application/json; charset=utf-8")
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

        if path == "/api/ocr":
            data_url = payload.get("imageDataUrl", "")
            file_name = payload.get("fileName", "uploaded_roster.png")
            if not data_url:
                self._send_json({"error": "Missing imageDataUrl"}, status=400)
                return
            try:
                result = _run_ocr_on_base64(data_url, file_name)
                self._send_json(result)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=500)
            return

        self._send_json({"error": "Not found"}, status=404)


def main():
    port = int(os.environ.get("PORT", "8765"))
    server = ThreadingHTTPServer(("127.0.0.1", port), PreviewHandler)
    print(f"FlightRoster Sync OCR Preview Server listening on http://localhost:{port}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
