<#
.SYNOPSIS
    Captures the OpenMebius2 window for the online tutorials, optionally
    highlighting UI elements and pixelating private regions.

.DESCRIPTION
    Intended to be called step by step while the application is operated
    (manually or by Claude Code computer use). The window is rendered with
    PrintWindow, so other windows lying on top of it are not captured.
    Dialog windows (e.g. input dialogs or file pickers) can be composited
    over the main window with -Overlay or -WithForeground.

    The process is made DPI aware: windows are captured at physical
    resolution and the result is scaled to -Scale times the logical (100 %)
    size.

    All coordinates (-Highlight, -Pixelate, -Crop) are "x1,y1,x2,y2" corner
    pairs in screen coordinates of a reference frame that is -FrameWidth
    pixels wide (by default the logical screen width, i.e. the coordinates
    a screenshot at 100 % scaling would show). Pass the width of the
    screenshots you read the coordinates from.

.EXAMPLE
    .\Capture-TutorialScreenshot.ps1 -OutFile docs\assets\images_tutorials\mfa_0.png `
        -Highlight '100,200,180,230' -FrameWidth 1389

.EXAMPLE
    .\Capture-TutorialScreenshot.ps1 -List
#>
[CmdletBinding()]
param(
    [string]$OutFile,
    [string]$WindowTitle = '^OpenMebius2$',
    [string[]]$Overlay = @(),
    [switch]$WithForeground,
    [string[]]$Highlight = @(),
    [string[]]$Pixelate = @(),
    [string]$Crop = '',
    [double]$Scale = 1.0,
    [double]$FrameWidth = 0,
    [int]$HighlightPadding = 4,
    [switch]$List
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

if (-not ('OM2Capture.Native' -as [type])) {
    Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;

namespace OM2Capture {
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }

    public class WindowInfo {
        public IntPtr Handle;
        public string Title;
        public uint ProcessId;
        public RECT Bounds;   // visible frame (DWM extended frame bounds)
        public int Width { get { return Bounds.Right - Bounds.Left; } }
        public int Height { get { return Bounds.Bottom - Bounds.Top; } }
    }

    public static class Native {
        delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

        [DllImport("user32.dll")] static extern bool EnumWindows(EnumWindowsProc cb, IntPtr lParam);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hWnd, StringBuilder sb, int max);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hWnd);
        [DllImport("user32.dll")] static extern bool IsIconic(IntPtr hWnd);
        [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr hWnd, out RECT r);
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
        [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr hWnd, IntPtr hdc, uint flags);
        [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr hWnd, int attr, out RECT r, int size);
        [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
        [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
        [DllImport("user32.dll")] public static extern uint GetDpiForSystem();
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();

        public static void MakeDpiAware() {
            // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = -4
            try { if (SetProcessDpiAwarenessContext(new IntPtr(-4))) return; } catch { }
            SetProcessDPIAware();
        }

        public static RECT Bounds(IntPtr hWnd) {
            RECT r;
            // DWMWA_EXTENDED_FRAME_BOUNDS = 9 excludes the invisible resize border.
            if (DwmGetWindowAttribute(hWnd, 9, out r, Marshal.SizeOf(typeof(RECT))) != 0) {
                GetWindowRect(hWnd, out r);
            }
            return r;
        }

        public static WindowInfo Describe(IntPtr hWnd) {
            var sb = new StringBuilder(512);
            GetWindowText(hWnd, sb, sb.Capacity);
            uint pid;
            GetWindowThreadProcessId(hWnd, out pid);
            return new WindowInfo { Handle = hWnd, Title = sb.ToString(), ProcessId = pid, Bounds = Bounds(hWnd) };
        }

        public static List<WindowInfo> VisibleWindows() {
            var list = new List<WindowInfo>();
            EnumWindows((h, l) => {
                if (IsWindowVisible(h) && !IsIconic(h)) {
                    var w = Describe(h);
                    if (w.Title.Length > 0 && w.Width > 0 && w.Height > 0) list.Add(w);
                }
                return true;
            }, IntPtr.Zero);
            return list;   // top-most window first (z-order)
        }

        // Renders the visible frame of a window, even if it is covered by other windows.
        public static Bitmap Render(IntPtr hWnd) {
            RECT wr;
            GetWindowRect(hWnd, out wr);
            RECT vb = Bounds(hWnd);
            int w = wr.Right - wr.Left, h = wr.Bottom - wr.Top;
            using (var full = new Bitmap(w, h, PixelFormat.Format24bppRgb)) {
                using (var g = Graphics.FromImage(full)) {
                    IntPtr hdc = g.GetHdc();
                    PrintWindow(hWnd, hdc, 2);   // PW_RENDERFULLCONTENT
                    g.ReleaseHdc(hdc);
                }
                var crop = new Rectangle(vb.Left - wr.Left, vb.Top - wr.Top, vb.Right - vb.Left, vb.Bottom - vb.Top);
                crop.Intersect(new Rectangle(0, 0, w, h));
                return full.Clone(crop, PixelFormat.Format24bppRgb);
            }
        }
    }
}
'@
}

[OM2Capture.Native]::MakeDpiAware()
$dpiScale = [OM2Capture.Native]::GetDpiForSystem() / 96.0
# In a DPI-aware process Screen.Bounds is physical; convert to logical.
$screenWidthLogical = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds.Width / $dpiScale
if ($FrameWidth -le 0) { $FrameWidth = $screenWidthLogical }
# factor converting frame coordinates to physical pixels
$toPhysical = ($screenWidthLogical / $FrameWidth) * $dpiScale

$windows = [OM2Capture.Native]::VisibleWindows()

if ($List) {
    $fg = [OM2Capture.Native]::GetForegroundWindow()
    foreach ($w in $windows) {
        $mark = if ($w.Handle -eq $fg) { '*' } else { ' ' }
        $p = Get-Process -Id $w.ProcessId -ErrorAction SilentlyContinue
        '{0} {1,-50} {2,-16} L={3} T={4} W={5} H={6}' -f $mark, $w.Title, $p.ProcessName,
            $w.Bounds.Left, $w.Bounds.Top, $w.Width, $w.Height
    }
    "dpiScale=$dpiScale frameWidth=$FrameWidth toPhysical=$toPhysical"
    return
}

if (-not $OutFile) { throw '-OutFile is required unless -List is given.' }

function ConvertTo-PhysicalRect([string]$spec) {
    $v = $spec -split ',' | ForEach-Object { [double]$_.Trim() }
    if ($v.Count -ne 4) { throw "Expected 'x1,y1,x2,y2' but got '$spec'." }
    $x1 = [Math]::Min($v[0], $v[2]); $x2 = [Math]::Max($v[0], $v[2])
    $y1 = [Math]::Min($v[1], $v[3]); $y2 = [Math]::Max($v[1], $v[3])
    New-Object System.Drawing.Rectangle ([int][Math]::Round($x1 * $toPhysical)),
        ([int][Math]::Round($y1 * $toPhysical)),
        ([int][Math]::Round(($x2 - $x1) * $toPhysical)),
        ([int][Math]::Round(($y2 - $y1) * $toPhysical))
}

function Get-Rect($info) {
    $b = $info.Bounds
    New-Object System.Drawing.Rectangle $b.Left, $b.Top, ($b.Right - $b.Left), ($b.Bottom - $b.Top)
}

# --- Render the main window and any overlay (dialog) windows ----------------
$main = $windows | Where-Object { $_.Title -match $WindowTitle } |
    Sort-Object { $_.Width * $_.Height } -Descending | Select-Object -First 1
if (-not $main) { throw "No visible window whose title matches '$WindowTitle'." }

$layers = New-Object System.Collections.Generic.List[object]
$layers.Add($main)
foreach ($pattern in $Overlay) {
    # $windows is in z-order (top first); paint bottom-most first.
    $matched = @($windows | Where-Object { $_.Title -match $pattern -and $_.Handle -ne $main.Handle })
    [array]::Reverse($matched)
    foreach ($m in $matched) { $layers.Add($m) }
}
if ($WithForeground) {
    $fgHandle = [OM2Capture.Native]::GetForegroundWindow()
    if ($fgHandle -ne $main.Handle) { $layers.Add([OM2Capture.Native]::Describe($fgHandle)) }
}

$canvasRect = Get-Rect $main
foreach ($l in $layers) { $canvasRect = [System.Drawing.Rectangle]::Union($canvasRect, (Get-Rect $l)) }

$bmp = New-Object System.Drawing.Bitmap $canvasRect.Width, $canvasRect.Height,
    ([System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.Clear([System.Drawing.Color]::White)
foreach ($l in $layers) {
    $img = [OM2Capture.Native]::Render($l.Handle)
    $g.DrawImage($img, ($l.Bounds.Left - $canvasRect.X), ($l.Bounds.Top - $canvasRect.Y), $img.Width, $img.Height)
    $img.Dispose()
}
$g.Dispose()

function Move-ToCanvas([System.Drawing.Rectangle]$r) {
    $r.Offset(-$canvasRect.X, -$canvasRect.Y)
    $r
}

# --- Pixelate private regions ---------------------------------------------
foreach ($spec in $Pixelate) {
    $r = Move-ToCanvas (ConvertTo-PhysicalRect $spec)
    $r = [System.Drawing.Rectangle]::Intersect($r, (New-Object System.Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height))
    if ($r.Width -le 0 -or $r.Height -le 0) { continue }
    $block = [Math]::Max(4, [int](10 * $dpiScale))
    $sw = [Math]::Max(1, [int]($r.Width / $block))
    $sh = [Math]::Max(1, [int]($r.Height / $block))
    $small = New-Object System.Drawing.Bitmap $sw, $sh
    $gs = [System.Drawing.Graphics]::FromImage($small)
    $gs.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBilinear
    $gs.DrawImage($bmp, (New-Object System.Drawing.Rectangle 0, 0, $sw, $sh), $r, [System.Drawing.GraphicsUnit]::Pixel)
    $gs.Dispose()
    $gb = [System.Drawing.Graphics]::FromImage($bmp)
    $gb.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $gb.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
    $gb.DrawImage($small, $r, (New-Object System.Drawing.Rectangle 0, 0, $sw, $sh), [System.Drawing.GraphicsUnit]::Pixel)
    $gb.Dispose()
    $small.Dispose()
}

# --- Highlight boxes (same style as the existing tutorial images) ---------
if ($Highlight.Count -gt 0) {
    $gh = [System.Drawing.Graphics]::FromImage($bmp)
    $gh.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $penWidth = [float](3 * $dpiScale)
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(255, 255, 69, 0)), $penWidth
    $pad = [int]($HighlightPadding * $dpiScale)
    $radius = [int](5 * $dpiScale)
    foreach ($spec in $Highlight) {
        $r = Move-ToCanvas (ConvertTo-PhysicalRect $spec)
        $r.Inflate($pad, $pad)
        $d = 2 * $radius
        $path = New-Object System.Drawing.Drawing2D.GraphicsPath
        $path.AddArc($r.X, $r.Y, $d, $d, 180, 90)
        $path.AddArc($r.Right - $d, $r.Y, $d, $d, 270, 90)
        $path.AddArc($r.Right - $d, $r.Bottom - $d, $d, $d, 0, 90)
        $path.AddArc($r.X, $r.Bottom - $d, $d, $d, 90, 90)
        $path.CloseFigure()
        $gh.DrawPath($pen, $path)
        $path.Dispose()
    }
    $pen.Dispose()
    $gh.Dispose()
}

# --- Crop -----------------------------------------------------------------
if ($Crop) {
    $c = Move-ToCanvas (ConvertTo-PhysicalRect $Crop)
    $c = [System.Drawing.Rectangle]::Intersect($c, (New-Object System.Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height))
    $cropped = $bmp.Clone($c, $bmp.PixelFormat)
    $bmp.Dispose()
    $bmp = $cropped
}

# --- Scale to the requested output size and save --------------------------
$outScale = $Scale / $dpiScale
$outW = [Math]::Max(1, [int][Math]::Round($bmp.Width * $outScale))
$outH = [Math]::Max(1, [int][Math]::Round($bmp.Height * $outScale))
$out = New-Object System.Drawing.Bitmap $outW, $outH, ([System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
$go = [System.Drawing.Graphics]::FromImage($out)
$go.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$go.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$go.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
$go.DrawImage($bmp, 0, 0, $outW, $outH)
$go.Dispose()
$bmp.Dispose()

$fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
$dir = Split-Path -Parent $fullPath
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
$out.Save($fullPath, [System.Drawing.Imaging.ImageFormat]::Png)
$out.Dispose()
'Saved {0} ({1}x{2})' -f $OutFile, $outW, $outH
