# Firebase 雲端即時訂閱設定指南

本專案採用 **Firebase（Cloud Firestore + Firebase Auth）** 作為雲端即時訂閱後端。請依照以下步驟完成設定：

## 1. 建立 Firebase 專案（Spark 免費方案即可）
1. 前往 [Firebase Console](https://console.firebase.google.com/) 建立新專案（例如 `skyworker-roster`）。
2. 左側選單 → **Databases & Storage（資料庫和儲存空間）→ Firestore** → 點選 **Create database（建立資料庫）**：
   - 版本選擇 **Standard edition（標準版）**
   - 區域選擇 **`asia-east1`（台灣）**
   - 安全規則先選 **Production mode（正式版模式）** 建立。
3. 左側選單 → **Security（安全性）→ Authentication** → 點選 **Get started（開始使用）**，在 **Sign-in method（登入方式）** 分頁啟用以下兩種免費登入方式：
   - **Anonymous（匿名）**：組員免註冊即可取得 `ownerUid` 並生成專屬邀請碼。
   - **Email/Password（電子郵件／密碼）**：支援組員選配綁定 Email，以便換手機／重裝 App 時自動還原原邀請碼與雲端班表。

## 2. 部署 Firestore 安全規則
1. 前往左側選單 **Databases & Storage（資料庫和儲存空間）→ Firestore → Rules（規則）** 分頁。
2. 複製專案根目錄的 [`firestore.rules`](../firestore.rules) 全部內容貼上並點選 **Publish（發布）**。
   - 規則說明：親友端免登入可透過精確邀請碼 `SKY-XXXXXX` 進行 `get` 與即時監聽（`snapshots()`），但禁止列舉全部文件（`list` 僅限擁有者本人查詢自己的紀錄）；寫入、更新與撤銷重設僅限綁定的 `ownerUid` 本人。

## 3. 連結 Flutter App（Android & iOS）
推薦使用 FlutterFire CLI 自動產生設定檔：
```bash
dart pub global activate flutterfire_cli
flutterfire configure
```
或手動從 Firebase Console 下載並放置平台設定檔：
- Android：`android/app/google-services.json`
- iOS：`ios/Runner/GoogleService-Info.plist`

> 離線與未設定容錯：若尚未放入平台設定檔或處於離線狀態，App 仍可完整以本機 SQLite 正常運作，不會閃退。
