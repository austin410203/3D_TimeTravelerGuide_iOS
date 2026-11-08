# 穿越者生活導師 原生 iOS App（SwiftUI）

網頁版 `Gaming/TimeTravelerGuide`（traveler.emptyoffice.app）是內容正本；這個 App 用同樣的規則和資料，原生 SwiftUI 介面。

## 架構
```
Sources/Core/      遊戲規則（只用 Foundation，Linux Docker 也能編譯測試）
  Data.swift       讀 game.json＋i18n/<lang>.json、語言選擇（zh／ja／ko／es 依手機，其他英文）
  Rules.swift      存檔格式 Run／Report、planDays、endingOf、starsOf、pickNight（同網頁版 content.js／game.js）
  Mock.swift       離線劇本（同 mock.js，五語）＋送 Worker 的請求格式 LLMReq
  Game.swift       遊戲流程（@Observable）：情境 → 筆記批改 → 睡前糾正 → 夜晚新聞 → 結局＋評估書；Brain＝先問 Worker、失敗用離線劇本
  SaveStore.swift  3 個存檔欄位（JSON 檔）、匯出／匯入
  L10n.swift       介面字串 L("繁中")，翻譯在 Resources/ui.json
Sources/App/       SwiftUI：TTGApp（啟動參數、截圖驅動）、Views（標題、選角）、GameView（舞台＋大麥克風）、Overlays（早上／睡前／夜晚／結局）、
                   Report（評估書＋分享圖、玩法、設定與存檔）、Voice（排隊播語音＋合成音效）、Mic（按住說話）、Net（Worker）、Duo（iPhone Duo 摺痕）
                   <lang>.lproj/InfoPlist.strings  App 名稱、權限說明五語
Resources/         data/game.json、i18n/*.json、Art/*.webp（tools/sync_web.py 從網頁版複製）、ui.json、Assets、PrivacyInfo
Tests/CoreCheck/   核心測試：五語 × 七位 × 好／爛玩法整局、規則、存檔
```

## 指令
- 網頁版內容改了：在 `../TimeTravelerGuide` 跑 `node tools/export_i18n.mjs`（＋翻譯後 `node tools/i18n_check.mjs`）→ 這裡 `python tools/sync_web.py`
- 介面字串：`python tools/ui_keys.py`（列出 ui.json 缺的翻譯、佔位符不合）
- 核心測試（Docker swift:6.2）：`sh tools/core_test.sh` → `CORE TEST PASS`
- 建置／截圖／TestFlight：GitHub Actions「iOS」（手動 Run workflow；repo 要先改公開，跑完改回私人）。截圖在 `ci` 分支 `shots/`（`shots/store/` 是 6.9 吋商店尺寸）。

## 連線
- LLM／語音走 Worker `https://traveler.emptyoffice.app`（`/api/llm` 帶 `lang`，Worker 依語言換提示詞、概念名稱、長度上限、Google 語音）。
- 網頁還在內部測試鎖（LAB_LOCK on）：App 打 `/api/health` 拿到 401 → 自動用離線劇本（照樣能玩完）。要讓 App 即時連線，需要老闆決定開放方式（見交接）。

## iPhone Duo
- 攤平：滿版；半摺（橫向摺痕）：上半舞台、下半書桌（筆記本／對話紀錄＋輸入＋麥克風）；直向摺：左頁舞台＋輸入、右頁書桌。
- 模擬：啟動參數 `-duo flat|table|book`（`-fold`＝table）。真機 API 在 `#if canImport(UIKit, _version: 9127.0.85)` 裡（iOS 27.1 SDK）。

## 截圖啟動參數
`-screen title|pick|morning|scene|book|bedtime|night|ending|reports|settings`、`--lang zh|en|ja|ko|es`、`-who caocao`、`-offline`
