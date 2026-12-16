# Win11 Mica Capture

[English](README.md) | **简体中文**

一个单文件、零外部依赖的 Windows 11 PowerShell 脚本，用于按显示器原生分辨率，直接抓取当前壁纸在 Windows 11 DWM（桌面窗口管理器）中渲染出的**真实 Mica（云母）、Mica Alt、Desktop Acrylic（亚克力）和 BlurBehind 模糊透明层**，导出为无损 PNG 图片并自动生成对比总览图。

与使用高斯模糊滤镜“模拟”效果的图像处理脚本不同，本工具直接调用 Windows 11 原生 DWM 材质接口（`DWMWA_SYSTEMBACKDROP_TYPE` 与 `SetWindowCompositionAttribute`），抓取系统实际合成出来的逐像素真实质感。

---

## 特性

- **单脚本零依赖**（`MicaCapture.ps1`）：无需安装 Python、.NET SDK 或任何第三方库，运行时自动调用 Windows 自带的 `.NET Framework csc.exe` 在临时目录编译执行，结束后自动清理临时文件。
- **原生物理分辨率抓取**：启用 `DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2`，无论系统缩放是 125%、150% 还是 200%，均以真实物理像素（如 `2560×1440`、`3840×2160`）无损抓取。
- **全屏严丝合缝无白边**：针对 Win11 Mica 必须依赖传统 Win32 窗口框架的特性，采用 64px 越界外扩（overscan）把标题栏、边框与圆角完全推至屏幕之外，确保四边 0 像素瑕疵。
- **不最小化窗口、无桌面图标干扰**：抓取 Acrylic / BlurBehind 时会自动在底层垫入按系统填充模式精确适配的纯壁纸窗口，无需最小化当前正在使用的软件，也不会透出桌面图标。
- **自动生成总览对比图**：抓取完成后自动拼出 `_preview_grid.png`，方便一目了然对比全部材质效果。

---

## 支持抓取的材质列表

| 输出文件名 | 材质名称 | Windows API / 参数 | 典型应用界面 |
| :--- | :--- | :--- | :--- |
| `00_wallpaper_fitted.png` | 原壁纸基准图 | 按当前 `WallpaperStyle` 适配屏幕 | 原图对照 |
| `01_mica_dark.png` | **Mica（深色）** | `DWMSBT_MAINWINDOW` · Dark | 设置、记事本、画图、照片 |
| `02_mica_light.png` | **Mica（浅色）** | `DWMSBT_MAINWINDOW` · Light | 设置、记事本、画图、照片 |
| `03_mica_alt_dark.png` | **Mica Alt / Tabbed（深色）** | `DWMSBT_TABBEDWINDOW` · Dark | 文件资源管理器、Windows 终端、Edge 标签栏 |
| `04_mica_alt_light.png` | **Mica Alt / Tabbed（浅色）** | `DWMSBT_TABBEDWINDOW` · Light | 文件资源管理器、Windows 终端、Edge 标签栏 |
| `05_acrylic_dwm_dark.png` | **Desktop Acrylic（深色）** | `DWMSBT_TRANSIENTWINDOW` · Dark | 右键菜单、系统浮窗、弹出面板 |
| `06_acrylic_dwm_light.png` | **Desktop Acrylic（浅色）** | `DWMSBT_TRANSIENTWINDOW` · Light | 右键菜单、系统浮窗、弹出面板 |
| `07_blurbehind_clear.png` | **Classic BlurBehind** | `ACCENT_ENABLE_BLURBEHIND` | 经典 DWM 纯高斯模糊（无噪点） |
| `08_acrylic_clear_blur.png` | **Acrylic Clear（极低遮罩）** | `ACCENT_ENABLE_ACRYLICBLURBEHIND` (`0x01808080`) | 纯净亚克力模糊 + 原生细微噪点质感 |
| `09_acrylic_thin_dark.png` | **Acrylic Thin（深色轻薄）** | `ACCENT_ENABLE_ACRYLICBLURBEHIND` (`0x551C1C1C`) | 轻度暗色磨砂（如终端半透明背景） |
| `10_acrylic_thin_light.png` | **Acrylic Thin（浅色轻薄）** | `ACCENT_ENABLE_ACRYLICBLURBEHIND` (`0x55F8F8F8`) | 轻度浅色磨砂 |
| `11_acrylic_taskbar_dark.png` | **Acrylic Heavy（深色高遮罩）** | `ACCENT_ENABLE_ACRYLICBLURBEHIND` (`0xB8202020`) | 接近深色任务栏 / 开始菜单磨砂质感 |
| `12_acrylic_taskbar_light.png` | **Acrylic Heavy（浅色高遮罩）** | `ACCENT_ENABLE_ACRYLICBLURBEHIND` (`0xB8F3F3F3`) | 接近浅色任务栏 / 开始菜单磨砂质感 |
| `13_acrylic_accent_color.png` | **Acrylic（系统主题色）** | `ACCENT_ENABLE_ACRYLICBLURBEHIND`（当前主题色） | 自动读取 Windows 当前主题色叠加的亚克力 |
| `_preview_grid.png` | **全部样式对比总览图** | 自动拼接缩略图与标注 | 一张图直观对比全部效果 |

---

## 环境要求

- **Windows 11**（Build 22000 及以上；推荐 22H2+ 以完整支持 `DWMWA_SYSTEMBACKDROP_TYPE`）。
- **已开启透明效果**：*设置 → 个性化 → 颜色 → 透明效果 = 开*（关闭时系统会自动回退为纯色）。
- 同时兼容 **Windows PowerShell 5.1** 与 **PowerShell 7+**。

---

## 使用方法

### 下载后直接运行

```powershell
powershell -ExecutionPolicy Bypass -File .\MicaCapture.ps1
```

> **提示**：运行期间屏幕会依次全屏闪过各种材质层（总计约 5~10 秒）以完成 DWM 合成抓取，不会最小化或影响你当前打开的任何窗口。

### 可选参数

| 参数 | 简写 | 默认值 | 说明 |
| :--- | :--- | :--- | :--- |
| `-OutDir <路径>` | `-o` | `.\output` | 图片输出目录 |
| `-Monitor <序号>` | `-m` | 主显示器 (`-1`) | 多显示器环境下指定要抓取的屏幕序号（从 0 开始） |
| `-Delay <毫秒>` | `-d` | `380` | 每种样式等待 DWM 完成合成的延迟时间 |
| `-Wallpaper <路径>` | `-w` | 当前系统壁纸 | 为 Acrylic / BlurBehind 指定自定义底图（*Mica / Mica Alt 由系统强制采样真实桌面壁纸*） |
| `-NoPreview` | — | 关闭 | 跳过生成 `_preview_grid.png` 总览图 |

### 使用示例

```powershell
# 指定输出目录并适当增加 DWM 渲染等待时间
powershell -ExecutionPolicy Bypass -File .\MicaCapture.ps1 -OutDir .\exports -Delay 500

# 抓取副屏，且不生成总览图
powershell -ExecutionPolicy Bypass -File .\MicaCapture.ps1 -Monitor 1 -NoPreview
```

---

## 实现原理简述

1. **Per-Monitor DPI V2 原生像素**：由于 PowerShell 宿主进程默认非 DPI 感知，脚本会利用 Windows 自带的 `.NET Framework 4.x csc.exe` 在 `%TEMP%` 临时编译一个原生 STA 辅助程序，启动第一时间调用 `SetProcessDpiAwarenessContext(-4)`，确保拿到真实的物理分辨率。
2. **越界外扩消除传统 Win32 边框**：Windows 11 的 `DWMWA_SYSTEMBACKDROP_TYPE` 仅在带非客户区框架的窗口上生效。程序通过拦截 `WM_GETMINMAXINFO` 与 `WM_NCCALCSIZE`，将窗口向屏幕四周外扩 `64px`，把隐藏边框、标题栏与圆角全部移出屏幕，从而实现真正的全屏纯材质抓取。
3. **双层置顶隔离 Acrylic 背景**：Mica / Mica Alt 在 DWM 内部直接采样壁纸、天然无视后方窗口；而 Acrylic / BlurBehind 会模糊背后所有像素，因此在抓取这类材质时，程序会在其正下方垫一层无边框纯壁纸窗口，彻底隔离桌面图标和其他打开的程序。
4. **DWM 刷新与截屏**：通过 `DwmFlush()` 等待合成完成后使用 `BitBlt(..., SRCCOPY | CAPTUREBLT)` 截取原生帧并保存无损 PNG，执行完毕自动删除临时文件。

---

## 开源协议

[MIT](LICENSE)
