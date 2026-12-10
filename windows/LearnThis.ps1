# Learn this for Windows: two tray icons and a global hotkey. No install needed (Windows PowerShell 5.1).
#   book icon   left-click: open the panel          right-click: menu
#   plus icon   left-click: add the selected text   right-click: menu
#   Ctrl+Alt+L  add the text selected in the app in front
# Start it with "Learn this.cmd". Settings live in %APPDATA%\LearnThis\config.json.
param([switch]$Setup)

Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Microsoft.VisualBasic
Add-Type -ReferencedAssemblies System.Windows.Forms -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public class LearnThisNative : NativeWindow {
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint vk);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h, int id);
    [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vk);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int max);
    public event EventHandler Pressed;
    public bool Registered;
    public LearnThisNative(uint mods, uint vk) {
        CreateHandle(new CreateParams());
        Registered = RegisterHotKey(Handle, 1, mods, vk);
    }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x0312 && Pressed != null) Pressed(this, EventArgs.Empty);
        base.WndProc(ref m);
    }
    public void Release() { UnregisterHotKey(Handle, 1); DestroyHandle(); }
    public static string ClassOf(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); }
    public static uint PidOf(IntPtr h) { uint pid; GetWindowThreadProcessId(h, out pid); return pid; }
}
"@

$created = $false
$mutex = New-Object System.Threading.Mutex($true, "LearnThisTray", [ref]$created)
if (-not $created) { exit }                                  # already running

# ---------------------------------------------------------------- settings
$configDir = Join-Path $env:APPDATA "LearnThis"
$configFile = Join-Path $configDir "config.json"
$script:cfg = $null

function Read-Config {
    if (Test-Path $configFile) { $script:cfg = Get-Content $configFile -Raw | ConvertFrom-Json }
    return ($script:cfg -and $script:cfg.server -and $script:cfg.token)
}
function Ask-Config {
    $server = if ($script:cfg) { $script:cfg.server } else { "https://PROJECT.web.app" }
    $server = [Microsoft.VisualBasic.Interaction]::InputBox("Server address (the same one your other devices use)", "Learn this", $server)
    if (-not $server) { return $false }
    $token = [Microsoft.VisualBasic.Interaction]::InputBox("Token", "Learn this", $(if ($script:cfg) { $script:cfg.token } else { "" }))
    if (-not $token) { return $false }
    $hotkey = if ($script:cfg -and $script:cfg.hotkey) { $script:cfg.hotkey } else { "Ctrl+Alt+L" }
    New-Item -ItemType Directory -Force $configDir | Out-Null
    @{ server = $server.Trim().TrimEnd("/"); token = $token.Trim(); hotkey = $hotkey } | ConvertTo-Json | Set-Content $configFile -Encoding UTF8
    return (Read-Config)
}
if ($Setup -or -not (Read-Config)) { if (-not (Ask-Config)) { exit } }

# ---------------------------------------------------------------- icons
function New-TrayIcon([string]$glyph) {
    $bmp = New-Object System.Drawing.Bitmap 32, 32
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = "AntiAlias"
    $g.TextRenderingHint = "AntiAliasGridFit"
    $g.FillEllipse((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(43, 108, 224))), 1, 1, 30, 30)
    $font = New-Object System.Drawing.Font "Segoe UI", 17, ([System.Drawing.FontStyle]::Bold), ([System.Drawing.GraphicsUnit]::Pixel)
    $fmt = New-Object System.Drawing.StringFormat
    $fmt.Alignment = "Center"; $fmt.LineAlignment = "Center"
    $g.DrawString($glyph, $font, [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF 0, 0, 32, 32), $fmt)
    $g.Dispose()
    return [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
}

# ---------------------------------------------------------------- actions
function Show-Note([string]$title, [string]$text) {
    if ($text.Length -gt 120) { $text = $text.Substring(0, 119) + [char]0x2026 }
    $script:addIcon.ShowBalloonTip(2500, $title, $text, [System.Windows.Forms.ToolTipIcon]::None)
}

function Send-Word([string]$text, [string]$source) {
    $text = ($text -replace "\s+", " ").Trim()
    if (-not $text) { return }
    $body = @{ text = $text; source_app = $source; device = "windows"; lang = "en"
               captured_at = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ") } | ConvertTo-Json -Compress
    try {
        Invoke-RestMethod -Method Post -Uri "$($script:cfg.server)/ingest" -TimeoutSec 10 `
            -Headers @{ Authorization = "Bearer $($script:cfg.token)" } `
            -ContentType "application/json; charset=utf-8" -Body ([System.Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
        Show-Note "Saved" $text
    } catch {
        Show-Note "Not saved" $_.Exception.Message
    }
}

# Presses Ctrl+C in the app in front and reads what it copied. Your earlier clipboard text is put back.
function Get-SelectedText {
    $until = (Get-Date).AddSeconds(1.5)                       # the hotkey's own keys must be up first
    while ((Get-Date) -lt $until -and (@(0x10, 0x11, 0x12, 0x5B, 0x5C) | Where-Object { [LearnThisNative]::GetAsyncKeyState($_) -band 0x8000 })) {
        Start-Sleep -Milliseconds 30
    }
    $hadText = [System.Windows.Forms.Clipboard]::ContainsText()
    $before = if ($hadText) { [System.Windows.Forms.Clipboard]::GetText() } else { "" }
    $seq = [LearnThisNative]::GetClipboardSequenceNumber()
    [System.Windows.Forms.SendKeys]::SendWait("^c")
    $copied = $false
    foreach ($i in 1..15) {
        Start-Sleep -Milliseconds 40
        if ([LearnThisNative]::GetClipboardSequenceNumber() -ne $seq) { $copied = $true; break }
    }
    if (-not $copied) { return "" }
    Start-Sleep -Milliseconds 60
    $text = ""
    try { $text = [System.Windows.Forms.Clipboard]::GetText() } catch { }
    if ($hadText) { try { [System.Windows.Forms.Clipboard]::SetText($before) } catch { } }
    return ($text -replace "\s+", " ").Trim()
}

function Get-SourceName([IntPtr]$window) {
    try { return "Windows:" + (Get-Process -Id ([LearnThisNative]::PidOf($window))).ProcessName } catch { return "Windows" }
}

function Add-Typed([string]$note) {
    $start = ""
    if ([System.Windows.Forms.Clipboard]::ContainsText()) {
        $clip = ([System.Windows.Forms.Clipboard]::GetText() -replace "\s+", " ").Trim()
        if ($clip.Length -le 80 -and ($clip -split " ").Count -le 8) { $start = $clip }
    }
    $text = [Microsoft.VisualBasic.Interaction]::InputBox($note, "Learn this", $start)
    if ($text) { Send-Word $text "Windows:typed" }
}

# $window: the app to read the selection from (the one in front for the hotkey; the last one used for a tray click).
function Add-Selection([IntPtr]$window, [bool]$refocus) {
    if ($window -eq [IntPtr]::Zero) { Add-Typed "Word or phrase"; return }
    if ($refocus) { [LearnThisNative]::SetForegroundWindow($window) | Out-Null; Start-Sleep -Milliseconds 200 }
    $text = Get-SelectedText
    if ($text) { Send-Word $text (Get-SourceName $window) } else { Add-Typed "Nothing is selected. Type or paste a word." }
}

function Open-Panel {
    $url = "$($script:cfg.server)/panel"
    $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") |
        Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($edge) {                                              # a narrow window on the right edge, like the Mac side panel
        $area = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        Start-Process $edge "--app=$url --window-size=420,$($area.Height) --window-position=$($area.Right - 420),$($area.Top)"
    } else {
        Start-Process $url
    }
}

$startupLink = Join-Path ([Environment]::GetFolderPath("Startup")) "Learn this.lnk"
function Set-Startup([bool]$on) {
    if (-not $on) { Remove-Item $startupLink -ErrorAction SilentlyContinue; return }
    $link = (New-Object -ComObject WScript.Shell).CreateShortcut($startupLink)
    $link.TargetPath = "powershell.exe"
    $link.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File `"$PSCommandPath`""
    $link.WindowStyle = 7
    $link.Save()
}

# ---------------------------------------------------------------- hotkey
function Convert-Hotkey([string]$spec) {
    $mods = 0; $key = 0
    foreach ($part in ($spec -split "\+")) {
        switch ($part.Trim().ToLower()) {
            "alt" { $mods = $mods -bor 1 } "ctrl" { $mods = $mods -bor 2 } "shift" { $mods = $mods -bor 4 } "win" { $mods = $mods -bor 8 }
            default { $key = [int][System.Windows.Forms.Keys]$part.Trim().ToUpper() }
        }
    }
    return @($mods, $key)
}
$hotkeyText = if ($script:cfg.hotkey) { $script:cfg.hotkey } else { "Ctrl+Alt+L" }
$hk = Convert-Hotkey $hotkeyText
$native = New-Object LearnThisNative ([uint32]$hk[0]), ([uint32]$hk[1])
$native.add_Pressed({ Add-Selection ([LearnThisNative]::GetForegroundWindow()) $false })

# Remember the last real app window, so a click on the tray icon can still read its selection.
$script:lastWindow = [IntPtr]::Zero
$shellClasses = @("Shell_TrayWnd", "Shell_SecondaryTrayWnd", "NotifyIconOverflowWindow", "TopLevelWindowForOverflowXamlIsland", "XamlExplorerHostIslandWindow", "#32768")
$watch = New-Object System.Windows.Forms.Timer
$watch.Interval = 300
$watch.add_Tick({
    $w = [LearnThisNative]::GetForegroundWindow()
    if ($w -ne [IntPtr]::Zero -and [LearnThisNative]::PidOf($w) -ne $PID -and $shellClasses -notcontains [LearnThisNative]::ClassOf($w)) { $script:lastWindow = $w }
})
$watch.Start()

# ---------------------------------------------------------------- tray
$menu = New-Object System.Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add("Add selected text  ($hotkeyText)", $null, { Add-Selection $script:lastWindow $true })
[void]$menu.Items.Add("Type a word", $null, { Add-Typed "Word or phrase" })
[void]$menu.Items.Add("Open panel", $null, { Open-Panel })
[void]$menu.Items.Add("-")
$startItem = New-Object System.Windows.Forms.ToolStripMenuItem "Start with Windows"
$startItem.Checked = Test-Path $startupLink
$startItem.add_Click({ Set-Startup (-not $startItem.Checked); $startItem.Checked = Test-Path $startupLink })
[void]$menu.Items.Add($startItem)
[void]$menu.Items.Add("Settings", $null, { [void](Ask-Config) })
[void]$menu.Items.Add("Quit", $null, { [System.Windows.Forms.Application]::Exit() })

$panelIcon = New-Object System.Windows.Forms.NotifyIcon
$panelIcon.Icon = New-TrayIcon "L"
$panelIcon.Text = "Learn this: open the panel"
$panelIcon.ContextMenuStrip = $menu
$panelIcon.add_MouseClick({ if ($_.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Open-Panel } })
$panelIcon.Visible = $true

$script:addIcon = New-Object System.Windows.Forms.NotifyIcon
$script:addIcon.Icon = New-TrayIcon "+"
$script:addIcon.Text = "Learn this: add the selected text ($hotkeyText)"
$script:addIcon.ContextMenuStrip = $menu
$script:addIcon.add_MouseClick({ if ($_.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Add-Selection $script:lastWindow $true } })
$script:addIcon.Visible = $true

if (-not $native.Registered) { Show-Note "Learn this" "$hotkeyText is used by another program. Change ""hotkey"" in $configFile." }

[System.Windows.Forms.Application]::Run()

$native.Release()
$panelIcon.Visible = $false
$script:addIcon.Visible = $false
$mutex.ReleaseMutex()
