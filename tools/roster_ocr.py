from __future__ import annotations

import calendar
import re
from datetime import date, timedelta
from typing import Any, Dict, List, Optional, Tuple

try:
    import pytesseract  # type: ignore
except ImportError:
    pytesseract = None  # type: ignore

try:
    from PIL import Image, ImageOps  # type: ignore
except ImportError:
    Image = None  # type: ignore
    ImageOps = None  # type: ignore


def _require_ocr_dependencies() -> None:
    missing = []
    if pytesseract is None:
        missing.append("pytesseract")
    if Image is None or ImageOps is None:
        missing.append("Pillow")
    if missing:
        raise RuntimeError(
            "伺服器端 OCR 套件未安裝（缺少 "
            + ", ".join(missing)
            + "）。UI 與 Firebase 預覽仍可正常使用；若需伺服器端截圖 OCR，請先安裝相關套件與 tesseract-ocr。"
        )

MONTH_MAP = {
    "JAN": 1, "FEB": 2, "MAR": 3, "APR": 4, "MAY": 5, "JUN": 6,
    "JUL": 7, "AUG": 8, "SEP": 9, "OCT": 10, "NOV": 11, "DEC": 12,
}


def _classify_bar_pixel(r: int, g: int, b: int) -> Optional[str]:
    """Classify a pixel into one of STARLUX roster bar colors or None."""
    # Ignore near-white and very light gray (calendar background / off-month tint ~230)
    if r > 205 and g > 205 and b > 205:
        return None
    # Dark crimson red (flight pairing bar)
    if r > 105 and g < 60 and b < 60:
        return "red"
    # Medium blue (AIC / training / office duty bar)
    if b > 105 and r < 65 and g < 135:
        return "blue"
    # Sage green (SH06 / SH15 standby bar)
    if g > 100 and r < 145 and b < 135 and (g - r) > 12:
        return "green"
    # Medium gray (DO day-off bar, ~165-185, darker than off-month cell bg ~228)
    if 130 <= r <= 195 and 130 <= g <= 195 and 130 <= b <= 195:
        if max(r, g, b) - min(r, g, b) <= 15:
            return "gray"
    return None


def _detect_year_month(img: Image.Image) -> Tuple[int, int, str]:
    """Detect YYYY.MMM header from top portion of the image."""
    w, h = img.size
    header_h = min(h, max(120, int(h * 0.35)))
    crop = img.crop((0, 0, w, header_h))
    # Upscale for reliable header recognition
    scale = 2 if w < 1000 else 1
    if scale > 1:
        crop = crop.resize((crop.width * scale, crop.height * scale), Image.Resampling.LANCZOS)
    text = pytesseract.image_to_string(crop, config="--psm 6")

    m = re.search(
        r"\b(20\d{2})\s*[.\-/\s]\s*(JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)\b",
        text,
        re.IGNORECASE,
    )
    if m:
        return int(m.group(1)), MONTH_MAP[m.group(2).upper()], text

    m_num = re.search(r"\b(20\d{2})\s*[.\-/年]\s*(\d{1,2})\b", text)
    if m_num:
        month_val = int(m_num.group(2))
        if 1 <= month_val <= 12:
            return int(m_num.group(1)), month_val, text

    today = date.today()
    return today.year, today.month, text


def _find_bar_bands(img: Image.Image) -> List[Tuple[int, int]]:
    """Find vertical Y-bands corresponding to STARLUX colored duty bars."""
    rgb = img.convert("RGB")
    w, h = rgb.size
    pixels = rgb.load()

    # Sample every 3px horizontally for speed
    step_x = max(1, w // 240)
    row_ratios: List[float] = []
    for y in range(h):
        bar_hits = 0
        total = 0
        for x in range(0, w, step_x):
            total += 1
            r, g, b = pixels[x, y]
            if _classify_bar_pixel(r, g, b) is not None:
                bar_hits += 1
        row_ratios.append(bar_hits / max(1, total))

    # A duty bar row typically has > 45% colored bar pixels (even with white text & gaps)
    # Exclude the very top dark header bar (top 14% of full-screen screenshot) if dark charcoal
    bands: List[Tuple[int, int]] = []
    in_band = False
    start_y = 0
    for y, ratio in enumerate(row_ratios):
        if ratio >= 0.40 and not in_band:
            in_band = True
            start_y = y
        elif ratio < 0.30 and in_band:
            in_band = False
            if y - start_y >= 10:
                bands.append((start_y, y - 1))
    if in_band and h - start_y >= 10:
        bands.append((start_y, h - 1))

    return bands


def _find_horizontal_segments(
    rgb: Image.Image, y0: int, y1: int
) -> List[Tuple[int, int, str]]:
    """Segment a horizontal bar band into contiguous colored bars [(x0, x1, color)]."""
    w, _ = rgb.size
    pixels = rgb.load()
    mid_y0 = y0 + max(1, (y1 - y0) // 4)
    mid_y1 = y1 - max(1, (y1 - y0) // 4)

    col_colors: List[Optional[str]] = []
    for x in range(w):
        counts: Dict[str, int] = {}
        for y in range(mid_y0, mid_y1 + 1):
            c = _classify_bar_pixel(*pixels[x, y])
            if c is not None:
                counts[c] = counts.get(c, 0) + 1
        if counts:
            col_colors.append(max(counts, key=counts.get))
        else:
            col_colors.append(None)

    # Bridge tiny 1-3px white text gaps inside a bar of the same color
    # Look for white gap <= 4px? Actually text characters are inside the bar vertically,
    # so top/bottom 2px of the bar are always solid color! Check top & bottom edges too.
    edge_colors: List[Optional[str]] = []
    sample_ys = [y0 + 1, y0 + 2, y1 - 2, y1 - 1]
    sample_ys = [y for y in sample_ys if y0 <= y <= y1]
    for x in range(w):
        counts: Dict[str, int] = {}
        for y in sample_ys:
            c = _classify_bar_pixel(*pixels[x, y])
            if c is not None:
                counts[c] = counts.get(c, 0) + 1
        if counts:
            edge_colors.append(max(counts, key=counts.get))
        else:
            edge_colors.append(col_colors[x])

    segments: List[Tuple[int, int, str]] = []
    cur_color: Optional[str] = None
    seg_start = 0
    min_seg_w = max(20, int(w / 14))

    for x, c in enumerate(edge_colors):
        if c != cur_color:
            if cur_color is not None and (x - seg_start) >= min_seg_w:
                segments.append((seg_start, x - 1, cur_color))
            cur_color = c
            seg_start = x
    if cur_color is not None and (w - seg_start) >= min_seg_w:
        segments.append((seg_start, w - 1, cur_color))

    return segments


def _ocr_bar_text(rgb: Image.Image, x0: int, y0: int, x1: int, y1: int, color: str) -> str:
    """Extract crisp white text from a colored bar segment using threshold + Tesseract."""
    pad_x = 2
    crop = rgb.crop((max(0, x0 + pad_x), y0, min(rgb.width, x1 - pad_x), y1 + 1))
    # Upscale 3x for sharp OCR
    crop = crop.resize((crop.width * 3, crop.height * 3), Image.Resampling.LANCZOS)
    gray = crop.convert("L")

    # White text on red/blue/green/gray bar -> invert to black text on white background
    # For medium gray (DO, bg ~170, text ~235), threshold at 198 separates white text cleanly.
    # For darker red/blue/green, threshold at 150 separates white text cleanly.
    thresh = 195 if color == "gray" else 150
    bw = gray.point(lambda p: 0 if p >= thresh else 255, mode="L")
    # Add white border padding for Tesseract
    bw = ImageOps.expand(bw, border=16, fill=255)

    raw = pytesseract.image_to_string(
        bw,
        config="--psm 7 -c tessedit_char_whitelist=ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789|-/",
    ).strip()
    return re.sub(r"\s+", "", raw).upper()


def _normalize_bar_code(raw_text: str, color: str) -> Tuple[str, str]:
    """
    Normalize OCR bar text into (primary_code, raw_label).
    Handles common Tesseract confusions such as:
    - 'JXO032|SEA' or 'JX032/SEA' -> ('JX032', 'JX032|SEA')
    - 'JX870|0KA' -> ('JX870', 'JX870|OKA')
    - '-SHO6' -> ('SH06', 'SH06')
    - '0' on gray bar -> ('DO', 'DO')
    """
    cleaned = re.sub(r"^[-|/.]+|[-|/.]+$", "", raw_text.replace(" ", "").upper())

    # Flight pairing with destination (e.g. JX002|LAX, JXO032|SEA, JX870/0KA)
    # Sometimes '0' is doubled as 'O0' by Tesseract on compressed JPEGs.
    cleaned_flight = re.sub(r"^([A-Z]{2})O0(\d{2})", r"\g<1>0\2", cleaned)
    flight_m = re.match(
        r"^([A-Z]{2})([O0-9]{3,4})[|I1L/]+([A-Z0]{3})$", cleaned_flight
    )
    if not flight_m:
        flight_m = re.match(
            r"^([A-Z]{2})([O0-9]{3})([A-Z0]{3})$", cleaned_flight
        )
    if flight_m:
        airline = flight_m.group(1)
        num = flight_m.group(2).replace("O", "0")
        dest = flight_m.group(3).replace("0", "O")
        code = f"{airline}{num}"
        return code, f"{code}|{dest}"

    # Flight number without destination
    flight_only = re.match(r"^([A-Z]{2})([O0-9]{2,4})", cleaned_flight)
    if flight_only:
        code = f"{flight_only.group(1)}{flight_only.group(2).replace('O', '0')}"
        return code, code

    # Standby code like SH06, SH15 (fix O -> 0)
    sh_m = re.match(r"^SH([O0-9]{2})$", cleaned)
    if sh_m:
        code = f"SH{sh_m.group(1).replace('O', '0')}"
        return code, code

    # Gray bar is always Day Off (DO) in STARLUX roster
    if color == "gray" and (
        cleaned in ("DO", "D0", "00", "O0", "0", "O", "") or "D" in cleaned
    ):
        return "DO", "DO"

    duty_m = re.match(r"^(DO|AIC|OFF|SBY|TRN|REST|AL|SL|RDO|STBY)$", cleaned)
    if duty_m:
        return duty_m.group(1), duty_m.group(1)

    return cleaned or ("DO" if color == "gray" else "UNKNOWN"), cleaned


def _ocr_day_numbers_for_row(rgb: Image.Image, y0: int, bar_h: int) -> List[Optional[int]]:
    """OCR the 7 day-number cells directly above a duty bar band."""
    w = rgb.width
    col_w = w / 7.0
    num_y0 = max(0, y0 - int(bar_h * 1.45))
    num_y1 = max(num_y0 + 1, y0 - 1)
    days: List[Optional[int]] = []

    for col in range(7):
        # Day numbers are right-aligned in each column
        cx0 = int(col * col_w + col_w * 0.45)
        cx1 = int((col + 1) * col_w - 2)
        crop = rgb.crop((cx0, num_y0, cx1, num_y1))
        crop = crop.resize((crop.width * 3, crop.height * 3), Image.Resampling.LANCZOS)
        gray = crop.convert("L")
        bw = gray.point(lambda p: 0 if p < 175 else 255, mode="L")
        bw = ImageOps.expand(bw, border=12, fill=255)
        txt = pytesseract.image_to_string(
            bw, config="--psm 7 -c tessedit_char_whitelist=0123456789"
        ).strip()
        m = re.search(r"\d{1,2}", txt)
        if m:
            val = int(m.group(0))
            days.append(val if 1 <= val <= 31 else None)
        else:
            days.append(None)
    return days


def _build_month_week_dates(year: int, month: int) -> List[List[date]]:
    """Build standard Sunday-first calendar week rows for (year, month)."""
    first = date(year, month, 1)
    # Sunday = 0, Monday = 1, ..., Saturday = 6
    leading = (first.weekday() + 1) % 7
    start = first - timedelta(days=leading)
    days_in_month = calendar.monthrange(year, month)[1]
    num_weeks = (leading + days_in_month + 6) // 7

    weeks: List[List[date]] = []
    cur = start
    for _ in range(num_weeks):
        weeks.append([cur + timedelta(days=i) for i in range(7)])
        cur += timedelta(days=7)
    return weeks


def _match_row_to_week(
    ocr_days: List[Optional[int]], candidate_weeks: List[List[date]], fallback_idx: int
) -> List[date]:
    """Match a row's OCR'd day numbers to the best matching calendar week."""
    best_week = candidate_weeks[min(fallback_idx, len(candidate_weeks) - 1)]
    best_score = -1
    for week in candidate_weeks:
        score = sum(
            1 for d_ocr, d_cal in zip(ocr_days, week)
            if d_ocr is not None and d_ocr == d_cal.day
        )
        if score > best_score:
            best_score = score
            best_week = week
    return best_week


def parse_roster_image(image_path: str) -> Dict[str, Any]:
    """
    Run real Tesseract OCR + STARLUX calendar grid & multi-day bar recognition
    on an image file. Falls back to line-based text OCR if no grid bars found.
    """
    _require_ocr_dependencies()
    img = Image.open(image_path).convert("RGB")
    year, month, header_text = _detect_year_month(img)
    bands = _find_bar_bands(img)

    if bands:
        w = img.width
        col_w = w / 7.0
        weeks = _build_month_week_dates(year, month)
        entries: List[Dict[str, Any]] = []
        raw_lines: List[str] = [f"偵測月份: {year}.{month:02d}（STARLUX 月曆格線模式）"]

        for row_idx, (y0, y1) in enumerate(bands):
            bar_h = max(12, y1 - y0 + 1)
            ocr_days = _ocr_day_numbers_for_row(img, y0, bar_h)
            week_dates = _match_row_to_week(ocr_days, weeks, row_idx)
            segments = _find_horizontal_segments(img, y0, y1)

            for x0, x1, color in segments:
                col_start = max(0, min(6, int(round(x0 / col_w))))
                col_end = max(col_start, min(6, int(round((x1 + 1) / col_w)) - 1))
                ocr_txt = _ocr_bar_text(img, x0, y0, x1, y1, color)
                code, raw_label = _normalize_bar_code(ocr_txt, color)
                span_days = col_end - col_start + 1

                for c in range(col_start, col_end + 1):
                    d = week_dates[c]
                    # Skip trailing/leading off-month days? Keep them flagged so user can see or uncheck,
                    # or include current-month days by default (matching monthly roster import!).
                    is_current_month = (d.year == year and d.month == month)
                    entries.append({
                        "dateKey": d.isoformat(),
                        "rawCode": code,
                        "rawLabel": raw_label,
                        "color": color,
                        "spanDays": span_days,
                        "dayIndexInSpan": (c - col_start) + 1,
                        "isCurrentMonth": is_current_month,
                    })
                raw_lines.append(
                    f"第{row_idx + 1}週 {week_dates[col_start].strftime('%m/%d')}"
                    + (f"-{week_dates[col_end].strftime('%m/%d')}" if span_days > 1 else "")
                    + f"  {raw_label} ({color})"
                )

        # Deduplicate by (dateKey, rawCode) preserving chronological order
        seen = set()
        unique_entries = []
        for item in sorted(entries, key=lambda x: x["dateKey"]):
            k = (item["dateKey"], item["rawCode"])
            if k not in seen:
                seen.add(k)
                unique_entries.append(item)

        # Merge cross-week consecutive flight bars of the same code (e.g. Sat 12/05 + Sun 12/06 JX741)
        i = 0
        while i < len(unique_entries):
            cur = unique_entries[i]
            if cur["color"] != "red":
                i += 1
                continue
            j = i
            while j + 1 < len(unique_entries):
                nxt = unique_entries[j + 1]
                d_cur = date.fromisoformat(unique_entries[j]["dateKey"])
                d_nxt = date.fromisoformat(nxt["dateKey"])
                if (
                    nxt["color"] == "red"
                    and nxt["rawCode"] == cur["rawCode"]
                    and (d_nxt - d_cur).days == 1
                ):
                    j += 1
                else:
                    break
            total_span = j - i + 1
            for k_idx in range(i, j + 1):
                unique_entries[k_idx]["spanDays"] = total_span
                unique_entries[k_idx]["dayIndexInSpan"] = (k_idx - i) + 1
            i = j + 1

        return {
            "mode": "starlux_grid",
            "year": year,
            "month": month,
            "rawText": "\n".join(raw_lines),
            "entries": unique_entries,
        }

    # Fallback: general text OCR
    full_text = pytesseract.image_to_string(img, config="--psm 6")
    return {
        "mode": "plain_text",
        "year": year,
        "month": month,
        "rawText": full_text,
        "entries": [],
    }


if __name__ == "__main__":
    import json
    import sys

    for path in sys.argv[1:]:
        result = parse_roster_image(path)
        print(f"=== {path} ===")
        print(json.dumps(result, ensure_ascii=False, indent=2))
