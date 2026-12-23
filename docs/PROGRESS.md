# SkyWorker（飛行班表小幫手）專案進度表

> 盤點日期：2026-12-23（實機測試第 2 輪回饋＋多月份 OCR 雙引擎修正完成）｜版本：`v1.6.1-dev`｜分支：`main`
> 實測結果：`flutter analyze` 0 issues、`flutter test` 25/25 通過（含真實星宇 `2027.JAN` 與 `2026.OCT` 月曆截圖像素解析、`2026.0CT` 容錯與格內日期反推、防日期沾黏 `DO02`/`DO03` 回歸、模擬 iPhone 59pt 頂部安全區底部列高度 `56dp` 驗證、Gemini API 404 自動偵測模型備援）、`flutter build web` 通過、`assets/default_flight_codes.json` 有效（119 筆，含 `HDO`/`CCD`/`MTM`）

## 📊 總覽

| 狀態 | 項目數 | 說明 |
|---|---|---|
| ✅ 已完成 | 31 | 核心功能、Firebase 三平台（Web / iOS / Android）實機設定、GitHub Actions 三平台建置（Pages / `.ipa` / `.apk`）、v1.5.0 去回程展開、裝置端星宇月曆格線＋色條 OCR（P4，含雙引擎月份辨識）、Gemini 404 自動模型探索與 iOS/Android 兩輪實機回饋修正 |
| 🟡 進行中 | 0 | 原進行中項目（P1–P5）已全數落地 |
| ⬜ 未完成 | 4 | 上架設定（N4）、資料備份匯出（N5）、多語系（N6）、錯誤追蹤（N8）（CI 已落地為 D31） |
| 🔧 待改善 | 6 | 中文 ML Kit 辨識（I3）、外站時數精算（I4）、Gemini API Key 安全儲存（I5）、時區處理（I7）、套件升級（I8）、原型收斂（I9） |

**整體完成度（實測評估）**：程式碼完成度約 **90–93%**｜實機端對端可用度約 **88–92%**（iOS / Android / Web 三平台皆已具備真實 Firebase 雲端共享、裝置端星宇月曆格線 OCR 與自動容錯 Gemini AI 分析）

```mermaid
flowchart LR
    A["✅ 已完成 31"] --- B["🟡 進行中 0"] --- C["⬜ 未完成 4"] --- D["🔧 待改善 6"]
```

圖例 — 優先級：🔴 P0 必須 / 🟠 P1 重要 / 🟢 P2 可延後

---

## ✅ 已完成

| # | 模組 | 項目 | 相關檔案 |
|---|---|---|---|
| D1 | 資料層 | SQLite 本機資料庫（代碼、行程、設定、訂閱四表）與 schema 升級（`return_code`、`pairing_id` 欄位），並支援 Web `localStorage` 相容層 | `lib/data/local_database.dart`、`local_database_io.dart`、`local_database_web.dart` |
| D2 | 資料層 | 內建星宇 119 筆航班＋勤務代碼（含 `HDO`、`CCD`、`MTM`），版本號（`2026.12.4`）比對自動導入 | `assets/default_flight_codes.json` |
| D3 | 代碼資料庫 | 代碼搜尋、新增、編輯、刪除（含回程代碼欄位） | `code_database_screen.dart`、`flight_code_editor_sheet.dart` |
| D4 | 行事曆 | 7 欄月曆、上/下月切換、返回今天、今日底色樣式、簡潔標題「飛行行事曆」 | `calendar_screen.dart` |
| D5 | 行事曆 | 手動新增／編輯／刪除行程 | `event_editor_sheet.dart` |
| D6 | 匯入 | 選圖 → ML Kit 文字辨識 → 日期＋代碼解析 → 已知／未知代碼比對 | `ocr_service.dart`、`roster_parser.dart` |
| D7 | 匯入 | 未定義代碼可現場建立新代碼並重新比對 | `import_roster_screen.dart` |
| D8 | 匯入 | 日期衝突偵測（覆蓋／保留並新增） | `import_roster_screen.dart`、`roster_controller.dart` |
| D9 | 統計 | 當月飛時、航段、飛行天數、休假（含 `HDO`）／勤務（含 `CCD`/`MTM`）天數、外站時數 | `flight_stats_screen.dart`、`ai_analysis_service.dart` |
| D10 | 統計 | 各機型累積時數（`X小時Y分` / `X天Y小時Z分`） | `ai_analysis_service.dart` |
| D11 | AI | Gemini API 當月分析並回寫統計欄：升級至最新模型（`gemini-3.5-flash-lite` → `gemini-helium` → `gemini-2.5-flash-lite`）＋ `x-goog-api-key` Header ＋ HTTP 404 自動查詢 `/v1beta/models` 切換可用模型 ＋ 中文錯誤提示 | `ai_analysis_service.dart`、`flight_stats_screen.dart` |
| D12 | 介面 | 三套航空主題（星宇金／長榮綠／華航藍）切換並持久化 | `app_theme.dart`、`settings_screen.dart` |
| D13 | 介面 | 底部導覽（精簡高度 `56`，同時移除 `removeTop: true` 修正 iOS 59pt／Android 狀態列上方多餘白框；iOS 收斂底部留白、Android 保留三鍵列安全區）、設定頁 Icon 選單、App Logo | `home_shell.dart`、`app_theme.dart` |
| D14 | 品質 | 單元測試＋Widget 流程測試（25/25 通過）、`flutter analyze` 0 issues | `test/widget_test.dart`、`test/pairing_and_ocr_test.dart`、`test/ios_feedback_fixes_test.dart` |
| D15 | 雲端共享 | **Firebase 雲端後端整合**：導入 `firebase_core` / `cloud_firestore` / `firebase_auth`，完成 `shared_rosters/{inviteCode}` 讀寫、Firestore `snapshots()` 即時訂閱、離線快取與安全規則（`allow get`／禁 `list`／`ownerUid` 保護） | `cloud_sync_service.dart`、`main.dart`、`firestore.rules` |
| D16 | 身分與權限 | **首次組員／親友模式引導 ＋ 匿名＆直接 Email 註冊／登入與登出**：支援直接匿名開始、首次直接註冊新 Email 或登入既有帳號（修正 Firebase `invalid-credential` 中文錯誤提示），並於「設定 → 使用模式」組員模式旁提供「登出」按鈕 | `onboarding_screen.dart`、`settings_screen.dart`、`roster_controller.dart`、`cloud_sync_service.dart` |
| D17 | 雲端共享 | **專屬 6 碼安全邀請碼（`SKY-XXXXXX`）與撤銷重設**：`Random.secure()` ＋ Firestore Transaction 防撞碼，支援於設定頁一鍵撤銷舊碼並重設新碼 | `cloud_sync_service.dart`、`settings_screen.dart` |
| D18 | 匯入與同步 | **OCR 匯入後雲端上傳確認與回查比對 ＋ 親友手動同步按鈕**：存入本機後詢問是否上傳並向雲端回查驗證；親友端除即時監聽外亦提供「手動同步雲端」按鈕 | `import_roster_screen.dart`、`calendar_screen.dart`、`settings_screen.dart` |
| D19 | 法遵／授權 | 新增 Tesseract OCR Apache-2.0 第三方授權全文，並於「設定 → 關於」加入低調的「開放原始碼授權」入口 | `licenses/THIRD_PARTY_LICENSES.txt`、`settings_screen.dart` |
| D20 | 配對（原 P1） | **去回程自動展開**：`RosterParser.expandRoundTrips` 依 `returnCode` 展開單日來回（去＋回）、兩日班（去／回）、三日以上多日班（去＋`LAYOVER`＋回），並支援已明確成對去回程綁定不重複展開 | `roster_parser.dart`、`ocr_roster_entry.dart` |
| D21 | 配對（原 P2） | **`pairingId` 寫入與月曆一格兩行顯示**：匯入預覽顯示去／回程／外站標籤並寫入 `pairingId`／起迄日；月曆格改為兩行顯示（無 overflow）、高亮同趟配對日，明細標題顯示整趟日期區間 | `import_roster_screen.dart`、`calendar_screen.dart` |
| D22 | 配對（原 P3） | **跨週／跨月／跨年相鄰航班合併與完整匯入**：相鄰日期合併採 UTC 日曆日差計算，自動跨週、跨月、跨年（12→1 月年份遞增）且完整保留跨月日期 | `roster_parser.dart` |
| D23 | 匯入（原 I2） | **正式化班表匯入介面與移除測試按鈕**：移除 OCR 失敗靜默回傳假班表、移除「載入範例測試」與「貼上文字測試」開發用按鈕，並修正深色 AppBar 右上角「清除」按鈕亮色對比 | `ocr_service.dart`、`import_roster_screen.dart` |
| D24 | 開發工具（原 I10） | **預覽伺服器啟動容錯**：`tools/roster_ocr.py` 改為延遲載入 `pytesseract` / `Pillow`，未安裝 Tesseract 環境下 `tools/preview_server.py` 仍可正常啟動 UI 與 API | `tools/roster_ocr.py` |
| D25 | 品質（原 I6） | **補齊自動化單元與 Widget 測試**：新增 `pairing_and_ocr_test.dart` 與 `ios_feedback_fixes_test.dart`（25/25 通過） | `test/pairing_and_ocr_test.dart`、`test/ios_feedback_fixes_test.dart` |
| D26 | 雲端設定（原 P5） | **Web / iOS / Android 三平台 Firebase 完整接通**：已配置 `lib/firebase_options.dart`、`ios/Runner/GoogleService-Info.plist`、`android/app/google-services.json` 與 Android `com.google.gms.google-services` Gradle 外掛 | `lib/firebase_options.dart`、`ios/Runner/GoogleService-Info.plist`、`android/app/google-services.json` |
| D27 | 辨識（原 P4） | **裝置端星宇月曆格線＋色條 OCR（雙引擎月份辨識＋日期防沾黏）**：純 Dart `StarluxGridParser` 結合像素色條偵測與 ML Kit 元素座標，支援 5/6 週星宇班表與跨週多日班；雙引擎月份辨識（`2026.0CT`/`N0V`/`5EP` 容錯＋格內 7 欄日期數字反推與交叉驗證）解決非當月誤判；收斂取樣框與分色解析修正 `DO02`/`DO03` | `lib/services/starlux_grid_parser.dart`、`lib/services/ocr_service_io.dart` |
| D28 | iOS 介面與帳號 | **iOS 實測兩輪回饋修正**：移除底部列誤帶入之 59pt 頂部安全區白框（高度 `56`）、首次組員設定頁支援直接註冊新 Email 或登入既有帳號、於「設定 → 使用模式」組員模式旁新增登出按鈕 | `home_shell.dart`、`app_theme.dart`、`onboarding_screen.dart`、`settings_screen.dart` |
| D29 | Android 介面 | **Android 實測回饋修正**：簡化行事曆標題為「飛行行事曆」避免截斷 `...`；修正底部列頂部多餘狀態列留白並保留三鍵列安全區；全 App 底部彈窗與底部操作列補齊 `SafeArea(top: false)` / `MediaQuery.paddingOf(context).bottom` | `calendar_screen.dart`、`home_shell.dart`、`settings_screen.dart`、`import_roster_screen.dart`、`event_editor_sheet.dart` |
| D30 | 跨平台 Web | **Flutter Web 支援與 GitHub Pages 部署**：新增 `web/` PWA 設定、瀏覽器 `localStorage` 資料庫層與條件匯入，支援 iPhone Safari 直接開啟驗證 | `web/`、`local_database_web.dart`、`ocr_service_web.dart` |
| D31 | CI / 建置（原 N7） | **三平台 GitHub Actions 自動化建置**：`deploy-web.yml`（analyze + test + Web Pages）、`build-ios-ipa.yml`（macOS 26 / Xcode 26 打包 `.ipa` 含 ML Kit 資源）、`build-android-apk.yml`（JDK 21 + R8 規則產出 `.apk`） | `.github/workflows/*.yml`、`android/app/proguard-rules.pro` |

---

## 🟡 進行中

*(目前無進行中項目，原 P1–P5 已全數完成)*

---

## ⬜ 未完成

| # | 優先 | 項目 | 說明 | 預估 |
|---|---|---|---|---|
| N4 | 🟠 | 上架設定 | App 名稱、正式 Release 簽章（目前 Android `build.gradle.kts` 仍使用 `debug` 簽章）、圖示調整、隱私權政策 | 1–2 天 |
| N5 | 🟢 | 資料備份／匯出 | 匯出 CSV／ICS、或同步至系統行事曆 | 2 天 |
| N6 | 🟢 | 多語系 | 目前文字寫死中文 | 1–2 天 |
| N8 | 🟢 | 錯誤追蹤／記錄 | Crashlytics 或 Sentry | 0.5 天 |

---

## 🔧 待改善

| # | 優先 | 項目 | 問題描述 | 建議做法 |
|---|---|---|---|---|
| I3 | 🟠 | ML Kit 只用 Latin script | 中文標題、日期格式辨識受限（星宇英文格線班表已可完整辨識） | 視需求加入 Chinese recognizer |
| I4 | 🟠 | 外站時數為粗估 | `layoverDays × 24`，非實際落地到起飛間隔 | 依實際起降時間（含時區）計算 |
| I5 | 🟠 | Gemini API Key 明碼存 SQLite | 本機儲存未加密（已改為 `x-goog-api-key` Header 傳遞，不再出現於 URL） | 改用 `flutter_secure_storage` |
| I7 | 🟢 | 時區處理 | 起降時間未考慮外站時區 | 代碼資料加入時區欄位 |
| I8 | 🟢 | 套件版本 | 17 個套件有新版超出版本限制 | 定期 `flutter pub outdated` 評估升級 |
| I9 | 🟢 | 原型與 App 雙軌維護 | `tools/` 與 `lib/` 邏輯重複，易不同步 | 功能移植完成後將原型定位為測試工具或移除 |

---

## 🗓️ 里程碑進度

| 里程碑 | 範圍 | 目標 | 狀態 |
|---|---|---|---|
| **v1.4.0 – Firebase 雲端共享落地** | D15–D19、D26（原 P5） | Firebase 匿名＋Email 綁定、`SKY-XXXXXX`、三平台設定與規則 | ✅ 已完成 |
| **v1.5.0 – 配對功能與三平台建置落地** | D20–D25、D30–D31 | 去回程展開、跨週／跨月合併、月曆兩行顯示、Web/iOS/Android CI | ✅ 已完成 |
| **v1.6.0 – 辨識強化與安全優化** | D27–D29（原 P4 已完成）、I3、I4、I5、I7 | 裝置端星宇格線 OCR 與雙平台實機 UI 修正完成；待補金鑰安全儲存與外站時區精算 | 🟡 進行中（P4 與實機修正完成） |
| **v2.0.0 – 正式上架** | N4、N8、N5、N6 | 送審 App Store / Google Play | ⬜ 待進行 |

```mermaid
flowchart LR
    V14["✅ v1.4.0 Firebase 雲端共享"] --> V15["✅ v1.5.0 配對與三平台建置"] --> V16["🟡 v1.6.0 格線 OCR 與安全強化"] --> V20["v2.0.0 正式上架"]
```

---

## ☁️ 雲端架構決策：Firebase（Spark 免費方案）

> **決策日期**：2026-12-15｜**狀態**：✅ 已決定並完成 Web / iOS / Android 三平台實機設定（專案：`skyworker-953f6`）

**架構摘要**
- **上傳者端（組員模式）**：查詢、OCR 匯入、編輯一律先寫入本機資料庫（飛航模式可用）。支援 **Firebase 匿名登入** 或 **首次直接註冊／登入 Email**（換機或重裝 App 登入原 Email 自動還原邀請碼與雲端班表），並支援於「使用模式」登出切換帳號。OCR 存入本機後詢問是否上傳，上傳後立即向 Firestore 回查比對確認。
- **親友訂閱端（親友模式）**：免註冊、免登入，輸入一次 6 碼邀請碼 `SKY-XXXXXX` 即可透過 Firestore `snapshots()` 自動即時同步，並提供「手動同步雲端」按鈕與本機快取。
- **資料結構**：`shared_rosters/{inviteCode}`（欄位：`inviteCode`、`ownerUid`、`ownerEmail`、`ownerName`、`updatedAt`、`events`）。
- **已部署安全規則**：見專案根目錄 [`firestore.rules`](../firestore.rules)（`allow get: if true;`、`allow list` 僅限 `ownerUid` 本人、`create/update/delete` 僅限 `ownerUid` 本人且驗證 `^SKY-[A-Z2-9]{6}$`）。
- **設定指南**：見 [`docs/FIREBASE_SETUP.md`](FIREBASE_SETUP.md)（Spark 免費方案即可完整運作）。

**實作分工**
- [x] 使用者：於 Firebase Console（Spark 方案）建立專案 `skyworker-953f6`、啟用 Firestore（`asia-east1`）、匿名登入與 Email/Password 登入、發布 `firestore.rules`，並提供 Web / iOS（`GoogleService-Info.plist`）/ Android（`google-services.json`）設定檔
- [x] 開發：完成三平台 Firebase 整合、安全邀請碼、直接 Email 註冊／登入與登出、裝置端星宇月曆格線 OCR、雙平台 UI 修正與 GitHub Actions 三平台自動化建置

---

## 🧪 實測驗證紀錄與下一步建議（2026-12-22）

### 實測項目與結果
| 檢查項目 | 實際執行指令／動作 | 結果 | 備註 |
|---|---|---|---|
| Flutter 靜態分析 | `flutter analyze` | ✅ 0 issues（11.3s） | 無警告、無錯誤 |
| Flutter 自動化測試 | `flutter test --reporter expanded` | ✅ 19/19 通過（12s） | 含真實 `2027.JAN` 星宇截圖 36 天像素解析、登出與直接註冊 UI 測試 |
| Flutter Web 建置 | `flutter build web --release --base-href /SkyWorker/` | ✅ 建置成功（89.9s） | Wasm dry run 通過 |
| iOS `.ipa` 雲端建置 | GitHub Actions `build-ios-ipa.yml`（`macos-26-intel`） | ✅ 建置成功並於 iPhone 實機安裝測試 | 含 `GoogleService-Info.plist` 與 ML Kit `LatinOCRResources.bundle` |
| Android `.apk` 雲端建置 | GitHub Actions `build-android-apk.yml`（`ubuntu-latest` + JDK 21） | ✅ 建置成功並於 Android 實機安裝測試 | 含 `google-services.json` 與 ML Kit R8 ProGuard 規則 |

### 建議下一步（依優先順序）
1. **iOS / Android 實機複測本次 6 項修正**：從最新 GitHub Actions 下載新版 `.ipa` 與 `.apk`，複測星宇真實班表截圖 OCR、首次直接註冊 Email、登出、iOS 底部選單高度、Android 標題與三鍵導覽列避讓。
2. **完成 v1.6.0 剩餘安全與統計強化**：Gemini API Key 改用 `flutter_secure_storage` 並改以 Header 傳遞（I5）、精算外站時數與時區（I4／I7）。
3. **邁向 v2.0.0 正式上架**：補齊 Release 簽章、隱私權政策與商店素材（N4）。

---

## 📝 更新紀錄

| 日期 | 更新內容 |
|---|---|
| 2026-12-15 | 建立初版進度表（依程式碼盤點） |
| 2026-12-15 | 雲端後端建議方案定為 Firebase（Firestore + 匿名登入） |
| 2026-12-15 | **正式決定改用 Firebase 取代方案 A（Supabase）**，新增「雲端架構決策」章節 |
| 2026-12-15 | **v1.4.0 完成並推送 `main`（`335c348`）**：完成 App 端 Firebase 整合、安全規則部署與真實專案 `skyworker-953f6` 端對端驗證、新增 Tesseract Apache-2.0 授權檔 |
| 2026-12-22 | **實測驗證盤點（`712a7c2`）**：實跑 `flutter analyze`、`flutter test` 與工具檢核 |
| 2026-12-22 | **v1.5.0 與三平台建置落地（`191498c`–`64a63c9`）**：完成去回程展開、月曆兩行顯示、跨週／跨月合併、OCR 容錯、Flutter Web GitHub Pages、iOS `.ipa`（含 `GoogleService-Info.plist`）與 Android `.apk`（含 `google-services.json`）雲端自動化建置 |
| 2026-12-22 | **雙平台實機回饋修正 ＋ 裝置端星宇格線 OCR（P4 完成）**：收斂 iOS 底部選單留白、支援首次直接註冊／登入 Email（修正 `invalid-credential`）、於「使用模式 → 組員模式」旁新增登出按鈕、實作純 Dart `StarluxGridParser`（支援真實星宇月曆截圖與 `HDO`/`CCD`/`MTM`）、簡化行事曆標題並修復 Android 15 底部三鍵導覽列遮擋彈窗問題；`flutter analyze` 0 issues、`flutter test` 19/19 通過 |

> 維護方式：每次功能提交時，同步更新對應項目狀態（⬜ → 🟡 → ✅）並在此新增一筆紀錄。
