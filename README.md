# Windows 系統部署與開機管理工具集 (sys)

![Warning](https://img.shields.io/badge/WARNING-涉及磁碟與開機底層修改_請謹慎操作-D32F2F?style=for-the-badge)
![Platform](https://img.shields.io/badge/Platform-Windows%2010%20%2F%2011%20%2F%20WinPE-0078D4?style=flat-square)
![Runtime](https://img.shields.io/badge/Runtime-CMD%20%2B%20PowerShell%20%2B%20DISM-5391FE?style=flat-square)

> [!CAUTION]
> **高風險底層操作警告：使用前請務必詳閱**
> 本專案工具直接操作 **磁碟分割區、Windows 開機設定資料 (BCD) 及主機板 UEFI NVRAM 韌體項目**。不當的格式化、刪除或順序變更可能導致**資料永久遺失**或**系統無法開機**。
> - 執行任何部署或修改前，請務必備份重要檔案與現有 BCD 設定。
> - 若系統已啟用 **BitLocker 磁碟加密**，修改開機設定可能觸發復原金鑰驗證，請事先妥善保存 **48 位數 BitLocker 復原金鑰**。
> - 本工具僅供具備基礎系統維護知識之人員使用，操作風險由使用者自行承擔。

## 專案簡介

本儲存庫（`github.com/ck-from-hk/sys`）收錄兩款免安裝、零外部依賴的 Windows 系統管理員單檔工具，基於原生命令列與 PowerShell 封裝，涵蓋系統映像部署與多重開機維護：

1. **BCD / UEFI 開機選單編輯器（`BCD_UEFIz.cmd`）**：圖形化管理 Windows 開機管理程式與主機板 UEFI 韌體啟動序列。
2. **DISM Windows 系統安裝工具**：透過原生 `DISM` 與 `bcdboot` 快速部署 Windows 映像檔並重建開機引導。

---

## 工具一：BCD / UEFI 開機選單編輯器 (`BCD_UEFIz.cmd`)

專為純 UEFI 環境設計的單檔圖形化工具，解決傳統軟體無法檢視或調整主機板 NVRAM 開機項目的限制，並內建多重防呆機制。

### 核心功能
- **雙層開機順序管理**：同時管理 Windows 開機管理程式（`{bootmgr}`）與主機板 UEFI 韌體（`{fwbootmgr}`）的排序、一鍵置頂設為預設、單次開機（`bootsequence`）與無損隱藏。
- **異常診斷與硬碟對照**：自動偵測遺失定義的殘留 GUID 與無效分割區，並將磁碟代號對應至實體硬碟型號與 EFI 分割區。
- **進階參數與離線修復**：支援移除倒數（無限等待）、開機畫面語系切換（`locale`）、文字／圖形選單切換、安全模式、測試簽章、副本複製（`/copy`）、離線 BCD 編輯（`/store`），以及一鍵重開機進 UEFI BIOS 或進階啟動。
- **三重確認與三語介面**：刪除或隱藏現行系統開機途徑前，強制執行**三次確認**（需手動輸入 `YES`、`確認` 或 `确认`）並自動備份；介面支援 **English / 繁體中文 / 简体中文** 自動偵測與即時切換。

---

## 工具二：DISM Windows 系統安裝工具

適用於 WinPE 環境或雙系統維護的輕量化部署腳本，封裝原生 `DISM` 與 `bcdboot` 指令流程。

### 核心功能
- **映像檔快速部署**：支援讀取 `.wim`、`.esd` 與 `.swm` 映像檔，自動列出內含版本索引（Index）並套用至指定系統分割區（`DISM /Apply-Image`）。
- **開機引導自動建置**：部署完成後自動呼叫 `bcdboot` 寫入 EFI 系統分割區（UEFI/GPT）或作用中主分割區（Legacy/MBR），建立完整開機項目。
- **驅動與無人值守整合**：支援離線注入磁碟／網路卡驅動程式（`/Add-Driver`）及套用 `unattend.xml` 自動應答檔。

---

## 使用方式與注意事項

1. **系統管理員權限**：執行時須具備系統管理員權限（腳本會自動請求 UAC 提權；DISM 安裝工具建議於 WinPE 下執行以部署系統磁碟區）。
2. **檔案編碼規範**：若需自行編輯 `.cmd` 檔案，請務必以 **UTF-8（無 BOM）** 或 **ANSI** 儲存；含 BOM 的 UTF-8 會導致首行指令解析錯誤。
3. **免責聲明**：本專案以原樣（AS-IS）提供，請於充分備份後再行操作。