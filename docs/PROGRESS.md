# SkyWorker（飛行班表小幫手）專案進度表

> 盤點日期：2026-12-15｜版本：`v1.3.0+3`｜分支：`main`（3 commits）
> 檢查結果：`flutter analyze` 無問題、`flutter test` 3/3 通過

## 📊 總覽

| 狀態 | 項目數 | 說明 |
|---|---|---|
| ✅ 已完成 | 14 | Flutter App 內已實作且可用 |
| 🟡 進行中 | 5 | 部分完成，或僅在 `tools/` 網頁原型完成、App 尚未移植 |
| ⬜ 未完成 | 8 | 尚未開始 |
| 🔧 待改善 | 9 | 已有功能但品質／正確性需加強 |

**整體完成度（以 README 規劃功能計）：約 60–65%**

```mermaid
flowchart LR
    A["✅ 已完成 14"] --- B["🟡 進行中 5"] --- C["⬜ 未完成 8"] --- D["🔧 待改善 9"]
```

圖例 — 優先級：🔴 P0 必須 / 🟠 P1 重要 / 🟢 P2 可延後

---

## ✅ 已完成

| # | 模組 | 項目 | 相關檔案 |
|---|---|---|---|
| D1 | 資料層 | SQLite 本機資料庫（代碼、行程、設定、訂閱四表）與 schema 升級（`return_code` 欄位） | `lib/data/local_database.dart` |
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
| D14 | 品質 | 基本單元測試＋Widget 流程測試、lint 全通過 | `test/widget_test.dart` |

---

## 🟡 進行中（原型完成 / App 未完成）

| # | 優先 | 項目 | 目前狀態 | 剩餘工作 | 預估 |
|---|---|---|---|---|---|
| P1 | 🔴 | 去回程自動展開 | 僅 `preview_ui.html` 實作；App 匯入時一個代碼只產生一筆行程 | 依 `returnCode` 展開回程、多日班（出發日／外站／返台日）邏輯移植至 Flutter | 2–3 天 |
| P2 | 🔴 | `pairingId` 配對與月曆一格兩行顯示 | App 有 `pairingId` 欄位與明細查詢，但匯入從未寫入；月曆格 `maxLines: 1` | 匯入時產生 `pairingId`；月曆格改兩行顯示去/回程代碼 | 1–2 天 |
| P3 | 🔴 | 跨週相鄰航班合併、跨月完整匯入 | 僅原型實作 | 移植合併規則並補測試 | 1–2 天 |
| P4 | 🟠 | 星宇月曆格線＋色條 OCR | 僅 `tools/roster_ocr.py`（伺服器 Tesseract） | 決策：移植到裝置端（ML Kit + 影像分析）或 App 呼叫後端 OCR API | 3–5 天 |
| P5 | 🟠 | 雲端親友共享 | 本機端完成（SQLite、自動同步開關、邀請碼／訂閱 UI）；雲端端 `CloudSyncService` 為記憶體暫存，尚未接 Firebase | 將 `CloudSyncService` 改寫為 Firestore 實作（見 N1–N3） | 依 N1 |

---

## ⬜ 未完成

| # | 優先 | 項目 | 說明 | 預估 |
|---|---|---|---|---|
| N1 | 🔴 | 正式雲端後端（Firebase） | **已決定採用 Firebase**（取代原方案 A 的 Supabase，詳見下方「雲端架構決策」）：建立 Firebase 專案、啟用 Firestore（`asia-east1`）與匿名登入、App 整合 `firebase_core` / `cloud_firestore` / `firebase_auth` | 2–3 天 |
| N2 | 🟠 | 身分與權限 | 匿名登入取得 `owner_uid`；Firestore 安全規則限制僅本人可寫入、親友唯讀；邀請碼撤銷／重設 | 1–2 天 |
| N3 | 🟠 | 即時同步與離線補拉 | 親友端使用 Firestore `snapshots()` 即時監聽並寫入本機 SQLite 快取；離線時由 Firestore 內建快取於連網後自動補拉 | 1–2 天 |
| N4 | 🟠 | 上架設定 | App 名稱、Bundle ID / applicationId、圖示、簽章、隱私權政策 | 1–2 天 |
| N5 | 🟢 | 資料備份／匯出 | 匯出 CSV／ICS、或同步至系統行事曆 | 2 天 |
| N6 | 🟢 | 多語系 | 目前文字寫死中文 | 1–2 天 |
| N7 | 🟢 | CI 流程 | GitHub Actions：analyze + test + build | 0.5 天 |
| N8 | 🟢 | 錯誤追蹤／記錄 | Crashlytics 或 Sentry | 0.5 天 |

---

## 🔧 待改善

| # | 優先 | 項目 | 問題描述 | 建議做法 |
|---|---|---|---|---|
| I1 | 🔴 | README 與實作不一致 | README 宣稱的去回程合併、格線 OCR 實際僅存在原型 | 功能移植前先在 README 標註「原型」，或完成 P1–P4 |
| I2 | 🔴 | OCR 失敗回傳範例資料 | 非行動平台或辨識空白時回傳假班表，使用者可能誤存 | 正式版移除或明確提示，僅保留於 debug |
| I3 | 🟠 | ML Kit 只用 Latin script | 中文標題、日期格式辨識受限 | 視需求加入 Chinese recognizer |
| I4 | 🟠 | 外站時數為粗估 | `layoverDays × 24`，非實際落地到起飛間隔 | 依實際起降時間（含時區）計算 |
| I5 | 🟠 | Gemini API Key 明碼存 SQLite | 安全性不足；URL query 帶 key | 改用 `flutter_secure_storage`；改用 header 傳遞 |
| I6 | 🟠 | 測試覆蓋不足 | 僅 3 個測試，未涵蓋配對、衝突、同步、AI 解析 | 為 parser／配對／統計補單元測試，目標覆蓋率 60%+ |
| I7 | 🟢 | 時區處理 | 起降時間未考慮外站時區 | 代碼資料加入時區欄位 |
| I8 | 🟢 | 套件版本 | 16 個套件有新版需調整版本限制 | 定期 `flutter pub outdated` 評估升級 |
| I9 | 🟢 | 原型與 App 雙軌維護 | `tools/` 與 `lib/` 邏輯重複，易不同步 | 功能移植完成後將原型定位為測試工具或移除 |

---

## 🗓️ 建議里程碑

| 里程碑 | 範圍 | 目標 |
|---|---|---|
| **v1.4.0 – 配對功能落地** | P1、P2、P3、I1、I2、I6（部分） | App 實際具備去回程展開與月曆兩行顯示 |
| **v1.5.0 – 辨識強化** | P4、I3、I4、I7 | 星宇月曆截圖可直接正確辨識 |
| **v1.6.0 – 雲端共享** | N1、N2、N3、P5、I5 | 親友共享真正跨裝置同步 |
| **v2.0.0 – 正式上架** | N4、N7、N8、I6、N5、N6 | 送審 App Store / Google Play |

```mermaid
flowchart LR
    V14["v1.4.0 配對功能"] --> V15["v1.5.0 辨識強化"] --> V16["v1.6.0 雲端共享"] --> V20["v2.0.0 正式上架"]
```

---

## ☁️ 雲端架構決策：改用 Firebase（取代方案 A Supabase）

> **決策日期**：2026-12-15｜**狀態**：✅ 已決定｜**實作**：⬜ 未開始（排入 v1.6.0）

**決策原因**
- 方案 A 的 Supabase 雲端端尚未有任何程式碼，切換零成本。
- Firebase 為 Google 官方 Flutter 整合，設定與後台操作較直覺，適合非專業開發者維護。
- Firestore 內建即時監聽與離線快取，「親友離線後自動補拉」不需額外撰寫。

**運作方式（流程與原方案 A 相同）**
- **上傳者端**：查詢、OCR 匯入、編輯一律先寫入本機 SQLite（飛航模式可用）。首次啟用共享時以 Firebase 匿名登入取得 `owner_uid`，並產生全球唯一固定邀請碼 `SKY-XXXXXX`。開啟「更新班表時自動雲端同步」後，每次匯入或修改即上傳至 Firestore。
- **親友訂閱端**：輸入一次邀請碼 → 拉取班表存入本機 SQLite 快取 → 建立 Firestore 即時監聽，上傳者更新時自動刷新；離線時於下次連網自動補拉最新版本。

**方案 A → Firebase 對照**

| 功能 | 原方案 A（Supabase） | 改用（Firebase） |
|---|---|---|
| 身分 `owner_uid` | Supabase Auth | Firebase Anonymous Auth |
| 班表儲存 | `shared_rosters` 資料表 | Firestore collection `shared_rosters/{inviteCode}` |
| 邀請碼唯一性 | 唯一欄位約束 | 邀請碼即文件 ID（建立時以 transaction 確認不存在） |
| 僅本人可改 | RLS 政策 | Firestore Security Rules |
| 即時推播 | Realtime（WebSocket） | Firestore `snapshots()` 即時監聽 |
| 離線補拉 | 自行實作 | Firestore 內建離線快取＋本機 SQLite |

**資料結構**

```text
shared_rosters/{inviteCode}        # 例：SKY-A1B2C3
  ownerUid:    string              # 上傳者匿名登入 UID
  ownerName:   string              # 分享顯示名稱
  updatedAt:   timestamp
  events:      array<CalendarEvent map>
```

**安全規則（草案）**

```text
match /shared_rosters/{code} {
  allow read:   if true;                                              // 知道邀請碼即可讀
  allow create: if request.auth != null
                && request.resource.data.ownerUid == request.auth.uid;
  allow update, delete: if request.auth != null
                && resource.data.ownerUid == request.auth.uid;        // 僅本人可改
}
```

**實作分工**
- [ ] 使用者：於 Firebase Console 建立專案、啟用 Firestore（`asia-east1`）、匿名登入與 Email/Password 登入
- [ ] 使用者：執行 `flutterfire configure` 或提供 `google-services.json` / `GoogleService-Info.plist`，並部署 `firestore.rules`
- [x] 開發：加入 Firebase 套件（`firebase_core` / `cloud_firestore` / `firebase_auth`）、改寫 `CloudSyncService`（移除 Supabase 字樣）
- [x] 開發：撰寫 `firestore.rules`（`allow get` / 禁 `list` / `ownerUid` 權限保護）、實作組員匿名＋選配 Email 綁定、邀請碼重設、OCR 上傳回查比對、親友端即時監聽＋手動同步按鈕
- [x] 開發：補測試（6/6 通過、`flutter analyze` 0 issues）、更新 README、預覽 HTML 與本進度表

---

## 📝 更新紀錄

| 日期 | 更新內容 |
|---|---|
| 2026-12-15 | 建立初版進度表（依程式碼盤點） |
| 2026-12-15 | 雲端後端建議方案定為 Firebase（Firestore + 匿名登入），N1 預估調整為 2–3 天 |
| 2026-12-15 | **正式決定改用 Firebase 取代方案 A（Supabase）**，新增「雲端架構決策」章節，更新 P5、N1–N3 |
| 2026-12-15 | 完成 App 端 Firebase 整合（匿名登入＋選配 Email 綁定、`SKY-XXXXXX` Transaction 唯一邀請碼與重設、OCR 上傳回查比對、Firestore `snapshots()` 即時訂閱＋手動同步按鈕）與全功能互動測試 HTML |

> 維護方式：每次功能提交時，同步更新對應項目狀態（⬜ → 🟡 → ✅）並在此新增一筆紀錄。
