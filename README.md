# 飛行班表小幫手 (FlightRoster Sync)

離線優先的飛行班表 OCR 辨識、內建行事曆、飛行統計與親友雲端共享 App（Flutter / Android & iOS）。

> 📋 專案開發進度請見 [docs/PROGRESS.md](docs/PROGRESS.md)｜🔥 Firebase 設定指南請見 [docs/FIREBASE_SETUP.md](docs/FIREBASE_SETUP.md)

## 核心功能

1. **首次模式引導（組員模式 / 親友模式）**
   - **組員模式**：採 **Firebase 匿名登入 ＋ 選配 Email 綁定**，開啟即可產生專屬 6 碼安全邀請碼（`SKY-XXXXXX`），綁定 Email 後換機／重裝 App 可自動還原原邀請碼與雲端班表。
   - **親友模式**：完全免註冊、免登入，輸入組員邀請碼即可透過 Firebase Firestore 自動即時同步，並提供「手動同步雲端」按鈕。
   - > ⚠️ **實機啟用前提**：雲端共享程式碼與安全規則已完成，但專案目前尚未加入 `google-services.json`、`GoogleService-Info.plist` 與 Android `google-services` Gradle plugin；未補齊設定檔前，App 實機啟動會自動退回本機離線模式（請見 [docs/FIREBASE_SETUP.md](docs/FIREBASE_SETUP.md)）。
2. **飛行行事曆（預設首頁）**
   - 7 欄月曆支援切換上／下個月與快速返回今天，今日日期以柔和底色標示；支援手動新增、編輯與刪除行程，並可切換檢視已訂閱親友的唯讀班表。
   - 目前 Flutter App 月曆單格採單行顯示；跨日／單日來回合併兩行顯示（如 `JX800` / `JX801`）與點選展開完整去回程明細目前僅於網頁互動預覽（`tools/preview_ui.html`）實作，Flutter App 移植排入 **v1.5.0**。
3. **飛行統計與 AI 分析**
   - 預設由離線資料庫計算當月累積飛行時數（去＋回程）、飛行航段／天數、外站時數（`XX小時`，目前以天數 × 24 估算）、休假／勤務天數，以及各執飛機型累積時數（超過 24 小時換算顯示 `X天Y小時Z分`）。
   - 支援透過 Google Gemini API 分析當月已完成航班的歷史實際飛行時數、機型種類與 DELAY 狀況（未來航班以表定計算），並自動更新上方統計資訊欄。
4. **設定與系統功能選單**
   - **匯入當月班表**：裝置端 ML Kit OCR 辨識後先存入本機 SQLite（支援日期衝突覆蓋／保留），再詢問是否上傳雲端共享；選擇上傳後會立即向 Firebase 回查比對確認，失敗則完整保留本機資料並引導手動補發佈。（去回程自動展開、跨週合併與星宇月曆格線 OCR 目前僅於 `tools/` 原型實作，分別排入 v1.5.0／v1.6.0。）
   - **代碼資料庫**：內建星宇航空現役 **116 筆代碼**（含 55 組去回程航班＋勤務代碼），支援搜尋與 CRUD，並隨 App 更新自動導入最新班表。
   - **介面風格**：支援「星宇大地金（預設）」、「長榮經典綠」、「華航經典藍」三套航空主題即時切換。
   - **使用模式與共享行事曆**：隨時切換組員／親友模式、綁定 Email、複製或一鍵撤銷重設 `SKY-XXXXXX` 邀請碼、管理訂閱與手動同步雲端。
   - **連接 AI (API KEY)**：本機儲存 Google Gemini API Key。
   - **關於與開放原始碼授權**：顯示版本資訊與開放原始碼授權聲明（含 Tesseract OCR Apache-2.0 全文於 [licenses/THIRD_PARTY_LICENSES.txt](licenses/THIRD_PARTY_LICENSES.txt)）。

---

## 版本更新紀錄（Changelog）

### `v1.1.0`
- **主視覺與 Logo 改版**：導入星宇航空官網精品風格（曜石黑 × 大地金 × 暖象牙白）與專屬飛行小星 App Logo，並新增 **星宇大地金 / 長榮經典綠 / 華航經典藍** 三套航空主題切換。
- **導覽列與設定重構**：底部選單調整為以「飛行行事曆」為預設首頁，設定頁改為直向滑動 Icon 選單（代碼資料庫、介面風格、共享行事曆、連接 AI、關於）。
- **雲端親友共享與 Gemini AI**：新增固定邀請碼雲端即時訂閱同步框架，以及 Google Gemini API Key 設定與當月班表分析。
- **班表 OCR 強化**：完成星宇月曆格線與色條真實 Tesseract OCR 辨識引擎（`tools/roster_ocr.py`），並以分片上傳修正大圖截圖辨識問題。

### `v1.2.0`
- **完整去回程航班配對（原型）**：補齊去回程關聯（`return_code`），單日班自動展開去程＋回程兩段，多日班第 1 天出發、中間外站停留、最後 1 天返台；支援跨週換行相鄰航班自動合併與完整跨月匯入。
- **新增「飛行統計」獨立分頁**：底部導覽列改為 **`飛行行事曆` / `飛行統計` / `設定`**，將「匯入當月班表」移入設定選單，並將「存入內建行事曆」按鈕上移至辨識清單上方。
- **執飛機型改以時數統計**：各機型改為累計去回程總飛時（未滿 24 小時顯示 `X小時Y分`，超過 24 小時換算為 `X天Y小時Z分`）。

### `v1.3.0`
- **星宇現役 110 筆航班資料庫匯入**：將星宇航空現役全航線 CSV（55 組去回程共 110 筆航班＋勤務代碼）完整更新至地端資料庫（版本 `2026.12.3`）。
- **月曆跨日合併兩行去回顯示與今日樣式優化**：回復緊湊月曆字體與尺寸，同趟來回以共用 `pairingId` 合併一格兩行顯示出發／回程代碼（如 `JX800` / `JX801`），點選任一天同步顯示去回程明細；今日日期改以比底色深一階的柔和底色填滿。
- **外站時數與 Gemini 歷史實飛分析回寫**：外站改以 `XX小時` 顯示；點擊「執行 AI 當月班表分析」時透過 Gemini API 結構化分析已完成航班的歷史實飛時數、機型與 DELAY 狀況，並自動更新頁面上方統計欄與顯示「已完成 AI 分析」。

### `v1.4.0`
- **Firebase 雲端即時訂閱同步（Firestore + Auth，Spark 免費方案適用）**：導入 `firebase_core`、`cloud_firestore`、`firebase_auth`，新增 [`firestore.rules`](firestore.rules)（精確 `get`／禁止 `list`／`ownerUid` 寫入保護）與 [`docs/FIREBASE_SETUP.md`](docs/FIREBASE_SETUP.md) 建置指南。
- **首次啟動模式引導（組員模式／親友模式）**：組員模式採 **Firebase 匿名登入 ＋ 選配 Email 綁定**（支援換機／重裝自動還原原邀請碼與雲端班表）；親友模式免登入直接進入主畫面，支援 Firestore `snapshots()` 即時自動同步與 **手動同步雲端按鈕**。
- **6 碼專屬安全邀請碼（`SKY-XXXXXX`）與重設撤銷**：使用 `Random.secure()` 生成 6 碼邀請碼並以 Firestore Transaction 確保全球唯一，支援於設定頁一鍵撤銷並重設新邀請碼。
- **OCR 匯入後雲端上傳確認與回查比對**：OCR 辨識完成先存入本機 SQLite，再詢問是否上傳雲端共享；選擇上傳後會立即向雲端回查比對確認，成功顯示上傳成功訊息，失敗則保留本機資料並引導至「設定 → 共享行事曆」手動補發佈。
- **第三方授權與全功能互動測試工具**：新增 [licenses/THIRD_PARTY_LICENSES.txt](licenses/THIRD_PARTY_LICENSES.txt)（Tesseract Apache-2.0 全文）與「設定 → 關於 → 開放原始碼授權」，並將網頁互動測試頁（`tools/preview_ui.html`）串接至真實 Firebase 端對端驗證通過。

---

## 開發與測試指令

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

### 啟動全功能互動預覽伺服器（含真實 Firebase 測試）
```bash
python3 tools/preview_server.py
```
> ⚠️ 注意：`tools/preview_server.py` 目前啟動時會載入 `tools/roster_ocr.py`，需先安裝 Python 套件（`pytesseract`、`Pillow`）與系統 `tesseract`；延遲載入容錯改善已列於進度表（I10）。
