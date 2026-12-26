# SkyWorker Design System Specification (Style 3: Boutique Aviation × Cute Accents)

本文件為 **SkyWorker（飛行班表小幫手）** 專屬 GUI 設計規範，採「**極簡精品 × 可愛點綴風**」美學定位：在保留航空專業俐落排版、黃金比例字級與三套航空主題切換的前提下，融入登機證卡片語言、柔和光影、懸浮膠囊導覽列，以及隨機散落於各頁面的 **SkyStar Crew** 星星航空小夥伴。

---

## 1. 品牌與視覺原則

- **克制的精品留白**：以溫潤象牙白／淺霧底色取代沉重色塊與生硬實心頂部列，卡片間距寬鬆、邊框細膩（`1px` 低對比分隔線＋柔霧擴散陰影）。
- **航空語彙融入日常元件**：航班詳情、個人邀請碼與 OCR 預覽均融入**登機證（Boarding Pass）**元素（頂部色帶、左右半圓缺口與虛線撕裂線）。
- **低調可愛記憶點**：**SkyStar Crew**（機長、空服員、機工長、休假）四隻香檳金星星隨機自然散落於常用卡片角落、空狀態與引導頁，不設繁瑣角色開關，維持驚喜感與專業度平衡。
- **三套航空主題一致適配**：所有自訂元件透過 `SkyThemeExtension` 讀取色票，切換「星宇大地金／長榮經典綠／華航經典藍」時，底色、金條、膠囊高亮與陰影皆同步無縫切換。

---

## 2. 色彩系統（Color Tokens）

| Token | 星宇大地金（預設） | 長榮經典綠 | 華航經典藍 | 用途 |
| :--- | :--- | :--- | :--- | :--- |
| `canvasBg` | `#F7F5F2` | `#F3F8F5` | `#F4F7FB` | 全站背景（溫潤象牙／淺霧底） |
| `surfaceCard` | `#FFFFFF` | `#FFFFFF` | `#FFFFFF` | 主要卡片表面 |
| `surfaceTint` | `#FBF9F5` | `#F7FBF8` | `#F7FAFE` | 次級資訊區塊／登機證副票區 |
| `accentPrimary` | `#231F20` | `#005A32` | `#003B71` | 主文字、主要按鈕底色 |
| `accentGold / Brand` | `#A6895B` | `#007A43` | `#1C5AA6` | 登機證頂條、進度條、圖示強調 |
| `accentSecondary` | `#C4A574` | `#E87722` | `#C8102E` | 次強調點綴 |
| `navPillActive` | `#EFE8DC` | `#DCF0E4` | `#DCE8F6` | 懸浮膠囊導覽列選中底色 |
| `borderSubtle` | `#EAE4DA` | `#DCEAE1` | `#DCE6F2` | 卡片微細邊框與分隔線 |
| `flightBarBg` | `#A6895B` | `#006E3C` | `#0E4D8A` | 行事曆配對航班條 |
| `dayOffBg / Fg` | `#F2EDFA` / `#6E569E` | `#F2EDFA` / `#6E569E` | `#F2EDFA` / `#6E569E` | `DO`/`HDO`/`OFF` 可愛粉紫休假膠囊 |
| `layoverBg / Fg` | `#F7EFE2` / `#8A6B3E` | `#FFF2E6` / `#B55812` | `#FCECEF` / `#A3162D` | 外站停留柔和膠囊 |
| `dutyBg / Fg` | `#EEF4FA` / `#3A648C` | `#EAF4EE` / `#206342` | `#EDF3FB` / `#28548A` | 待命／勤務柔和膠囊 |

---

## 3. 字級與排版（Typography）

延續 `v1.7.0` 繁體中文行動端黃金比例字級與 `MediaQuery.withClampedTextScaling(0.90–1.12)`：
- **頂部頁首標題**：`18pt` Bold（搭配細膩圖示，淺底深字取代沉重黑底）
- **彈窗 / 主數字標題**：`17.5–28pt` Bold + `FontFeature.tabularFigures()`（時數、日期等寬對齊）
- **區塊標題（`titleMedium`）**：`15pt` SemiBold
- **卡片標題（`titleSmall`）**：`14pt` SemiBold
- **內文（`bodyMedium`）**：`13pt` Regular
- **輔助說明（`bodySmall`）**：`12pt` Regular，暖灰 `#6E675F`

---

## 4. 圓角、陰影與間距（Shape & Elevation）

- **主卡片圓角**：`20px`
- **次卡片 / Bento 小卡圓角**：`16px`
- **膠囊按鈕 / 狀態貼紙**：`999px`（Stadium）
- **懸浮底部導覽列**：`28px` 全圓角膠囊，左右外距 `16px`，柔和擴散陰影 `BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 20, offset: Offset(0, 6))`
- **一般卡片陰影**：`BoxShadow(color: Color(0x0D1E1C1A), blurRadius: 16, offset: Offset(0, 4))`

---

## 5. SkyStar Crew 吉祥物素材與散落規則

所有素材放置於 `assets/mascots/`（去背透明 PNG，共 12 款日常角色）：
- `star_captain.png`（機長星星）、`star_cabin_crew.png`（空服員星星）、`star_engineer.png`（機工長星星）、`star_day_off.png`（休假星星）
- `star_playful_wink.png`（俏皮眨眼）、`star_hard_work.png`（努力核對班表）、`star_coffee_fuel.png`（咖啡續命）、`star_yay_cheer.png`（元氣歡呼）
- `star_dizzy_jetlag.png`（昏頭轉向／時差）、`star_rushing.png`（趕班狂奔）、`star_sleepy_standby.png`（愛睏待命）、`star_peeking_hi.png`（探頭打招呼）

**隨機散落原則**：
- 透過 `SkyMascotSticker` 共用元件呈現，提供 `seed` 或依情境自動挑選：
  - 休假日／空狀態優先出現 `star_day_off.png`（或隨機搭配）
  - 飛行行事曆詳情登機證、飛行統計主卡、匯入班表上傳區、設定邀請碼卡、首次引導頁自然散落四位角色，每次開啟或不同日期／區塊都能遇見不同小夥伴。

---

## 6. 核心共用元件庫（`lib/widgets/sky/`）

1. `SkyBoardingPassCard`：含頂部品牌色帶、左右半圓撕票缺口與虛線分隔線的精品登機證卡片。
2. `SkySurfaceCard`：統一圓角 `20px`、微細邊框與柔和陰影的極簡白卡。
3. `SkyFloatingNavBar`：懸浮磨砂膠囊底部導覽列（3 分頁：飛行行事曆、飛行統計、設定）。
4. `SkyStatusPill`：可愛圓角狀態膠囊（內建小圖示：休假月亮、外站行李箱、航班小飛機、勤務星光）。
5. `SkyMascotSticker`：負責載入並自然呈現隨機／指定 SkyStar Crew 透明貼紙，附微浮動或輕量進場質感。
