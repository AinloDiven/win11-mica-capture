<#
.SYNOPSIS
    Captures genuine Windows 11 DWM Mica, Mica Alt, Desktop Acrylic, and BlurBehind
    backdrop layers directly from your current desktop wallpaper at native resolution.

.DESCRIPTION
    Single-file, zero-dependency PowerShell script for Windows 11.
    Compiles a tiny native Per-Monitor DPI Aware V2 helper in %TEMP% using Windows'
    built-in .NET Framework C# compiler (csc.exe), captures all Windows 11 DWM backdrop
    materials cleanly without borders/titlebars/icons, generates a labeled comparison
    contact sheet (_preview_grid.png), and removes the temporary executable on exit.

.PARAMETER OutDir
    Output directory for captured PNGs. Defaults to ".\output" next to the script
    (or ".\mica-output" in the current working directory if piped via iex).

.PARAMETER Monitor
    Zero-based monitor index to capture. Defaults to the primary monitor (-1).

.PARAMETER Delay
    DWM composition settle delay in milliseconds per style. Default: 380.

.PARAMETER Wallpaper
    Optional custom image path used as the clean backing layer for Acrylic / BlurBehind.
    Note: Native Mica / Mica Alt always sample the active Windows desktop wallpaper.

.PARAMETER NoPreview
    Skip generating the _preview_grid.png contact sheet.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\MicaCapture.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\MicaCapture.ps1 -OutDir .\my-layers -Delay 500
#>
[CmdletBinding()]
param(
    [Alias("o")]
    [string]$OutDir = "",

    [Alias("m")]
    [int]$Monitor = -1,

    [Alias("d")]
    [int]$Delay = 380,

    [Alias("w")]
    [string]$Wallpaper = "",

    [switch]$NoPreview
)

$ErrorActionPreference = "Stop"

# Verify Windows 11 (Build >= 22000)
$build = [System.Environment]::OSVersion.Version.Build
if ($build -lt 22000) {
    Write-Warning "Windows 11 (Build 22000+) is required for native DWM Mica/Mica Alt. Current build: $build. Legacy BlurBehind/Acrylic may still work."
}

# Locate built-in .NET Framework 4.x C# compiler (ships with Windows 10/11)
$cscCandidates = @(
    "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe",
    "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe"
)
$csc = $cscCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $csc) {
    throw "Could not find built-in .NET Framework csc.exe under $env:WINDIR\Microsoft.NET."
}

if ([string]::IsNullOrWhiteSpace($OutDir)) {
    if ($PSScriptRoot) {
        $OutDir = Join-Path $PSScriptRoot "output"
    } else {
        $OutDir = Join-Path (Get-Location).Path "mica-output"
    }
}
$OutDir = [System.IO.Path]::GetFullPath($OutDir)

$csharpSource = @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

namespace MicaCapture
{
    internal static class Native
    {
        public static readonly IntPtr DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = new IntPtr(-4);
        public static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);

        public const uint SWP_NOACTIVATE = 0x0010;
        public const uint SWP_FRAMECHANGED = 0x0020;
        public const uint SWP_SHOWWINDOW = 0x0040;

        public const int WM_GETMINMAXINFO = 0x0024;
        public const int WM_NCCALCSIZE = 0x0083;
        public const int WM_ERASEBKGND = 0x0014;

        public const int DWMWA_TRANSITIONS_FORCEDISABLED = 3;
        public const int DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
        public const int DWMWA_WINDOW_CORNER_PREFERENCE = 33;
        public const int DWMWA_BORDER_COLOR = 34;
        public const int DWMWA_SYSTEMBACKDROP_TYPE = 38;

        public const int DWMWCP_DONOTROUND = 1;
        public const uint DWMWA_COLOR_NONE = 0xFFFFFFFE;

        public const int DWMSBT_MAINWINDOW = 2;       // Mica
        public const int DWMSBT_TRANSIENTWINDOW = 3;  // Desktop Acrylic
        public const int DWMSBT_TABBEDWINDOW = 4;     // Mica Alt (Tabbed)

        public const int WCA_ACCENT_POLICY = 19;
        public const int ACCENT_ENABLE_BLURBEHIND = 3;
        public const int ACCENT_ENABLE_ACRYLICBLURBEHIND = 4;

        public const uint SRCCOPY = 0x00CC0020;
        public const uint CAPTUREBLT = 0x40000000;
        public const int BLACK_BRUSH = 4;

        [StructLayout(LayoutKind.Sequential)]
        public struct POINT
        {
            public int X;
            public int Y;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct MINMAXINFO
        {
            public POINT ptReserved;
            public POINT ptMaxSize;
            public POINT ptMaxPosition;
            public POINT ptMinTrackSize;
            public POINT ptMaxTrackSize;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct RECT
        {
            public int Left;
            public int Top;
            public int Right;
            public int Bottom;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct MARGINS
        {
            public int cxLeftWidth;
            public int cxRightWidth;
            public int cyTopHeight;
            public int cyBottomHeight;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct AccentPolicy
        {
            public int AccentState;
            public int AccentFlags;
            public uint GradientColor; // AABBGGRR
            public int AnimationId;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct WindowCompositionAttributeData
        {
            public int Attribute;
            public IntPtr Data;
            public int SizeOfData;
        }

        [DllImport("user32.dll")]
        public static extern bool SetProcessDpiAwarenessContext(IntPtr value);

        [DllImport("user32.dll")]
        public static extern bool SetForegroundWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern IntPtr SetActiveWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);

        [DllImport("user32.dll")]
        public static extern int SetWindowCompositionAttribute(IntPtr hwnd, ref WindowCompositionAttributeData data);

        [DllImport("user32.dll")]
        public static extern int FillRect(IntPtr hDC, ref RECT lprc, IntPtr hbr);

        [DllImport("user32.dll")]
        public static extern bool GetClientRect(IntPtr hWnd, out RECT lpRect);

        [DllImport("user32.dll")]
        public static extern IntPtr GetDC(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);

        [DllImport("gdi32.dll")]
        public static extern IntPtr GetStockObject(int fnObject);

        [DllImport("gdi32.dll")]
        public static extern IntPtr CreateCompatibleDC(IntPtr hdc);

        [DllImport("gdi32.dll")]
        public static extern bool DeleteDC(IntPtr hdc);

        [DllImport("gdi32.dll")]
        public static extern IntPtr CreateCompatibleBitmap(IntPtr hdc, int nWidth, int nHeight);

        [DllImport("gdi32.dll")]
        public static extern IntPtr SelectObject(IntPtr hdc, IntPtr hgdiobj);

        [DllImport("gdi32.dll")]
        public static extern bool DeleteObject(IntPtr hObject);

        [DllImport("gdi32.dll")]
        public static extern bool BitBlt(IntPtr hdcDest, int nXDest, int nYDest, int nWidth, int nHeight, IntPtr hdcSrc, int nXSrc, int nYSrc, uint dwRop);

        [DllImport("dwmapi.dll")]
        public static extern int DwmExtendFrameIntoClientArea(IntPtr hWnd, ref MARGINS pMarInset);

        [DllImport("dwmapi.dll")]
        public static extern int DwmSetWindowAttribute(IntPtr hwnd, int dwAttribute, ref int pvAttribute, int cbAttribute);

        [DllImport("dwmapi.dll")]
        public static extern int DwmSetWindowAttribute(IntPtr hwnd, int dwAttribute, ref uint pvAttribute, int cbAttribute);

        [DllImport("dwmapi.dll")]
        public static extern int DwmFlush();
    }

    internal enum BackdropMode
    {
        DwmSystemBackdrop,
        AccentPolicy
    }

    internal sealed class CapturePreset
    {
        public string FileName;
        public string Title;
        public string Subtitle;
        public BackdropMode Mode;
        public int DwmBackdropType;
        public bool DarkMode;
        public int AccentState;
        public int AccentFlags;
        public uint GradientColor; // AABBGGRR
        public bool NeedsWallpaperBacking;
    }

    /// <summary>
    /// Borderless fullscreen backing window that renders the fitted desktop wallpaper cleanly
    /// behind Acrylic / BlurBehind capture windows so open apps and desktop icons never bleed through.
    /// </summary>
    internal sealed class WallpaperBackingForm : Form
    {
        private readonly Bitmap _wallpaper;

        public WallpaperBackingForm(Rectangle bounds, Bitmap wallpaper)
        {
            _wallpaper = wallpaper;
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            Bounds = bounds;
            ShowInTaskbar = false;
            TopMost = true;
            DoubleBuffered = true;
            BackColor = Color.Black;
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            int disable = 1;
            Native.DwmSetWindowAttribute(Handle, Native.DWMWA_TRANSITIONS_FORCEDISABLED, ref disable, sizeof(int));
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            if (_wallpaper != null)
            {
                e.Graphics.DrawImageUnscaled(_wallpaper, 0, 0);
            }
        }
    }

    /// <summary>
    /// Fullscreen DWM backdrop surface. Overscans by 64px in DwmSystemBackdrop mode so that
    /// Win32 non-client borders/titlebars/rounded corners stay completely off-screen while
    /// preserving the DWM frame required for Mica, Mica Alt, and Desktop Acrylic.
    /// </summary>
    internal sealed class DwmBackdropForm : Form
    {
        private readonly CapturePreset _preset;
        private readonly Rectangle _targetBounds;

        public DwmBackdropForm(Rectangle bounds, CapturePreset preset)
        {
            _preset = preset;
            _targetBounds = bounds;

            StartPosition = FormStartPosition.Manual;
            ShowInTaskbar = false;
            TopMost = true;
            BackColor = Color.Black;

            if (preset.Mode == BackdropMode.DwmSystemBackdrop)
            {
                FormBorderStyle = FormBorderStyle.Sizable;
                ControlBox = false;
                Text = string.Empty;
            }
            else
            {
                FormBorderStyle = FormBorderStyle.None;
            }

            Bounds = bounds;
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);

            int disableTrans = 1;
            Native.DwmSetWindowAttribute(Handle, Native.DWMWA_TRANSITIONS_FORCEDISABLED, ref disableTrans, sizeof(int));

            int corner = Native.DWMWCP_DONOTROUND;
            Native.DwmSetWindowAttribute(Handle, Native.DWMWA_WINDOW_CORNER_PREFERENCE, ref corner, sizeof(int));

            uint noBorder = Native.DWMWA_COLOR_NONE;
            Native.DwmSetWindowAttribute(Handle, Native.DWMWA_BORDER_COLOR, ref noBorder, sizeof(uint));

            var margins = new Native.MARGINS
            {
                cxLeftWidth = -1,
                cxRightWidth = -1,
                cyTopHeight = -1,
                cyBottomHeight = -1
            };
            Native.DwmExtendFrameIntoClientArea(Handle, ref margins);

            if (_preset.Mode == BackdropMode.DwmSystemBackdrop)
            {
                int dark = _preset.DarkMode ? 1 : 0;
                Native.DwmSetWindowAttribute(Handle, Native.DWMWA_USE_IMMERSIVE_DARK_MODE, ref dark, sizeof(int));

                int backdrop = _preset.DwmBackdropType;
                Native.DwmSetWindowAttribute(Handle, Native.DWMWA_SYSTEMBACKDROP_TYPE, ref backdrop, sizeof(int));
            }
            else
            {
                var accent = new Native.AccentPolicy
                {
                    AccentState = _preset.AccentState,
                    AccentFlags = _preset.AccentFlags,
                    GradientColor = _preset.GradientColor,
                    AnimationId = 0
                };
                int size = Marshal.SizeOf(accent);
                IntPtr ptr = Marshal.AllocHGlobal(size);
                try
                {
                    Marshal.StructureToPtr(accent, ptr, false);
                    var data = new Native.WindowCompositionAttributeData
                    {
                        Attribute = Native.WCA_ACCENT_POLICY,
                        Data = ptr,
                        SizeOfData = size
                    };
                    Native.SetWindowCompositionAttribute(Handle, ref data);
                }
                finally
                {
                    Marshal.FreeHGlobal(ptr);
                }
            }
        }

        protected override void WndProc(ref Message m)
        {
            if (_preset != null && _preset.Mode == BackdropMode.DwmSystemBackdrop)
            {
                if (m.Msg == Native.WM_GETMINMAXINFO)
                {
                    var mmi = (Native.MINMAXINFO)Marshal.PtrToStructure(m.LParam, typeof(Native.MINMAXINFO));
                    mmi.ptMaxTrackSize.X = _targetBounds.Width + 256;
                    mmi.ptMaxTrackSize.Y = _targetBounds.Height + 256;
                    mmi.ptMaxSize.X = _targetBounds.Width + 256;
                    mmi.ptMaxSize.Y = _targetBounds.Height + 256;
                    Marshal.StructureToPtr(mmi, m.LParam, true);
                    m.Result = IntPtr.Zero;
                    return;
                }

                if (m.Msg == Native.WM_NCCALCSIZE && m.WParam != IntPtr.Zero)
                {
                    m.Result = IntPtr.Zero;
                    return;
                }
            }

            if (m.Msg == Native.WM_ERASEBKGND)
            {
                Native.RECT rc;
                Native.GetClientRect(m.HWnd, out rc);
                Native.FillRect(m.WParam, ref rc, Native.GetStockObject(Native.BLACK_BRUSH));
                m.Result = new IntPtr(1);
                return;
            }

            base.WndProc(ref m);
        }

        protected override void OnPaintBackground(PaintEventArgs e) { }
        protected override void OnPaint(PaintEventArgs e) { }

        public void PositionExact()
        {
            if (_preset.Mode == BackdropMode.DwmSystemBackdrop)
            {
                const int pad = 64;
                Native.SetWindowPos(
                    Handle,
                    Native.HWND_TOPMOST,
                    _targetBounds.X - pad,
                    _targetBounds.Y - pad,
                    _targetBounds.Width + pad * 2,
                    _targetBounds.Height + pad * 2,
                    Native.SWP_FRAMECHANGED | Native.SWP_SHOWWINDOW);
            }
            else
            {
                Native.SetWindowPos(
                    Handle,
                    Native.HWND_TOPMOST,
                    _targetBounds.X,
                    _targetBounds.Y,
                    _targetBounds.Width,
                    _targetBounds.Height,
                    Native.SWP_FRAMECHANGED | Native.SWP_SHOWWINDOW);
            }
        }
    }

    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            Native.SetProcessDpiAwarenessContext(Native.DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            string outputDir = Path.Combine(Environment.CurrentDirectory, "output");
            int monitorIndex = -1;
            int settleMs = 380;
            string customWallpaper = null;
            bool skipPreview = false;

            for (int i = 0; i < args.Length; i++)
            {
                string a = args[i];
                if ((a == "--out" || a == "-o") && i + 1 < args.Length)
                    outputDir = args[++i];
                else if ((a == "--monitor" || a == "-m") && i + 1 < args.Length)
                    int.TryParse(args[++i], out monitorIndex);
                else if ((a == "--delay" || a == "-d") && i + 1 < args.Length)
                    int.TryParse(args[++i], out settleMs);
                else if ((a == "--wallpaper" || a == "-w") && i + 1 < args.Length)
                    customWallpaper = args[++i];
                else if (a == "--no-preview")
                    skipPreview = true;
            }

            Directory.CreateDirectory(outputDir);

            if (!IsTransparencyEnabled())
            {
                Console.Error.WriteLine("[WARN] Windows 'Transparency effects' is disabled! Mica/Acrylic will fall back to solid colors.");
            }

            Screen[] screens = Screen.AllScreens;
            Screen targetScreen = (monitorIndex >= 0 && monitorIndex < screens.Length)
                ? screens[monitorIndex]
                : Screen.PrimaryScreen;
            Rectangle bounds = targetScreen.Bounds;

            Console.WriteLine("Monitor  : " + targetScreen.DeviceName + " (" + bounds.Width + "x" + bounds.Height + " at " + bounds.X + "," + bounds.Y + ")");
            Console.WriteLine("Output   : " + outputDir);

            string wallpaperPath = ResolveWallpaperPath(customWallpaper);
            Console.WriteLine("Wallpaper: " + (wallpaperPath ?? "(not found)"));

            Bitmap fittedWallpaper = null;
            if (!string.IsNullOrEmpty(wallpaperPath) && File.Exists(wallpaperPath))
            {
                fittedWallpaper = LoadFittedWallpaper(wallpaperPath, bounds.Width, bounds.Height);
                string wpOut = Path.Combine(outputDir, "00_wallpaper_fitted.png");
                fittedWallpaper.Save(wpOut, ImageFormat.Png);
                Console.WriteLine("Saved    : 00_wallpaper_fitted.png");
            }

            var presets = BuildPresets();
            var capturedItems = new List<Tuple<string, string, string>>();

            if (fittedWallpaper != null)
            {
                capturedItems.Add(Tuple.Create("00_wallpaper_fitted.png", "Original Wallpaper", "Raw desktop wallpaper (fitted)"));
            }

            WallpaperBackingForm backingForm = null;
            try
            {
                if (fittedWallpaper != null)
                {
                    backingForm = new WallpaperBackingForm(bounds, fittedWallpaper);
                }

                foreach (var preset in presets)
                {
                    if (preset.NeedsWallpaperBacking && backingForm != null)
                    {
                        if (!backingForm.Visible)
                        {
                            backingForm.Show();
                        }
                        Native.SetWindowPos(backingForm.Handle, Native.HWND_TOPMOST, bounds.X, bounds.Y, bounds.Width, bounds.Height, Native.SWP_NOACTIVATE | Native.SWP_SHOWWINDOW);
                        backingForm.Refresh();
                    }
                    else if (backingForm != null && backingForm.Visible)
                    {
                        backingForm.Hide();
                    }

                    using (var form = new DwmBackdropForm(bounds, preset))
                    {
                        form.Show();
                        form.PositionExact();
                        form.Activate();
                        Native.SetForegroundWindow(form.Handle);
                        Native.SetActiveWindow(form.Handle);

                        if (preset.NeedsWallpaperBacking && backingForm != null && backingForm.Visible)
                        {
                            Native.SetWindowPos(backingForm.Handle, form.Handle, bounds.X, bounds.Y, bounds.Width, bounds.Height, Native.SWP_NOACTIVATE | Native.SWP_SHOWWINDOW);
                            form.PositionExact();
                        }

                        PumpAndWait(settleMs);

                        string outPath = Path.Combine(outputDir, preset.FileName);
                        using (var bmp = CaptureScreenRect(bounds))
                        {
                            bmp.Save(outPath, ImageFormat.Png);
                        }

                        Console.WriteLine("Saved    : " + preset.FileName + "  [" + preset.Title + "]");
                        capturedItems.Add(Tuple.Create(preset.FileName, preset.Title, preset.Subtitle));

                        form.Hide();
                        Application.DoEvents();
                    }
                }
            }
            finally
            {
                if (backingForm != null)
                {
                    backingForm.Close();
                    backingForm.Dispose();
                }
                if (fittedWallpaper != null)
                {
                    fittedWallpaper.Dispose();
                }
            }

            if (!skipPreview && capturedItems.Count > 0)
            {
                string gridPath = Path.Combine(outputDir, "_preview_grid.png");
                CreatePreviewGrid(outputDir, capturedItems, gridPath, bounds.Width, bounds.Height);
                Console.WriteLine("Saved    : _preview_grid.png");
            }

            Console.WriteLine("Done! Captured " + capturedItems.Count + " images.");
            return 0;
        }

        private static List<CapturePreset> BuildPresets()
        {
            var list = new List<CapturePreset>
            {
                new CapturePreset
                {
                    FileName = "01_mica_dark.png",
                    Title = "Mica (Dark)",
                    Subtitle = "DWMSBT_MAINWINDOW · Dark · Settings / Notepad",
                    Mode = BackdropMode.DwmSystemBackdrop,
                    DwmBackdropType = Native.DWMSBT_MAINWINDOW,
                    DarkMode = true,
                    NeedsWallpaperBacking = false
                },
                new CapturePreset
                {
                    FileName = "02_mica_light.png",
                    Title = "Mica (Light)",
                    Subtitle = "DWMSBT_MAINWINDOW · Light · Settings / Notepad",
                    Mode = BackdropMode.DwmSystemBackdrop,
                    DwmBackdropType = Native.DWMSBT_MAINWINDOW,
                    DarkMode = false,
                    NeedsWallpaperBacking = false
                },
                new CapturePreset
                {
                    FileName = "03_mica_alt_dark.png",
                    Title = "Mica Alt / Tabbed (Dark)",
                    Subtitle = "DWMSBT_TABBEDWINDOW · Dark · Explorer / Terminal / Edge",
                    Mode = BackdropMode.DwmSystemBackdrop,
                    DwmBackdropType = Native.DWMSBT_TABBEDWINDOW,
                    DarkMode = true,
                    NeedsWallpaperBacking = false
                },
                new CapturePreset
                {
                    FileName = "04_mica_alt_light.png",
                    Title = "Mica Alt / Tabbed (Light)",
                    Subtitle = "DWMSBT_TABBEDWINDOW · Light · Explorer / Terminal / Edge",
                    Mode = BackdropMode.DwmSystemBackdrop,
                    DwmBackdropType = Native.DWMSBT_TABBEDWINDOW,
                    DarkMode = false,
                    NeedsWallpaperBacking = false
                },
                new CapturePreset
                {
                    FileName = "05_acrylic_dwm_dark.png",
                    Title = "Desktop Acrylic (Dark)",
                    Subtitle = "DWMSBT_TRANSIENTWINDOW · Dark · Menus / Flyouts",
                    Mode = BackdropMode.DwmSystemBackdrop,
                    DwmBackdropType = Native.DWMSBT_TRANSIENTWINDOW,
                    DarkMode = true,
                    NeedsWallpaperBacking = true
                },
                new CapturePreset
                {
                    FileName = "06_acrylic_dwm_light.png",
                    Title = "Desktop Acrylic (Light)",
                    Subtitle = "DWMSBT_TRANSIENTWINDOW · Light · Menus / Flyouts",
                    Mode = BackdropMode.DwmSystemBackdrop,
                    DwmBackdropType = Native.DWMSBT_TRANSIENTWINDOW,
                    DarkMode = false,
                    NeedsWallpaperBacking = true
                },
                new CapturePreset
                {
                    FileName = "07_blurbehind_clear.png",
                    Title = "Classic BlurBehind",
                    Subtitle = "ACCENT_ENABLE_BLURBEHIND · Pure Gaussian Blur",
                    Mode = BackdropMode.AccentPolicy,
                    AccentState = Native.ACCENT_ENABLE_BLURBEHIND,
                    AccentFlags = 0,
                    GradientColor = 0x00000000,
                    NeedsWallpaperBacking = true
                },
                new CapturePreset
                {
                    FileName = "08_acrylic_clear_blur.png",
                    Title = "Acrylic Clear (Minimal Tint)",
                    Subtitle = "ACCENT_ENABLE_ACRYLIC · 0x01808080 · Blur + Grain",
                    Mode = BackdropMode.AccentPolicy,
                    AccentState = Native.ACCENT_ENABLE_ACRYLICBLURBEHIND,
                    AccentFlags = 0,
                    GradientColor = 0x01808080,
                    NeedsWallpaperBacking = true
                },
                new CapturePreset
                {
                    FileName = "09_acrylic_thin_dark.png",
                    Title = "Acrylic Thin (Dark)",
                    Subtitle = "ACCENT_ENABLE_ACRYLIC · 0x551C1C1C · Terminal / Thin",
                    Mode = BackdropMode.AccentPolicy,
                    AccentState = Native.ACCENT_ENABLE_ACRYLICBLURBEHIND,
                    AccentFlags = 2,
                    GradientColor = 0x551C1C1C,
                    NeedsWallpaperBacking = true
                },
                new CapturePreset
                {
                    FileName = "10_acrylic_thin_light.png",
                    Title = "Acrylic Thin (Light)",
                    Subtitle = "ACCENT_ENABLE_ACRYLIC · 0x55F8F8F8 · Light Thin",
                    Mode = BackdropMode.AccentPolicy,
                    AccentState = Native.ACCENT_ENABLE_ACRYLICBLURBEHIND,
                    AccentFlags = 2,
                    GradientColor = 0x55F8F8F8,
                    NeedsWallpaperBacking = true
                },
                new CapturePreset
                {
                    FileName = "11_acrylic_taskbar_dark.png",
                    Title = "Acrylic Heavy / Taskbar (Dark)",
                    Subtitle = "ACCENT_ENABLE_ACRYLIC · 0xB8202020 · Start / Taskbar",
                    Mode = BackdropMode.AccentPolicy,
                    AccentState = Native.ACCENT_ENABLE_ACRYLICBLURBEHIND,
                    AccentFlags = 2,
                    GradientColor = 0xB8202020,
                    NeedsWallpaperBacking = true
                },
                new CapturePreset
                {
                    FileName = "12_acrylic_taskbar_light.png",
                    Title = "Acrylic Heavy / Taskbar (Light)",
                    Subtitle = "ACCENT_ENABLE_ACRYLIC · 0xB8F3F3F3 · Start / Taskbar",
                    Mode = BackdropMode.AccentPolicy,
                    AccentState = Native.ACCENT_ENABLE_ACRYLICBLURBEHIND,
                    AccentFlags = 2,
                    GradientColor = 0xB8F3F3F3,
                    NeedsWallpaperBacking = true
                }
            };

            uint? accentColor = GetWindowsAccentColor();
            if (accentColor.HasValue)
            {
                uint bgr = accentColor.Value & 0x00FFFFFFu;
                uint tinted = 0x88000000u | bgr;
                list.Add(new CapturePreset
                {
                    FileName = "13_acrylic_accent_color.png",
                    Title = "Acrylic (Windows Accent)",
                    Subtitle = string.Format("ACCENT_ENABLE_ACRYLIC · 0x{0:X8} · System Accent", tinted),
                    Mode = BackdropMode.AccentPolicy,
                    AccentState = Native.ACCENT_ENABLE_ACRYLICBLURBEHIND,
                    AccentFlags = 2,
                    GradientColor = tinted,
                    NeedsWallpaperBacking = true
                });
            }

            return list;
        }

        private static void PumpAndWait(int ms)
        {
            int elapsed = 0;
            const int step = 20;
            while (elapsed < ms)
            {
                Application.DoEvents();
                Native.DwmFlush();
                Thread.Sleep(step);
                elapsed += step;
            }
            Application.DoEvents();
            Native.DwmFlush();
        }

        private static Bitmap CaptureScreenRect(Rectangle bounds)
        {
            IntPtr hdcScreen = Native.GetDC(IntPtr.Zero);
            IntPtr hdcMem = Native.CreateCompatibleDC(hdcScreen);
            IntPtr hBitmap = Native.CreateCompatibleBitmap(hdcScreen, bounds.Width, bounds.Height);
            IntPtr hOld = Native.SelectObject(hdcMem, hBitmap);
            try
            {
                Native.BitBlt(hdcMem, 0, 0, bounds.Width, bounds.Height, hdcScreen, bounds.X, bounds.Y, Native.SRCCOPY | Native.CAPTUREBLT);
                return Image.FromHbitmap(hBitmap);
            }
            finally
            {
                Native.SelectObject(hdcMem, hOld);
                Native.DeleteObject(hBitmap);
                Native.DeleteDC(hdcMem);
                Native.ReleaseDC(IntPtr.Zero, hdcScreen);
            }
        }

        private static bool IsTransparencyEnabled()
        {
            try
            {
                using (var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"))
                {
                    if (key != null)
                    {
                        object v = key.GetValue("EnableTransparency");
                        if (v is int) return ((int)v) != 0;
                    }
                }
            }
            catch { }
            return true;
        }

        private static uint? GetWindowsAccentColor()
        {
            try
            {
                using (var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\DWM"))
                {
                    if (key != null)
                    {
                        object v = key.GetValue("AccentColor");
                        if (v is int) return unchecked((uint)(int)v);
                    }
                }
            }
            catch { }
            return null;
        }

        private static string ResolveWallpaperPath(string customWallpaper)
        {
            if (!string.IsNullOrEmpty(customWallpaper) && File.Exists(customWallpaper))
                return customWallpaper;

            try
            {
                using (var key = Registry.CurrentUser.OpenSubKey(@"Control Panel\Desktop"))
                {
                    if (key != null)
                    {
                        string wp = key.GetValue("WallPaper") as string;
                        if (!string.IsNullOrEmpty(wp) && File.Exists(wp))
                            return wp;
                    }
                }
            }
            catch { }

            string transcoded = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                @"Microsoft\Windows\Themes\TranscodedWallpaper");
            if (File.Exists(transcoded))
                return transcoded;

            return null;
        }

        private static Bitmap LoadFittedWallpaper(string path, int targetW, int targetH)
        {
            string style = "10";
            string tile = "0";
            try
            {
                using (var key = Registry.CurrentUser.OpenSubKey(@"Control Panel\Desktop"))
                {
                    if (key != null)
                    {
                        style = (key.GetValue("WallpaperStyle") as string) ?? "10";
                        tile = (key.GetValue("TileWallpaper") as string) ?? "0";
                    }
                }
            }
            catch { }

            using (var src = Image.FromFile(path))
            {
                var dst = new Bitmap(targetW, targetH, PixelFormat.Format32bppArgb);
                using (var g = Graphics.FromImage(dst))
                {
                    g.Clear(Color.Black);
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                    g.SmoothingMode = SmoothingMode.HighQuality;

                    if (style == "2")
                    {
                        g.DrawImage(src, new Rectangle(0, 0, targetW, targetH));
                    }
                    else if (style == "6")
                    {
                        double scale = Math.Min((double)targetW / src.Width, (double)targetH / src.Height);
                        int w = (int)Math.Round(src.Width * scale);
                        int h = (int)Math.Round(src.Height * scale);
                        g.DrawImage(src, new Rectangle((targetW - w) / 2, (targetH - h) / 2, w, h));
                    }
                    else if (style == "0" && tile == "0")
                    {
                        g.DrawImage(src, new Rectangle((targetW - src.Width) / 2, (targetH - src.Height) / 2, src.Width, src.Height));
                    }
                    else if (style == "0" && tile == "1")
                    {
                        using (var brush = new TextureBrush(src))
                        {
                            g.FillRectangle(brush, 0, 0, targetW, targetH);
                        }
                    }
                    else
                    {
                        double scale = Math.Max((double)targetW / src.Width, (double)targetH / src.Height);
                        int w = (int)Math.Round(src.Width * scale);
                        int h = (int)Math.Round(src.Height * scale);
                        g.DrawImage(src, new Rectangle((targetW - w) / 2, (targetH - h) / 2, w, h));
                    }
                }
                return dst;
            }
        }

        private static void CreatePreviewGrid(string outputDir, List<Tuple<string, string, string>> items, string gridPath, int screenW, int screenH)
        {
            int cols = 4;
            int rows = (int)Math.Ceiling(items.Count / (double)cols);

            int thumbW = 480;
            int thumbH = (int)Math.Round(thumbW * ((double)screenH / screenW));
            int labelH = 54;
            int pad = 20;
            int headerH = 68;

            int gridW = pad + cols * (thumbW + pad);
            int gridH = headerH + pad + rows * (thumbH + labelH + pad);

            using (var grid = new Bitmap(gridW, gridH, PixelFormat.Format32bppArgb))
            using (var g = Graphics.FromImage(grid))
            using (var headerFont = new Font("Segoe UI", 18f, FontStyle.Bold))
            using (var titleFont = new Font("Segoe UI", 11f, FontStyle.Bold))
            using (var subFont = new Font("Segoe UI", 8.5f, FontStyle.Regular))
            using (var cardBrush = new SolidBrush(Color.FromArgb(30, 32, 36)))
            using (var borderPen = new Pen(Color.FromArgb(62, 66, 74), 1f))
            using (var whiteBrush = new SolidBrush(Color.FromArgb(242, 244, 248)))
            using (var mutedBrush = new SolidBrush(Color.FromArgb(165, 172, 184)))
            {
                g.Clear(Color.FromArgb(18, 19, 22));
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

                g.DrawString("Windows 11 Mica & Acrylic Backdrop Capture (" + screenW + "x" + screenH + ")", headerFont, whiteBrush, pad, 18);

                for (int i = 0; i < items.Count; i++)
                {
                    int col = i % cols;
                    int row = i / cols;
                    int x = pad + col * (thumbW + pad);
                    int y = headerH + pad + row * (thumbH + labelH + pad);

                    g.FillRectangle(cardBrush, x, y, thumbW, thumbH + labelH);

                    string filePath = Path.Combine(outputDir, items[i].Item1);
                    if (File.Exists(filePath))
                    {
                        using (var img = Image.FromFile(filePath))
                        {
                            g.DrawImage(img, new Rectangle(x, y, thumbW, thumbH));
                        }
                    }

                    g.DrawString(items[i].Item2, titleFont, whiteBrush, x + 10, y + thumbH + 7);
                    g.DrawString(items[i].Item3, subFont, mutedBrush, x + 10, y + thumbH + 29);
                    g.DrawRectangle(borderPen, x, y, thumbW - 1, thumbH + labelH - 1);
                }

                grid.Save(gridPath, ImageFormat.Png);
            }
        }
    }
}
'@

$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("MicaCapture_" + [System.Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tempDir -Force | Out-Null

$csPath = Join-Path $tempDir "MicaCapture.cs"
$exePath = Join-Path $tempDir "MicaCapture.exe"

try {
    [System.IO.File]::WriteAllText($csPath, $csharpSource, [System.Text.UTF8Encoding]::new($false))

    $compileOutput = & $csc /nologo /optimize+ /target:exe /out:$exePath /r:System.Drawing.dll /r:System.Windows.Forms.dll $csPath 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "C# compilation failed:`n$($compileOutput -join "`n")"
    }

    $cliArgs = @("--out", $OutDir, "--delay", $Delay.ToString())
    if ($Monitor -ge 0) { $cliArgs += @("--monitor", $Monitor.ToString()) }
    if (-not [string]::IsNullOrWhiteSpace($Wallpaper)) { $cliArgs += @("--wallpaper", $Wallpaper) }
    if ($NoPreview) { $cliArgs += "--no-preview" }

    & $exePath @cliArgs
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}
finally {
    if (Test-Path $tempDir) {
        Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
