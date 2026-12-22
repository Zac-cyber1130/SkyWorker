# SkyWorker（飛行班表小幫手）專案進度表

> 盤點日期：2026-12-22（實測驗證）｜版本：`v1.4.0+4`｜分支：`main`
> 實測結果：`flutter analyze` 0 issues、`flutter test` 6/6 通過（本機離線 loopback 模式）、`assets/default_flight_codes.json` 有效（116 筆，55 筆含 `return_code`）、`tools/preview_server.py` 在未安裝 `pytesseract` 的乾淨環境啟動失敗

## 📊 總覽

| 狀態 | 項目數 | 說明 |
|---|---|---|
| ✅ 已完成 | 19 | Flutter App 內已實作且通過本機測試（含 Firebase 雲端共享程式碼與安全規則） |
| 🟡 進行中 | 5 | 部分完成（缺行動端 Firebase 設定檔／Gradle plugin，或僅在 `tools/` 網頁原型完成） |
| ⬜ 未完成 | 5 | 尚未開始（上架設定、匯出備份、多語系、CI、錯誤追蹤） |
| 🔧 待改善 | 10 | 已有功能但品質／正確性／啟動容錯需加強 |

**整體完成度（實測評估）**：程式碼完成度約 **70–75%**｜實機端對端可用度約 **60–65%**（Firebase 實機設定檔與去回程配對尚未在 App 落地）

```mermaid
flowchart LR
    A["✅ 已完成 19"] --- B["🟡 進行中 5"] --- C["⬜ 未完成 5"] --- D["🔧 待改善 10"]
```

圖例 — 優先級：🔴 P0 必須 / 🟠 P1 重要 / 🟢 P2 可延後

---

## ✅ 已完成

| # | 模組 | 項目 | 相關檔案 |
|---|---|---|---|
| D1 | 資料層 | SQLite 本機資料庫（代碼、行程、設定、訂閱四表）與 schema 升級（`return_code`、`pairing_id` 欄位） | `lib/data/local_database.dart` |
| D2 | 資料層 | 內建星宇 110 筆航班＋勤務代碼，版本號比對自動導入 | `assets/default_flight_codes.json` |
| D3 | 代碼資料庫 | 代碼搜尋、新增、編輯、刪除（含回程代碼欄位） | `code_database_screen.dart`、`flight_code_editor_sheet.dart` |
| D4 | 行事曆 | 7 欄月曆、上/下月切換、返回今天、今日底色樣式 | `calendar_screen.dart` |
| D5 | 行事曆 | 手動新增／編輯／刪除行程 | `event_editor_sheet.dart` |
| D6 | 匯入 | 選圖 → ML Kit 文字辨識 → 日期＋代碼解析 → 已知／未知代碼比對 | `ocr_service.dart`、`roster_parser.dart` |
| D7 | 匯入 | 未定義代碼可現場建立新代碼並重新比對 | `import_roster_screen.dart` |
| D8 | 匯入 | 日期衝突偵測（覆蓋／保留並新增） | `import_roster_screen.dart`、`roster_controller.dart` |
| D9 | 統計 | 當月飛時、航段、飛行天數、休假／勤務天數、外站時數 | `flight_stats_screen.dart` |
| D10 | 統計 | 各機型累積時數（`X小時Y分` / `X天Y小時Z分`） | `ai_analysis_service.dart` |
| D11 | AI | Gemini API 當月分析並回寫統計欄、API Key 本機儲存 | `ai_analysis_service.dart` |
| D12 | 介面 | 三套航空主題（星宇金／長榮綠／華航藍）切換並持久化 | `app_theme.dart`、`settings_screen.dart` |
| D13 | 介面 | 底部導覽（行事曆／統計／設定）、設定頁 Icon 選單、App Logo | `home_shell.dart` |
| D14 | 品質 | 單元測試＋Widget 流程測試（6/6 通過）、`flutter analyze` 0 issues | `test/widget_test.dart` |
| D15 | 雲端共享 | **Firebase 雲端後端整合**：導入 `firebase_core` / `cloud_firestore` / `firebase_auth`，完成 `shared_rosters/{inviteCode}` 讀寫、Firestore `snapshots()` 即時訂閱、離線快取與安全規則（`allow get`／禁 `list`／`ownerUid` 保護） | `cloud_sync_service.dart`、`main.dart`、`firestore.rules` |
| D16 | 身分與權限 | **首次組員／親友模式引導 ＋ 匿名＆選配 Email 綁定**：組員採 Firebase 匿名登入（可選配 Email 綁定以便換機／重裝還原原邀請碼與雲端班表）；親友模式免登入訂閱 | `onboarding_screen.dart`、`roster_controller.dart` |
| D17 | 雲端共享 | **專屬 6 碼安全邀請碼（`SKY-XXXXXX`）與撤銷重設**：`Random.secure()` ＋ Firestore Transaction 防撞碼，支援於設定頁一鍵撤銷舊碼並重設新碼 | `cloud_sync_service.dart`、`settings_screen.dart` |
| D18 | 匯入與同步 | **OCR 匯入後雲端上傳確認與回查比對 ＋ 親友手動同步按鈕**：存入本機後詢問是否上傳並向雲端回查驗證；親友端除即時監聽外亦提供「手動同步雲端」按鈕 | `import_roster_screen.dart`、`calendar_screen.dart`、`settings_screen.dart` |
| D19 | 法遵／授權 | 新增 Tesseract OCR Apache-2.0 第三方授權全文，並於「設定 → 關於」加入低調的「開放原始碼授權」入口 | `licenses/THIRD_PARTY_LICENSES.txt`、`settings_screen.dart` |

---

## 🟡 進行中（原型完成 / App 實機設定待補）

| # | 優先 | 項目 | 目前狀態 | 剩餘工作 | 預估 |
|---|---|---|---|---|---|
| P1 | 🔴 | 去回程自動展開 | 僅 `preview_ui.html` 實作；App 匯入時一個代碼只產生一筆行程 | 依 `returnCode` 展開回程、多日班（出發日／外站／返台日）邏輯移植至 Flutter | 2–3 天 |
| P2 | 🔴 | `pairingId` 配對與月曆一格兩行顯示 | App 有 `pairingId` 欄位與明細查詢，但匯入從未寫入；月曆格 `maxLines: 1` | 匯入時產生 `pairingId`；月曆格改兩行顯示去/回程代碼 | 1–2 天 |
| P3 | 🔴 | 跨週相鄰航班合併、跨月完整匯入 | 僅原型實作 | 移植合併規則並補測試 | 1–2 天 |
| P4 | 🟠 | 星宇月曆格線＋色條 OCR | 僅 `tools/roster_ocr.py`（伺服器 Tesseract） | 決策：移植到裝置端（ML Kit + 影像分析）或 App 呼叫後端 OCR API | 3–5 天 |
| P5 | 🟠 | 行動端 Firebase 平台設定檔與 Gradle 外掛 | App 端程式碼與安全規則已完成，但專案缺少 `google-services.json`、`GoogleService-Info.plist`、`lib/firebase_options.dart`，且 `android/app/build.gradle.kts` 尚未套用 `com.google.gms.google-services`；目前實機啟動 `Firebase.initializeApp()` 會退回本機離線 loopback | 執行 `flutterfire configure` 或放入平台設定檔並啟用 Gradle plugin，完成實機端對端驗證 | 0.5 天 |

---

## ⬜ 未完成

| # | 優先 | 項目 | 說明 | 預估 |
|---|---|---|---|---|
| N4 | 🟠 | 上架設定 | App 名稱、Bundle ID / applicationId、圖示、Release 簽章（目前 Android `build.gradle.kts` 仍使用 `debug` 簽章）、隱私權政策 | 1–2 天 |
| N5 | 🟢 | 資料備份／匯出 | 匯出 CSV／ICS、或同步至系統行事曆 | 2 天 |
| N6 | 🟢 | 多語系 | 目前文字寫死中文 | 1–2 天 |
| N7 | 🟢 | CI 流程 | GitHub Actions：analyze + test + build | 0.5 天 |
| N8 | 🟢 | 錯誤追蹤／記錄 | Crashlytics 或 Sentry | 0.5 天 |

---

## 🔧 待改善

| # | 優先 | 項目 | 問題描述 | 建議做法 |
|---|---|---|---|---|
| I1 | 🔴 | README 與實作不一致 | README 提及的去回程合併、格線 OCR 目前僅存在 `tools/` 原型（README 已加註說明） | 完成 P1–P4 移植至 Flutter App |
| I2 | 🔴 | OCR 失敗回傳範例資料 | 非行動平台或辨識空白時回傳假班表，使用者可能誤存 | 正式版移除或明確提示，僅保留於 debug |
| I3 | 🟠 | ML Kit 只用 Latin script | 中文標題、日期格式辨識受限 | 視需求加入 Chinese recognizer |
| I4 | 🟠 | 外站時數為粗估 | `layoverDays × 24`，非實際落地到起飛間隔 | 依實際起降時間（含時區）計算 |
| I5 | 🟠 | Gemini API Key 明碼存 SQLite | 安全性不足；URL query 帶 key（`ai_analysis_service.dart`） | 改用 `flutter_secure_storage`；改用 header 傳遞 |
| I6 | 🟠 | 測試覆蓋率再提升 | 目前 6 個測試皆在本機 loopback 模式執行，尚未涵蓋配對、衝突細節與 AI 解析 | 為 parser／配對／統計補更多單元測試，目標覆蓋率 60%+ |
| I7 | 🟢 | 時區處理 | 起降時間未考慮外站時區 | 代碼資料加入時區欄位 |
| I8 | 🟢 | 套件版本 | 17 個套件有新版超出版本限制 | 定期 `flutter pub outdated` 評估升級 |
| I9 | 🟢 | 原型與 App 雙軌維護 | `tools/` 與 `lib/` 邏輯重複，易不同步 | 功能移植完成後將原型定位為測試工具或移除 |
| I10 | 🟠 | 預覽伺服器啟動缺容錯 | `tools/roster_ocr.py` 頂層硬性 `import pytesseract`，未安裝 Tesseract 的環境執行 `tools/preview_server.py` 直接報 `ModuleNotFoundError` 無法啟動 | 改為延遲載入（lazy import），未裝 OCR 套件時仍可啟動 UI 與 Firebase 預覽 |

---

## 🗓️ 里程碑進度

| 里程碑 | 範圍 | 目標 | 狀態 |
|---|---|---|---|
| **v1.4.0 – Firebase 雲端共享落地** | D15–D19、P5（程式碼與規則完成） | Firebase 匿名＋Email 綁定、`SKY-XXXXXX`、OCR 回查比對、親友即時＋手動同步 | ✅ 程式碼與網頁實測完成（待補行動端設定檔） |
| **v1.5.0 – 配對功能落地** | P1、P2、P3、I1、I2、I6 | Flutter App 實際具備去回程展開與月曆兩行顯示 | ⬜ 待進行 |
| **v1.6.0 – 辨識強化與安全優化** | P4、I3、I4、I5、I7 | 星宇月曆截圖裝置端／API 辨識強化與金鑰安全儲存 | ⬜ 待進行 |
| **v2.0.0 – 正式上架** | N4、N7、N8、N5、N6 | 送審 App Store / Google Play | ⬜ 待進行 |

```mermaid
flowchart LR
    V14["✅ v1.4.0 Firebase 雲端共享"] --> V15["v1.5.0 配對功能"] --> V16["v1.6.0 辨識與安全強化"] --> V20["v2.0.0 正式上架"]
```

---

## ☁️ 雲端架構決策：Firebase（Spark 免費方案）

> **決策日期**：2026-12-15｜**狀態**：✅ 已決定並完成整合驗證（專案：`skyworker-953f6`）

**架構摘要**
- **上傳者端（組員模式）**：查詢、OCR 匯入、編輯一律先寫入本機 SQLite（飛航模式可用）。採 **Firebase 匿名登入 ＋ 選配 Email 綁定**（`linkWithCredential` 保留原 `ownerUid` 與 `SKY-XXXXXX`，換機或重裝 App 登入原 Email 自動還原邀請碼與雲端班表）。OCR 存入本機後詢問是否上傳，上傳後立即向 Firestore 回查比對確認。
- **親友訂閱端（親友模式）**：免註冊、免登入，輸入一次 6 碼邀請碼 `SKY-XXXXXX` 即可透過 Firestore `snapshots()` 自動即時同步，並提供「手動同步雲端」按鈕與本機 SQLite 快取。
- **資料結構**：`shared_rosters/{inviteCode}`（欄位：`inviteCode`、`ownerUid`、`ownerEmail`、`ownerName`、`updatedAt`、`events`）。
- **已部署安全規則**：見專案根目錄 [`firestore.rules`](../firestore.rules)（`allow get: if true;`、`allow list` 僅限 `ownerUid` 本人、`create/update/delete` 僅限 `ownerUid` 本人且驗證 `^SKY-[A-Z2-9]{6}$`）。
- **設定指南**：見 [`docs/FIREBASE_SETUP.md`](FIREBASE_SETUP.md)（Spark 免費方案即可完整運作）。

**實作分工**
- [x] 使用者：於 Firebase Console（Spark 方案）建立專案 `skyworker-953f6`、啟用 Firestore（`asia-east1`）、匿名登入與 Email/Password 登入，並發布 `firestore.rules`
- [x] 開發：加入 Firebase 套件（`firebase_core` / `cloud_firestore` / `firebase_auth`）、改寫 `CloudSyncService`、完成組員匿名＋選配 Email 綁定、邀請碼重設、OCR 上傳回查比對、親友端即時監聽＋手動同步按鈕
- [x] 開發：完成真實 Firebase（`skyworker-953f6`）端對端實測驗證（6/6 通過）、Flutter 測試（6/6 通過）與 Tesseract Apache-2.0 授權檔
- [ ] 使用者：日後建置 Android / iOS 實機 App 時執行 `flutterfire configure` 或放入 `google-services.json` / `GoogleService-Info.plist`

---

## 🧪 實測驗證紀錄與下一步建議（2026-12-22）

### 實測項目與結果
| 檢查項目 | 實際執行指令／動作 | 結果 | 備註 |
|---|---|---|---|
| Flutter 靜態分析 | `flutter pub get && flutter analyze` | ✅ 0 issues（24.9s） | 17 個套件有新版超出限制 |
| Flutter 自動化測試 | `flutter test --reporter expanded` | ✅ 6/6 通過（9s） | 皆於本機 SQLite ＋ 記憶體 loopback 執行，未實際連線 Firebase |
| 內建航班資料檔 | 解析 `assets/default_flight_codes.json` | ✅ 有效 JSON | 共 116 筆（55 筆含 `return_code`） |
| Python 原型語法 | `python3 -m py_compile tools/*.py` | ✅ 語法正常 | `tools/firebase_live.py` 可直接載入（專案 `skyworker-953f6`） |
| 網頁預覽伺服器 | 載入 `tools/preview_server.py` | ❌ 啟動失敗 | 缺 `pytesseract` / `tesseract` 直接報 `ModuleNotFoundError` |

### 實測確認的關鍵落差
1. **Firebase 實機尚未接通**：專案缺少 `google-services.json`、`GoogleService-Info.plist`、`lib/firebase_options.dart`，且 `android/app/build.gradle.kts` 未套用 `com.google.gms.google-services`；`lib/main.dart` 啟動時會 `catch` 錯誤並退回本機離線 loopback。
2. **去回程配對與月曆兩行顯示尚未進 Flutter App**：`import_roster_screen.dart` 仍逐筆建立單一 `CalendarEvent`（未展開 `returnCode`、未寫入 `pairingId`），`calendar_screen.dart` 月曆格仍為 `maxLines: 1`。
3. **預覽伺服器容錯不足**：`tools/roster_ocr.py` 頂層硬性匯入 `pytesseract`，導致乾淨環境無法啟動 `tools/preview_server.py`。
4. **安全與上架前項目**：Android Release 仍為 `debug` 簽章；Gemini API Key 仍明碼存於 SQLite 並以 URL query 傳遞。

### 建議下一步（依優先順序）
1. **主線開發（v1.5.0）**：將去回程自動展開（P1）、`pairingId` 配對與月曆一格兩行顯示（P2）、跨週合併與跨月匯入（P3）移植至 Flutter App，同步修正 OCR 失敗回傳假班表（I2）並補上單元測試（I6）。
2. **補齊實機 Firebase 設定（P5）**：執行 `flutterfire configure` 或放入 `google-services.json` / `GoogleService-Info.plist` 並設定 Gradle plugin，讓行動端真正連上 `skyworker-953f6`。
3. **修正預覽工具啟動容錯（I10）**：將 `tools/roster_ocr.py` 的 `pytesseract` 改為延遲載入，確保未裝 Tesseract 時仍能啟動預覽介面與 Firebase 測試。

---

## 📝 更新紀錄

| 日期 | 更新內容 |
|---|---|
| 2026-12-15 | 建立初版進度表（依程式碼盤點） |
| 2026-12-15 | 雲端後端建議方案定為 Firebase（Firestore + 匿名登入） |
| 2026-12-15 | **正式決定改用 Firebase 取代方案 A（Supabase）**，新增「雲端架構決策」章節 |
| 2026-12-15 | **v1.4.0 完成並推送 `main`（`335c348`）**：完成 App 端 Firebase 整合、安全規則部署與真實專案 `skyworker-953f6` 端對端驗證、新增 Tesseract Apache-2.0 授權檔，更新進度總覽（D15–D19 已完成） |
| 2026-12-22 | **實測驗證盤點**：實跑 `flutter analyze`（0 issues）、`flutter test`（6/6 本機通過）、資產與 Python 工具檢核；更新完成度評估（程式 70–75%／實機 60–65%）、補充 P5 Gradle 外掛缺口、新增 I10 與「實測驗證紀錄與下一步建議」章節 |

> 維護方式：每次功能提交時，同步更新對應項目狀態（⬜ → 🟡 → ✅）並在此新增一筆紀錄。
