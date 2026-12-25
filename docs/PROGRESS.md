# SkyWorker（飛行班表小幫手）專案進度表

> 盤點日期：2026-12-25（v1.7.0：Style 3 精品航空介面與 SkyStar Crew 吉祥物 ＋ 帳號密碼錯誤行內提示 ＋ 全介面去贅字／消除 `…` 截斷）｜版本：`v1.7.0`｜分支：`main`
> 實測結果：`flutter analyze` 0 issues、`flutter test` 35/35 通過（含行內密碼錯誤顯示、Web/行動端 `INVALID_LOGIN_CREDENTIALS` 錯誤轉換、`compactRosterTitle` 去重複標題、`flutter_secure_storage` 遷移、親友開啟自動同步、Web 數值反序列化、「關於」AI 隱私提醒與 1 月／10 月實圖解析）、`flutter build web` 通過、`assets/default_flight_codes.json` 有效（120 筆，含 `HDO`/`CCD`/`MTM`/`PT5`）

## 📊 總覽

| 狀態 | 項目數 | 說明 |
|---|---|---|
| ✅ 已完成 | 34 | 核心功能、Firebase 三平台實機設定、GitHub Actions 三平台建置、v1.5.0 去回程展開、方案 C 極速混合雙引擎 OCR、AI Google Search 聯網查核、Style 3 精品航空介面與去贅字換行排版、行內帳號密碼錯誤提示、Web 雲端同步修正、親友開啟同步一次、AI 隱私注意事項與 **`flutter_secure_storage` API Key 加密（原 I5）** |
| 🟡 進行中 | 0 | 原進行中項目（P1–P5）已全數落地 |
| ⬜ 未完成 | 5 | 上架設定（N4）、資料備份匯出（N5）、多語系（N6）、錯誤追蹤（N8）、手機桌面行事曆小工具（N9）（CI 已落地為 D31） |
| 🔧 待改善 | 5 | 中文 ML Kit 辨識（I3）、外站時數精算（I4）、時區處理（I7）、套件升級（I8）、原型收斂（I9）（I5 已完成為 D33） |

**整體完成度（實測評估）**：程式碼完成度約 **96–98%**｜實機端對端可用度約 **96–98%**（iOS / Android / Web 三平台皆已具備真實 Firebase 雲端共享、極速混合雙引擎 OCR、Google Search 聯網 AI 分析、Style 3 精品航空介面與加密金鑰儲存）

```mermaid
flowchart LR
    A["✅ 已完成 34"] --- B["🟡 進行中 0"] --- C["⬜ 未完成 5"] --- D["🔧 待改善 5"]
```

圖例 — 優先級：🔴 P0 必須 / 🟠 P1 重要 / 🟢 P2 可延後

---

## ✅ 已完成

| # | 模組 | 項目 | 相關檔案 |
|---|---|---|---|
| D1 | 資料層 | SQLite 本機資料庫（代碼、行程、設定、訂閱四表）與 schema 升級（`return_code`、`pairing_id` 欄位），並支援 Web `localStorage` 相容層與跨裝置無碰撞 `replaceAllCalendarEvents` | `lib/data/local_database.dart`、`local_database_io.dart`、`local_database_web.dart` |
| D2 | 資料層 | 內建星宇 120 筆航班＋勤務代碼（含 `HDO`、`CCD`、`MTM`、`PT5`），版本號（`2026.12.5`）比對自動導入 | `assets/default_flight_codes.json` |
| D3 | 代碼資料庫 | 代碼搜尋、新增、編輯、刪除（含回程代碼欄位） | `code_database_screen.dart`、`flight_code_editor_sheet.dart` |
| D4 | 行事曆 | 7 欄月曆、上/下月切換、返回今天、今日底色樣式、簡潔標題「飛行行事曆」 | `calendar_screen.dart` |
| D5 | 行事曆 | 手動新增／編輯／刪除行程 | `event_editor_sheet.dart` |
| D6 | 匯入 | 選圖 → 極速混合 OCR（離線雙重高對比＋Gemini Vision 視覺）→ 日期＋代碼解析 → 已知／未知代碼比對 | `ocr_service.dart`、`gemini_vision_ocr_service.dart`、`roster_parser.dart` |
| D7 | 匯入 | 未定義／未辨識代碼可現場建立新代碼、手動選碼或一鍵 AI 視覺校對並重新比對 | `import_roster_screen.dart` |
| D8 | 匯入 | 日期衝突偵測（覆蓋／保留並新增） | `import_roster_screen.dart`、`roster_controller.dart` |
| D9 | 統計 | 當月飛時、航段、飛行天數、休假（含 `HDO`）／勤務（含 `CCD`/`MTM`/`PT5`）天數、外站時數 | `flight_stats_screen.dart`、`ai_analysis_service.dart` |
| D10 | 統計 | 各機型累積時數（`X小時Y分` / `X天Y小時Z分`） | `ai_analysis_service.dart` |
| D11 | AI | Gemini API 當月分析並回寫統計欄：開啟 **Google Search 聯網查核**（`tools: [{"google_search": {}}]`），針對已執飛航班分析準點率與已飛行時數、針對尚未執飛航班查詢目的地當地天氣與穿著建議；支援最新模型（`gemini-3.5-flash-lite` → `gemini-helium` → `gemini-2.5-flash-lite`）、`x-goog-api-key` Header、HTTP 404 自動查詢 `/v1beta/models` 切換可用模型與中文錯誤提示；「設定 → 關於」明確標示 AI 資料訓練注意事項 | `ai_analysis_service.dart`、`flight_stats_screen.dart`、`settings_screen.dart` |
| D12 | 介面 | 三套航空主題（星宇金／長榮綠／華航藍）切換並持久化 | `app_theme.dart`、`settings_screen.dart` |
| D13 | 介面 | 底部導覽（高度 `60`＋頂部 4pt 呼吸留白與細線分隔；移除 `removeTop: true` 修正 iOS 59pt／Android 狀態列上方多餘白框；iOS 收斂底部留白、Android 保留三鍵列安全區）、設定頁 Icon 選單、App Logo | `home_shell.dart`、`app_theme.dart` |
| D14 | 品質 | 單元測試＋Widget 流程測試（35/35 通過）、`flutter analyze` 0 issues | `test/widget_test.dart`、`test/pairing_and_ocr_test.dart`、`test/ios_feedback_fixes_test.dart` |
| D15 | 雲端共享 | **Firebase 雲端後端整合（開啟同步＋Web 同步修正）**：導入 `firebase_core` / `cloud_firestore` / `firebase_auth`，完成 `shared_rosters/{inviteCode}` 讀寫與安全規則；**親友端改為每次開啟 App 自動同步一次＋手動同步**（取代 `snapshots()` 持續監聽以節省雲端呼叫）；修復 Web 登入後 Auth Session 還原、ID Token 刷新、`Source.server` 優先查詢與開啟自動拉取組員雲端班表 | `cloud_sync_service.dart`、`roster_controller.dart`、`main.dart`、`firestore.rules` |
| D16 | 身分與權限 | **首次組員／親友模式引導 ＋ 行內密碼錯誤提示 ＋ 登出**：支援直接匿名開始、首次直接註冊新 Email 或登入既有帳號；於首次登入頁與設定頁綁定彈窗內建紅色行內錯誤框（不再被 BottomSheet 或鍵盤遮擋），完整捕捉 Web/行動端 `wrong-password` / `invalid-credential` / `INVALID_LOGIN_CREDENTIALS` 錯誤；「設定 → 使用模式」組員模式旁提供「登出」按鈕 | `onboarding_screen.dart`、`settings_screen.dart`、`roster_controller.dart`、`cloud_sync_service.dart` |
| D17 | 雲端共享 | **專屬 6 碼安全邀請碼（`SKY-XXXXXX`）與撤銷重設**：`Random.secure()` ＋ Firestore Transaction 防撞碼，支援於設定頁一鍵撤銷舊碼並重設新碼 | `cloud_sync_service.dart`、`settings_screen.dart` |
| D18 | 匯入與同步 | **OCR 匯入後雲端上傳確認與回查比對 ＋ 雙向手動同步按鈕**：存入本機後詢問是否上傳並向雲端回查驗證；組員端新增「從雲端下載」，親友端保留「手動同步」按鈕 | `import_roster_screen.dart`、`calendar_screen.dart`、`settings_screen.dart` |
| D19 | 法遵／授權 | 新增 Tesseract OCR Apache-2.0 第三方授權全文，並於「設定 → 關於」加入「開放原始碼授權」入口與「AI API 使用注意事項」隱私提醒 | `licenses/THIRD_PARTY_LICENSES.txt`、`settings_screen.dart` |
| D20 | 配對（原 P1） | **去回程自動展開**：`RosterParser.expandRoundTrips` 依 `returnCode` 展開單日來回（去＋回）、兩日班（去／回）、三日以上多日班（去＋`LAYOVER`＋回），並支援已明確成對去回程綁定不重複展開 | `roster_parser.dart`、`ocr_roster_entry.dart` |
| D21 | 配對（原 P2） | **`pairingId` 寫入與月曆一格兩行顯示**：匯入預覽顯示去／回程／外站標籤並寫入 `pairingId`／起迄日；月曆格改為兩行顯示（無 overflow）、高亮同趟配對日，明細標題顯示整趟日期區間 | `import_roster_screen.dart`、`calendar_screen.dart` |
| D22 | 配對（原 P3） | **跨週／跨月／跨年相鄰航班合併與完整匯入**：相鄰日期合併採 UTC 日曆日差計算，自動跨週、跨月、跨年（12→1 月年份遞增）且完整保留跨月日期 | `roster_parser.dart` |
| D23 | 匯入（原 I2） | **正式化班表匯入介面與移除測試按鈕**：移除 OCR 失敗靜默回傳假班表、移除「載入範例測試」與「貼上文字測試」開發用按鈕，並修正深色 AppBar 右上角「清除」按鈕亮色對比 | `ocr_service.dart`、`import_roster_screen.dart` |
| D24 | 開發工具（原 I10） | **預覽伺服器啟動容錯**：`tools/roster_ocr.py` 改為延遲載入 `pytesseract` / `Pillow`，未安裝 Tesseract 環境下 `tools/preview_server.py` 仍可正常啟動 UI 與 API | `tools/roster_ocr.py` |
| D25 | 品質（原 I6） | **補齊自動化單元與 Widget 測試**：`widget_test.dart`、`pairing_and_ocr_test.dart` 與 `ios_feedback_fixes_test.dart`（35/35 通過） | `test/widget_test.dart`、`test/pairing_and_ocr_test.dart`、`test/ios_feedback_fixes_test.dart` |
| D26 | 雲端設定（原 P5） | **Web / iOS / Android 三平台 Firebase 完整接通**：已配置 `lib/firebase_options.dart`、`ios/Runner/GoogleService-Info.plist`、`android/app/google-services.json` 與 Android `com.google.gms.google-services` Gradle 外掛 | `lib/firebase_options.dart`、`ios/Runner/GoogleService-Info.plist`、`android/app/google-services.json` |
| D27 | 辨識（原 P4） | **方案 C 極速混合雙引擎 OCR**：(1) 強化離線引擎：HSV 抗偏色條＋左右邊界自動偵測＋雙引擎月份判定＋機場三碼資料庫模糊糾錯＋第二層副勤務（`PT5`）＋選擇性 Pass-2 3× 反白高對比局部裁切重辨識＋漏格標記 `UNKNOWN` 不靜默跳過；(2) 極速 Gemini Vision（原圖壓縮 ≤1280px ＋精簡 JSON ＋ 404 自動模型探索），於離線有待確認項目時背景自動精準校對，並支援 Web 版圖片辨識與手動三模式切換 | `lib/services/starlux_grid_parser.dart`、`lib/services/ocr_service_io.dart`、`lib/services/gemini_vision_ocr_service.dart`、`lib/screens/import_roster_screen.dart` |
| D28 | iOS 介面與帳號 | **iOS 實測兩輪回饋修正**：移除底部列誤帶入之 59pt 頂部安全區白框（現調整為高度 `60`＋頂部留白）、首次組員設定頁支援直接註冊新 Email 或登入既有帳號、於「設定 → 使用模式」組員模式旁新增登出按鈕 | `home_shell.dart`、`app_theme.dart`、`onboarding_screen.dart`、`settings_screen.dart` |
| D29 | Android 介面 | **Android 實測回饋修正**：簡化行事曆標題為「飛行行事曆」避免截斷 `...`；修正底部列頂部多餘狀態列留白並保留三鍵列安全區；全 App 底部彈窗與底部操作列補齊 `SafeArea(top: false)` / `MediaQuery.paddingOf(context).bottom` | `calendar_screen.dart`、`home_shell.dart`、`settings_screen.dart`、`import_roster_screen.dart`、`event_editor_sheet.dart` |
| D30 | 跨平台 Web | **Flutter Web 支援與 GitHub Pages 部署**：新增 `web/` PWA 設定、瀏覽器 `localStorage` 資料庫層與條件匯入，現已透過 Gemini Vision 支援瀏覽器直接圖片辨識並修復 Web 登入雲端同步 | `web/`、`local_database_web.dart`、`ocr_service_web.dart`、`cloud_sync_service.dart` |
| D31 | CI / 建置（原 N7） | **三平台 GitHub Actions 自動化建置**：`deploy-web.yml`（analyze + test + Web Pages）、`build-ios-ipa.yml`（macOS 26 / Xcode 26 打包 `.ipa` 含 ML Kit 資源）、`build-android-apk.yml`（JDK 21 + R8 規則產出 `.apk`） | `.github/workflows/*.yml`、`android/app/proguard-rules.pro` |
| D32 | 介面排版 | **繁中行動端黃金比例字級系統 ＋ 去重複文案與自然換行**：建立 `18/17.5/15/14/13/12pt` 字級階層與全域縮放鎖定 `0.90–1.12`；新增 `compactRosterTitle` 移除卡片中重複的航空公司名與航班／勤務代碼，並全面移除 Style 3 各頁面不必要的 `TextOverflow.ellipsis`（僅保留固定高度月曆日格）改為自然換行 | `lib/utils/display_text.dart`、`app_theme.dart`、`lib/screens/*.dart`、`lib/widgets/*.dart` |
| D33 | 安全（原 I5） | **Gemini API Key 改用 `flutter_secure_storage` 加密儲存**：改以 iOS Keychain / Android KeyStore / WebCrypto 加密儲存金鑰，啟動時自動將舊版明碼金鑰從 SQLite／`localStorage` 遷移至加密區並刪除明碼紀錄 | `lib/services/secure_storage_service.dart`、`roster_controller.dart`、`pubspec.yaml` |
| D34 | 介面設計 | **Style 3 精品航空介面改版（SkyStar Crew）**：導入暖白卡片、香檳金點綴、登機證造型卡片（`SkyBoardingPassCard`）、狀態膠囊（`SkyStatusPill`）與 SkyStar Crew 吉祥物貼紙，並完成全頁面文案精簡與無 `…` 截斷排版校調 | `lib/widgets/sky/sky_widgets.dart`、`docs/DESIGN_SYSTEM.md`、`assets/mascots/*.png`、`lib/screens/*.dart` |

---

## 🟡 進行中

*(目前無進行中項目，原 P1–P5 已全數完成)*

---

## ⬜ 未完成

| # | 優先 | 項目 | 說明 | 預估 |
|---|---|---|---|---|
| N4 | 🟠 | 上架設定 | App 名稱、正式 Release 簽章（目前 Android `build.gradle.kts` 仍使用 `debug` 簽章）、圖示調整、隱私權政策 | 1–2 天 |
| N5 | 🟢 | 資料備份／匯出 | 匯出 CSV／ICS、或一鍵同步至手機系統行事曆（專屬「飛行班表」分組，不覆蓋個人行程；亦可直接搭配系統／Widgetsmith 小工具放桌面） | 2 天 |
| N6 | 🟢 | 多語系 | 目前文字寫死中文 | 1–2 天 |
| N8 | 🟢 | 錯誤追蹤／記錄 | Crashlytics 或 Sentry | 0.5 天 |
| N9 | 🟢 | 手機桌面行事曆小工具（未來選項） | 將班表行事曆放上手機桌面，保留三種候選實作路線：① **方案 A 原生 Widget（`home_widget`）**：支援 4×4 整月月曆＋4×2 近期航班並套用航空主題（Android `.apk` 可直接實作；iOS WidgetKit 需 App Group，免費 Apple ID 側載受限，待付費開發者帳號或上架後啟用）；② **方案 B 系統行事曆同步／`.ics`（與 N5 整合）**：雙平台與 iOS 免費側載 100% 可用，連帶支援 Apple Watch 與鎖定畫面；③ **方案 C WebCal 動態 `.ics` 訂閱網址**（透過 Cloudflare Workers 免費層代理 Firestore `SKY-XXXXXX`），讓組員與親友桌面日曆自動定時更新 | 2–3 天 |

---

## 🔧 待改善

| # | 優先 | 項目 | 問題描述 | 建議做法 |
|---|---|---|---|---|
| I3 | 🟠 | ML Kit 只用 Latin script | 中文標題、日期格式辨識受限（星宇英文格線班表已可完整辨識） | 視需求加入 Chinese recognizer |
| I4 | 🟠 | 外站時數為粗估 | `layoverDays × 24`，非實際落地到起飛間隔 | 依實際起降時間（含時區）計算 |
| I7 | 🟢 | 時區處理 | 起降時間未考慮外站時區 | 代碼資料加入時區欄位 |
| I8 | 🟢 | 套件版本 | 套件定期有新版釋出 | 定期 `flutter pub outdated` 評估升級 |
| I9 | 🟢 | 原型與 App 雙軌維護 | `tools/` 與 `lib/` 邏輯重複，易不同步 | 功能移植完成後將原型定位為測試工具或移除 |

---

## 🗓️ 里程碑進度

| 里程碑 | 範圍 | 目標 | 狀態 |
|---|---|---|---|
| **v1.4.0 – Firebase 雲端共享落地** | D15–D19、D26（原 P5） | Firebase 匿名＋Email 綁定、`SKY-XXXXXX`、三平台設定與規則 | ✅ 已完成 |
| **v1.5.0 – 配對功能與三平台建置落地** | D20–D25、D30–D31 | 去回程展開、跨週／跨月合併、月曆兩行顯示、Web/iOS/Android CI | ✅ 已完成 |
| **v1.6.0 – 裝置端格線 OCR、雙平台修正與 Gemini 升級** | D11、D13、D16、D27–D29 | 裝置端星宇格線 OCR、多月份雙引擎辨識、Gemini 404 自動切換模型、iOS/Android 兩輪實機 UI 修正 | ✅ 已完成 |
| **v1.7.0 – 方案 C 極速混合 OCR、AI 聯網查核、黃金比例 UI 與安全同步強化** | D2、D6、D11、D13、D15、D27、D32、D33 | 極速離線 Two-Pass＋Gemini Vision、Google Search 聯網查核、黃金比例單行介面、Web 雲端同步修正、親友開啟同步一次、AI 隱私提醒與 `flutter_secure_storage` 金鑰加密 | ✅ 已完成 |
| **v2.0.0 – 正式上架** | N4、N8、N5、N6、N9 | 送審 App Store / Google Play 與桌面行事曆延伸功能 | ⬜ 待進行 |

```mermaid
flowchart LR
    V14["✅ v1.4.0 Firebase 雲端共享"] --> V15["✅ v1.5.0 配對與三平台建置"] --> V16["✅ v1.6.0 格線 OCR 與雙平台修正"] --> V17["✅ v1.7.0 極速混合 OCR、聯網 AI 與安全同步強化"] --> V20["v2.0.0 正式上架"]
```

---

## ☁️ 雲端架構決策：Firebase（Spark 免費方案）

> **決策日期**：2026-12-15｜**狀態**：✅ 已決定並完成 Web / iOS / Android 三平台實機設定（專案：`skyworker-953f6`）

**架構摘要**
- **上傳者端（組員模式）**：查詢、OCR 匯入、編輯一律先寫入本機資料庫（飛航模式可用）。支援 **Firebase 匿名登入** 或 **首次直接註冊／登入 Email**（換機、重裝或切換至 Web 登入原 Email 自動還原邀請碼與雲端班表；開啟 App／重整 Web 亦自動拉取較新雲端班表），並支援於「使用模式」登出切換帳號與「共享行事曆」手動從雲端下載。OCR 存入本機後詢問是否上傳，上傳後立即向 Firestore 回查比對確認。
- **親友訂閱端（親友模式）**：免註冊、免登入，輸入一次 6 碼邀請碼 `SKY-XXXXXX` 即可於**每次開啟 App 時自動同步一次**（取代持續 `snapshots()` 監聽，降低雲端呼叫），並提供「手動同步雲端」按鈕與本機快取。
- **資料結構**：`shared_rosters/{inviteCode}`（欄位：`inviteCode`、`ownerUid`、`ownerEmail`、`ownerName`、`updatedAt`、`events`）。
- **已部署安全規則**：見專案根目錄 [`firestore.rules`](../firestore.rules)（`allow get: if true;`、`allow list` 僅限 `ownerUid` 本人、`create/update/delete` 僅限 `ownerUid` 本人且驗證 `^SKY-[A-Z2-9]{6}$`）。
- **設定指南**：見 [`docs/FIREBASE_SETUP.md`](FIREBASE_SETUP.md)（Spark 免費方案即可完整運作）。

**實作分工**
- [x] 使用者：於 Firebase Console（Spark 方案）建立專案 `skyworker-953f6`、啟用 Firestore（`asia-east1`）、匿名登入與 Email/Password 登入、發布 `firestore.rules`，並提供 Web / iOS（`GoogleService-Info.plist`）/ Android（`google-services.json`）設定檔
- [x] 開發：完成三平台 Firebase 整合、安全邀請碼、直接 Email 註冊／登入與登出、方案 C 極速混合雙引擎 OCR、Google Search 聯網 AI 分析、繁中黃金比例單行介面、Web 雲端同步修正、親友開啟同步一次、`flutter_secure_storage` 金鑰加密與 GitHub Actions 三平台自動化建置

---

## 🧪 實測驗證紀錄與下一步建議（2026-12-24）

### 實測項目與結果
| 檢查項目 | 實際執行指令／動作 | 結果 | 備註 |
|---|---|---|---|
| Flutter 靜態分析 | `flutter analyze` | ✅ 0 issues | 無警告、無錯誤 |
| Flutter 自動化測試 | `flutter test --reporter expanded` | ✅ 33/33 通過 | 含 `flutter_secure_storage` 遷移、親友開啟自動同步、Web 數值反序列化與 ID 防撞、「關於」AI 隱私提醒、黃金比例字級與 `1.12×` 縮放鎖定、底部列高度 `60`、`2027.JAN`／`2026.OCT` 實圖解析 |
| Flutter Web 建置 | `flutter build web --release --base-href /SkyWorker/` | ✅ 建置成功 | Wasm dry run 通過；Web 版支援 `flutter_secure_storage`（WebCrypto）與雲端班表同步 |
| iOS `.ipa` / Android `.apk` 建置 | GitHub Actions（本次依指示 `[skip ci]` 暫不打包安裝檔） | ⏸️ 暫緩打包 | 待確認要打包時再觸發三平台建置 |

### 建議下一步（依優先順序）
1. **確認細節後打包新版 `.ipa` / `.apk` 與部署 Web**：確認無其他要一起進版的修正後，再觸發三平台正式打包與部署。
2. **完成剩餘統計強化**：精算外站時數與外站時區（I4／I7）。
3. **未來功能選項（暫緩執行）**：手機桌面行事曆小工具（N9，可搭配系統行事曆同步／`.ics` 匯出 N5 或 Android 原生 Widget／WebCal 訂閱）。
4. **邁向 v2.0.0 正式上架**：補齊 Release 簽章、隱私權政策與商店素材（N4）。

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
| 2026-12-22 | **v1.6.0 雙平台實機回饋修正 ＋ 裝置端星宇格線 OCR（`7c11595`）**：收斂 iOS 底部選單留白、支援首次直接註冊／登入 Email（修正 `invalid-credential`）、於「使用模式 → 組員模式」旁新增登出按鈕、實作純 Dart `StarluxGridParser`（支援真實星宇月曆截圖與 `HDO`/`CCD`/`MTM`）、簡化行事曆標題並修復 Android 15 底部三鍵導覽列遮擋彈窗問題；`flutter test` 19/19 通過 |
| 2026-12-23 | **v1.6.1 第 2 輪實機修正 ＋ 多月份雙引擎 OCR（`0871a16`–`f138053`）**：修正底部列誤帶入 iOS 59pt／Android 狀態列上方多餘白框（`removeTop: true`、高度 `56`）、修正 `DO02`/`DO03` 日期沾黏、移除匯入頁測試按鈕並修復「清除」按鈕對比色、升級 Gemini API 模型並加入 HTTP 404 自動查詢 `/v1beta/models` 備援與 `x-goog-api-key` Header、新增雙引擎月份辨識（`2026.0CT` 容錯＋格內 7 欄日期數字反推，修正 10 月誤判 12 月）；三平台 CI 全部綠勾通過（`flutter test` 25/25） |
| 2026-12-24 | **v1.7.0 方案 C 極速混合雙引擎 OCR ＋ AI Google Search 聯網查核 ＋ UI 黃金比例字級與全介面單行標題優化（`7bd860b`）**：強化離線引擎與新增極速 `GeminiVisionOcrService`；升級 AI 當月分析啟用 `google_search` 聯網查核已執飛準點率／已飛時數與未執飛目的地天氣／穿著建議；建立繁中行動端黃金比例字級階層、鎖定系統字體縮放 `0.90–1.12`，並精煉全 App 9 個 UI 檔案共 28 處標題與按鈕文案避免雙行折行；`flutter analyze` 0 issues、`flutter test` 29/29 通過、`flutter build web` 通過 |
| 2026-12-24 | **新增未來開發選項 `N9`（手機桌面行事曆小工具，`d7928a0`）**：整理原生 Widget（`home_widget`＋iOS 免費側載 App Group 限制）、系統行事曆同步／`.ics` 匯出（N5）與 WebCal 動態訂閱連結三方案，列入待辦備查，暫不實作 |
| 2026-12-24 | **五項系統與安全優化（暫不打包安裝檔）**：① 底部導覽列高度調整為 `60` 並增加頂部 4pt 留白；② 修復 Web 登入雲端同步 BUG（等待 `authStateChanges` 還原、登入刷新 ID Token、改用 `Source.server` 優先查詢並取消 `.limit(1)`、修正 JS 數值轉型與 ID 碰撞、開啟自動同步＋「從雲端下載我的班表」）；③ 親友端改為每次開啟 App 自動同步一次（移除持續 `snapshots()` 監聽）；④「設定 → 關於」加入 AI API 資料利用與模型訓練注意事項；⑤ Gemini API Key 改以 `flutter_secure_storage` 加密儲存並自動遷移清除舊版明碼（完成原 I5 → D33）；`flutter analyze` 0 issues、`flutter test` 33/33 通過、`flutter build web` 通過 |

> 維護方式：每次功能提交時，同步更新對應項目狀態（⬜ → 🟡 → ✅）並在此新增一筆紀錄。
