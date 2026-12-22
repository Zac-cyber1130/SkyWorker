# SkyWorker（飛行班表小幫手）專案進度表

> 盤點日期：2026-12-22（實測驗證）｜版本：`v1.5.0`（進行中，待打版）｜分支：`main`
> 實測結果：`flutter analyze` 0 issues、`flutter test` 14/14 通過（含去回程配對展開、跨週／跨月／跨年合併、衝突處理、OCR 無假資料容錯、月曆兩行顯示 Widget 測試）、`assets/default_flight_codes.json` 有效（116 筆，55 筆含 `return_code`）、`tools/preview_server.py` 在無 `pytesseract` 環境下可正常啟動並回傳 HTTP 200

## 📊 總覽

| 狀態 | 項目數 | 說明 |
|---|---|---|
| ✅ 已完成 | 25 | Flutter App 核心功能、Firebase 雲端共享程式碼、v1.5.0 去回程自動展開／月曆兩行顯示／跨週跨月合併、OCR 容錯、預覽伺服器延遲載入與 14 項自動化測試 |
| 🟡 進行中 | 2 | 星宇月曆格線＋色條裝置端／API OCR 決策（P4）、行動端 Firebase 平台設定檔與 Gradle 外掛（P5） |
| ⬜ 未完成 | 5 | 尚未開始（上架設定、匯出備份、多語系、CI、錯誤追蹤） |
| 🔧 待改善 | 7 | 已有功能但品質／正確性／安全性需加強（含 README 與 P4 同步、中文辨識、外站時數精算、金鑰安全儲存等） |

**整體完成度（實測評估）**：程式碼完成度約 **80–85%**｜實機端對端可用度約 **70–75%**（v1.5.0 配對功能已落地，待補行動端 Firebase 設定檔 P5 與格線 OCR 決策 P4）

```mermaid
flowchart LR
    A["✅ 已完成 25"] --- B["🟡 進行中 2"] --- C["⬜ 未完成 5"] --- D["🔧 待改善 7"]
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
| D14 | 品質 | 單元測試＋Widget 流程測試（14/14 通過）、`flutter analyze` 0 issues | `test/widget_test.dart`、`test/pairing_and_ocr_test.dart` |
| D15 | 雲端共享 | **Firebase 雲端後端整合**：導入 `firebase_core` / `cloud_firestore` / `firebase_auth`，完成 `shared_rosters/{inviteCode}` 讀寫、Firestore `snapshots()` 即時訂閱、離線快取與安全規則（`allow get`／禁 `list`／`ownerUid` 保護） | `cloud_sync_service.dart`、`main.dart`、`firestore.rules` |
| D16 | 身分與權限 | **首次組員／親友模式引導 ＋ 匿名＆選配 Email 綁定**：組員採 Firebase 匿名登入（可選配 Email 綁定以便換機／重裝還原原邀請碼與雲端班表）；親友模式免登入訂閱 | `onboarding_screen.dart`、`roster_controller.dart` |
| D17 | 雲端共享 | **專屬 6 碼安全邀請碼（`SKY-XXXXXX`）與撤銷重設**：`Random.secure()` ＋ Firestore Transaction 防撞碼，支援於設定頁一鍵撤銷舊碼並重設新碼 | `cloud_sync_service.dart`、`settings_screen.dart` |
| D18 | 匯入與同步 | **OCR 匯入後雲端上傳確認與回查比對 ＋ 親友手動同步按鈕**：存入本機後詢問是否上傳並向雲端回查驗證；親友端除即時監聽外亦提供「手動同步雲端」按鈕 | `import_roster_screen.dart`、`calendar_screen.dart`、`settings_screen.dart` |
| D19 | 法遵／授權 | 新增 Tesseract OCR Apache-2.0 第三方授權全文，並於「設定 → 關於」加入低調的「開放原始碼授權」入口 | `licenses/THIRD_PARTY_LICENSES.txt`、`settings_screen.dart` |
| D20 | 配對（原 P1） | **去回程自動展開**：`RosterParser.expandRoundTrips` 依 `returnCode` 展開單日來回（去＋回）、兩日班（去／回）、三日以上多日班（去＋`LAYOVER`＋回），並支援已明確成對去回程綁定不重複展開 | `roster_parser.dart`、`ocr_roster_entry.dart` |
| D21 | 配對（原 P2） | **`pairingId` 寫入與月曆一格兩行顯示**：匯入預覽顯示去／回程／外站標籤並寫入 `pairingId`／起迄日；月曆格改為兩行顯示（無 overflow）、高亮同趟配對日，明細標題顯示整趟日期區間 | `import_roster_screen.dart`、`calendar_screen.dart` |
| D22 | 配對（原 P3） | **跨週／跨月／跨年相鄰航班合併與完整匯入**：相鄰日期合併採 UTC 日曆日差計算，自動跨週、跨月、跨年（12→1 月年份遞增）且完整保留跨月日期 | `roster_parser.dart` |
| D23 | 匯入（原 I2） | **移除 OCR 失敗靜默回傳假班表**：辨識空白或非行動裝置時回傳空結果與明確錯誤提示，避免誤存假資料；保留手動「載入範例測試」按鈕 | `ocr_service.dart`、`import_roster_screen.dart` |
| D24 | 開發工具（原 I10） | **預覽伺服器啟動容錯**：`tools/roster_ocr.py` 改為延遲載入 `pytesseract` / `Pillow`，未安裝 Tesseract 環境下 `tools/preview_server.py` 仍可正常啟動 UI 與 API | `tools/roster_ocr.py` |
| D25 | 品質（原 I6） | **補齊自動化單元與 Widget 測試**：新增 `test/pairing_and_ocr_test.dart` 涵蓋配對展開、跨週／跨月／跨年合併、衝突覆蓋／保留、OCR 無假資料容錯與月曆兩行顯示（總計 14/14 通過） | `test/pairing_and_ocr_test.dart` |

---

## 🟡 進行中（原型完成 / App 實機設定待補）

| # | 優先 | 項目 | 目前狀態 | 剩餘工作 | 預估 |
|---|---|---|---|---|---|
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
| I1 | 🟠 | README 與格線 OCR 實作落差 | 去回程配對已完成移植（D20–D22），僅剩星宇月曆格線 OCR（P4）仍存在 `tools/` 原型 | 完成 P4 後同步更新 README |
| I3 | 🟠 | ML Kit 只用 Latin script | 中文標題、日期格式辨識受限 | 視需求加入 Chinese recognizer |
| I4 | 🟠 | 外站時數為粗估 | `layoverDays × 24`，非實際落地到起飛間隔 | 依實際起降時間（含時區）計算 |
| I5 | 🟠 | Gemini API Key 明碼存 SQLite | 安全性不足；URL query 帶 key（`ai_analysis_service.dart`） | 改用 `flutter_secure_storage`；改用 header 傳遞 |
| I7 | 🟢 | 時區處理 | 起降時間未考慮外站時區 | 代碼資料加入時區欄位 |
| I8 | 🟢 | 套件版本 | 17 個套件有新版超出版本限制 | 定期 `flutter pub outdated` 評估升級 |
| I9 | 🟢 | 原型與 App 雙軌維護 | `tools/` 與 `lib/` 邏輯重複，易不同步 | 功能移植完成後將原型定位為測試工具或移除 |

---

## 🗓️ 里程碑進度

| 里程碑 | 範圍 | 目標 | 狀態 |
|---|---|---|---|
| **v1.4.0 – Firebase 雲端共享落地** | D15–D19、P5（程式碼與規則完成） | Firebase 匿名＋Email 綁定、`SKY-XXXXXX`、OCR 回查比對、親友即時＋手動同步 | ✅ 程式碼與網頁實測完成（待補行動端設定檔） |
| **v1.5.0 – 配對功能落地** | D20–D25（原 P1–P3、I2、I6、I10） | Flutter App 實際具備去回程展開、跨週／跨月合併、月曆兩行顯示、OCR 容錯與測試覆蓋 | ✅ 已完成並通過 14/14 測試 |
| **v1.6.0 – 辨識強化與安全優化** | P4、I3、I4、I5、I7 | 星宇月曆截圖裝置端／API 辨識強化與金鑰安全儲存 | ⬜ 待進行 |
| **v2.0.0 – 正式上架** | N4、N7、N8、N5、N6 | 送審 App Store / Google Play | ⬜ 待進行 |

```mermaid
flowchart LR
    V14["✅ v1.4.0 Firebase 雲端共享"] --> V15["✅ v1.5.0 配對功能"] --> V16["v1.6.0 辨識與安全強化"] --> V20["v2.0.0 正式上架"]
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
- [x] 開發：完成真實 Firebase（`skyworker-953f6`）端對端實測驗證（6/6 通過）、Flutter 測試（14/14 通過）與 Tesseract Apache-2.0 授權檔
- [ ] 使用者：日後建置 Android / iOS 實機 App 時執行 `flutterfire configure` 或放入 `google-services.json` / `GoogleService-Info.plist`

---

## 🧪 實測驗證紀錄與下一步建議（2026-12-22）

### 實測項目與結果
| 檢查項目 | 實際執行指令／動作 | 結果 | 備註 |
|---|---|---|---|
| Flutter 靜態分析 | `flutter analyze` | ✅ 0 issues（19.7s） | 17 個套件有新版超出限制 |
| Flutter 自動化測試 | `flutter test --reporter expanded` | ✅ 14/14 通過（9s） | 涵蓋去回程展開、跨週／跨月／跨年、衝突模式、OCR 容錯、月曆兩行顯示與整趟明細 |
| 內建航班資料檔 | 解析 `assets/default_flight_codes.json` | ✅ 有效 JSON | 共 116 筆（55 筆含 `return_code`） |
| Python 原型語法 | `python3 -m py_compile tools/*.py` | ✅ 語法正常 | `tools/firebase_live.py` 可直接載入（專案 `skyworker-953f6`） |
| 網頁預覽伺服器（無 Tesseract） | 啟動 `tools/preview_server.py` 並請求 `/` 與 `/api/default-codes` | ✅ 啟動成功（HTTP 200） | 呼叫 `parse_roster_image` 時回傳友善 `RuntimeError`，不影響 UI 與 Firebase 預覽 |

### 實測確認的剩餘落差
1. **Firebase 實機尚未接通（P5）**：專案缺少 `google-services.json`、`GoogleService-Info.plist`、`lib/firebase_options.dart`，且 `android/app/build.gradle.kts` 未套用 `com.google.gms.google-services`；`lib/main.dart` 啟動時會 `catch` 錯誤並退回本機離線 loopback。
2. **星宇月曆格線 OCR 尚未移植至 App（P4）**：目前僅存在於 `tools/roster_ocr.py`。
3. **安全與上架前項目（I5 / N4）**：Android Release 仍為 `debug` 簽章；Gemini API Key 仍明碼存於 SQLite 並以 URL query 傳遞。

### 建議下一步（依優先順序）
1. **補齊實機 Firebase 設定（P5）**：執行 `flutterfire configure` 或放入 `google-services.json` / `GoogleService-Info.plist` 並設定 Gradle plugin，讓行動端真正連上 `skyworker-953f6`。
2. **進入 v1.6.0 辨識強化與安全優化**：決定星宇月曆格線 OCR 方案（P4）、Gemini API Key 改用 `flutter_secure_storage` 與 Header 傳遞（I5）、精算外站時數與時區（I4／I7）。

---

## 📝 更新紀錄

| 日期 | 更新內容 |
|---|---|
| 2026-12-15 | 建立初版進度表（依程式碼盤點） |
| 2026-12-15 | 雲端後端建議方案定為 Firebase（Firestore + 匿名登入） |
| 2026-12-15 | **正式決定改用 Firebase 取代方案 A（Supabase）**，新增「雲端架構決策」章節 |
| 2026-12-15 | **v1.4.0 完成並推送 `main`（`335c348`）**：完成 App 端 Firebase 整合、安全規則部署與真實專案 `skyworker-953f6` 端對端驗證、新增 Tesseract Apache-2.0 授權檔，更新進度總覽（D15–D19 已完成） |
| 2026-12-22 | **實測驗證盤點（`712a7c2`）**：實跑 `flutter analyze`（0 issues）、`flutter test`（6/6 本機通過）、資產與 Python 工具檢核；更新完成度評估與待辦缺口 |
| 2026-12-22 | **v1.5.0 高優先項目完成並實測通過**：完成 P1–P3 去回程自動展開、跨週／跨月／跨年合併、`pairingId` 寫入與月曆兩行顯示；修正 I2（OCR 不再靜默回傳假班表）與 I10（`tools/roster_ocr.py` 延遲載入）；新增 `test/pairing_and_ocr_test.dart`，`flutter analyze` 0 issues、`flutter test` 14/14 通過 |

> 維護方式：每次功能提交時，同步更新對應項目狀態（⬜ → 🟡 → ✅）並在此新增一筆紀錄。
