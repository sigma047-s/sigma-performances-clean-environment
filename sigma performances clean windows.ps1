#Requires -RunAsAdministrator

# =============================================================================
# SIGMA PERFORMANCES — DEBLOAT & AI REMOVAL SUITE (v8.9)
# -----------------------------------------------------------------------------
# Global mode: APPLY or RESTORE (Steps 1-5)
# AI Removal (Step 6) ALWAYS applies regardless of global mode.
#
# Order:
#   1. Desktop & Pin Lock       (Recycle Bin kept on taskbar)
#   2. Taskbar Cleanup          (CENTERED LOGO ONLY — no tray/volume/network/clock)
#   3. Start Menu Cleanup       (pins, recommendations, layout)
#   4. File Explorer Cleanup    (Home clutter, Quick Access, panes)
#   5. Notification & Suggest.  (banners, lock screen, tips, Settings ads)
#   6. AI Removal               (ALWAYS APPLIED — Copilot, Recall, Browsers)
#
# Single 'Y' confirmation + APPLY/RESTORE choice at start. Reboot prompt at end.
# =============================================================================

$script:TotalSteps  = 6
$script:CurrentStep = 0
$script:ScriptStart = Get-Date

# =============================================================================
# VISUAL ENGINE — presentation only, zero logic impact
# =============================================================================

$script:ActualTermWidth = 100
try {
    $w = [Console]::WindowWidth
    if ($w -lt 20) { $w = $Host.UI.RawUI.WindowSize.Width }
    if ($w -ge 20) { $script:ActualTermWidth = [int]$w }
} catch {
    try {
        $w = $Host.UI.RawUI.WindowSize.Width
        if ($w -ge 20) { $script:ActualTermWidth = [int]$w }
    } catch { }
}
$script:ContentWidth = [Math]::Min($script:ActualTermWidth - 4, 110)
if ($script:ContentWidth -lt 30) {
    $script:ContentWidth = [Math]::Max(20, $script:ActualTermWidth - 2)
}
$script:TermWidth = $script:ContentWidth

$script:UseAnsi = (-not $env:NO_COLOR) -and (-not [Console]::IsOutputRedirected)
$script:TrueColor = $script:UseAnsi -and (
    [bool]$env:WT_SESSION -or
    ($env:COLORTERM -match 'truecolor|24bit') -or
    ($env:TERM_PROGRAM -in @('vscode','iTerm.app','WezTerm','kitty','ghostty'))
)

$script:Color = @{
    OK     = [System.ConsoleColor]::Green
    INFO   = [System.ConsoleColor]::Cyan
    WARN   = [System.ConsoleColor]::Yellow
    FAIL   = [System.ConsoleColor]::Red
    MUTED  = [System.ConsoleColor]::DarkGray
    ACCENT = [System.ConsoleColor]::Magenta
    BORDER = [System.ConsoleColor]::DarkCyan
    TITLE  = [System.ConsoleColor]::White
    GRAY   = [System.ConsoleColor]::Gray
    DIM    = [System.ConsoleColor]::DarkGray
}

$script:RGB = @{
    Black       = @(0, 0, 0)
    DarkBlue    = @(0, 80, 180)
    DarkGreen   = @(0, 130, 60)
    DarkCyan    = @(0, 130, 130)
    DarkRed     = @(160, 40, 40)
    DarkMagenta = @(130, 40, 130)
    DarkYellow  = @(180, 160, 40)
    Gray        = @(160, 160, 170)
    DarkGray    = @(90, 90, 105)
    Blue        = @(80, 140, 255)
    Green       = @(80, 220, 130)
    Cyan        = @(0, 220, 255)
    Red         = @(255, 90, 90)
    Magenta     = @(200, 100, 255)
    Yellow      = @(255, 205, 80)
    White       = @(240, 240, 245)
}

function Get-RGBFromColor {
    param([System.ConsoleColor]$Color)
    $key = $Color.ToString()
    if ($script:RGB.ContainsKey($key)) { return $script:RGB[$key] }
    return @(200, 200, 200)
}

function Get-GradientString {
    param([string]$Text, [System.ConsoleColor]$StartColor, [System.ConsoleColor]$EndColor)
    if (-not $script:TrueColor) { return $Text }
    if ($Text.Length -eq 0) { return "" }
    $srgb = Get-RGBFromColor $StartColor
    $ergb = Get-RGBFromColor $EndColor
    $sb = [System.Text.StringBuilder]::new()
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $t = if ($Text.Length -le 1) { 0 } else { $i / ($Text.Length - 1) }
        $r = [int]($srgb[0] + ($ergb[0] - $srgb[0]) * $t)
        $g = [int]($srgb[1] + ($ergb[1] - $srgb[1]) * $t)
        $b = [int]($srgb[2] + ($ergb[2] - $srgb[2]) * $t)
        [void]$sb.Append("`e[38;2;${r};${g};${b}m$($Text[$i])")
    }
    [void]$sb.Append("`e[0m")
    return $sb.ToString()
}

function Write-RGB {
    param([string]$Text = "", [System.ConsoleColor]$Color = [System.ConsoleColor]::Cyan, [switch]$NoNewline)
    if ($script:TrueColor) {
        $rgb = Get-RGBFromColor $Color
        $esc = "`e[38;2;$($rgb[0]);$($rgb[1]);$($rgb[2])m$Text`e[0m"
        Write-Host $esc -NoNewline:$NoNewline
    } else {
        Write-Host $Text -ForegroundColor $Color -NoNewline:$NoNewline
    }
}

function Write-GradientLine {
    param([string]$Text, [System.ConsoleColor]$StartColor, [System.ConsoleColor]$EndColor, [string]$Indent = "  ")
    if ($script:TrueColor) {
        Write-Host ($Indent + (Get-GradientString -Text $Text -StartColor $StartColor -EndColor $EndColor))
    } else {
        Write-Host ($Indent + $Text) -ForegroundColor $StartColor
    }
}

function Write-Rule {
    param([string]$Label = "", [System.ConsoleColor]$Color = [System.ConsoleColor]::Cyan)
    $w = $script:ContentWidth
    if ($Label) {
        $labelPart = "  $Label  "
        $rem = $w - $labelPart.Length
        if ($rem -lt 4) { $rem = 4 }
        $l = [Math]::Floor($rem / 2)
        $r = $rem - $l
        $line = ("─" * $l) + $labelPart + ("─" * $r)
    } else {
        $line = "─" * $w
    }
    $leftMargin = [Math]::Max(2, [Math]::Floor(($script:ActualTermWidth - $w) / 2))
    Write-GradientLine -Text $line -StartColor $Color -EndColor $script:Color.ACCENT -Indent (" " * $leftMargin)
}

function Write-Panel {
    param([string]$Title, [string[]]$Body, [System.ConsoleColor]$AccentColor = [System.ConsoleColor]::Cyan)
    $outerW = $script:ContentWidth
    $innerW = $outerW - 2
    $leftMargin = [Math]::Max(2, [Math]::Floor(($script:ActualTermWidth - $outerW) / 2))
    $indent = " " * $leftMargin
    $top = "┌" + ("─" * $innerW) + "┐"
    $div = "├" + ("─" * $innerW) + "┤"
    $bot = "└" + ("─" * $innerW) + "┘"
    Write-Host ""
    Write-GradientLine -Text $top -StartColor $AccentColor -EndColor $script:Color.ACCENT -Indent $indent
    if ($Title) {
        $titleSpace = $innerW - 2
        $pad      = [Math]::Max(0, [Math]::Floor(($titleSpace - $Title.Length) / 2))
        $rightPad = [Math]::Max(0, $titleSpace - $pad - $Title.Length)
        $titleLine = "│ " + (" " * $pad) + $Title + (" " * $rightPad) + " │"
        Write-RGB -Text ($indent + $titleLine) -Color $script:Color.TITLE
        Write-GradientLine -Text $div -StartColor $AccentColor -EndColor $script:Color.ACCENT -Indent $indent
    }
    foreach ($line in $Body) {
        $contentW = $innerW - 3
        $safe = if ($line.Length -gt $contentW) { $line.Substring(0, $contentW) } else { $line }
        $padded = "│  " + $safe.PadRight($contentW) + " │"
        Write-Host ($indent + $padded) -ForegroundColor Gray
    }
    Write-GradientLine -Text $bot -StartColor $AccentColor -EndColor $script:Color.ACCENT -Indent $indent
    Write-Host ""
}

function Write-StepBanner {
    param([int]$Step, [int]$Total, [string]$Title)
    Reset-AllProgress
    if ($env:WT_SESSION -or $Host.Name -eq "ConsoleHost") {
        try { $Host.UI.RawUI.WindowTitle = "SIGMA PERFORMANCES  ·  Step $Step/$Total  ·  $Title" } catch { }
    }
    Write-Host ""
    $label = "STEP $('{0:D2}' -f $Step) / $('{0:D2}' -f $Total)  ·  $($Title.ToUpper())"
    Write-Rule -Label $label -Color $script:Color.ACCENT
    Write-Host ""
}

function Write-ResultOK   { param([string]$Msg) Write-RGB "    ✓  " $script:Color.OK   -NoNewline; Write-RGB $Msg $script:Color.TITLE }
function Write-ResultInfo { param([string]$Msg) Write-RGB "    ╡  " $script:Color.INFO -NoNewline; Write-RGB $Msg $script:Color.GRAY }
function Write-ResultWarn { param([string]$Msg) Write-RGB "    ⚠  " $script:Color.WARN -NoNewline; Write-RGB $Msg $script:Color.WARN }
function Write-ResultSkip { param([string]$Msg) Write-RGB "    »  " $script:Color.WARN -NoNewline; Write-RGB $Msg $script:Color.WARN }
function Write-ResultFail { param([string]$Msg) Write-RGB "    ✗  " $script:Color.FAIL -NoNewline; Write-RGB $Msg $script:Color.FAIL }

function Show-Splash {
    $logo = @(
        '██████╗██╗ ██████╗ ███╗   ███╗ █████╗ ',
        '██╔════╝██║██╔════╝ ████╗ ████║██╔══██╗',
        '██████╗ ██║██║  ███╗██╔████╔██║███████║',
        '╚════██╗██║██║   ██║██║╚██╔╝██║██╔══██║',
        '██████╔╝██║╚██████╔╝██║ ╚═╝ ██║██║  ██║',
        '╚═════╝ ╚═╝ ╚═════╝ ╚═╝     ╚═╝╚═╝  ╚═╝'
    )
    $lineCount = $logo.Count
    Write-Host ""
    for ($i = 0; $i -lt $lineCount; $i++) {
        $t = $i / ($lineCount - 1)
        $srgb = @(0, 220, 255); $ergb = @(200, 100, 255)
        $r = [int]($srgb[0] + ($ergb[0] - $srgb[0]) * $t)
        $g = [int]($srgb[1] + ($ergb[1] - $srgb[1]) * $t)
        $b = [int]($srgb[2] + ($ergb[2] - $srgb[2]) * $t)
        $pad = [Math]::Max(0, [int](($script:ActualTermWidth - $logo[$i].Length) / 2))
        $lineText = (" " * $pad) + $logo[$i]
        if ($script:TrueColor) { Write-Host "`e[38;2;${r};${g};${b}m$lineText`e[0m" }
        else {
            $cc = if ($i -lt 3) { [System.ConsoleColor]::Cyan } else { [System.ConsoleColor]::Magenta }
            Write-Host $lineText -ForegroundColor $cc
        }
        Start-Sleep -Milliseconds 35
    }
    Write-Host ""
    $sub = "P E R F O R M A N C E S"
    $pad = [Math]::Max(0, [int](($script:ActualTermWidth - $sub.Length) / 2))
    Write-Host (" " * $pad) -NoNewline
    foreach ($c in $sub.ToCharArray()) { Write-Host $c -ForegroundColor White -NoNewline; Start-Sleep -Milliseconds 30 }
    Write-Host ""
    Write-Host ""
    $tag = "Debloat + AI Removal Suite"
    $pad = [Math]::Max(0, [int](($script:ActualTermWidth - $tag.Length) / 2))
    Write-Host ((" " * $pad) + $tag) -ForegroundColor DarkGray
    Write-Host ""
    Start-Sleep -Milliseconds 200
}

function Show-Environment {
    $host_ = $env:COMPUTERNAME; if (-not $host_) { $host_ = $env:USERDOMAIN }
    $user = $env:USERNAME
    $psv  = $PSVersionTable.PSVersion.ToString()
    $term = if ($env:WT_SESSION) { 'Windows Terminal' } elseif ($env:TERM_PROGRAM) { $env:TERM_PROGRAM } else { 'Console Host' }
    $colorLabel = if ($script:TrueColor) { '24-bit RGB' } elseif ($script:UseAnsi) { '16-color ANSI' } else { 'no color' }
    Write-Host "    ─" -ForegroundColor DarkCyan -NoNewline
    Write-Host "  $host_ " -ForegroundColor White -NoNewline
    Write-Host "·" -ForegroundColor DarkGray -NoNewline
    Write-Host " $user " -ForegroundColor Gray -NoNewline
    Write-Host "·" -ForegroundColor DarkGray -NoNewline
    Write-Host " $term " -ForegroundColor Gray -NoNewline
    Write-Host "·" -ForegroundColor DarkGray -NoNewline
    Write-Host " PowerShell $psv " -ForegroundColor Gray -NoNewline
    Write-Host "·" -ForegroundColor DarkGray -NoNewline
    Write-Host " $colorLabel " -ForegroundColor Gray -NoNewline
    Write-Host "─" -ForegroundColor DarkCyan
    Write-Host ""
}

function Show-BootSequence {
    $items = @(
        @("Initializing visual engine",     "OK"),
        @("Loading debloat modules",       "OK"),
        @("Verifying administrator rights", "OK"),
        @("Ready",                          "OK")
    )
    foreach ($item in $items) {
        Write-Host "    " -NoNewline
        Write-Host "▸" -ForegroundColor Cyan -NoNewline
        Write-Host " $($item[0])" -NoNewline -ForegroundColor DarkGray
        Start-Sleep -Milliseconds 160
        Write-Host "   " -NoNewline
        Write-RGB "✓" $script:Color.OK -NoNewline
        Write-Host " $($item[1])" -ForegroundColor DarkGray
    }
    Write-Host ""
}

function Write-OverallProgress {
    param([string]$Status, [int]$SubPercent = 0)
    $overall = [math]::Round((($script:CurrentStep - 1) + ($SubPercent / 100)) / $script:TotalSteps * 100)
    if ($overall -gt 100) { $overall = 100 }
    if ($overall -lt 0)   { $overall = 0 }
    Write-Progress -Id 0 -Activity "SIGMA PERFORMANCES — Debloat Suite" `
        -Status "Step $($script:CurrentStep)/$($script:TotalSteps): $Status" -PercentComplete $overall
}

function Write-SubProgress {
    param([string]$Activity, [string]$Status, [int]$PercentComplete)
    if ($PercentComplete -gt 100) { $PercentComplete = 100 }
    if ($PercentComplete -lt 0)   { $PercentComplete = 0 }
    Write-Progress -Id 1 -ParentId 0 -Activity $Activity -Status $Status -PercentComplete $PercentComplete
}

function Complete-SubProgress { param([string]$Activity) Write-Progress -Id 1 -ParentId 0 -Activity $Activity -Completed }
function Reset-AllProgress {
    Write-Progress -Id 1 -ParentId 0 -Activity " " -Completed
    Write-Progress -Id 0 -Activity " " -Completed
}

# =============================================================================
# SHARED HELPERS
# =============================================================================
$script:ErrorLog = "$env:TEMP\sigma_debloat_errors.log"

function Initialize-ErrorLog {
    $script:ErrorLog = "$env:TEMP\sigma_debloat_errors.log"
    if (Test-Path $script:ErrorLog) { Remove-Item $script:ErrorLog -Force -ErrorAction SilentlyContinue }
}

function Add-ErrLog { param([string]$Msg) Add-Content -Path $script:ErrorLog -Value $Msg -ErrorAction SilentlyContinue }

function Set-RegDword {
    param([string]$Path, [string]$Name, [int]$Value)
    try {
        if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType DWord -Force -ErrorAction Stop | Out-Null
    } catch { Add-ErrLog "$Path\$Name : $($_.Exception.Message)" }
}

function Remove-RegValue {
    param([string]$Path, [string]$Name)
    try {
        if (Test-Path $Path) {
            $prop = Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
            if ($null -ne $prop) { Remove-ItemProperty -Path $Path -Name $Name -Force -ErrorAction Stop }
        }
    } catch { Add-ErrLog "$Path\$Name : $($_.Exception.Message)" }
}

function Remove-RegKey {
    param([string]$Path)
    try {
        if (Test-Path $Path) { Remove-Item -Path $Path -Recurse -Force -ErrorAction Stop }
    } catch { Add-ErrLog "RemoveKey($Path) : $($_.Exception.Message)" }
}

function Stop-AndDisableService {
    param([string]$Name)
    try {
        $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if (-not $svc) { return $false }
        & sc.exe stop $Name 2>$null | Out-Null
        & sc.exe config $Name start= disabled 2>$null | Out-Null
        return $true
    } catch {
        Add-ErrLog "Service($Name) : $($_.Exception.Message)"
        return $false
    }
}

function Start-AndEnableService {
    param([string]$Name)
    try {
        $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if (-not $svc) { return $false }
        & sc.exe config $Name start= auto 2>$null | Out-Null
        & sc.exe start $Name 2>$null | Out-Null
        return $true
    } catch {
        Add-ErrLog "ServiceStart($Name) : $($_.Exception.Message)"
        return $false
    }
}

function Stop-ProcessByName {
    param([string[]]$Names)
    foreach ($n in $Names) {
        try {
            Get-Process -Name $n -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        } catch { Add-ErrLog "Process($n) : $($_.Exception.Message)" }
    }
}

function Write-ErrorSummary {
    if (Test-Path $script:ErrorLog) {
        $errorCount = (Get-Content $script:ErrorLog | Measure-Object -Line).Lines
        if ($errorCount -gt 0) { Write-ResultWarn "$errorCount error(s) logged — see $script:ErrorLog" }
        else { Remove-Item $script:ErrorLog -Force -ErrorAction SilentlyContinue }
    }
}

# =============================================================================
# INTRO
# =============================================================================
Reset-AllProgress
Clear-Host
Show-Splash
Show-Environment
Show-BootSequence

Write-Panel -Title "THIS SCRIPT APPLIES" -Body @(
    "  01   Desktop & Pin Lock      →  hide desktop icons + Recycle Bin on taskbar"
    "  02   Taskbar Cleanup         →  CENTERED LOGO ONLY — no tray/volume/network/clock"
    "  03   Start Menu Cleanup      →  pins, recommendations, layout"
    "  04   File Explorer Cleanup   →  Home clutter, Quick Access, panes"
    "  05   Notification & Suggest. →  banners, lock screen, tips, Settings ads"
    "  06   AI Removal              →  Copilot, Recall, Edge/Chrome/Brave/Firefox AI"
    ""
    "  Steps 1-5 follow APPLY / RESTORE. Step 6 (AI) ALWAYS applies."
) -AccentColor $script:Color.WARN

Write-RGB "    ⚠  Make sure you have a System Restore point." $script:Color.FAIL
Write-Host ""

$confirm = Read-Host "    » Proceed? (Y/N)"
if ($confirm -ne "Y" -and $confirm -ne "y") {
    Write-Host ""
    Write-ResultInfo "Exiting. No changes made."
    exit 0
}

Write-Host ""
Write-Panel -Title "CHOOSE GLOBAL MODE" -Body @(
    "  [1]  APPLY    →  apply debloat (Steps 1-5) + AI removal (Step 6)"
    "  [2]  RESTORE  →  undo debloat (Steps 1-5); AI removal STILL APPLIES (Step 6)"
) -AccentColor $script:Color.INFO

$modeChoice = Read-Host "    » Enter 1 or 2"
$script:GlobalMode = ""
if ($modeChoice -eq "1") { $script:GlobalMode = "APPLY" }
elseif ($modeChoice -eq "2") { $script:GlobalMode = "RESTORE" }
else {
    Write-ResultInfo "Invalid choice. Exiting."
    exit 0
}

Write-Host ""
Write-RGB "    ▶  Running in $($script:GlobalMode) mode. AI always applies." $script:Color.INFO
Write-Host ""

# =============================================================================
# STEP 1 — DESKTOP & PIN LOCK
# =============================================================================
$script:CurrentStep = 1
Initialize-ErrorLog
Write-OverallProgress -Status "Desktop & Pin Lock" -SubPercent 0
Write-StepBanner -Step 1 -Total 6 -Title "Desktop & Pin Lock"

function Disable-DesktopAndPins {
    Write-SubProgress -Activity "Desktop & Pin Lock" -Status "Hiding desktop icons..." -PercentComplete 8
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'HideIcons' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'NoDesktop' -Value 1
    $hideAll = '{00000000-0000-0000-0000-000000000000}'
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel'  -Name $hideAll -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\ClassicStartMenu' -Name $hideAll -Value 1

    Write-SubProgress -Activity "Desktop & Pin Lock" -Status "Removing pin-blocking policies..." -PercentComplete 16
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'TaskbarNoPinnedList'
    Remove-RegValue -Path 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' -Name 'TaskbarNoPinnedList'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'NoPinningToTaskbar'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'NoPinningToTaskbar'

    Write-SubProgress -Activity "Desktop & Pin Lock" -Status "Deleting desktop shortcuts..." -PercentComplete 24
    $desktopPaths = @("$env:USERPROFILE\Desktop", "C:\Users\Public\Desktop")
    foreach ($dp in $desktopPaths) {
        if (Test-Path $dp) {
            $lnks = @(Get-ChildItem -Path $dp -Filter *.lnk -ErrorAction SilentlyContinue)
            foreach ($lnk in $lnks) {
                try { Remove-Item -Path $lnk.FullName -Force -ErrorAction Stop }
                catch { Add-ErrLog "Desktop lnk ($($lnk.FullName)) : $($_.Exception.Message)" }
            }
            Write-ResultInfo "Removed $($lnks.Count) shortcut(s) from $dp."
        }
    }

    Write-SubProgress -Activity "Desktop & Pin Lock" -Status "Deleting existing taskbar pins..." -PercentComplete 34
    $taskbarPins = "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar"
    if (Test-Path $taskbarPins) {
        $pinFiles = @(Get-ChildItem -Path $taskbarPins -Filter *.lnk -ErrorAction SilentlyContinue)
        foreach ($pf in $pinFiles) {
            try { Remove-Item -Path $pf.FullName -Force -ErrorAction Stop }
            catch { Add-ErrLog "Taskbar pin ($($pf.FullName)) : $($_.Exception.Message)" }
        }
        Write-ResultInfo "Removed $($pinFiles.Count) taskbar shortcut(s)."
    }

    Write-SubProgress -Activity "Desktop & Pin Lock" -Status "Wiping Taskband registry key..." -PercentComplete 44
    Remove-RegKey -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband'

    Write-SubProgress -Activity "Desktop & Pin Lock" -Status "Pinning Recycle Bin (Shell verb)..." -PercentComplete 56
    $pinnedOk = $false
    try {
        $shell = New-Object -ComObject Shell.Application
        $recycleBin = $shell.Namespace(0xA)
        if ($recycleBin -and $recycleBin.Self) {
            $pinVerb = $recycleBin.Self.Verbs() | Where-Object { $_.Name.Replace('&','') -match 'Pin to taskbar' } | Select-Object -First 1
            if ($pinVerb) {
                $pinVerb.DoIt()
                Start-Sleep -Milliseconds 500
                $pinnedOk = $true
                Write-ResultOK "Recycle Bin pinned via Shell verb."
            } else {
                Write-ResultInfo "Shell 'Pin to taskbar' verb not available — using shortcut method."
            }
        }
        if ($shell) { [System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell) | Out-Null }
    } catch { Add-ErrLog "Recycle Bin Shell pin : $($_.Exception.Message)" }

    if (-not $pinnedOk) {
        Write-SubProgress -Activity "Desktop & Pin Lock" -Status "Pinning Recycle Bin (.lnk fallback)..." -PercentComplete 66
        $rbLnk = Join-Path $taskbarPins "Recycle Bin.lnk"
        try {
            if (-not (Test-Path $taskbarPins)) { New-Item -Path $taskbarPins -Force | Out-Null }
            $wsh = New-Object -ComObject WScript.Shell
            $sc = $wsh.CreateShortcut($rbLnk)
            $sc.TargetPath   = "explorer.exe"
            $sc.Arguments    = "shell:RecycleBinFolder"
            $sc.IconLocation = "%SystemRoot%\System32\imageres.dll,54"
            $sc.Description  = "Recycle Bin"
            $sc.Save()
            [System.Runtime.InteropServices.Marshal]::ReleaseComObject($wsh) | Out-Null
            Write-ResultInfo "Recycle Bin .lnk shortcut created."
        } catch { Add-ErrLog "Recycle Bin shortcut : $($_.Exception.Message)" }
    }

    Write-SubProgress -Activity "Desktop & Pin Lock" -Status "Restarting Explorer..." -PercentComplete 78
    try { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue } catch { Add-ErrLog "Explorer restart : $($_.Exception.Message)" }
    Start-Sleep -Milliseconds 2000

    Write-SubProgress -Activity "Desktop & Pin Lock" -Status "Locking future pinning..." -PercentComplete 92
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'NoPinningToTaskbar' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'NoPinningToTaskbar' -Value 1
}

function Restore-DesktopAndPins {
    Write-SubProgress -Activity "Desktop & Pin Lock" -Status "Restoring desktop icon visibility..." -PercentComplete 20
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'HideIcons'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'NoDesktop'
    $hideAll = '{00000000-0000-0000-0000-000000000000}'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel'  -Name $hideAll
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\ClassicStartMenu' -Name $hideAll

    Write-SubProgress -Activity "Desktop & Pin Lock" -Status "Removing pin-locking policies..." -PercentComplete 60
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'NoPinningToTaskbar'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'NoPinningToTaskbar'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'TaskbarNoPinnedList'
    Remove-RegValue -Path 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' -Name 'TaskbarNoPinnedList'

    Write-SubProgress -Activity "Desktop & Pin Lock" -Status "Restarting Explorer..." -PercentComplete 90
    try { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue } catch { Add-ErrLog "Explorer restart : $($_.Exception.Message)" }
    Start-Sleep -Milliseconds 800
}

if ($script:GlobalMode -eq "APPLY") {
    Disable-DesktopAndPins
    Write-ResultOK "Desktop & Taskbar — CLEANED, Recycle Bin pinned"
} else {
    Restore-DesktopAndPins
    Write-ResultOK "Desktop & Pin Policies — RESTORED"
}

Write-ErrorSummary
Complete-SubProgress -Activity "Desktop & Pin Lock"
Write-OverallProgress -Status "Desktop & Pin Lock complete" -SubPercent 100

# =============================================================================
# STEP 2 — TASKBAR CLEANUP
# =============================================================================
$script:CurrentStep = 2
Initialize-ErrorLog
Write-OverallProgress -Status "Taskbar Cleanup" -SubPercent 0
Write-StepBanner -Step 2 -Total 6 -Title "Taskbar Cleanup"

function Apply-TaskbarCleanup {
    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Disabling taskbar badges & notifications..." -PercentComplete 5
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarBadges'             -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowNotificationsOnTaskbar' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -Name 'ShowNotificationBadge'    -Value 0

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Centering the Start button..." -PercentComplete 12
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarAl' -Value 1

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Hiding Search box..." -PercentComplete 20
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'         -Name 'SearchboxTaskbarMode'      -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'         -Name 'SearchboxTaskbarModeCache' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' -Name 'IsDynamicSearchBoxEnabled' -Value 0

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Hiding Task View button..." -PercentComplete 26
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowTaskViewButton' -Value 0

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Hiding Show Desktop button..." -PercentComplete 30
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarSd' -Value 0

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Disabling Widgets..." -PercentComplete 38
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarDa' -Value 0
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' -Name 'AllowNewsAndInterests' -Value 0
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Widgets' -Name 'WidgetsEnabled' -Value 0

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Disabling News and interests..." -PercentComplete 44
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Feeds' -Name 'ShellFeedsTaskbarViewMode' -Value 2
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds' -Name 'EnableFeeds' -Value 0

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Disabling Chat & Copilot..." -PercentComplete 50
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarMn' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowCopilotButton' -Value 0
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -Value 1

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Hiding ALL system tray items..." -PercentComplete 56
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'NoTrayItemsDisplay' -Value 1
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'               -Name 'NoTrayItemsDisplay' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'HideClock'         -Value 1
    try {
        $trayNotify = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\TrayNotify'
        if (Test-Path $trayNotify) {
            Remove-ItemProperty -Path $trayNotify -Name 'IconStreams'     -Force -ErrorAction SilentlyContinue
            Remove-ItemProperty -Path $trayNotify -Name 'PastIconsStream' -Force -ErrorAction SilentlyContinue
        }
    } catch { Add-ErrLog "TrayNotify : $($_.Exception.Message)" }

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Removing Notification Center icon..." -PercentComplete 62
    Set-RegDword -Path 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' -Name 'DisableNotificationCenter' -Value 1
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'DisableNotificationCenter' -Value 1

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Hiding Volume and Network icons..." -PercentComplete 68
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'HideSCAVolume'   -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'HideSCANetwork'  -Value 1
    Set-RegDword -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'HideSCAVolume'   -Value 1
    Set-RegDword -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'HideSCANetwork'  -Value 1

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Disabling web search (Bing)..." -PercentComplete 76
    Set-RegDword -Path 'HKCU:\Software\Policies\Microsoft\Windows\Explorer'         -Name 'DisableSearchBoxSuggestions' -Value 1
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'         -Name 'DisableSearchBoxSuggestions' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'     -Name 'BingSearchEnabled'           -Value 0
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'   -Name 'ConnectedSearchUseWeb'       -Value 0
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'   -Name 'AllowCloudSearch'            -Value 0
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'   -Name 'AllowSearchToUseLocation'    -Value 0
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'   -Name 'DisableWebSearch'            -Value 1

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Fixing Edge taskbar icon..." -PercentComplete 84
    Remove-RegKey -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\msedge.exe'

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Stopping AI workload processes..." -PercentComplete 90
    Stop-ProcessByName -Names @('WorkloadsSessionHost','WorkloadsSessionManager')

    Write-SubProgress -Activity "Taskbar Cleanup" -Status "Clearing icon cache and restarting Explorer..." -PercentComplete 96
    try { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue } catch { Add-ErrLog "Explorer restart : $($_.Exception.Message)" }
    Start-Sleep -Milliseconds 800
    Remove-Item -Path "$env:LOCALAPPDATA\IconCache.db" -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\iconcache_*.db" -Force -ErrorAction SilentlyContinue
}

function Restore-TaskbarCleanup {
    Write-SubProgress -Activity "Taskbar Restore" -Status "Restoring taskbar badges & notifications..." -PercentComplete 8
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarBadges'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowNotificationsOnTaskbar'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -Name 'ShowNotificationBadge'

    Write-SubProgress -Activity "Taskbar Restore" -Status "Restoring Start button to left..." -PercentComplete 16
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarAl' -Value 0

    Write-SubProgress -Activity "Taskbar Restore" -Status "Restoring Search box..." -PercentComplete 24
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' -Name 'SearchboxTaskbarMode'      -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' -Name 'SearchboxTaskbarModeCache' -Value 1
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' -Name 'IsDynamicSearchBoxEnabled'

    Write-SubProgress -Activity "Taskbar Restore" -Status "Restoring Task View & Show Desktop..." -PercentComplete 32
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowTaskViewButton'
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarSd' -Value 1

    Write-SubProgress -Activity "Taskbar Restore" -Status "Re-enabling Widgets..." -PercentComplete 40
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarDa' -Value 1
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' -Name 'AllowNewsAndInterests'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Widgets' -Name 'WidgetsEnabled'

    Write-SubProgress -Activity "Taskbar Restore" -Status "Restoring News & interests..." -PercentComplete 48
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Feeds' -Name 'ShellFeedsTaskbarViewMode'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds' -Name 'EnableFeeds'

    Write-SubProgress -Activity "Taskbar Restore" -Status "Restoring Chat & Copilot..." -PercentComplete 54
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarMn'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowCopilotButton'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot'

    Write-SubProgress -Activity "Taskbar Restore" -Status "Restoring system tray + clock..." -PercentComplete 60
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'NoTrayItemsDisplay'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'NoTrayItemsDisplay'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'HideClock'

    Write-SubProgress -Activity "Taskbar Restore" -Status "Restoring Notification Center..." -PercentComplete 68
    Remove-RegValue -Path 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' -Name 'DisableNotificationCenter'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'DisableNotificationCenter'

    Write-SubProgress -Activity "Taskbar Restore" -Status "Restoring Volume & Network icons..." -PercentComplete 74
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'HideSCAVolume'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'HideSCANetwork'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'HideSCAVolume'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'HideSCANetwork'

    Write-SubProgress -Activity "Taskbar Restore" -Status "Restoring web search (Bing)..." -PercentComplete 84
    Remove-RegValue -Path 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' -Name 'DisableSearchBoxSuggestions'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'DisableSearchBoxSuggestions'
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' -Name 'BingSearchEnabled' -Value 1
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'ConnectedSearchUseWeb'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'AllowCloudSearch'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'AllowSearchToUseLocation'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'DisableWebSearch'

    Write-SubProgress -Activity "Taskbar Restore" -Status "Restarting Explorer & clearing cache..." -PercentComplete 94
    try { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue } catch { Add-ErrLog "Explorer restart : $($_.Exception.Message)" }
    Start-Sleep -Milliseconds 800
    Remove-Item -Path "$env:LOCALAPPDATA\IconCache.db" -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\iconcache_*.db" -Force -ErrorAction SilentlyContinue
}

if ($script:GlobalMode -eq "APPLY") {
    Apply-TaskbarCleanup
    Write-ResultOK "Taskbar Cleanup applied"
} else {
    Restore-TaskbarCleanup
    Write-ResultOK "Taskbar Cleanup restored"
}

Write-ErrorSummary
Complete-SubProgress -Activity "Taskbar Cleanup"
Write-OverallProgress -Status "Taskbar Cleanup complete" -SubPercent 100

# =============================================================================
# STEP 3 — START MENU CLEANUP
# =============================================================================
$script:CurrentStep = 3
Initialize-ErrorLog
Write-OverallProgress -Status "Start Menu Cleanup" -SubPercent 0
Write-StepBanner -Step 3 -Total 6 -Title "Start Menu Cleanup"

function Apply-StartMenuCleanup {
    Write-SubProgress -Activity "Start Cleanup" -Status "Disabling recently added apps..." -PercentComplete 8
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackProgs' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'ShowRecentApps' -Value 0

    Write-SubProgress -Activity "Start Cleanup" -Status "Disabling recommended files & tips..." -PercentComplete 18
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_IrisRecommendations' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'ShowRecommendedFiles' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'ShowRecommendations' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'ShowTips' -Value 0

    Write-SubProgress -Activity "Start Cleanup" -Status "Disabling recent items..." -PercentComplete 28
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackDocs' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackFiles' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackFolders' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackKnownFolders' -Value 0

    Write-SubProgress -Activity "Start Cleanup" -Status "Setting Start layout..." -PercentComplete 38
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'Layout' -Value 1
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'HideRecommendedSection' -Value 1

    Write-SubProgress -Activity "Start Cleanup" -Status "Clearing ConfigureStartPins policy..." -PercentComplete 46
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'ConfigureStartPins'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'ConfigureStartPinsJson'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'StartLayout_ProviderSet'

    Write-SubProgress -Activity "Start Cleanup" -Status "Disabling Start layout cloud sync..." -PercentComplete 54
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SettingSync\Groups\StartLayout' -Name 'Enabled' -Value 0
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync' -Name 'DisableSettingSync'            -Value 2
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync' -Name 'DisableSettingSyncUserOverride' -Value 1
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync' -Name 'DisableStartLayoutSync'         -Value 2
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableCloudOptimizedContent'       -Value 1
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableConsumerAccountStateContent' -Value 1
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableWindowsConsumerFeatures'     -Value 1
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsBackup' -Name 'DisableRestore' -Value 1

    Write-SubProgress -Activity "Start Cleanup" -Status "Unpinning all pinned Start menu apps..." -PercentComplete 68
    $shell = $null
    try {
        $shell = New-Object -ComObject Shell.Application
        $startPinsNamespace = 'shell:::{4234d49b-0245-4df3-b780-3893943456e1}'
        $startFolder = $shell.Namespace($startPinsNamespace)
        if ($null -eq $startFolder) {
            Add-ErrLog "Start pins namespace not available: $startPinsNamespace"
        } else {
            $unpinnedCount = 0; $failedCount = 0
            $items = @($startFolder.Items())
            foreach ($item in $items) {
                try {
                    $unpinVerb = $item.Verbs() | Where-Object { $_.Name.Replace('&','') -match 'Unpin from Start' } | Select-Object -First 1
                    if ($unpinVerb) { $unpinVerb.DoIt(); Start-Sleep -Milliseconds 150; $unpinnedCount++ }
                    else { $failedCount++ }
                } catch { Add-ErrLog "Unpin failed for $($item.Name): $($_.Exception.Message)"; $failedCount++ }
            }
            Write-ResultOK "Unpinned $unpinnedCount item(s). Failed: $failedCount."
        }
    } catch { Add-ErrLog "Shell.Application unpin error: $($_.Exception.Message)" }
    finally { if ($shell) { [System.Runtime.Interopservices.Marshal]::ReleaseComObject($shell) | Out-Null } }

    Write-SubProgress -Activity "Start Cleanup" -Status "Removing Start layout binary..." -PercentComplete 82
    Stop-ProcessByName -Names @('StartMenuExperienceHost')
    Start-Sleep -Milliseconds 800
    $startPkgDir   = "$env:LOCALAPPDATA\Packages\Microsoft.Windows.StartMenuExperienceHost_cw5n1h2txyewy\LocalState"
    $startBinNames = @('start2.bin','start.bin','startmenu.bin')
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        foreach ($name in $startBinNames) {
            $full = Join-Path $startPkgDir $name
            if (Test-Path $full) {
                try { Remove-Item -Path $full -Force -ErrorAction Stop }
                catch { Add-ErrLog "Start layout ($full) attempt $attempt : $($_.Exception.Message)" }
            }
        }
        Get-ChildItem -Path $startPkgDir -Filter 'start*.bin' -ErrorAction SilentlyContinue | ForEach-Object {
            try { Remove-Item -Path $_.FullName -Force -ErrorAction Stop }
            catch { Add-ErrLog "Start layout ($($_.FullName)) : $($_.Exception.Message)" }
        }
        $stillThere = @(Get-ChildItem -Path $startPkgDir -Filter 'start*.bin' -ErrorAction SilentlyContinue)
        if ($stillThere.Count -eq 0) { break }
        Start-Sleep -Milliseconds 500
    }

    Write-SubProgress -Activity "Start Cleanup" -Status "Clearing legacy pinned-app registry..." -PercentComplete 92
    $pinRegPaths = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start\PinnedApps',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartPage',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartPage2',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartPage\PinnedApps'
    )
    foreach ($pp in $pinRegPaths) { Remove-RegKey -Path $pp }
}

function Restore-StartMenuCleanup {
    Write-SubProgress -Activity "Start Restore" -Status "Restoring recently added apps..." -PercentComplete 12
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackProgs'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'ShowRecentApps'

    Write-SubProgress -Activity "Start Restore" -Status "Restoring recommended files & tips..." -PercentComplete 24
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_IrisRecommendations'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'ShowRecommendedFiles'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'ShowRecommendations'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'ShowTips'

    Write-SubProgress -Activity "Start Restore" -Status "Restoring recent items..." -PercentComplete 34
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackDocs'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackFiles'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackFolders'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackKnownFolders'

    Write-SubProgress -Activity "Start Restore" -Status "Restoring Start layout..." -PercentComplete 44
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'Layout'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'HideRecommendedSection'

    Write-SubProgress -Activity "Start Restore" -Status "Removing Start cloud sync policies..." -PercentComplete 56
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SettingSync\Groups\StartLayout' -Name 'Enabled'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync' -Name 'DisableSettingSync'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync' -Name 'DisableSettingSyncUserOverride'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync' -Name 'DisableStartLayoutSync'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableCloudOptimizedContent'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableConsumerAccountStateContent'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableWindowsConsumerFeatures'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsBackup' -Name 'DisableRestore'

    Write-SubProgress -Activity "Start Restore" -Status "Restarting Start menu..." -PercentComplete 80
    Stop-ProcessByName -Names @('StartMenuExperienceHost')
    Start-Sleep -Milliseconds 600
}

if ($script:GlobalMode -eq "APPLY") {
    Apply-StartMenuCleanup
    Write-ResultOK "Start Menu Cleanup applied"
} else {
    Restore-StartMenuCleanup
    Write-ResultOK "Start Menu Cleanup restored"
}

Write-ErrorSummary
Complete-SubProgress -Activity "Start Cleanup"
Write-OverallProgress -Status "Start Menu Cleanup complete" -SubPercent 100

# =============================================================================
# STEP 4 — FILE EXPLORER CLEANUP
# =============================================================================
$script:CurrentStep = 4
Initialize-ErrorLog
Write-OverallProgress -Status "File Explorer Cleanup" -SubPercent 0
Write-StepBanner -Step 4 -Total 6 -Title "File Explorer Cleanup"

function Apply-ExplorerCleanup {
    Write-SubProgress -Activity "Explorer Cleanup" -Status "Disabling recent files/folders..." -PercentComplete 15
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer' -Name 'ShowRecent' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer' -Name 'ShowFrequent' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowRecent' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowFrequent' -Value 0

    Write-SubProgress -Activity "Explorer Cleanup" -Status "Opening File Explorer to This PC..." -PercentComplete 35
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'LaunchTo' -Value 1

    Write-SubProgress -Activity "Explorer Cleanup" -Status "Enabling compact view..." -PercentComplete 50
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'UseCompactMode' -Value 1

    Write-SubProgress -Activity "Explorer Cleanup" -Status "Hiding Details/Preview panes..." -PercentComplete 65
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowDetailsPane' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowPreviewPane' -Value 0

    Write-SubProgress -Activity "Explorer Cleanup" -Status "Removing Gallery & OneDrive nav entries..." -PercentComplete 80
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowGallery' -Value 0
    Remove-RegKey -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Desktop\NameSpace\{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}'

    Write-SubProgress -Activity "Explorer Cleanup" -Status "Clearing Quick Access pins..." -PercentComplete 92
    Remove-RegKey -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Quick Access'
    try {
        $qa = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RecentDocs'
        if (Test-Path $qa) { Remove-Item -Path $qa -Recurse -Force -ErrorAction SilentlyContinue }
    } catch { Add-ErrLog "QuickAccess : $($_.Exception.Message)" }
}

function Restore-ExplorerCleanup {
    Write-SubProgress -Activity "Explorer Restore" -Status "Re-enabling recent files/folders..." -PercentComplete 20
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer' -Name 'ShowRecent' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer' -Name 'ShowFrequent' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowRecent' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowFrequent' -Value 1

    Write-SubProgress -Activity "Explorer Restore" -Status "Restoring File Explorer launch view..." -PercentComplete 40
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'LaunchTo'

    Write-SubProgress -Activity "Explorer Restore" -Status "Disabling compact view..." -PercentComplete 55
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'UseCompactMode' -Value 0

    Write-SubProgress -Activity "Explorer Restore" -Status "Restoring Details/Preview panes..." -PercentComplete 70
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowDetailsPane'
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowPreviewPane'

    Write-SubProgress -Activity "Explorer Restore" -Status "Re-enabling Gallery..." -PercentComplete 88
    Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowGallery'

    Write-SubProgress -Activity "Explorer Restore" -Status "Restarting Explorer..." -PercentComplete 96
    try { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue } catch { Add-ErrLog "Explorer restart : $($_.Exception.Message)" }
    Start-Sleep -Milliseconds 600
}

if ($script:GlobalMode -eq "APPLY") {
    Apply-ExplorerCleanup
    Write-ResultOK "File Explorer Cleanup applied"
} else {
    Restore-ExplorerCleanup
    Write-ResultOK "File Explorer Cleanup restored"
}

Write-ErrorSummary
Complete-SubProgress -Activity "Explorer Cleanup"
Write-OverallProgress -Status "File Explorer Cleanup complete" -SubPercent 100

# =============================================================================
# STEP 5 — NOTIFICATIONS & SUGGESTIONS
# =============================================================================
$script:CurrentStep = 5
Initialize-ErrorLog
Write-OverallProgress -Status "Notifications & Suggestions" -SubPercent 0
Write-StepBanner -Step 5 -Total 6 -Title "Notifications & Suggestions"

function Apply-NotificationsCleanup {
    Write-SubProgress -Activity "Notifications" -Status "Disabling notification banners..." -PercentComplete 15
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -Name 'ToastEnabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -Name 'LockScreenToastEnabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -Name 'ShowNotificationBadge' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings' -Name 'NOC_GLOBAL_SETTING_TOASTS_ENABLED' -Value 0

    Write-SubProgress -Activity "Notifications" -Status "Disabling lock screen tips & fun facts..." -PercentComplete 35
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338387Enabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'RotatingLockScreenOverlayEnabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'RotatingLockScreenEnabled' -Value 0

    Write-SubProgress -Activity "Notifications" -Status "Disabling welcome experience & setup suggestions..." -PercentComplete 55
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-310093Enabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338389Enabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SilentInstalledAppsEnabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'OemPreInstalledAppsEnabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'PreInstalledAppsEnabled' -Value 0

    Write-SubProgress -Activity "Notifications" -Status "Disabling Settings suggestions & ads..." -PercentComplete 75
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338393Enabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-353694Enabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-353696Enabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-353698Enabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SystemPaneSuggestionsEnabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SoftLandingEnabled' -Value 0

    Write-SubProgress -Activity "Notifications" -Status "Disabling tips & tricks notifications..." -PercentComplete 90
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338388Enabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338389Enabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' -Name 'ScoobeSystemSettingEnabled' -Value 0

    Write-SubProgress -Activity "Notifications" -Status "Stopping notification & telemetry services..." -PercentComplete 96
    Stop-AndDisableService -Name 'WpnService'       | Out-Null
    Stop-AndDisableService -Name 'WpnUserService'   | Out-Null
    Stop-AndDisableService -Name 'DiagTrack'        | Out-Null
    Stop-AndDisableService -Name 'dmwappushservice' | Out-Null
}

function Restore-NotificationsCleanup {
    Write-SubProgress -Activity "Notifications Restore" -Status "Re-enabling notification banners..." -PercentComplete 15
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -Name 'ToastEnabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -Name 'LockScreenToastEnabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -Name 'ShowNotificationBadge' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings' -Name 'NOC_GLOBAL_SETTING_TOASTS_ENABLED' -Value 1

    Write-SubProgress -Activity "Notifications Restore" -Status "Re-enabling lock screen tips & fun facts..." -PercentComplete 35
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338387Enabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'RotatingLockScreenOverlayEnabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'RotatingLockScreenEnabled' -Value 1

    Write-SubProgress -Activity "Notifications Restore" -Status "Re-enabling welcome experience & setup..." -PercentComplete 55
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-310093Enabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338389Enabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SilentInstalledAppsEnabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'OemPreInstalledAppsEnabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'PreInstalledAppsEnabled' -Value 1

    Write-SubProgress -Activity "Notifications Restore" -Status "Re-enabling Settings suggestions & ads..." -PercentComplete 75
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338393Enabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-353694Enabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-353696Enabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-353698Enabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SystemPaneSuggestionsEnabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SoftLandingEnabled' -Value 1

    Write-SubProgress -Activity "Notifications Restore" -Status "Re-enabling tips & tricks..." -PercentComplete 88
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338388Enabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338389Enabled' -Value 1
    Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' -Name 'ScoobeSystemSettingEnabled' -Value 1

    Write-SubProgress -Activity "Notifications Restore" -Status "Re-enabling notification & telemetry services..." -PercentComplete 96
    Start-AndEnableService -Name 'WpnService'       | Out-Null
    Start-AndEnableService -Name 'WpnUserService'   | Out-Null
    Start-AndEnableService -Name 'DiagTrack'        | Out-Null
    Start-AndEnableService -Name 'dmwappushservice' | Out-Null
}

if ($script:GlobalMode -eq "APPLY") {
    Apply-NotificationsCleanup
    Write-ResultOK "Notifications & Suggestions applied"
} else {
    Restore-NotificationsCleanup
    Write-ResultOK "Notifications & Suggestions restored"
}

Write-ErrorSummary
Complete-SubProgress -Activity "Notifications"
Write-OverallProgress -Status "Notifications & Suggestions complete" -SubPercent 100

# =============================================================================
# STEP 6 — AI REMOVAL (ALWAYS APPLIES)
# =============================================================================
$script:CurrentStep = 6
Initialize-ErrorLog
Write-OverallProgress -Status "AI Removal" -SubPercent 0
Write-StepBanner -Step 6 -Total 6 -Title "AI Removal"

Write-SubProgress -Activity "AI Removal" -Status "Disabling Windows Copilot..." -PercentComplete 10
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -Value 1
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowCopilotButton' -Value 0
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' -Name 'DisableAIDataAnalysis' -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' -Name 'AllowRecallEnablement' -Value 0

Write-SubProgress -Activity "AI Removal" -Status "Disabling Windows Recall..." -PercentComplete 22
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' -Name 'DisableRecall' -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' -Name 'TurnOffWindowsRecall' -Value 1
$recallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
Set-RegDword -Path $recallKey -Name 'DisableAIDataAnalysis' -Value 1

Write-SubProgress -Activity "AI Removal" -Status "Disabling AI in Microsoft Edge..." -PercentComplete 35
$edgePolicies = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
Set-RegDword -Path $edgePolicies -Name 'CopilotCDPEnabled' -Value 0
Set-RegDword -Path $edgePolicies -Name 'CopilotModeEnabled' -Value 0
Set-RegDword -Path $edgePolicies -Name 'DiscoverPageContextEnabled' -Value 0
Set-RegDword -Path $edgePolicies -Name 'ComposeInlineEnabled' -Value 0
Set-RegDword -Path $edgePolicies -Name 'EdgeAIServicesEnabled' -Value 0
Set-RegDword -Path $edgePolicies -Name 'HubsSidebarEnabled' -Value 0
Set-RegDword -Path $edgePolicies -Name 'ShowRecommendationsEnabled' -Value 0
Set-RegDword -Path $edgePolicies -Name 'BingChatEnabled' -Value 0
Set-RegDword -Path $edgePolicies -Name 'NewTabPageContentEnabled' -Value 0
Set-RegDword -Path $edgePolicies -Name 'PersonalizationReportingEnabled' -Value 0
Set-RegDword -Path $edgePolicies -Name 'UserFeedbackAllowed' -Value 0
Set-RegDword -Path $edgePolicies -Name 'EdgeCollectionsEnabled' -Value 0
Set-RegDword -Path $edgePolicies -Name 'WebWidgetAllowed' -Value 0
Set-RegDword -Path $edgePolicies -Name 'SearchbarAllowed' -Value 0

Write-SubProgress -Activity "AI Removal" -Status "Disabling AI in Google Chrome..." -PercentComplete 50
$chromePolicies = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
Set-RegDword -Path $chromePolicies -Name 'GeminiSettings' -Value 0
Set-RegDword -Path $chromePolicies -Name 'GenAiDefaultSettings' -Value 2
Set-RegDword -Path $chromePolicies -Name 'HelpMeWriteSettings' -Value 2
Set-RegDword -Path $chromePolicies -Name 'TabOrganizationSettings' -Value 2
Set-RegDword -Path $chromePolicies -Name 'AutofillPredictionSettings' -Value 2
Set-RegDword -Path $chromePolicies -Name 'CreateThemesSettings' -Value 2
Set-RegDword -Path $chromePolicies -Name 'HistorySearchSettings' -Value 2
Set-RegDword -Path $chromePolicies -Name 'ComposeSettings' -Value 2
Set-RegDword -Path $chromePolicies -Name 'DevToolsGenAiSettings' -Value 2
Set-RegDword -Path $chromePolicies -Name 'AIInfoSettings' -Value 2
Set-RegDword -Path $chromePolicies -Name 'AIPromptApiSettings' -Value 2

Write-SubProgress -Activity "AI Removal" -Status "Disabling AI in Brave..." -PercentComplete 62
$bravePolicies = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave'
Set-RegDword -Path $bravePolicies -Name 'BraveAIChatEnabled' -Value 0
Set-RegDword -Path $bravePolicies -Name 'BraveRewardsDisabled' -Value 1
Set-RegDword -Path $bravePolicies -Name 'BraveWalletDisabled' -Value 1
Set-RegDword -Path $bravePolicies -Name 'BraveVPNDisabled' -Value 1
Set-RegDword -Path $bravePolicies -Name 'BraveLeoEnabled' -Value 0
Set-RegDword -Path $bravePolicies -Name 'BraveSummarizerEnabled' -Value 0

Write-SubProgress -Activity "AI Removal" -Status "Disabling AI in Firefox..." -PercentComplete 72
$ffPolicies = 'HKLM:\SOFTWARE\Policies\Mozilla\Firefox'
Set-RegDword -Path $ffPolicies -Name 'DisableAIChat' -Value 1
Set-RegDword -Path $ffPolicies -Name 'AIChatEnabled' -Value 0
Set-RegDword -Path $ffPolicies -Name 'DisableFirefoxStudies' -Value 1
Set-RegDword -Path $ffPolicies -Name 'DisableTelemetry' -Value 1
Set-RegDword -Path $ffPolicies -Name 'UserMessaging' -Value 0
Set-RegDword -Path $ffPolicies -Name 'DisablePocket' -Value 1
Set-RegDword -Path $ffPolicies -Name 'DisableDefaultBrowserAgent' -Value 1

Write-SubProgress -Activity "AI Removal" -Status "Disabling AI in other apps..." -PercentComplete 82
$aiPolicies = @(
    'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI',
    'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Copilot'
)
foreach ($p in $aiPolicies) {
    Set-RegDword -Path $p -Name 'DisableAIDataAnalysis' -Value 1
    Set-RegDword -Path $p -Name 'AllowAIDataAnalysis' -Value 0
    Set-RegDword -Path $p -Name 'DisableCopilot' -Value 1
    Set-RegDword -Path $p -Name 'TurnOffCopilot' -Value 1
}

Write-SubProgress -Activity "AI Removal" -Status "Stopping and disabling all AI services..." -PercentComplete 90
$aiServices = @(
    'WSAIFabricSvc','WorkloadsSessionHost','WorkloadsSessionManager',
    'CoPilotLibraryBroker','AarSvc','IsoEnvBroker','IsolationSession',
    'IsoSessionCore','CopilotService','WindowsCopilot','AIService'
)
foreach ($svc in $aiServices) { Stop-AndDisableService -Name $svc | Out-Null }

Write-SubProgress -Activity "AI Removal" -Status "Killing running AI processes..." -PercentComplete 93
Stop-ProcessByName -Names @('WorkloadsSessionHost','WorkloadsSessionManager','CoPilotLibraryBroker','aihost','aimgr','AIXHost')

Write-SubProgress -Activity "AI Removal" -Status "Disabling AI scheduled tasks..." -PercentComplete 95
$aiTasks = @('\Microsoft\Windows\Windows Copilot\*','\Microsoft\Windows\WindowsAI\*','\Microsoft\Windows\Recall\*')
foreach ($t in $aiTasks) {
    $parent = Split-Path $t -Parent
    if ($parent) {
        Get-ScheduledTask -TaskPath $parent -ErrorAction SilentlyContinue |
            ForEach-Object { Disable-ScheduledTask -TaskName $_.TaskName -ErrorAction SilentlyContinue | Out-Null }
    }
}

$recallTasks = @(
    'Microsoft\Windows\WindowsAI\Recall\PolicyConfiguration',
    'Microsoft\Windows\WindowsAI\Settings\InitialConfiguration'
)
foreach ($tn in $recallTasks) {
    $result = & schtasks /Change /TN $tn /Disable 2>&1
    if ($LASTEXITCODE -ne 0) { Add-ErrLog "Recall task ($tn) disable failed — may require SYSTEM privileges: $result" }
}

Write-SubProgress -Activity "AI Removal" -Status "Removing AI app packages..." -PercentComplete 97
$aiPackages = @(
    'Microsoft.Windows.Ai.Copilot.Provider','Microsoft.Copilot',
    'Microsoft.WindowsRecall','Microsoft.BingChat','Microsoft.BingSearch'
)
foreach ($pkg in $aiPackages) {
    Get-AppxPackage -Name $pkg -AllUsers -ErrorAction SilentlyContinue |
        Remove-AppxPackage -AllUsers -ErrorAction SilentlyContinue 2>$null
}

Write-ErrorSummary
Complete-SubProgress -Activity "AI Removal"
Write-OverallProgress -Status "AI Removal complete" -SubPercent 100
Write-ResultOK "AI Removal applied"

# =============================================================================
# FINAL SUMMARY
# =============================================================================
Reset-AllProgress
Start-Sleep -Milliseconds 200
Write-Host ""

$innerW     = $script:ContentWidth - 2
$leftMargin = [Math]::Max(2, [Math]::Floor(($script:ActualTermWidth - $script:ContentWidth) / 2))
$indent     = " " * $leftMargin

$script:ScriptEnd = Get-Date
$elapsed = $script:ScriptEnd - $script:ScriptStart
$elapsedStr = '{0:hh\:mm\:ss}' -f $elapsed
if ($elapsed.TotalHours -lt 1) { $elapsedStr = '{0:mm\:ss}' -f $elapsed }

$topBar = "┌" + ("─" * $innerW) + "┐"
Write-GradientLine -Text $topBar -StartColor $script:Color.OK -EndColor $script:Color.INFO -Indent $indent
Write-Host ($indent + "│" + (" " * $innerW) + "│") -ForegroundColor DarkCyan

$titleTxt = "SIGMA PERFORMANCES"
$padT = [Math]::Max(0, [Math]::Floor(($innerW - $titleTxt.Length) / 2))
Write-Host ($indent + "│" + (" " * $padT)) -NoNewline -ForegroundColor DarkCyan
Write-RGB $titleTxt $script:Color.TITLE -NoNewline
Write-Host ((" " * ($innerW - $padT - $titleTxt.Length)) + "│") -ForegroundColor DarkCyan

$subTxt = "Mode: $($script:GlobalMode)  ·  All tasks complete"
$padS = [Math]::Max(0, [Math]::Floor(($innerW - $subTxt.Length) / 2))
Write-Host ($indent + "│" + (" " * $padS)) -NoNewline -ForegroundColor DarkCyan
Write-RGB $subTxt $script:Color.GRAY -NoNewline
Write-Host ((" " * ($innerW - $padS - $subTxt.Length)) + "│") -ForegroundColor DarkCyan

Write-Host ($indent + "│" + (" " * $innerW) + "│") -ForegroundColor DarkCyan

$sep = "├" + ("─" * $innerW) + "┤"
Write-GradientLine -Text $sep -StartColor $script:Color.OK -EndColor $script:Color.INFO -Indent $indent
Write-Host ($indent + "│" + (" " * $innerW) + "│") -ForegroundColor DarkCyan

function Write-SummaryRow {
    param([string]$Number, [string]$Name, [string]$Status, [int]$Width)
    $dotsLen = $Width - 19 - $Name.Length
    if ($dotsLen -lt 3) { $dotsLen = 3 }
    $dots = "·" * $dotsLen
    Write-Host ($indent + "│  ") -NoNewline -ForegroundColor DarkCyan
    Write-RGB $Number $script:Color.INFO -NoNewline
    Write-Host "  $Name  " -NoNewline -ForegroundColor Gray
    Write-Host $dots -NoNewline -ForegroundColor DarkGray
    Write-Host "  " -NoNewline
    Write-RGB "✓" $script:Color.OK -NoNewline
    Write-Host " " -NoNewline
    Write-RGB $Status.PadRight(6) $script:Color.OK -NoNewline
    Write-Host " │" -ForegroundColor DarkCyan
}

Write-SummaryRow -Number "01" -Name "Desktop & Pin Lock"        -Status $script:GlobalMode -Width $innerW
Write-SummaryRow -Number "02" -Name "Taskbar Cleanup"           -Status $script:GlobalMode -Width $innerW
Write-SummaryRow -Number "03" -Name "Start Menu Cleanup"        -Status $script:GlobalMode -Width $innerW
Write-SummaryRow -Number "04" -Name "File Explorer Cleanup"     -Status $script:GlobalMode -Width $innerW
Write-SummaryRow -Number "05" -Name "Notifications & Suggest."  -Status $script:GlobalMode -Width $innerW
Write-SummaryRow -Number "06" -Name "AI Removal"                -Status "APPLY" -Width $innerW

Write-Host ($indent + "│" + (" " * $innerW) + "│") -ForegroundColor DarkCyan

$sep2 = "├" + ("─" * $innerW) + "┤"
Write-GradientLine -Text $sep2 -StartColor $script:Color.OK -EndColor $script:Color.INFO -Indent $indent
Write-Host ($indent + "│" + (" " * $innerW) + "│") -ForegroundColor DarkCyan

$rowLabel1 = "Elapsed"
$rowValue1 = $elapsedStr
Write-Host ($indent + "│  ") -NoNewline -ForegroundColor DarkCyan
Write-Host $rowLabel1.PadRight(20) -NoNewline -ForegroundColor Gray
Write-RGB $rowValue1 $script:Color.TITLE -NoNewline
$padR1 = $innerW - 23 - $rowValue1.Length
if ($padR1 -lt 0) { $padR1 = 0 }
Write-Host ((" " * $padR1) + " │") -ForegroundColor DarkCyan

$rowLabel2 = "Reboot"
$rowValue2 = "REQUIRED"
Write-Host ($indent + "│  ") -NoNewline -ForegroundColor DarkCyan
Write-Host $rowLabel2.PadRight(20) -NoNewline -ForegroundColor Gray
Write-RGB $rowValue2 $script:Color.WARN -NoNewline
$padR2 = $innerW - 23 - $rowValue2.Length
if ($padR2 -lt 0) { $padR2 = 0 }
Write-Host ((" " * $padR2) + " │") -ForegroundColor DarkCyan

Write-Host ($indent + "│" + (" " * $innerW) + "│") -ForegroundColor DarkCyan

$botBar = "└" + ("─" * $innerW) + "┘"
Write-GradientLine -Text $botBar -StartColor $script:Color.OK -EndColor $script:Color.INFO -Indent $indent
Write-Host ""

Write-RGB "    I hope you created a restore point." $script:Color.ACCENT
Write-RGB "    Have a good day."                    $script:Color.INFO
Write-Host ""

# =============================================================================
# REBOOT PROMPT
# =============================================================================
Write-Rule -Label "REBOOT" -Color $script:Color.ACCENT
$rebootChoice = Read-Host "    » Press 'R' to reboot now, or 'Q' to quit"

if ($rebootChoice -eq "R" -or $rebootChoice -eq "r") { shutdown /r /f /t 0 } else { exit 0 }
