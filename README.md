# SkyWorker（飛行班表小幫手）

離線優先的飛行班表 OCR 辨識、內建行事曆、飛行統計與親友雲端共享 App（Flutter — **iOS / Android / Web** 三平台支援）。

> 📋 專案開發進度請見 [docs/PROGRESS.md](docs/PROGRESS.md)｜🎨 專屬設計系統請見 [docs/DESIGN_SYSTEM.md](docs/DESIGN_SYSTEM.md)｜🔥 Firebase 設定指南請見 [docs/FIREBASE_SETUP.md](docs/FIREBASE_SETUP.md)｜🌐 Web 線上版：https://zac-cyber1130.github.io/SkyWorker/

---

## 核心功能

1. **首次模式引導（組員模式 / 親友模式）**
   - **組員模式**：支援 **Firebase 匿名快速開始** 或 **首次直接註冊／登入 Email**（含行內即時密碼錯誤提示），開啟即可產生專屬 6 碼安全邀請碼（`SKY-XXXXXX`），綁定 Email 後換機／重裝 App 或切換至 Web 版可自動還原原邀請碼與雲端班表（並於「共享行事曆」支援手動「從雲端下載我的班表」）；於「設定 → 使用模式」組員模式旁提供「登出」選項（登出時保留本機班表）。
   - **親友模式**：完全免註冊、免登入，輸入組員邀請碼即可於**每次開啟 App 時自動同步一次**（減少頻繁呼叫雲端），並提供「手動同步雲端」按鈕與本機離線快取。
   - 已完成 **Web / iOS / Android** 三平台 Firebase 設定（`lib/firebase_options.dart`、`ios/Runner/GoogleService-Info.plist`、`android/app/google-services.json`）。

2. **飛行行事曆（預設首頁 · Style 3 精品航空介面）**
   - 7 欄柔霧白卡月曆支援切換上／下個月、快速返回今天與今日標示；搭配懸浮圓角膠囊底部導覽列與柔和粉彩狀態標籤。
   - **登機證造型行程詳情卡與 12 款 SkyStar Crew 日常星星**：每張行程卡統一呈現頂部品牌色帶、虛線撕裂線與隨機情境散落的 **12 款星星小夥伴**（機長、空服員、機工長、休假、俏皮眨眼、努力核對、咖啡續命、元氣歡呼、昏頭轉向時差、趕班狂奔、愛睏待命、探頭打招呼），機型與城市航線自動分行清晰呈現。
   - **同趟配對兩行顯示**：支援跨日／單日來回兩行顯示（如 `JX800` / `JX801`）、高亮同趟配對區間，點選任一天可展開整趟去回程與外站明細，並支援手動新增、編輯、刪除與檢視已訂閱親友唯讀班表。

3. **飛行統計與雙卡片 Gemini AI 分析**
   - **上半部本機數據區**：離線計算當月累積飛行時數（去＋回程）、飛行航段／天數、外站時數（`XX小時`）、休假（含 `DO`/`HDO`/`OFF`）與勤務（含 `AIC`/`CCD`/`MTM`/`PT5`/`SHxx`/`SBY`）天數，以及各執飛機型累積時數與進度條（超過 24 小時自動換算 `X天Y小時Z分`）。
   - **下半部獨立 AI 分析專區（持久化保存各月結果）**：透過 **Google Gemini API ＋ Google Search 聯網查核**（`gemini-2.5-flash` → `gemini-2.5-flash-lite` → 自動探索備援，遇 HTTP 429/503 自動輪換模型或降級標準模式），各月份最後一次分析結果自動持久化保存於本機（切換月份或重開 App 均不消失），並拆分為兩張結構化卡片呈現：
     - **卡片 1｜本月已執飛航班**：依 Google 資料摘要準點率與延誤概況、已飛行累計時數，並獨立列出截至今日「已飛行各機型時數」。
     - **卡片 2｜本月未執飛航班**：逐筆條列尚未執飛航班日期、編號、目的地城市、當日天氣概況與具體穿衣建議。

4. **極速混合雙引擎班表匯入與辨識（設定 → 匯入當月班表）**
   - 提供 **「極速混合（預設）」／「純離線」／「AI 視覺」** 三模式切換：
     - **純離線強化引擎（< 1 秒）**：結合 Google ML Kit 與純 Dart 星宇月曆格線解析器（[`StarluxGridParser`](lib/services/starlux_grid_parser.dart)），具備自動左右邊界偵測、RGB+HSV 抗偏色條辨識、雙引擎月份判定（標題 OCR 容錯如 `2026.0CT` ＋ 格內 7 欄日期數字反推驗證）、機場三碼＋資料庫模糊糾錯、第二層副勤務條（如 `PT5`）、選擇性 Pass-2 3× 高對比反白裁切重辨識，以及零靜默漏格（無法讀字色條標記為「未辨識」黃卡）。
     - **極速 Gemini Vision 多模態引擎（~1.5–2.5 秒）**：原圖自動縮放（≤ 1280px）＋極簡 JSON 輸出，於「極速混合」模式偵測到待確認項目時自動在背景精準校對，亦支援一鍵「AI 校對」與 **Web 瀏覽器直接截圖辨識**。
   - 自動執行去回程展開與跨週／跨月／跨年相鄰航班合併；存入本機 SQLite（支援日期衝突覆蓋／保留）後詢問是否上傳雲端，並向 Firebase 回查比對確認。

5. **設定與系統功能選單**
   - **頂部登機證個人卡**：顯示組員／親友身分、雙行錯落排版 Email（`@` 前靠左、`@` 後靠右）與專屬邀請碼一鍵複製。
   - **代碼資料庫**：內建星宇航空現役 **120 筆代碼**（含 55 組去回程航班與 `DO`/`HDO`/`AIC`/`CCD`/`MTM`/`PT5`/`SH06`/`SH15`/`SBY` 勤務代碼，版本 `2026.12.5`），支援搜尋與 CRUD，隨 App 更新自動導入。
   - **介面風格**：支援「星宇大地金（預設）」、「長榮經典綠」、「華航經典藍」三套 Style 3 航空主題即時切換。
   - **使用模式與共享行事曆**：隨時切換組員／親友模式、註冊／登入／登出 Email、複製或一鍵撤銷重設 `SKY-XXXXXX` 邀請碼、管理訂閱、從雲端下載我的班表與手動同步雲端。
   - **連接 AI (API KEY)**：以 **`flutter_secure_storage`** 加密儲存 Google Gemini API Key（iOS Keychain / Android KeyStore / WebCrypto，不再明碼存 SQLite），供當月 AI 班表分析與 AI 視覺 OCR 共用。
   - **關於與開放原始碼授權**：顯示版本資訊、**AI API 使用注意事項（提醒資料可能由 AI 廠商利用並用於訓練 AI 模型）** 與開放原始碼授權聲明（含 Tesseract OCR Apache-2.0 全文於 [licenses/THIRD_PARTY_LICENSES.txt](licenses/THIRD_PARTY_LICENSES.txt)）。

---

## 版本更新紀錄（Changelog）

### `v1.7.0` 專屬 GUI、品牌與 AI 體驗升級（2026-12-25 – 2026-12-26）
- **Style 3 精品航空專屬 GUI ＋ 12 款 SkyStar Crew 日常星星（`086eda7`、`bc7f0c9`、`9888bcf`）**：
  - 建立 [`docs/DESIGN_SYSTEM.md`](docs/DESIGN_SYSTEM.md)、[`SkyThemeExtension`](lib/theme/app_theme.dart) 與共用元件庫 [`lib/widgets/sky/sky_widgets.dart`](lib/widgets/sky/sky_widgets.dart)（登機證卡 `SkyBoardingPassCard`、柔霧白卡、懸浮圓角膠囊導覽列、狀態膠囊與虛線上傳區），同步適配星宇金／長榮綠／華航藍三套主題。
  - 導入 **12 款去背透明 SkyStar Crew 星星小夥伴**，依休假／待命／外站／執飛情境自然隨機散落於各頁面。
  - 修正登入頁與綁定彈窗行內錯誤提示，消除全介面不必要的 `…` 截斷與重複前綴文字。
- **全平台品牌更名為 `SkyWorker` ＋ 放大版 Skywalker 諧音主 Logo（`1c95297`、`9888bcf`、`100cc3e`）**：
  - 以 Skywalker 諧音設計「往左拖箱狂奔星星」專屬主 Logo（`1.25×` 滿版構圖）並全面更新 iOS / Android / Web 全套啟動圖示。
  - 將 iOS `Info.plist`、Android `AndroidManifest.xml`、Web 與 App 內所有顯示名稱統一更新為 **`SkyWorker`**。
- **登機證排版與組員 Email 實機精修（`e8c0959`）**：
  - 修正登機證航班編號（如 `JX822`）斷字換行問題、統一每張登機證皆附虛線撕裂線與吉祥物、將備註中「機型」與「城市航線說明」依 `｜` 自動分行顯示，並將設定頁組員 Email 改為 `@` 前靠左、`@` 後靠右雙行錯落排版。
- **Gemini 429 容錯、各月份 AI 分析持久化與雙卡片結構化顯示（`e8c0959`、`100cc3e`）**：
  - 新增 HTTP 429/503 自動模型輪換與無搜尋標準模式降級，顯著降低免費方案分析失敗機率。
  - 各月份最後一次 AI 分析結果自動快取並持久化存於本機（切換月份或重開 App 均保留並顯示更新時間）。
  - 於「執飛機型時數」下方獨立劃分 AI 專區，改寫 Prompt 並以 **「本月已執飛航班」**（準點率、已飛時數、已飛行各機型時數）與 **「本月未執飛航班」**（逐筆條列未飛航班、當日天氣與穿衣建議）兩張卡片清楚顯示。

### `v1.7.0`（2026-12-24）
- **跨平台同步、隱私安全與底部列細節優化**：
  - **底部導覽列高度微調**：高度調整為 `60` 並增加頂部 4pt 呼吸留白與細線分隔。
  - **修復 Web 版登入帳號無法同步雲端班表 BUG**：修正 Firebase Web 啟動非同步還原 `authStateChanges` 時誤覆寫匿名 Session、登入後強制刷新 ID Token（含 `permission-denied` 自動重試）、改以 `Source.server` 優先查詢並取消 `.limit(1)` 避免讀到空檔、修正 `CalendarEvent.fromMap` JS 數值轉型與跨裝置 `id` 碰撞、補上開啟 App／重新整理 Web 自動拉取雲端新班表與「從雲端下載我的班表」按鈕。
  - **親友端改為開啟 App 自動同步一次**：移除 Firestore `snapshots()` 持續監聽以降低雲端讀取次數，改為每次開啟 App 自動同步一次＋保留手動同步按鈕。
  - **AI API 隱私注意事項**：於「設定 → 關於」（及 AI 金鑰設定頁）明確提醒資料可能由 AI 廠商利用並用於訓練 AI，請確認知悉後再使用。
  - **API Key 安全加密儲存**：導入 `flutter_secure_storage` 取代明碼存 SQLite，並自動將舊版明碼金鑰遷移至加密區後清除明碼紀錄。
- **UI 黃金比例字級與全介面單行標題優化**：
  - 建立繁體中文行動端黃金比例字級階層（AppBar `18pt` / 彈窗標題 `17.5pt` / 區塊標題 `15pt` / 卡片標題 `14pt` / 正文 `13pt` / 輔助說明 `12pt` / 精簡按鈕與等寬數字 `tabularFigures`）。
  - 於全域 `MaterialApp.builder` 鎖定系統字體縮放區間（`0.90–1.12`），搭配 `maxLines: 1`、`TextOverflow.ellipsis` 與 `FittedBox(fit: BoxFit.scaleDown)`，徹底消除 iPhone／Android 各頁面、彈窗與按鈕標題折成兩行的問題。
  - 精煉全 App 9 個 UI 檔案共 28 處標題與按鈕文案（含行事曆／代碼卡片自動去除重複航空公司前綴），並統一「關於」頁版本至 `v1.7.0`。
- **方案 C 極速混合雙引擎 OCR**：
  - **強化離線引擎**：自動偵測日曆左右留白邊界、RGB+HSV 抗偏色條分類、機場三碼＋資料庫模糊糾錯（如 `JK8O4|NRT` → `JX804`）、支援第二層副勤務條與新增 `PT5` 預設代碼（120 筆，版本 `2026.12.5`）、選擇性 Pass-2 3× 反白高對比局部裁切重辨識，以及零靜默漏格（輸出 `UNKNOWN` 待確認卡片）。
  - **極速 Gemini Vision OCR**：新增 `GeminiVisionOcrService`（自動縮圖 ≤ 1280px ＋極簡 JSON ＋ HTTP 404 自動探索模型備援），支援 Web 版直接圖片辨識。
  - **漸進式混合匯入介面**：匯入頁新增「極速混合／純離線／AI 視覺」三模式切換、耗時顯示與背景自動 AI 校對／一鍵「AI 校對」。
- **AI 當月班表分析升級（Google Search 聯網查核）**：啟用 `tools: [{"google_search": {}}]`，針對已執飛航班分析準點率與已飛行時數，針對尚未執飛航班查詢目的地當地天氣並提供穿著建議，並於飛行統計頁新增對應資訊卡片。

### `v1.6.1`（2026-12-23）
- **多月份雙引擎 OCR 辨識**：強化標題年月 OCR 字元混淆容錯（如 `2026.0CT`、`2026.N0V`、`2026OCT`）並以月曆格 7 欄實際日期數字反推與交叉驗證，徹底修正非當月班表（如 10 月）誤判成系統當月（12 月）問題。
- **底部導覽列與 OCR 細節修復**：修正底部導覽列誤帶入 iOS 59pt／Android 狀態列上方多餘白框（`removeTop: true`、高度 `56`）；修正 `DO` 誤併當日日期（`DO02`/`DO03`）；移除匯入頁「載入範例測試」與「貼上文字測試」按鈕並修正深色 AppBar「清除」對比色。
- **Gemini AI 分析 404 修復**：汰換退役的 `gemini-2.0-flash`，改依序呼叫最新官方模型（`gemini-3.5-flash-lite` → `gemini-helium` → `gemini-2.5-flash-lite`）＋ `x-goog-api-key` Header ＋ HTTP 404 自動查詢 `/v1beta/models` 備援與中文錯誤提示；補齊統計頁對 `HDO` 與 `CCD`/`MTM` 分類。

### `v1.6.0`（2026-12-22）
- **裝置端星宇月曆格線 OCR 落地**：實作純 Dart `StarluxGridParser`，結合像素色條偵測與 ML Kit 元素座標離線解析 5/6 週星宇截圖，並於預設代碼庫新增 `HDO`/`CCD`/`MTM`。
- **iOS / Android 實機回饋修正**：首次啟用支援直接註冊新 Email 或登入既有帳號（含 Firebase 錯誤中文化）、於「使用模式 → 組員模式」旁新增登出按鈕、簡化行事曆標題為「飛行行事曆」，並修正 Android 15 Edge-to-Edge 下方三鍵導覽列遮擋彈窗問題。

### `v1.5.0`（2026-12-22）
- **Flutter App 完整配對展開與月曆兩行顯示**：將去回程自動展開、跨週／跨月／跨年合併與月曆兩行顯示完整移植至 Flutter App；移除 OCR 失敗靜默回傳假班表。
- **三平台 Firebase 設定與 GitHub Actions 自動化建置**：接通 Web / iOS / Android Firebase 設定，建立 Flutter Web（GitHub Pages）、iOS Unsigned `.ipa`（macOS 26 / Xcode 26）與 Android `.apk`（JDK 21 + R8 ProGuard）三條自動建置流程。

### `v1.4.0`（2026-12-15）
- **Firebase 雲端即時訂閱同步（Firestore + Auth，Spark 免費方案適用）**：導入 `firebase_core`、`cloud_firestore`、`firebase_auth`，新增 [`firestore.rules`](firestore.rules) 與 [`docs/FIREBASE_SETUP.md`](docs/FIREBASE_SETUP.md)。
- **首次啟動模式引導、6 碼安全邀請碼與上傳回查驗證**：完成匿名登入＋選配 Email 綁定、`SKY-XXXXXX` 防撞碼與撤銷重設、OCR 存入本機後詢問上傳與回查確認、親友手動同步與第三方授權檔。

### `v1.1.0` – `v1.3.0`
- 完成三套航空主題（星宇金／長榮綠／華航藍）與專屬 App Logo、星宇現役 110 筆航線資料庫導入、「飛行統計」獨立分頁與執飛機型飛時統計、以及初期網頁預覽原型（`tools/`）。

---

## 開發、測試與自動化建置

```bash
flutter pub get
flutter analyze
flutter test
flutter build web --release --base-href /SkyWorker/
flutter run
```

### GitHub Actions 自動建置工作流
- **Web 部署**：[`.github/workflows/deploy-web.yml`](.github/workflows/deploy-web.yml)（執行 `flutter analyze` + `flutter test` 並部署至 GitHub Pages）
- **Android APK**：[`.github/workflows/build-android-apk.yml`](.github/workflows/build-android-apk.yml)（產出 `SkyWorker-android-apk`）
- **iOS Unsigned IPA**：[`.github/workflows/build-ios-ipa.yml`](.github/workflows/build-ios-ipa.yml)（產出 `SkyWorker-ios-unsigned-ipa`，供 Sideloadly / AltStore 簽署安裝）

### 啟動本機網頁互動預覽伺服器（開發工具）
```bash
python3 tools/preview_server.py
```
> 註：`tools/roster_ocr.py` 已支援延遲載入，未安裝 `tesseract` / `pytesseract` 時仍可正常啟動預覽伺服器介面與非 OCR API。
