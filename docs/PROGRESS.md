# SkyWorker 專案進度表

> 盤點日期：2026-12-26（Style 3 精品航空介面 ＋ 12 款 SkyStar Crew 日常星星 ＋ Android 滿版去背放大 Adaptive Icon ＋ 親友端停用 AI 呼叫並改為同步組員雲端 AI 報告）｜版本：`v1.7.0`｜分支：`main`
> 實測結果：`flutter analyze` 0 issues、`flutter test` 44/44 通過（含親友模式隱藏 API Key／AI 觸發並唯讀同步組員雲端雙卡片報告、各月 AI 分析持久化、Gemini 429 降級標準分析、行內密碼錯誤顯示、`flutter_secure_storage` 遷移與 1 月／10 月實圖解析）、`flutter build web` 通過、`assets/default_flight_codes.json` 有效（120 筆，含 `HDO`/`CCD`/`MTM`/`PT5`）

## 📊 總覽

| 狀態 | 項目數 | 說明 |
|---|---|---|
| ✅ 已完成 | 38 | 核心功能、Firebase 三平台實機設定、GitHub Actions 三平台建置、v1.5.0 去回程展開、方案 C 極速混合雙引擎 OCR、Style 3 精品航空介面與 **12 款 SkyStar Crew 星星小夥伴**、**SkyWorker 全平台品牌命名＋Android 透明去背滿版放大 Adaptive Icon**、**組員 AI 報告雲端同步供親友唯讀共用（親友端隱藏 API Key 與觸發鈕）**、Gemini 429 降級＋各月持久化雙卡片報告、行內帳號密碼錯誤提示、Web 雲端同步修正與 `flutter_secure_storage` API Key 加密 |
| 🟡 進行中 | 0 | 原進行中項目（P1–P5）已全數落地 |
| ⬜ 未完成 | 5 | 上架設定（N4）、資料備份匯出（N5）、多語系（N6）、錯誤追蹤（N8）、手機桌面行事曆小工具（N9）（CI 已落地為 D31） |
| 🔧 待改善 | 5 | 中文 ML Kit 辨識（I3）、外站時數精算（I4）、時區處理（I7）、套件升級（I8）、原型收斂（I9）（I5 已完成為 D33） |

**整體完成度（實測評估）**：程式碼完成度約 **98–99%**｜實機端對端可用度約 **98–99%**（iOS / Android / Web 三平台皆已具備真實 Firebase 雲端共享、極速混合雙引擎 OCR、組員雲端同步共享之雙卡片 AI 分析、Style 3 精品航空專屬介面、12 款 SkyStar Crew 日常角色、Android 滿版 Adaptive Icon 與加密金鑰儲存）

```mermaid
flowchart LR
    A["✅ 已完成 38"] --- B["🟡 進行中 0"] --- C["⬜ 未完成 5"] --- D["🔧 待改善 5"]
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
| D10 | 統計 | 各機型累積時數（`X小時Y分` / `X天Y小時Z分`）與香檳金進度條視覺化 | `ai_analysis_service.dart`、`flight_stats_screen.dart` |
| D11 | AI | Gemini API 當月分析並回寫統計欄：開啟 **Google Search 聯網查核**（`tools: [{"google_search": {}}]`），支援免費層主力模型優先順序（`gemini-2.5-flash` → `gemini-2.5-flash-lite` → `gemini-2.0-flash-lite` → `gemini-3.5-flash-lite`）、`x-goog-api-key` Header、HTTP 404/429/503 自動輪換與 `/v1beta/models` 動態探索，以及搜尋額度耗盡時自動降級標準模式；「設定 → 關於」明確標示 AI 資料訓練注意事項 | `ai_analysis_service.dart`、`flight_stats_screen.dart`、`settings_screen.dart` |
| D12 | 介面 | 三套航空主題（星宇金／長榮綠／華航藍）透過 `SkyThemeExtension` 同步切換並持久化 | `app_theme.dart`、`settings_screen.dart` |
| D13 | 介面 | 懸浮圓角膠囊底部導覽列（高度 `60`、`removeTop: true` 修正 iOS 59pt／Android 狀態列白框；iOS 收斂底部留白、Android 保留三鍵列安全區）、極簡分組設定選單與 SkyWorker 專屬 App Logo | `home_shell.dart`、`app_theme.dart` |
| D14 | 品質 | 單元測試＋Widget 流程測試（**44/44 通過**）、`flutter analyze` 0 issues | `test/widget_test.dart`、`test/pairing_and_ocr_test.dart`、`test/ios_feedback_fixes_test.dart` |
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
| D25 | 品質（原 I6） | **補齊自動化單元與 Widget 測試**：`widget_test.dart`、`pairing_and_ocr_test.dart` 與 `ios_feedback_fixes_test.dart`（**44/44 通過**） | `test/widget_test.dart`、`test/pairing_and_ocr_test.dart`、`test/ios_feedback_fixes_test.dart` |
| D26 | 雲端設定（原 P5） | **Web / iOS / Android 三平台 Firebase 完整接通**：已配置 `lib/firebase_options.dart`、`ios/Runner/GoogleService-Info.plist`、`android/app/google-services.json` 與 Android `com.google.gms.google-services` Gradle 外掛 | `lib/firebase_options.dart`、`ios/Runner/GoogleService-Info.plist`、`android/app/google-services.json` |
| D27 | 辨識（原 P4） | **方案 C 極速混合雙引擎 OCR**：(1) 強化離線引擎：HSV 抗偏色條＋左右邊界自動偵測＋雙引擎月份判定＋機場三碼資料庫模糊糾錯＋第二層副勤務（`PT5`）＋選擇性 Pass-2 3× 反白高對比局部裁切重辨識＋漏格標記 `UNKNOWN` 不靜默跳過；(2) 極速 Gemini Vision（原圖壓縮 ≤1280px ＋精簡 JSON ＋ 404 自動模型探索），於離線有待確認項目時背景自動精準校對，並支援 Web 版圖片辨識與手動三模式切換 | `lib/services/starlux_grid_parser.dart`、`lib/services/ocr_service_io.dart`、`lib/services/gemini_vision_ocr_service.dart`、`lib/screens/import_roster_screen.dart` |
| D28 | iOS 介面與帳號 | **iOS 實測多輪回饋修正**：移除底部列誤帶入之 59pt 頂部安全區白框（高度 `60` 懸浮膠囊）、首次組員設定頁支援直接註冊新 Email 或登入既有帳號、於「設定 → 使用模式」組員模式旁新增登出按鈕 | `home_shell.dart`、`app_theme.dart`、`onboarding_screen.dart`、`settings_screen.dart` |
| D29 | Android 介面 | **Android 實測回饋修正**：簡化行事曆標題為「飛行行事曆」避免截斷 `...`；修正底部列頂部多餘狀態列留白並保留三鍵列安全區；全 App 底部彈窗與底部操作列補齊 `SafeArea(top: false)` / `MediaQuery.paddingOf(context).bottom` | `calendar_screen.dart`、`home_shell.dart`、`settings_screen.dart`、`import_roster_screen.dart`、`event_editor_sheet.dart` |
| D30 | 跨平台 Web | **Flutter Web 支援與 GitHub Pages 部署**：新增 `web/` PWA 設定、瀏覽器 `localStorage` 資料庫層與條件匯入，現已透過 Gemini Vision 支援瀏覽器直接圖片辨識並修復 Web 登入雲端同步 | `web/`、`local_database_web.dart`、`ocr_service_web.dart`、`cloud_sync_service.dart` |
| D31 | CI / 建置（原 N7） | **三平台 GitHub Actions 自動化建置**：`deploy-web.yml`（analyze + test + Web Pages）、`build-ios-ipa.yml`（macOS 26 / Xcode 26 打包 `.ipa` 含 ML Kit 資源）、`build-android-apk.yml`（JDK 21 + R8 規則產出 `.apk`） | `.github/workflows/*.yml`、`android/app/proguard-rules.pro` |
| D32 | 介面排版 | **繁中行動端黃金比例字級系統 ＋ 去重複文案與自然換行**：建立 `18/17.5/15/14/13/12pt` 字級階層與全域縮放鎖定 `0.90–1.12`；新增 `compactRosterTitle` 移除卡片中重複的航空公司名與航班／勤務代碼，並全面移除 Style 3 各頁面不必要的 `TextOverflow.ellipsis`（僅保留固定高度月曆日格）改為自然換行 | `lib/utils/display_text.dart`、`app_theme.dart`、`lib/screens/*.dart`、`lib/widgets/*.dart` |
| D33 | 安全（原 I5） | **Gemini API Key 改用 `flutter_secure_storage` 加密儲存**：改以 iOS Keychain / Android KeyStore / WebCrypto 加密儲存金鑰，啟動時自動將舊版明碼金鑰從 SQLite／`localStorage` 遷移至加密區並刪除明碼紀錄 | `lib/services/secure_storage_service.dart`、`roster_controller.dart`、`pubspec.yaml` |
| D34 | 介面設計 | **Style 3 精品航空介面改版 ＋ 12 款 SkyStar Crew 日常星星**：導入暖象牙底色、香檳金點綴、登機證卡片（`SkyBoardingPassCard`）、狀態膠囊（`SkyStatusPill`）、虛線上傳卡（`SkyDashedCard`）與 **12 款去背透明日常星星角色**（機長、空服員、機工長、休假、俏皮眨眼、努力核對、咖啡續命、元氣歡呼、昏頭轉向時差、趕班狂奔、愛睏待命、探頭打招呼），依休假／待命／外站／執飛情境自然隨機散落 | `lib/widgets/sky/sky_widgets.dart`、`docs/DESIGN_SYSTEM.md`、`assets/mascots/*.png`、`lib/screens/*.dart` |
| D35 | 品牌與圖示 | **全平台更名為 `SkyWorker` ＋ 放大版狂奔星星主 Logo ＋ Android 滿版去背 Adaptive Icon**：設計「往左拖箱狂奔星星」專屬主 Logo 並更新全平台顯示名稱為 `SkyWorker`；Android 端新增標準 Adaptive Icon（`mipmap-anydpi-v26/ic_launcher.xml`＋純白底＋透明去背放大主角前景 `ic_launcher_foreground.png`）與去背滿版 `mipmap-*/ic_launcher.png`，徹底解決桌面圖示縮小成方塊問題 | `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml`、`android/app/src/main/res/drawable-*/ic_launcher_foreground.png`、`android/app/src/main/res/mipmap-*/ic_launcher.png`、`ios/Runner/Info.plist` |
| D36 | AI 體驗 | **各月 AI 分析結果持久化保留 ＋ 執飛機型下方雙卡片結構化報告**：修復切換月份（或重開 App）AI 結果消失 BUG（依班表對象＋年月持久化存於本機設定）；將「執飛機型時數」下方完整獨立為 AI 分析專區，依序以 **「本月已執飛航班」** 與 **「本月未執飛航班」** 兩張卡片清晰呈現 | `lib/services/ai_analysis_service.dart`、`lib/state/roster_controller.dart`、`lib/screens/flight_stats_screen.dart` |
| D37 | 實機 UI 精修 | **登機證排版與組員 Email 雙行優化**：修正登機證航班編號（如 `JX822`）被 `Spacer` 擠壓換行問題並統一所有登機證皆附虛線撕裂線與吉祥物存根；將備註中的「機型」與「城市航線說明」依 `｜` 自動分行顯示；將設定頁組員 Email 拆分為 `@` 前靠左、`@`（含）後靠右兩行錯落排版 | `lib/widgets/sky/sky_widgets.dart`、`lib/screens/calendar_screen.dart`、`lib/screens/settings_screen.dart` |
| D38 | AI 雲端共用 | **親友模式移除 AI 觸發／API Key 介面 ＋ 組員 AI 報告雲端同步共用（iOS → Web 強化）**：親友模式下隱藏「設定 → 連接 AI (API KEY)」、月曆右上 AI 鈕與統計頁「開始分析」鈕；組員分析完成強制以 Firestore `SetOptions(merge: true)` 獨立合併上傳（不受「編輯後自動同步」開關限制、支援權杖過期重試且多裝置發佈班表絕不洗白既有 AI 報告），啟動時自動補傳本機既有 AI 快取並於統計頁顯示同步狀態與「立即同步」鈕；親友端切換模式自動同步，並於統計頁提供「立即同步雲端」與已同步月份快速切換膠囊 | `lib/models/shared_subscription.dart`、`lib/services/cloud_sync_service.dart`、`lib/services/ai_analysis_service.dart`、`lib/state/roster_controller.dart`、`lib/screens/flight_stats_screen.dart`、`lib/screens/settings_screen.dart`、`lib/screens/calendar_screen.dart` |
| D39 | 同步效能 | **親友／組員雲端同步秒級加速**：Web 端關閉 Firestore IndexedDB 持久化避免分頁鎖定、親友端改優先透過 Firestore REST API 單一 HTTPS GET 拉取（6s 逾時＋SDK 8s 降級）、組員端快取本工作階段已驗證邀請碼並改以 `Future.wait` 並行同步多位訂閱者 | `lib/main.dart`、`lib/services/cloud_sync_service.dart`、`lib/state/roster_controller.dart`、`test/cloud_sync_rest_test.dart` |
| D40 | OTA 代碼庫 | **航班代碼庫 OTA 熱更新底座 ＋ AirLabs 每週自動同步**：App 啟動 24 小時節流靜默檢查 `data/flight_codes.json` 並保留使用者自訂代碼；GitHub Actions 每週自動透過 AirLabs 基地拆分＋缺口補齊查詢更新 118 班星宇時刻表（含 `JX001` 冬季時刻）並發佈至 GitHub Pages | `lib/services/flight_code_ota_service.dart`、`lib/screens/code_database_screen.dart`、`web/data/flight_codes.json`、`scripts/update_flight_codes_ota.py`、`.github/workflows/update-flight-codes-ota.yml`、`test/flight_code_ota_test.dart` |
| D41 | AI 降耗架構 | **台灣交通部 TDX 中央實際起降快取 ＋ Open-Meteo 16 天免費天氣 ＋ 純文字 Gemini（關閉 Search）**：GitHub Actions 每日 2 次向交通部 TDX 抓取 TPE/RMQ 星宇實際起降與延誤寫入 `web/data/flight_status/YYYY-MM.json` 供百人共享；App 程式精準計算準點率與飛時、透過免 Key 的 Open-Meteo 取得未執飛 16 天目的地預報，並以純文字 JSON 模式呼叫 Gemini（關閉 Google Search Grounding 徹底避開免費層 429 限流） | `scripts/collect_tdx_flight_status.py`、`.github/workflows/collect-tdx-flight-status.yml`、`lib/services/flight_status_service.dart`、`lib/services/weather_service.dart`、`lib/services/ai_analysis_service.dart`、`test/tdx_weather_ai_test.dart` |
| D42 | 雙平台 OCR 優化 | **跨平台純像素網格藍圖＋跨日色條校對器 ＋ 通用勤務／複合／括號代碼解析**：新增純 Dart `StarluxGridParser.extractVisualGrid` 與 `reconcileAiItemsWithVisualGrid` 供 Web／iOS／Android 共用（注入 Gemini Prompt 並強制校對跨日連續紅條與 `ANL` 暖棕色條）；解除 `RosterParser` 寫死白名單並支援 `ICT`、`AIC(A)`、`ICRT+AIC`、`ANL`、`SH08`、`PT4` 與 `JX1834`/`JX1835`（自動種子版號 `2026.12.30`），7 份實機月班表（2026.06–2027.01）雙平台 100% 驗證通過 | `lib/services/starlux_grid_parser.dart`、`lib/services/gemini_vision_ocr_service.dart`、`lib/services/roster_parser.dart`、`assets/default_flight_codes.json`、`web/data/flight_codes.json`、`test/seven_rosters_verification_test.dart` |

---

## 🟡 進行中

*(目前無進行中項目，原 P1–P5 已全數完成)*

---

## ⬜ 未完成

| # | 優先 | 項目 | 說明 | 預估 |
|---|---|---|---|---|
| N4 | 🟠 | 上架設定 | App 名稱（`SkyWorker`）與專屬圖示已完成；剩餘正式 Release 簽章（目前 Android `build.gradle.kts` 仍使用 `debug` 簽章）、隱私權政策與商店上架素材 | 1 天 |
| N5 | 🟢 | 資料備份／匯出 | 匯出 CSV／ICS、或一鍵同步至手機系統行事曆（專屬「飛行班表」分組，不覆蓋個人行程；亦可直接搭配系統／Widgetsmith 小工具放桌面） | 2 天 |
| N6 | 🟢 | 多語系 | 目前文字寫死中文 | 1–2 天 |
| N8 | 🟢 | 錯誤追蹤／記錄 | Crashlytics 或 Sentry | 0.5 天 |
| N9 | 🟢 | 手機桌面行事曆小工具（未來選項） | 將班表行事曆放上手機桌面，保留三種候選實作路線：① **方案 A 原生 Widget（`home_widget`）**：支援 4×4 整月月曆＋4×2 近期航班並套用航空主題（Android `.apk` 可直接實作；iOS WidgetKit 需 App Group，免費 Apple ID 側載受限，待付費開發者帳號或上架後啟用）；② **方案 B 系統行事曆同步／`.ics`（與 N5 整合）**：雙平台與 iOS 免費側載 100% 可用，連帶支援 Apple Watch 與鎖定畫面；③ **方案 C WebCal 動態 `.ics` 訂閱網址**（透過 Cloudflare Workers 免費層代理 Firestore `SKY-XXXXXX`），讓組員與親友桌面日曆自動定時更新 | 2–3 天 |
| N10 | 🟢 | 暗黑模式／他航像素網格（未來選項） | 擴充純 Dart 像素網格偵測（`StarluxGridParser`），支援暗黑模式反相底色截圖與他航（長榮／華航等）月曆色條與版面自適應，讓跨平台像素藍圖與校對器不只限於星宇亮色主題 | 2–3 天 |
| N11 | 🟢 | Web 版免 API Key 離線 OCR（未來選項） | 於瀏覽器端整合 WASM 本地辨識引擎（如 Tesseract.js）並串接現有純 Dart `StarluxGridParser` 像素網格，讓 Web 版在未設定 Gemini API Key 時也能離線完成月曆班表辨識 | 2–3 天 |
| N12 | 🟢 | 專案轉 Private ＋ Firebase Hosting 雙站點代管（未來選項） | 待開發進度達 90% 以上進行專案保護時執行：① 將 GitHub Repo 改為 Private（開發期間暫維持 Public 續用免費 GitHub Pages 與無限 Actions 額度）；② 於既有 `skyworker-953f6` 專案啟用 Firebase Hosting（Spark 免費方案）雙站點 Multi-site，透過 `FIREBASE_SERVICE_ACCOUNT` Secret 由 GitHub Actions 全自動部署：主站（`skyworker-953f6.web.app`）僅於修改 App 時部署 Flutter Web，資料站（`skyworker-953f6-data.web.app`）僅部署 `web/data/`（`flight_codes.json`、`flight_status/*.json`，TDX 每日更新約 15 秒免重編 Flutter，節省 Private Repo Actions 2,000 分鐘／月額度）；③ Firebase Console 設定 Release 保留上限（5～10 版）避免累積達 10 GB、設定 `/data/**` CORS，並更新 App 端 OTA／TDX 網址與重編三平台 | 0.5–1 天 |

---

## 🔧 待改善

| # | 優先 | 項目 | 問題描述 | 建議做法 |
|---|---|---|---|---|
| I3 | 🟠 | ML Kit 只用 Latin script | 中文標題、日期格式辨識受限（星宇英文格線班表已可完整辨識） | 視需求加入 Chinese recognizer |
| I4 | 🟠 | 外站時數為粗估 | `layoverDays × 24`，非實際落地到起飛間隔 | 依實際起降時間（含時區）計算 |
| I7 | 🟢 | 時區處理 | 起降時間未考慮外站時區 | 代碼資料加入時區欄位 |
| I8 | 🟢 | 套件版本 | 套件定期有新版釋出 | 定期 `flutter pub outdated` 評估升級 |
| I9 | 🟢 | 原型與 App 雙軌維護 | `tools/` 與 `lib/` 邏輯重複，易不同步 | 功能移植完成後將原型定位為測試工具或移除 |
| I11 | 🟢 | GitHub 輕量方案（未來評估） | TDX 每日同步 `web/data/flight_status/YYYY-MM.json` 長期累積可能增加 Git 歷史體積 | 未來評估：① 自動只保留最近 12 個月月檔並清除舊檔；② 調整為每日凌晨單次結算減少 commit 數；③ 將資料檔改存獨立 `gh-pages` 分支或 Firestore（免費 1 GB）以保持 `main` 歷史精簡 |

---

## 🗓️ 里程碑進度

| 里程碑 | 範圍 | 目標 | 狀態 |
|---|---|---|---|
| **v1.4.0 – Firebase 雲端共享落地** | D15–D19、D26（原 P5） | Firebase 匿名＋Email 綁定、`SKY-XXXXXX`、三平台設定與規則 | ✅ 已完成 |
| **v1.5.0 – 配對功能與三平台建置落地** | D20–D25、D30–D31 | 去回程展開、跨週／跨月合併、月曆兩行顯示、Web/iOS/Android CI | ✅ 已完成 |
| **v1.6.0 – 裝置端格線 OCR、雙平台修正與 Gemini 升級** | D11、D13、D16、D27–D29 | 裝置端星宇格線 OCR、多月份雙引擎辨識、Gemini 404 自動切換模型、iOS/Android 兩輪實機 UI 修正 | ✅ 已完成 |
| **v1.7.0 – 極速混合 OCR、安全同步、Style 3 專屬 GUI 與雲端共享雙卡片 AI** | D2、D6、D11、D13、D15、D27、D32–D38 | 極速離線 Two-Pass＋Gemini Vision、Web 同步修正與 `flutter_secure_storage` 加密、Style 3 精品航空介面＋12 款 SkyStar Crew、Android 滿版 Adaptive Icon、組員雲端共享雙卡片 AI 報告與親友唯讀模式 | ✅ 已完成 |
| **v2.0.0 – 正式上架** | N4、N8、N5、N6、N9 | 送審 App Store / Google Play 與桌面行事曆延伸功能 | ⬜ 待進行 |

```mermaid
flowchart LR
    V14["✅ v1.4.0 Firebase 雲端共享"] --> V15["✅ v1.5.0 配對與三平台建置"] --> V16["✅ v1.6.0 格線 OCR 與雙平台修正"] --> V17["✅ v1.7.0 Style 3 專屬 GUI 與雲端共享 AI"] --> V20["v2.0.0 正式上架"]
```

---

## ☁️ 雲端架構決策：Firebase（Spark 免費方案）

> **決策日期**：2026-12-15｜**狀態**：✅ 已決定並完成 Web / iOS / Android 三平台實機設定（專案：`skyworker-953f6`）

**架構摘要**
- **上傳者端（組員模式）**：查詢、OCR 匯入、編輯一律先寫入本機資料庫（飛航模式可用）。支援 **Firebase 匿名登入** 或 **首次直接註冊／登入 Email**（換機、重裝或切換至 Web 登入原 Email 自動還原邀請碼、雲端班表與各月 AI 報告；開啟 App／重整 Web 亦自動拉取較新資料），並支援於「使用模式」登出切換帳號與「共享行事曆」手動從雲端下載。OCR 存入本機後詢問是否上傳，上傳後立即向 Firestore 回查比對確認；執行 AI 分析後亦自動將報告同步至雲端。
- **親友訂閱端（親友模式）**：免註冊、免登入，輸入一次 6 碼邀請碼 `SKY-XXXXXX` 即可於**每次開啟 App 時自動同步一次**（取代持續 `snapshots()` 監聽，降低雲端呼叫），並提供「手動同步雲端」按鈕與本機快取。親友端不開放手動呼叫 AI 或設定 API Key，直接唯讀檢視組員同步之 AI 報告。
- **資料結構**：`shared_rosters/{inviteCode}`（欄位：`inviteCode`、`ownerUid`、`ownerEmail`、`ownerName`、`updatedAt`、`events`、`aiAnalyses`）。
- **已部署安全規則**：見專案根目錄 [`firestore.rules`](../firestore.rules)（`allow get: if true;`、`allow list` 僅限 `ownerUid` 本人、`create/update/delete` 僅限 `ownerUid` 本人且驗證 `^SKY-[A-Z2-9]{6}$`）。
- **設定指南**：見 [`docs/FIREBASE_SETUP.md`](FIREBASE_SETUP.md)（Spark 免費方案即可完整運作）。

**實作分工**
- [x] 使用者：於 Firebase Console（Spark 方案）建立專案 `skyworker-953f6`、啟用 Firestore（`asia-east1`）、匿名登入與 Email/Password 登入、發布 `firestore.rules`，並提供 Web / iOS（`GoogleService-Info.plist`）/ Android（`google-services.json`）設定檔
- [x] 開發：完成三平台 Firebase 整合、安全邀請碼、直接 Email 註冊／登入與登出、方案 C 極速混合雙引擎 OCR、組員雲端共享之雙卡片 AI 分析與親友唯讀同步、Style 3 精品航空專屬介面與 12 款 SkyStar Crew、Android 滿版 Adaptive Icon、Web 雲端同步修正、親友開啟同步一次、`flutter_secure_storage` 金鑰加密與 GitHub Actions 三平台自動化建置

---

## 🧪 實測驗證紀錄與下一步建議（2026-12-26）

### 實測項目與結果
| 檢查項目 | 實際執行指令／動作 | 結果 | 備註 |
|---|---|---|---|
| Flutter 靜態分析 | `flutter analyze` | ✅ 0 issues | 無警告、無錯誤 |
| Flutter 自動化測試 | `flutter test` | ✅ 44/44 通過 | 含親友模式隱藏 API Key／AI 觸發與雲端 AI 同步唯讀檢視、各月 AI 分析持久化與雙卡片顯示、Gemini 429 降級標準分析、行內密碼錯誤提示、`flutter_secure_storage` 遷移、`2027.JAN`／`2026.OCT` 實圖解析 |
| Android Adaptive Icon | `mipmap-anydpi-v26/ic_launcher.xml` + `drawable-*/ic_launcher_foreground.png` | ✅ 已生成驗證 | 透明去背僅留狂奔星星主角＋純白底滿版放大（不動 iOS／Web） |
| iOS `.ipa` / Android `.apk` / Web | GitHub Actions 三平台自動化建置 | ✅ 已觸發建置 | 推送至 `main` 自動打包最新三平台產物 |

### 建議下一步（依優先順序）
1. **實機驗證新版 `.apk` 與 `.ipa`**：確認 Android 桌面滿版去背 Logo、組員執行 AI 後自動存雲端、以及親友模式同步後直接顯示雙卡片報告且無 API Key 設定介面。
2. **完成剩餘統計強化**：精算外站時數與外站時區（I4／I7）。
3. **未來功能選項（暫緩執行）**：手機桌面行事曆小工具（N9，可搭配系統行事曆同步／`.ics` 匯出 N5 或 Android 原生 Widget／WebCal 訂閱）。
4. **邁向 v2.0.0 正式上架**：補齊 Release 簽章、隱私權政策與商店上架素材（N4）。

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
| 2026-12-24 | **五項系統與安全優化（`be1a683`）**：① 底部導覽列高度調整為 `60`；② 修復 Web 登入雲端同步 BUG 與「從雲端下載我的班表」；③ 親友端改為每次開啟 App 自動同步一次；④「設定 → 關於」加入 AI API 隱私注意事項；⑤ Gemini API Key 改以 `flutter_secure_storage` 加密儲存並自動遷移清除舊版明碼（完成原 I5 → D33）；`flutter test` 33/33 通過 |
| 2026-12-25 | **Style 3 精品航空專屬 GUI 改版 ＋ 品牌 App Logo 升級（`086eda7`、`bc7f0c9`、`1c95297`）**：建立 `docs/DESIGN_SYSTEM.md`、`SkyThemeExtension` 與 `lib/widgets/sky/sky_widgets.dart`（登機證卡、懸浮膠囊底部列、柔和狀態膠囊與 SkyStar Crew 吉祥物）；修正行內帳號密碼錯誤顯示與全介面無 `…` 截斷排版；以 Skywalker 諧音設計「往左拖箱狂奔星星」專屬 App Logo 並更新全平台圖示 |
| 2026-12-26 | **實機 UI 精修、12 款日常星星擴充、放大版主 Logo、App 改名 `SkyWorker` 與雙卡片持久化 AI 報告（`e8c0959`、`9888bcf`、`100cc3e`）**：① 修正登機證編號折字並統一全部登機證附吉祥物、將機型與城市航線依 `｜` 自動分行、將組員 Email 拆分為 `@` 前靠左／`@` 後靠右雙行；② 擴充 SkyStar Crew 至 **12 款日常角色** 並將主 App Logo 放大 `1.25×` 滿版構圖；③ 全平台 App 名稱統一改為 `SkyWorker`；④ 新增 Gemini HTTP 429/503 自動模型輪換與無搜尋標準模式降級、各月份 AI 分析結果持久化保留（切換月份與重開不消失），並於「執飛機型時數」下方獨立呈現 **「本月已執飛航班」** 與 **「本月未執飛航班」** 兩張結構化卡片；`flutter analyze` 0 issues、`flutter test` 38/38 通過、GitHub Actions iOS `.ipa`（Run `#51887526884`）建置成功 |
| 2026-12-26 | **親友模式停用 AI 呼叫、組員 AI 雲端同步共用 ＋ Android 滿版去背放大 Adaptive Icon（D38）**：① 親友模式隱藏「連接 AI (API KEY)」、月曆 AI 按鈕與統計頁執行按鈕，未有組員報告時改顯示方案 B 精簡提示；② 組員分析完成自動將最近 12 個月結構化報告同步至 `shared_rosters/{inviteCode}.aiAnalyses`（絕不上傳 API Key），親友端開啟同步或手動同步即可直接唯讀瀏覽雙卡片報告；③ Android 抽出純主角透明去背圖並建立 `mipmap-anydpi-v26/ic_launcher.xml` 滿版放大 Adaptive Icon（不動 iOS／Web）；`flutter analyze` 0 issues、`flutter test` 44/44 通過、觸發三平台正式建置打包 |
| 2026-12-27 | **雙平台 OCR 引擎優化（D42）＋ 未來路線 N10／N11**：① 新增純 Dart 跨平台像素藍圖 `StarluxGridParser.extractVisualGrid` 與跨日色條校對器 `reconcileAiItemsWithVisualGrid` 供 Web／App 共用，補齊暖棕 `ANL`（含連續跨日年假）偵測；② 解除 `RosterParser` 寫死白名單並支援 `ICT`、`AIC(A)`、`ICRT+AIC`、`ANL`、`SH08`、`PT4` 與 `JX1834`/`JX1835`（版號 `2026.12.30`）；③ 以 7 份真實月班表（2026.06–2027.01）完成 App 離線＋Web AI 雙平台 100% 驗證；④ 將「暗黑模式／他航像素網格（N10）」與「Web 版免 API Key 離線 OCR（N11）」列入待開發清單 |
| 2026-12-28 | **新增未來開發選項 `N12`（專案轉 Private ＋ Firebase Hosting 雙站點代管）**：開發期間維持 GitHub Public 續用免費 GitHub Pages 與無限 Actions 分鐘數；待開發進度達 90% 以上進行專案保護時，再改為 Private 並切換至 Firebase Hosting（Spark 免費雙站點：主站放 Flutter Web、資料站僅部署 `web/data/` JSON），同步記錄 Release 保留上限（5～10 版）與 App 網址更新注意事項 |

> 維護方式：每次功能提交時，同步更新對應項目狀態（⬜ → 🟡 → ✅）並在此新增一筆紀錄。
