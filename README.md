# Win11 Mica Capture

**English** | [简体中文](README.zh-CN.md)

A single-file, zero-dependency Windows 11 PowerShell script that captures the **actual GPU-composited DWM backdrop layers** — **Mica**, **Mica Alt (Tabbed)**, **Desktop Acrylic**, and **BlurBehind** — directly from your current desktop wallpaper at native physical resolution, and exports them as lossless PNGs plus a labeled comparison grid.

Unlike image-filter scripts that approximate blur with Gaussian filters, this tool spawns real borderless DWM backdrop surfaces (`DWMWA_SYSTEMBACKDROP_TYPE` & `SetWindowCompositionAttribute`) and captures the exact pixels rendered by Windows 11's Desktop Window Manager (DWM).

---

## Features

- **Single self-contained script** (`MicaCapture.ps1`) — no external packages, Python, or third-party runtimes required (uses Windows' built-in `.NET Framework csc.exe` on the fly and cleans up temporary files automatically).
- **True native physical resolution** — runs with `DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2`, so 125% / 150% / 200% display scaling won't downscale or blur captures.
- **100% edge-to-edge, artifact-free** — overscans DWM system backdrop surfaces off-screen so no Win32 borders, titlebars, or rounded corners leak into the PNGs.
- **Clean Acrylic without minimizing apps** — places a clean fitted copy of your desktop wallpaper directly behind Acrylic / BlurBehind capture windows, so open app windows and desktop icons never bleed through.
- **Automatic contact sheet** — generates `_preview_grid.png` showing every captured material side by side with labels.

---

## Captured Backdrop Styles

| Output File | Material | Windows API / Parameters | Typical Windows 11 Usage |
| :--- | :--- | :--- | :--- |
| `00_wallpaper_fitted.png` | Original Wallpaper | Fitted to monitor (`WallpaperStyle`) | Baseline reference |
| `01_mica_dark.png` | **Mica (Dark)** | `DWMSBT_MAINWINDOW` · Dark | Settings, Notepad, Paint, Photos |
| `02_mica_light.png` | **Mica (Light)** | `DWMSBT_MAINWINDOW` · Light | Settings, Notepad, Paint, Photos |
| `03_mica_alt_dark.png` | **Mica Alt / Tabbed (Dark)** | `DWMSBT_TABBEDWINDOW` · Dark | File Explorer, Windows Terminal, Edge tabs |
| `04_mica_alt_light.png` | **Mica Alt / Tabbed (Light)** | `DWMSBT_TABBEDWINDOW` · Light | File Explorer, Windows Terminal, Edge tabs |
| `05_acrylic_dwm_dark.png` | **Desktop Acrylic (Dark)** | `DWMSBT_TRANSIENTWINDOW` · Dark | Context menus, flyouts, popups |
| `06_acrylic_dwm_light.png` | **Desktop Acrylic (Light)** | `DWMSBT_TRANSIENTWINDOW` · Light | Context menus, flyouts, popups |
| `07_blurbehind_clear.png` | **Classic BlurBehind** | `ACCENT_ENABLE_BLURBEHIND` | Pure DWM Gaussian blur (no grain) |
| `08_acrylic_clear_blur.png` | **Acrylic Clear (Minimal Tint)** | `ACCENT_ENABLE_ACRYLICBLURBEHIND` (`0x01808080`) | Raw Acrylic blur + procedural noise |
| `09_acrylic_thin_dark.png` | **Acrylic Thin (Dark)** | `ACCENT_ENABLE_ACRYLICBLURBEHIND` (`0x551C1C1C`) | Light-tint dark acrylic (e.g. Terminal) |
| `10_acrylic_thin_light.png` | **Acrylic Thin (Light)** | `ACCENT_ENABLE_ACRYLICBLURBEHIND` (`0x55F8F8F8`) | Light-tint frosted white acrylic |
| `11_acrylic_taskbar_dark.png` | **Acrylic Heavy (Dark)** | `ACCENT_ENABLE_ACRYLICBLURBEHIND` (`0xB8202020`) | Taskbar / Start menu style (Dark) |
| `12_acrylic_taskbar_light.png` | **Acrylic Heavy (Light)** | `ACCENT_ENABLE_ACRYLICBLURBEHIND` (`0xB8F3F3F3`) | Taskbar / Start menu style (Light) |
| `13_acrylic_accent_color.png` | **Acrylic (Windows Accent)** | `ACCENT_ENABLE_ACRYLICBLURBEHIND` (System Accent) | Tinted with your active Windows Accent Color |
| `_preview_grid.png` | **Comparison Grid** | Auto-generated contact sheet | Side-by-side preview of all layers |

---

## Requirements

- **Windows 11** (Build 22000 or later; 22H2+ recommended for full `DWMWA_SYSTEMBACKDROP_TYPE` support).
- **Transparency effects enabled**: *Settings → Personalization → Colors → Transparency effects = On*.
- Works in both **Windows PowerShell 5.1** and **PowerShell 7+**.

---

## Usage

### Run directly after downloading

```powershell
powershell -ExecutionPolicy Bypass -File .\MicaCapture.ps1
```

> **Note:** Your screen will briefly flash fullscreen backdrop surfaces for ~5–10 seconds while DWM renders and captures each material. No existing windows are minimized or modified.

### Options

| Parameter | Alias | Default | Description |
| :--- | :--- | :--- | :--- |
| `-OutDir <path>` | `-o` | `.\output` | Output directory for captured PNGs |
| `-Monitor <index>` | `-m` | Primary (`-1`) | Zero-based display index for multi-monitor setups |
| `-Delay <ms>` | `-d` | `380` | Wait time per style for DWM composition to settle |
| `-Wallpaper <path>` | `-w` | Current desktop wallpaper | Custom image backing for Acrylic / BlurBehind layers *(Mica always samples the live desktop wallpaper)* |
| `-NoPreview` | — | Off | Skip generating `_preview_grid.png` |

### Examples

```powershell
# Save to a custom folder with a longer DWM settle delay
powershell -ExecutionPolicy Bypass -File .\MicaCapture.ps1 -OutDir .\exports -Delay 500

# Capture on the second monitor without generating the preview grid
powershell -ExecutionPolicy Bypass -File .\MicaCapture.ps1 -Monitor 1 -NoPreview
```

---

## How It Works

1. **Per-Monitor DPI Awareness V2** — Compiles a tiny native C# helper in `%TEMP%` (using Windows' built-in `.NET Framework 4.x csc.exe`) and invokes `SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2)` before any window or screen query.
2. **Overscanned DWM Backdrop Frame** — Windows 11's `DWMWA_SYSTEMBACKDROP_TYPE` requires an overlapped Win32 window frame (`WS_CAPTION` / `WS_THICKFRAME`) to activate Mica/Mica Alt. The helper overrides `WM_GETMINMAXINFO` & `WM_NCCALCSIZE` and overscans the window by `64px` on all sides so that every pixel on the monitor is 100% pure backdrop with zero titlebar, border, or corner artifacts.
3. **Clean Wallpaper Backing for Acrylic** — Because Mica/Mica Alt always sample the wallpaper directly inside DWM, they ignore open windows automatically. Acrylic and BlurBehind sample whatever is behind them, so the tool places a borderless topmost window displaying your exact fitted desktop wallpaper directly beneath the Acrylic surface.
4. **Native BitBlt Capture** — Flushes DWM (`DwmFlush`), captures the final composited monitor surface with `BitBlt(..., SRCCOPY | CAPTUREBLT)`, saves lossless PNGs, and deletes the temporary helper binary upon exit.

---

## License

[MIT](LICENSE)
