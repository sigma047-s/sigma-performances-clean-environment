#Requires -RunAsAdministrator

# =============================================================================
# SIGMA PERFORMANCES — DEBLOAT (v9.4)
# -----------------------------------------------------------------------------
# Steps:
#   1. AppX Package Removal      (provisioned & installed bloatware)
#   2. UI Cleanup                (Taskbar + Start Menu + File Explorer)
#   3. Notifications & Suggestions
#   4. AI Removal                (Copilot, Recall, Edge/Chrome/Brave/Firefox/Office AI)
#   5. Gaming Overlay Fix        (ms-gamingoverlay popup suppression)
#
# Installability is preserved: Microsoft Store, winget/App Installer, VCLibs,
# UI.Xaml, .NET Native Framework/Runtime, WebView2, WindowsAppRuntime,
# StorePurchaseApp, Services.Store.Engagement are all explicitly KEPT.
#
# Inspired by:
#   • AI Removal             — https://github.com/marcostolosa
#   • AppX / UI tweaks       — https://github.com/samueljayasingh/Universal-Windows-Debloater
#   • Hide All Apps launcher — https://github.com/rayraylalonde-sys/Hide-All-Apps_Windows-_11
# =============================================================================

$script:TotalSteps  = 5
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
    $tag = "Debloat Suite"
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
    Write-Progress -Id 0 -Activity "SIGMA PERFORMANCES — Debloat" `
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

function Set-RegString {
    param([string]$Path, [string]$Name, [string]$Value)
    try {
        if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType String -Force -ErrorAction Stop | Out-Null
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
# GAMING OVERLAY HELPERS  (ms-gamingoverlay popup suppression)
# -----------------------------------------------------------------------------
# Root cause of the popup:
#   Windows invokes the ms-gamingoverlay:// protocol even when Xbox Game Bar
#   has been uninstalled. If the protocol key is MISSING, Windows shows
#   "You'll need a new app to open this ms-gamingoverlay".
#
# Fix (5 layers, belt-and-suspenders):
#   1. Disable Game DVR (per-user + machine + policy)   -> stop the call
#   2. Redirect overlay protocols to a silent no-op     -> swallow the call
#   3. Remove Game Bar / Xbox overlay packages          -> delete the app
#   4. Disable Game Bar scheduled tasks                 -> stop background triggers
#   5. Kill Game Bar processes + disable its services   -> stop live triggers
# =============================================================================

function Disable-GameDVR {
    # --- Per-user Game DVR settings ---
    Set-RegDword -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'AppCaptureEnabled'        -Value 0
    Set-RegDword -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'HistoricalCaptureEnabled' -Value 0
    Set-RegDword -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'AudioCaptureEnabled'      -Value 0
    Set-RegDword -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'CursorCaptureEnabled'     -Value 0

    # --- GameConfigStore (this is what games actually check) ---
    Set-RegDword -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_Enabled'                        -Value 0
    Set-RegDword -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_FSEBehavior'                    -Value 2
    Set-RegDword -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_FSEBehaviorMode'                -Value 2
    Set-RegDword -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_HonorUserFSEBehaviorMode'       -Value 1
    Set-RegDword -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_DXGIHonorFSEWindowsCompatible' -Value 1
    Set-RegDword -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_EFSEFeatureFlags'               -Value 0
    Set-RegDword -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_DSEBehavior'                    -Value 2

    # --- Game Bar UI settings (stop startup panel / auto game mode) ---
    Set-RegDword -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AutoGameModeEnabled'       -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'UseNexusForGameBarEnabled' -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'ShowStartupPanel'          -Value 0
    Set-RegDword -Path 'HKCU:\Software\Microsoft\GameBar' -Name 'AllowAutoGameMode'         -Value 0

    # --- Machine-wide + policy ---
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' -Name 'AllowGameDVR' -Value 0
    Set-RegDword -Path 'HKLM:\SOFTWARE\Microsoft\PolicyManager\default\ApplicationManagement\AllowGameDVR' -Name 'value' -Value 0
    Set-RegDword -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'AppCaptureEnabled'        -Value 0
    Set-RegDword -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'HistoricalCaptureEnabled' -Value 0

    # --- App-level capture policy ---
    Set-RegDword -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR\AppCaptureEnabled' -Name 'AppCaptureEnabled' -Value 0

    Write-ResultOK "Game DVR disabled (per-user + machine-wide + policy)"
}

function Set-OverlayProtocolNoop {
    # Redirect ms-gamingoverlay:// and friends to a silent no-op so Windows
    # never shows the "You'll need a new app" popup.
    #
    # IMPORTANT: We do NOT delete the protocol keys. If the key is missing,
    # Windows still shows the popup ("no app associated"). If the key exists
    # and shell\open\command points to a valid exe that silently exits, no
    # popup appears.
    #
    # No-op target: %SystemRoot%\System32\rundll32.exe (no args → exits silently)
    $noop = "$env:SystemRoot\System32\rundll32.exe"

    $protocols = @(
        @{ Key = 'Registry::HKEY_CLASSES_ROOT\ms-gamingoverlay';  Name = 'ms-gamingoverlay'  },
        @{ Key = 'Registry::HKEY_CLASSES_ROOT\ms-gamebar';        Name = 'ms-gamebar'        },
        @{ Key = 'Registry::HKEY_CLASSES_ROOT\ms-gamebaroverlay'; Name = 'ms-gamebaroverlay' },
        @{ Key = 'Registry::HKEY_CLASSES_ROOT\ms-gamestore';      Name = 'ms-gamestore'      },
        @{ Key = 'Registry::HKEY_CLASSES_ROOT\ms-gameinput';      Name = 'ms-gameinput'      }
    )

    $fixed = 0
    foreach ($p in $protocols) {
        $key = $p.Key
        try {
            if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
            Set-RegString -Path $key -Name '(default)'    -Value "URL:$($p.Name)"
            Set-RegString -Path $key -Name 'URL Protocol' -Value ''

            $cmdKey = Join-Path $key 'shell\open\command'
            if (-not (Test-Path $cmdKey)) { New-Item -Path $cmdKey -Force | Out-Null }
            Set-RegString -Path $cmdKey -Name '(default)' -Value "`"$noop`""
            $fixed++
        } catch {
            Add-ErrLog "Overlay protocol noop ($key): $($_.Exception.Message)"
        }
    }

    Write-ResultOK "Redirected $fixed overlay protocol(s) to silent no-op (popup suppressed)"
}

function Remove-GameBarPackages {
    $gameBarPackages = @(
        'Microsoft.XboxGamingOverlay',      # Xbox Game Bar proper
        'Microsoft.XboxGameOverlay',        # legacy Game Bar
        'Microsoft.Xbox.TCUI',              # Xbox UI bridge
        'Microsoft.XboxSpeechToTextOverlay' # Xbox speech overlay
    )

    $removed = 0
    foreach ($name in $gameBarPackages) {
        Get-AppxPackage -Name $name -AllUsers -ErrorAction SilentlyContinue | ForEach-Object {
            try {
                Remove-AppxPackage -Package $_.PackageFullName -AllUsers -ErrorAction Stop | Out-Null
                $removed++
            } catch {
                Add-ErrLog "Installed($name): $($_.Exception.Message)"
            }
        }
        Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -eq $name -or $_.PackageName -like "$name*" } |
            ForEach-Object {
                try {
                    Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -ErrorAction Stop | Out-Null
                    $removed++
                } catch {
                    Add-ErrLog "Provisioned($name): $($_.Exception.Message)"
                }
            }
    }
    Write-ResultOK "Removed $removed Game Bar / Xbox overlay package(s)"
}

function Disable-GameBarTasks {
    $paths = @(
        '\Microsoft\Windows\GameBar',
        '\Microsoft\Windows\Xbox',
        '\Microsoft\Windows\Gaming',
        '\Microsoft\Windows\WindowsGameBar'
    )
    $disabled = 0
    foreach ($path in $paths) {
        Get-ScheduledTask -TaskPath $path -ErrorAction SilentlyContinue | ForEach-Object {
            try {
                Disable-ScheduledTask -TaskName $_.TaskName -TaskPath $_.TaskPath -ErrorAction Stop | Out-Null
                $disabled++
            } catch {
                Add-ErrLog "Task($($_.TaskPath)$($_.TaskName)): $($_.Exception.Message)"
            }
        }
    }
    # Belt-and-suspenders: disable any task whose name mentions GameBar / overlay
    Get-ScheduledTask -ErrorAction SilentlyContinue |
        Where-Object { $_.TaskName -match 'GameBar|GamingOverlay|XboxGaming' } |
        ForEach-Object {
            try {
                Disable-ScheduledTask -TaskName $_.TaskName -TaskPath $_.TaskPath -ErrorAction Stop | Out-Null
                $disabled++
            } catch { }
        }
    Write-ResultOK "Disabled $disabled Game Bar scheduled task(s)"
}

function Stop-GameBarProcesses {
    Stop-ProcessByName -Names @(
        'GameBar', 'GameBarPresenceWriter', 'GameBarFTServer',
        'XboxGameBarWidgets', 'XboxGameBar', 'GameBarEditor',
        'GameBarElevatedService'
    )
    Write-ResultOK "Terminated running Game Bar processes"
}

function Disable-GameBarServices {
    # Only Game Bar / overlay services — Xbox Live controller services
    # (XblAuthManager, XblGameSave, XboxGipSvc, XboxNetApiSvc) are intentionally
    # NOT touched so controllers keep working.
    $svcs = @(
        'GameBarElevatedService',
        'XboxGamingOverlayService'
    )
    foreach ($s in $svcs) {
        $ok = Stop-AndDisableService -Name $s
        if ($ok) { Write-ResultInfo "Disabled service: $s" }
    }
    Write-ResultOK "Game Bar services disabled"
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
    "  01   AppX Package Removal     →  provisioned & installed bloatware (Store/winget kept)"
    "  02   UI Cleanup               →  Taskbar + Start Menu + File Explorer + folder/context tweaks"
    "  03   Notifications & Suggestions →  banners, lock screen, tips, search, telemetry"
    "  04   AI Removal               →  Copilot, Recall, Edge/Chrome/Brave/Firefox/Office AI"
    "  05   Gaming Overlay Fix       →  disable Game DVR + redirect ms-gamingoverlay to no-op"
) -AccentColor $script:Color.WARN

Write-Panel -Title "CREDITS" -Body @(
    "  AI Removal             →  inspired by https://github.com/marcostolosa"
    "  AppX / UI tweaks       →  inspired by https://github.com/samueljayasingh/Universal-Windows-Debloater"
    "  Hide All Apps launcher →  inspired by https://github.com/rayraylalonde-sys/Hide-All-Apps_Windows-_11"
) -AccentColor $script:Color.INFO

Write-RGB "    ⚠  Make sure you have a System Restore point." $script:Color.FAIL
Write-Host ""

$confirm = Read-Host "    » Proceed with ALL debloat tasks? (Y/N)"
if ($confirm -ne "Y" -and $confirm -ne "y") {
    Write-Host ""
    Write-ResultInfo "Exiting. No changes made."
    exit 0
}

Write-Host ""
Write-RGB "    ▶  Applying all debloat tasks." $script:Color.INFO
Write-Host ""

# =============================================================================
# STEP 1 — APPX PACKAGE REMOVAL
# =============================================================================
$script:CurrentStep = 1
Initialize-ErrorLog
Write-OverallProgress -Status "AppX Package Removal" -SubPercent 0
Write-StepBanner -Step 1 -Total 5 -Title "AppX Package Removal"

Write-ResultInfo "Preserving Store, winget, VCLibs, UI.Xaml, .NET Native, WebView2, WindowsAppRuntime."

$removePatterns = @(
    # --- Original nano11-style patterns ---
    '*Zune*', '*Bing*', '*Clipchamp*', '*Gaming*', '*People*',
    '*PowerAutomate*', '*Teams*', '*Todos*', '*YourPhone*',
    '*SoundRecorder*', '*Solitaire*', '*FeedbackHub*', '*Maps*',
    '*OfficeHub*', '*Help*', '*Family*', '*Alarms*',
    '*CommunicationsApps*', '*Copilot*', '*CompatibilityEnhancements*',
    '*AV1VideoExtension*', '*AVCEncoderVideoExtension*',
    '*HEIFImageExtension*', '*HEVCVideoExtension*',
    '*MicrosoftStickyNotes*', '*OutlookForWindows*', '*RawImageExtension*',
    '*SecHealthUI*', '*VP9VideoExtensions*', '*WebpImageExtension*',
    '*DevHome*', '*Photos*', '*Camera*', '*QuickAssist*', '*CoreAI*',
    '*PeopleExperienceHost*', '*PinningConfirmationDialog*',
    '*SecureAssessmentBrowser*', '*Paint*', '*Notepad*',

    # --- Additional patterns from Universal Windows Debloater ---
    '*AdobeSystemsIncorporated.AdobePhotoshopExpress*',
    '*Dolby*',
    '*Duolingo-LearnLanguagesforFree*',
    '*Facebook*',
    '*Flipboard*',
    '*HULULLC.HULUPLUS*',
    '*Microsoft.3DBuilder*',
    '*Microsoft.549981C3F5F10*',          # Cortana app
    '*Microsoft.Asphalt8Airborne*',
    '*Microsoft.GetHelp*',
    '*Microsoft.Getstarted*',
    '*Microsoft.Messaging*',
    '*Microsoft.Microsoft3DViewer*',
    '*Microsoft.MixedReality.Portal*',
    '*Microsoft.NetworkSpeedTest*',
    '*Microsoft.News*',
    '*Microsoft.Office.OneNote*',
    '*Microsoft.Office.Sway*',
    '*Microsoft.OneConnect*',
    '*Microsoft.Print3D*',
    '*Microsoft.RemoteDesktop*',
    '*Microsoft.SkypeApp*',
    '*PandoraMediaInc*',
    '*PICSART-PHOTOSTUDIO*',
    '*Royal Revolt*',
    '*Speed Test*',
    '*Spotify*',
    '*Twitter*',
    '*Wunderlist*',
    '*king.com.BubbleWitch3Saga*',
    '*king.com.CandyCrushSaga*',
    '*king.com.CandyCrushSodaSaga*'
)

$keepPatterns = @(
    'Microsoft.WindowsStore',
    'Microsoft.StorePurchaseApp',
    'Microsoft.DesktopAppInstaller',
    'Microsoft.Services.Store.Engagement',
    'Microsoft.VCLibs',
    'Microsoft.UI.Xaml',
    'Microsoft.NET.Native.Framework',
    'Microsoft.NET.Native.Runtime',
    'Microsoft.WindowsAppRuntime',
    'Microsoft.WebView2',
    'Microsoft.Winget.Source'
)

function Test-ShouldKeep {
    param([string]$PackageName)
    if (-not $PackageName) { return $false }
    foreach ($k in $keepPatterns) {
        if ($PackageName -like "*$k*") { return $true }
    }
    return $false
}

function Test-ShouldRemove {
    param([string]$PackageName)
    if (-not $PackageName) { return $false }
    if (Test-ShouldKeep -PackageName $PackageName) { return $false }
    foreach ($p in $removePatterns) {
        if ($PackageName -like $p) { return $true }
    }
    return $false
}

Write-SubProgress -Activity "AppX Removal" -Status "Enumerating provisioned packages..." -PercentComplete 10
$provisioned = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue)
$provToRemove = @($provisioned | Where-Object { Test-ShouldRemove -PackageName $_.PackageName })
Write-ResultInfo "Provisioned packages to remove: $($provToRemove.Count) of $($provisioned.Count)"

$i = 0
foreach ($pkg in $provToRemove) {
    $i++
    $pct = 10 + [int](($i / [Math]::Max(1, $provToRemove.Count)) * 35)
    Write-SubProgress -Activity "AppX Removal" -Status "Removing provisioned: $($pkg.DisplayName)" -PercentComplete $pct
    try {
        Remove-AppxProvisionedPackage -Online -PackageName $pkg.PackageName -ErrorAction Stop | Out-Null
    } catch {
        Add-ErrLog "Provisioned($($pkg.PackageName)) : $($_.Exception.Message)"
    }
}

Write-SubProgress -Activity "AppX Removal" -Status "Enumerating installed packages..." -PercentComplete 50
$installed = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue)
$instToRemove = @($installed | Where-Object { Test-ShouldRemove -PackageName $_.Name })
Write-ResultInfo "Installed packages to remove: $($instToRemove.Count) of $($installed.Count)"

$i = 0
foreach ($pkg in $instToRemove) {
    $i++
    $pct = 50 + [int](($i / [Math]::Max(1, $instToRemove.Count)) * 40)
    Write-SubProgress -Activity "AppX Removal" -Status "Removing installed: $($pkg.Name)" -PercentComplete $pct
    try {
        Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -ErrorAction Stop | Out-Null
    } catch {
        Add-ErrLog "Installed($($pkg.Name)) : $($_.Exception.Message)"
    }
}

Write-SubProgress -Activity "AppX Removal" -Status "Cleaning leftover WindowsApps folders..." -PercentComplete 92
$waRoot = 'C:\Program Files\WindowsApps'
if (Test-Path $waRoot) {
    foreach ($pkg in $provToRemove) {
        $short = ($pkg.PackageName -split '_')[0]
        Get-ChildItem -Path $waRoot -Directory -Filter "$short`_*" -ErrorAction SilentlyContinue | ForEach-Object {
            try { Remove-Item -Path $_.FullName -Recurse -Force -ErrorAction Stop }
            catch { Add-ErrLog "WindowsApps folder($($_.FullName)) : $($_.Exception.Message)" }
        }
    }
}

Write-ErrorSummary
Complete-SubProgress -Activity "AppX Removal"
Write-OverallProgress -Status "AppX Package Removal complete" -SubPercent 100
Write-ResultOK "AppX Package Removal"

# =============================================================================
# STEP 2 — UI CLEANUP (Taskbar + Start Menu + File Explorer)
# =============================================================================
$script:CurrentStep = 2
Initialize-ErrorLog
Write-OverallProgress -Status "UI Cleanup" -SubPercent 0
Write-StepBanner -Step 2 -Total 5 -Title "UI Cleanup"

# ---------- 2a. Taskbar ----------
Write-SubProgress -Activity "UI Cleanup" -Status "Taskbar: badges & notifications..." -PercentComplete 5
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarBadges'            -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowNotificationsOnTaskbar' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -Name 'ShowNotificationBadge'    -Value 0

Write-SubProgress -Activity "UI Cleanup" -Status "Taskbar: widgets..." -PercentComplete 10
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarDa' -Value 0
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' -Name 'AllowNewsAndInterests' -Value 0
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Widgets' -Name 'WidgetsEnabled' -Value 0

Write-SubProgress -Activity "UI Cleanup" -Status "Taskbar: News and interests (Win10)..." -PercentComplete 15
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Feeds' -Name 'ShellFeedsTaskbarViewMode' -Value 2
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds' -Name 'EnableFeeds' -Value 0

Write-SubProgress -Activity "UI Cleanup" -Status "Taskbar: Chat & Copilot buttons..." -PercentComplete 20
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarMn' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowCopilotButton' -Value 0
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -Value 1

Write-SubProgress -Activity "UI Cleanup" -Status "Taskbar: tray icons..." -PercentComplete 25
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowSystemTrayIcons' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowHiddenIcons'      -Value 0
try {
    $trayNotify = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\TrayNotify'
    if (Test-Path $trayNotify) {
        Remove-ItemProperty -Path $trayNotify -Name 'IconStreams' -Force -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path $trayNotify -Name 'PastIconsStream' -Force -ErrorAction SilentlyContinue
    }
} catch { Add-ErrLog "TrayNotify : $($_.Exception.Message)" }

# ---------- 2b. Start Menu ----------
Write-SubProgress -Activity "UI Cleanup" -Status "Start: recent apps..." -PercentComplete 30
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackProgs' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'ShowRecentApps' -Value 0

Write-SubProgress -Activity "UI Cleanup" -Status "Start: recommended & tips..." -PercentComplete 34
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_IrisRecommendations' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'ShowRecommendedFiles' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'ShowRecommendations' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'ShowTips' -Value 0

Write-SubProgress -Activity "UI Cleanup" -Status "Start: recent items tracking..." -PercentComplete 38
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackDocs' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackFiles' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackFolders' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'Start_TrackKnownFolders' -Value 0

Write-SubProgress -Activity "UI Cleanup" -Status "Start: layout & recommended section..." -PercentComplete 42
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start' -Name 'Layout' -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'HideRecommendedSection' -Value 1

Write-SubProgress -Activity "UI Cleanup" -Status "Start: hide All apps..." -PercentComplete 46
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'HideAllAppsSection' -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'HideAllAppsList'     -Value 1
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'NoStartMenuAllPrograms'  -Value 1
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'NoStartMenuMorePrograms' -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' -Name 'NoStartMenuMorePrograms' -Value 1

# ---------- All Programs launcher shortcut ----------
Write-SubProgress -Activity "UI Cleanup" -Status "Start: creating 'All Programs' launcher shortcut..." -PercentComplete 49
try {
    $desktopPath       = [Environment]::GetFolderPath("Desktop")
    $startMenuPrograms = [Environment]::GetFolderPath("Programs")
    $lnkPath           = Join-Path $desktopPath "All Programs.lnk"

    $wshShell = New-Object -ComObject WScript.Shell
    $shortcut = $wshShell.CreateShortcut($lnkPath)
    $shortcut.TargetPath    = "explorer.exe"
    $shortcut.Arguments     = "shell:AppsFolder"
    $shortcut.IconLocation  = "imageres.dll,197"
    $shortcut.Description   = "Opens a list of all installed apps"
    $shortcut.Save()

    if (Test-Path $startMenuPrograms) {
        Copy-Item -Path $lnkPath -Destination $startMenuPrograms -Force
    }
    Write-ResultOK "Created 'All Programs' shortcut (Desktop + Start Menu Programs)"
    Write-ResultInfo "After reboot: Start → search 'All Programs' → right-click → Pin to Start"
    try { [System.Runtime.Interopservices.Marshal]::ReleaseComObject($wshShell) | Out-Null } catch { }
} catch {
    Add-ErrLog "All Programs shortcut: $($_.Exception.Message)"
}

Write-SubProgress -Activity "UI Cleanup" -Status "Start: clear ConfigureStartPins..." -PercentComplete 52
Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'ConfigureStartPins'
Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'ConfigureStartPinsJson'
Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'StartLayout_ProviderSet'
try {
    if (-not (Test-Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer')) {
        New-Item -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Force | Out-Null
    }
} catch { Add-ErrLog "Explorer policy key : $($_.Exception.Message)" }

Write-SubProgress -Activity "UI Cleanup" -Status "Start: disable layout cloud sync..." -PercentComplete 56
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SettingSync\Groups\StartLayout' -Name 'Enabled' -Value 0
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync' -Name 'DisableSettingSync'            -Value 2
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync' -Name 'DisableSettingSyncUserOverride' -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync' -Name 'DisableStartLayoutSync'         -Value 2
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableCloudOptimizedContent'       -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableConsumerAccountStateContent' -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableWindowsConsumerFeatures'     -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsBackup' -Name 'DisableRestore' -Value 1

Write-SubProgress -Activity "UI Cleanup" -Status "Start: unpinning all pinned apps..." -PercentComplete 62
$shell = $null
try {
    $shell = New-Object -ComObject Shell.Application
    $startPinsNamespace = 'shell:::{4234d49b-0245-4df3-b780-3893943456e1}'
    $startFolder = $shell.Namespace($startPinsNamespace)
    if ($null -eq $startFolder) {
        Add-ErrLog "Start pins namespace not available: $startPinsNamespace"
    } else {
        $unpinnedCount = 0
        $failedCount   = 0
        $items = @($startFolder.Items())
        Write-ResultInfo "Found $($items.Count) pinned Start item(s) to unpin."
        foreach ($item in $items) {
            try {
                $unpinVerb = $item.Verbs() | Where-Object {
                    $_.Name.Replace('&','') -match 'Unpin from Start'
                } | Select-Object -First 1
                if ($unpinVerb) {
                    $unpinVerb.DoIt()
                    Start-Sleep -Milliseconds 150
                    $unpinnedCount++
                } else {
                    Add-ErrLog "No 'Unpin from Start' verb for item: $($item.Name)"
                    $failedCount++
                }
            } catch {
                Add-ErrLog "Unpin failed for $($item.Name): $($_.Exception.Message)"
                $failedCount++
            }
        }
        Write-ResultOK "Unpinned $unpinnedCount item(s). Failed: $failedCount."
    }
} catch {
    Add-ErrLog "Shell.Application unpin error: $($_.Exception.Message)"
} finally {
    if ($shell) { [System.Runtime.Interopservices.Marshal]::ReleaseComObject($shell) | Out-Null }
}

Write-SubProgress -Activity "UI Cleanup" -Status "Start: remove start*.bin layout..." -PercentComplete 68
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

Write-SubProgress -Activity "UI Cleanup" -Status "Start: clear legacy pinned registry..." -PercentComplete 74
$pinRegPaths = @(
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start\PinnedApps',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartPage',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartPage2',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartPage\PinnedApps'
)
foreach ($pp in $pinRegPaths) { Remove-RegKey -Path $pp }
try {
    $tilesRoot = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CloudStore\Store\Cache\DefaultAccount'
    if (Test-Path $tilesRoot) {
        Get-ChildItem -Path $tilesRoot -ErrorAction SilentlyContinue | ForEach-Object {
            if ($_.PSChildName -like '*start*') {
                Remove-Item -Path $_.PSPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
} catch { Add-ErrLog "Start tiles : $($_.Exception.Message)" }

# ---------- 2c. File Explorer ----------
Write-SubProgress -Activity "UI Cleanup" -Status "Explorer: recent files/folders..." -PercentComplete 78
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer' -Name 'ShowRecent' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer' -Name 'ShowFrequent' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowRecent' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowFrequent' -Value 0

Write-SubProgress -Activity "UI Cleanup" -Status "Explorer: open to This PC..." -PercentComplete 80
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'LaunchTo' -Value 1

Write-SubProgress -Activity "UI Cleanup" -Status "Explorer: compact view..." -PercentComplete 82
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'UseCompactMode' -Value 1

Write-SubProgress -Activity "UI Cleanup" -Status "Explorer: hide Details/Preview panes..." -PercentComplete 84
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowDetailsPane' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowPreviewPane' -Value 0

Write-SubProgress -Activity "UI Cleanup" -Status "Explorer: remove Gallery & OneDrive entries..." -PercentComplete 86
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowGallery' -Value 0
Remove-RegKey -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Desktop\NameSpace\{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}'
Set-RegDword -Path 'HKCU:\Software\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}' -Name 'System.IsPinnedToNameSpaceTree' -Value 0
Remove-RegKey -Path 'HKCU:\Software\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}\ShellFolder'
Remove-RegKey -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{0DB7E03F-FC29-4DC6-9020-FF41B59E513A}'
Remove-RegKey -Path 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{0DB7E03F-FC29-4DC6-9020-FF41B59E513A}'
Remove-RegKey -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{3dfdf296-dbec-4fb0-86a6-1f21635885da}'
Remove-RegKey -Path 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Explorer\MyComputer\NameSpace\{3dfdf296-dbec-4fb0-86a6-1f21635885da}'

Write-SubProgress -Activity "UI Cleanup" -Status "Explorer: disable context-menu clutter..." -PercentComplete 90
Remove-RegKey -Path 'HKLM:\SOFTWARE\Classes\CLSID\{3dad6c5d-2167-4cae-9914-f99e41c12cfa}\InProcServer32'
Set-RegString -Path 'HKLM:\SOFTWARE\Classes\CLSID\{3dad6c5d-2167-4cae-9914-f99e41c12cfa}\InProcServer32' -Name '(Default)' -Value ''
Remove-RegKey -Path 'HKCU:\Software\Classes\*\shellex\ContextMenuHandlers\Sharing'
Remove-RegKey -Path 'HKCU:\Software\Classes\Directory\shellex\ContextMenuHandlers\Sharing'
Remove-RegKey -Path 'HKCU:\Software\Classes\Drive\shellex\ContextMenuHandlers\Sharing'
Remove-RegKey -Path 'HKCU:\Software\Classes\LibraryFolder\background\shellex\ContextMenuHandlers\Sharing'
Remove-RegKey -Path 'HKCU:\Software\Classes\*\shellex\ContextMenuHandlers\ModernSharing'
Remove-RegKey -Path 'HKCU:\Software\Classes\Directory\shellex\ContextMenuHandlers\ModernSharing'
Remove-RegKey -Path 'HKCU:\Software\Classes\LibraryFolder\background\shellex\ContextMenuHandlers\ModernSharing'

Write-SubProgress -Activity "UI Cleanup" -Status "Explorer: clear Quick Access pins..." -PercentComplete 94
Remove-RegKey -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Quick Access'
try {
    $qa = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RecentDocs'
    if (Test-Path $qa) { Remove-Item -Path $qa -Recurse -Force -ErrorAction SilentlyContinue }
} catch { Add-ErrLog "QuickAccess : $($_.Exception.Message)" }

Write-SubProgress -Activity "UI Cleanup" -Status "Stopping AI workload processes..." -PercentComplete 97
Stop-ProcessByName -Names @('WorkloadsSessionHost','WorkloadsSessionManager')

Write-SubProgress -Activity "UI Cleanup" -Status "Restarting Explorer..." -PercentComplete 99
try { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue } catch { Add-ErrLog "Explorer restart : $($_.Exception.Message)" }
Start-Sleep -Milliseconds 800
try { Start-Process explorer.exe -ErrorAction SilentlyContinue } catch { }

Write-ErrorSummary
Complete-SubProgress -Activity "UI Cleanup"
Write-OverallProgress -Status "UI Cleanup complete" -SubPercent 100
Write-ResultOK "UI Cleanup"

# =============================================================================
# STEP 3 — NOTIFICATIONS & SUGGESTIONS (includes telemetry + search)
# =============================================================================
$script:CurrentStep = 3
Initialize-ErrorLog
Write-OverallProgress -Status "Notifications & Suggestions" -SubPercent 0
Write-StepBanner -Step 3 -Total 5 -Title "Notifications & Suggestions"

Write-SubProgress -Activity "Notifications" -Status "Disabling notification banners..." -PercentComplete 10
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -Name 'ToastEnabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -Name 'LockScreenToastEnabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -Name 'ShowNotificationBadge' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings' -Name 'NOC_GLOBAL_SETTING_TOASTS_ENABLED' -Value 0

Write-SubProgress -Activity "Notifications" -Status "Disabling lock screen tips & fun facts..." -PercentComplete 25
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338387Enabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'RotatingLockScreenOverlayEnabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'RotatingLockScreenEnabled' -Value 0

Write-SubProgress -Activity "Notifications" -Status "Disabling welcome experience & setup suggestions..." -PercentComplete 40
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-310093Enabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338389Enabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SilentInstalledAppsEnabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'OemPreInstalledAppsEnabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'PreInstalledAppsEnabled' -Value 0

Write-SubProgress -Activity "Notifications" -Status "Disabling Settings suggestions & ads..." -PercentComplete 55
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338393Enabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-353694Enabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-353696Enabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-353698Enabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SystemPaneSuggestionsEnabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SoftLandingEnabled' -Value 0

Write-SubProgress -Activity "Notifications" -Status "Disabling tips & tricks notifications..." -PercentComplete 68
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338388Enabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SubscribedContent-338389Enabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' -Name 'ScoobeSystemSettingEnabled' -Value 0

Write-SubProgress -Activity "Notifications" -Status "Disabling Bing search & Cortana in Windows Search..." -PercentComplete 78
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'DisableWebSearch'         -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'ConnectedSearchUseWeb'    -Value 0
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'AllowCortana'             -Value 0
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'AllowSearchToUseLocation' -Value 0
Set-RegDword -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Search'  -Name 'BingSearchEnabled'          -Value 0
Set-RegDword -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Search'  -Name 'CortanaConsent'             -Value 0
Set-RegDword -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Search'  -Name 'SearchboxTaskbarMode'       -Value 1

Write-SubProgress -Activity "Notifications" -Status "Disabling telemetry & diagnostic data..." -PercentComplete 88
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry'                 -Value 0
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowDeviceNameInTelemetry'     -Value 0
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'LimitDiagnosticLogCollection'   -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'LimitDumpCollection'            -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'DoNotShowFeedbackNotifications' -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowCommercialDataPipeline'    -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' -Name 'Enabled' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy'         -Name 'TailoredExperiencesWithDiagnosticDataEnabled' -Value 0

Write-SubProgress -Activity "Notifications" -Status "Stopping notification & telemetry services..." -PercentComplete 96
Stop-AndDisableService -Name 'WpnService'      | Out-Null
Stop-AndDisableService -Name 'WpnUserService'  | Out-Null
Stop-AndDisableService -Name 'DiagTrack'       | Out-Null
Stop-AndDisableService -Name 'dmwappushservice'| Out-Null

Write-ErrorSummary
Complete-SubProgress -Activity "Notifications"
Write-OverallProgress -Status "Notifications & Suggestions complete" -SubPercent 100
Write-ResultOK "Notifications & Suggestions"

# =============================================================================
# STEP 4 — AI REMOVAL (SYSTEM + BROWSERS + APPS)
# -----------------------------------------------------------------------------
# AI section inspired by https://github.com/marcostolosa
# =============================================================================
$script:CurrentStep = 4
Initialize-ErrorLog
Write-OverallProgress -Status "AI Removal" -SubPercent 0
Write-StepBanner -Step 4 -Total 5 -Title "AI Removal"
Write-ResultInfo "AI section inspired by https://github.com/marcostolosa"

# -----------------------------------------------------------------------------
# 4.1  Windows Copilot & Recall policies (HKLM + HKCU)
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Disabling Windows Copilot & Recall policies..." -PercentComplete 5
$aiPolicyHives = @('HKLM:\SOFTWARE\Policies\Microsoft\Windows', 'HKCU:\SOFTWARE\Policies\Microsoft\Windows')
foreach ($h in $aiPolicyHives) {
    Set-RegDword -Path "$h\WindowsCopilot" -Name 'TurnOffWindowsCopilot'           -Value 1
    Set-RegDword -Path "$h\WindowsAI"      -Name 'DisableAIDataAnalysis'           -Value 1
    Set-RegDword -Path "$h\WindowsAI"      -Name 'AllowAIDataAnalysis'             -Value 0
    Set-RegDword -Path "$h\WindowsAI"      -Name 'AllowRecallEnablement'           -Value 0
    Set-RegDword -Path "$h\WindowsAI"      -Name 'DisableClickToDo'                -Value 1
    Set-RegDword -Path "$h\WindowsAI"      -Name 'TurnOffSavingSnapshots'          -Value 1
    Set-RegDword -Path "$h\WindowsAI"      -Name 'DisableSettingsAgent'            -Value 1
    Set-RegDword -Path "$h\WindowsAI"      -Name 'DisableAgentConnectors'          -Value 1
    Set-RegDword -Path "$h\WindowsAI"      -Name 'DisableAgentWorkspaces'          -Value 1
    Set-RegDword -Path "$h\WindowsAI"      -Name 'DisableRemoteAgentConnectors'    -Value 1
    Set-RegDword -Path "$h\WindowsAI"      -Name 'DisableRecall'                   -Value 1
    Set-RegDword -Path "$h\WindowsAI"      -Name 'TurnOffWindowsRecall'            -Value 1
    Set-RegDword -Path "$h\WindowsAI"      -Name 'DisableCopilot'                  -Value 1
    Set-RegDword -Path "$h\WindowsAI"      -Name 'TurnOffCopilot'                  -Value 1
    Set-RegDword -Path "$h\Windows\Copilot" -Name 'DisableAIDataAnalysis'          -Value 1
    Set-RegDword -Path "$h\Windows\Copilot" -Name 'AllowAIDataAnalysis'            -Value 0
    Set-RegDword -Path "$h\Windows\Copilot" -Name 'DisableCopilot'                 -Value 1
    Set-RegDword -Path "$h\Windows\Copilot" -Name 'TurnOffCopilot'                 -Value 1
}
foreach ($root in @('HKLM:\SOFTWARE','HKCU:\SOFTWARE')) {
    Set-RegDword  -Path "$root\Microsoft\Windows\Shell\Copilot\BingChat" -Name 'IsUserEligible'       -Value 0
    Set-RegDword  -Path "$root\Microsoft\Windows\Shell\Copilot"          -Name 'IsCopilotAvailable'    -Value 0
    Set-RegString -Path "$root\Microsoft\Windows\Shell\Copilot"          -Name 'CopilotDisabledReason' -Value 'FeatureIsDisabled'
}
Set-RegDword -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsCopilot' -Name 'AllowCopilotRuntime' -Value 0

# -----------------------------------------------------------------------------
# 4.2  Copilot runtime / telemetry deletions
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Removing Copilot runtime & telemetry keys..." -PercentComplete 12
Remove-RegKey   -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsAI\LastConfiguration'
Remove-RegValue -Path 'HKCU:\Software\Microsoft\Windows\Shell\Copilot' -Name 'CopilotLogonTelemetryTime'
Remove-RegKey   -Path 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData\Microsoft.Copilot_8wekyb3d8bbwe\Copilot.StartupTaskId'
Remove-RegKey   -Path 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData\Microsoft.MicrosoftOfficeHub_8wekyb3d8bbwe\WebViewHostStartupId'
Remove-RegValue -Path 'HKCU:\Software\Microsoft\Copilot' -Name 'WakeApp'

# -----------------------------------------------------------------------------
# 4.3  Capability & consent (microphone, systemAIModels, generativeAI)
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Denying AI capability & consent..." -PercentComplete 18
Set-RegString -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone\Microsoft.Copilot_8wekyb3d8bbwe'             -Name 'Value' -Value 'Deny'
Set-RegString -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone\Microsoft.MicrosoftOfficeHub_8wekyb3d8bbwe'    -Name 'Value' -Value 'Deny'
Set-RegString -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\systemAIModels'                                          -Name 'Value' -Value 'Deny'
Set-RegDword  -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\Capabilities\systemAIModels'                                          -Name 'RecordUsageData' -Value 0
Set-RegString -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\generativeAI'                                           -Name 'Value' -Value 'Deny'
Set-RegString -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\systemAIModels'                                         -Name 'Value' -Value 'Deny'
Set-RegDword  -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' -Name 'LetAppsAccessGenerativeAI'  -Value 2
Set-RegDword  -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' -Name 'LetAppsAccessSystemAIModels' -Value 2
Set-RegDword  -Path 'HKCU:\Software\Microsoft\Speech_OneCore\Settings\VoiceActivation\UserPreferenceForAllApps' -Name 'AgentActivationEnabled' -Value 0
Set-RegDword  -Path 'HKCU:\Software\Microsoft\input\Settings' -Name 'InsightsEnabled' -Value 0
Set-RegDword  -Path 'HKCU:\Software\Microsoft\Windows\Shell\ClickToDo' -Name 'DisableClickToDo' -Value 1

# -----------------------------------------------------------------------------
# 4.4  Microsoft Edge AI
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Disabling AI in Microsoft Edge..." -PercentComplete 25
$edgePolicies = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
Set-RegDword -Path $edgePolicies -Name 'CopilotCDPEnabled'           -Value 0
Set-RegDword -Path $edgePolicies -Name 'CopilotModeEnabled'          -Value 0
Set-RegDword -Path $edgePolicies -Name 'DiscoverPageContextEnabled'  -Value 0
Set-RegDword -Path $edgePolicies -Name 'ComposeInlineEnabled'        -Value 0
Set-RegDword -Path $edgePolicies -Name 'EdgeAIServicesEnabled'       -Value 0
Set-RegDword -Path $edgePolicies -Name 'HubsSidebarEnabled'          -Value 0
Set-RegDword -Path $edgePolicies -Name 'ShowRecommendationsEnabled'  -Value 0
Set-RegDword -Path $edgePolicies -Name 'BingChatEnabled'             -Value 0
Set-RegDword -Path $edgePolicies -Name 'NewTabPageContentEnabled'    -Value 0
Set-RegDword -Path $edgePolicies -Name 'PersonalizationReportingEnabled' -Value 0
Set-RegDword -Path $edgePolicies -Name 'UserFeedbackAllowed'         -Value 0
Set-RegDword -Path $edgePolicies -Name 'EdgeCollectionsEnabled'      -Value 0
Set-RegDword -Path $edgePolicies -Name 'WebWidgetAllowed'            -Value 0
Set-RegDword -Path $edgePolicies -Name 'SearchbarAllowed'            -Value 0
Set-RegDword -Path $edgePolicies -Name 'CopilotCDPPageContext'                    -Value 0
Set-RegDword -Path $edgePolicies -Name 'CopilotPageContext'                       -Value 0
Set-RegDword -Path $edgePolicies -Name 'EdgeEntraCopilotPageContext'              -Value 0
Set-RegDword -Path $edgePolicies -Name 'Microsoft365CopilotChatIconEnabled'       -Value 0
Set-RegDword -Path $edgePolicies -Name 'EdgeHistoryAISearchEnabled'               -Value 0
Set-RegDword -Path $edgePolicies -Name 'GenAILocalFoundationalModelSettings'      -Value 1
Set-RegDword -Path $edgePolicies -Name 'BuiltInAIAPIsEnabled'                     -Value 0
Set-RegDword -Path $edgePolicies -Name 'AIGenThemesEnabled'                       -Value 0
Set-RegDword -Path $edgePolicies -Name 'DevToolsGenAiSettings'                    -Value 2
Set-RegDword -Path $edgePolicies -Name 'ShareBrowsingHistoryWithCopilotSearchAllowed' -Value 0

Write-SubProgress -Activity "AI Removal" -Status "Disabling Edge Copilot flags (Local State)..." -PercentComplete 30
Stop-ProcessByName -Names @('msedge')
$edgeLocalState = "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Local State"
if (Test-Path $edgeLocalState) {
    try {
        $rawJson = Get-Content -Path $edgeLocalState -Raw -ErrorAction Stop
        $jsonObj = $rawJson.Replace('""', '"_empty"') | ConvertFrom-Json -ErrorAction Stop
        if (-not ($jsonObj.browser.PSObject.Properties.Name -contains 'enabled_labs_experiments')) {
            $jsonObj.browser | Add-Member -MemberType NoteProperty -Name 'enabled_labs_experiments' -Value @()
        }
        $edgeFlags = @('edge-copilot-mode@2','edge-ntp-composer@2','edge-compose@2')
        foreach ($f in $edgeFlags) {
            if ($jsonObj.browser.enabled_labs_experiments -notcontains $f) {
                $jsonObj.browser.enabled_labs_experiments += $f
            }
        }
        $newRawJson = ($jsonObj | ConvertTo-Json -Compress -Depth 10).Replace('"_empty"', '""')
        Set-Content -Path $edgeLocalState -Value $newRawJson -Encoding UTF8 -Force
    } catch {
        Add-ErrLog "Edge Local State flags: $($_.Exception.Message)"
    }
} else {
    Write-ResultSkip "Edge Local State not found — open Edge once and re-run"
}

# -----------------------------------------------------------------------------
# 4.5  Google Chrome AI
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Disabling AI in Google Chrome..." -PercentComplete 36
$chromePolicies = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
Set-RegDword -Path $chromePolicies -Name 'GeminiSettings'             -Value 0
Set-RegDword -Path $chromePolicies -Name 'GenAiDefaultSettings'       -Value 2
Set-RegDword -Path $chromePolicies -Name 'HelpMeWriteSettings'        -Value 2
Set-RegDword -Path $chromePolicies -Name 'TabOrganizationSettings'    -Value 2
Set-RegDword -Path $chromePolicies -Name 'AutofillPredictionSettings' -Value 2
Set-RegDword -Path $chromePolicies -Name 'CreateThemesSettings'       -Value 2
Set-RegDword -Path $chromePolicies -Name 'HistorySearchSettings'      -Value 2
Set-RegDword -Path $chromePolicies -Name 'ComposeSettings'            -Value 2
Set-RegDword -Path $chromePolicies -Name 'DevToolsGenAiSettings'      -Value 2
Set-RegDword -Path $chromePolicies -Name 'AIInfoSettings'             -Value 2
Set-RegDword -Path $chromePolicies -Name 'AIPromptApiSettings'        -Value 2

# -----------------------------------------------------------------------------
# 4.6  Brave AI
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Disabling AI in Brave..." -PercentComplete 42
$bravePolicies = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave'
Set-RegDword -Path $bravePolicies -Name 'BraveAIChatEnabled'      -Value 0
Set-RegDword -Path $bravePolicies -Name 'BraveRewardsDisabled'    -Value 1
Set-RegDword -Path $bravePolicies -Name 'BraveWalletDisabled'     -Value 1
Set-RegDword -Path $bravePolicies -Name 'BraveVPNDisabled'        -Value 1
Set-RegDword -Path $bravePolicies -Name 'BraveLeoEnabled'         -Value 0
Set-RegDword -Path $bravePolicies -Name 'BraveSummarizerEnabled'  -Value 0

# -----------------------------------------------------------------------------
# 4.7  Firefox AI
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Disabling AI in Firefox..." -PercentComplete 48
$ffPolicies = 'HKLM:\SOFTWARE\Policies\Mozilla\Firefox'
Set-RegDword -Path $ffPolicies -Name 'DisableAIChat'              -Value 1
Set-RegDword -Path $ffPolicies -Name 'AIChatEnabled'              -Value 0
Set-RegDword -Path $ffPolicies -Name 'DisableFirefoxStudies'      -Value 1
Set-RegDword -Path $ffPolicies -Name 'DisableTelemetry'           -Value 1
Set-RegDword -Path $ffPolicies -Name 'UserMessaging'              -Value 0
Set-RegDword -Path $ffPolicies -Name 'DisablePocket'              -Value 1
Set-RegDword -Path $ffPolicies -Name 'DisableDefaultBrowserAgent' -Value 1

# -----------------------------------------------------------------------------
# 4.8  Microsoft Office AI
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Disabling Office AI & content safety..." -PercentComplete 55
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\office\16.0\common\ai\training\general'                  -Name 'disabletraining'                     -Value 1
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\office\16.0\common\ai\training\specific\adaptivefloatie'  -Name 'disabletrainingofadaptivefloatie'     -Value 1
Set-RegDword -Path 'HKCU:\Software\Policies\Microsoft\office\16.0\common\privacy' -Name 'controllerconnectedservicesenabled' -Value 2
Set-RegDword -Path 'HKCU:\Software\Policies\Microsoft\office\16.0\common\privacy' -Name 'usercontentdisabled'                -Value 2
Set-RegDword -Path 'HKCU:\Software\Microsoft\Office\16.0\Word\Options'                -Name 'EnableCopilot'              -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Office\16.0\Excel\Options'               -Name 'EnableCopilot'              -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Office\16.0\OneNote\Options\Copilot'     -Name 'CopilotEnabled'             -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Office\16.0\OneNote\Options\Copilot'     -Name 'CopilotNotebooksEnabled'    -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Office\16.0\OneNote\Options\Copilot'     -Name 'CopilotSkittleEnabled'      -Value 0
$officeSafetyPaths = @(
    'HKLM:\SOFTWARE\Policies\Microsoft\office\16.0\common\ai\contentsafety\general',
    'HKLM:\SOFTWARE\Policies\Microsoft\office\16.0\common\ai\contentsafety\specific\alternativetext',
    'HKLM:\SOFTWARE\Policies\Microsoft\office\16.0\common\ai\contentsafety\specific\imagequestionandanswering',
    'HKLM:\SOFTWARE\Policies\Microsoft\office\16.0\common\ai\contentsafety\specific\promptassistance',
    'HKLM:\SOFTWARE\Policies\Microsoft\office\16.0\common\ai\contentsafety\specific\rewrite',
    'HKLM:\SOFTWARE\Policies\Microsoft\office\16.0\common\ai\contentsafety\specific\summarization',
    'HKLM:\SOFTWARE\Policies\Microsoft\office\16.0\common\ai\contentsafety\specific\summarizationwithreferences',
    'HKLM:\SOFTWARE\Policies\Microsoft\office\16.0\common\ai\contentsafety\specific\texttotable'
)
foreach ($p in $officeSafetyPaths) {
    Set-RegDword -Path $p -Name 'disablecontentsafety' -Value 1
}

# -----------------------------------------------------------------------------
# 4.9  Paint AI
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Disabling Paint AI..." -PercentComplete 62
$paintPolicies = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'
Set-RegDword -Path $paintPolicies -Name 'DisableImageCreator'     -Value 1
Set-RegDword -Path $paintPolicies -Name 'DisableCocreator'        -Value 1
Set-RegDword -Path $paintPolicies -Name 'DisableGenerativeFill'   -Value 1
Set-RegDword -Path $paintPolicies -Name 'DisableGenerativeErase'  -Value 1
Set-RegDword -Path $paintPolicies -Name 'DisableRemoveBackground' -Value 1

# -----------------------------------------------------------------------------
# 4.10  Search box, taskbar & notification Copilot surfaces
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Disabling Copilot search/taskbar surfaces..." -PercentComplete 68
Set-RegDword -Path 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'DisableSearchBoxSuggestions'   -Value 1
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowCopilotButton' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarCompanion'  -Value 0
Set-RegDword -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Notifications\Settings' -Name 'AutoOpenCopilotLargeScreens' -Value 0
Set-RegString -Path 'HKCU:\Software\Microsoft\Windows\Shell\BrandedKey' -Name 'BrandedKeyChoiceType' -Value 'Search'
Set-RegString -Path 'HKCU:\Software\Microsoft\Windows\Shell\BrandedKey' -Name 'AppAumid'             -Value ' '
Set-RegString -Path 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\CopilotKey' -Name 'SetCopilotHardwareKey' -Value ' '
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband\AuxilliaryPins' -Name 'CopilotPWAPin' -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband\AuxilliaryPins' -Name 'RecallPin'     -Value 0

# -----------------------------------------------------------------------------
# 4.11  Input personalization / typing data harvesting
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Disabling typing-data harvesting..." -PercentComplete 73
Set-RegDword -Path 'HKCU:\Software\Microsoft\InputPersonalization'                 -Name 'RestrictImplicitInkCollection'  -Value 1
Set-RegDword -Path 'HKCU:\Software\Microsoft\InputPersonalization'                 -Name 'RestrictImplicitTextCollection' -Value 1
Set-RegDword -Path 'HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore' -Name 'HarvestContacts'              -Value 0
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CPSS\Store\InkingAndTypingPersonalization' -Name 'Value' -Value 0

# -----------------------------------------------------------------------------
# 4.12  Background apps, settings sync, CloudContent
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Disabling Copilot background apps & sync..." -PercentComplete 78
foreach ($app in @('Microsoft.Copilot_8wekyb3d8bbwe','Microsoft.MicrosoftOfficeHub_8wekyb3d8bbwe')) {
    Set-RegDword -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\$app" -Name 'DisabledByUser' -Value 1
    Set-RegDword -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\$app" -Name 'Disabled'       -Value 1
    Set-RegDword -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications\$app" -Name 'SleepDisabled'  -Value 1
}
Set-RegDword -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SettingSync\WindowsSettingHandlers' -Name 'A9HomeContentEnabled' -Value 0
Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableConsumerAccountStateContent' -Value 1
Set-RegDword -Path 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData\Microsoft.MicrosoftOfficeHub_8wekyb3d8bbwe\WebViewHostStartupId' -Name 'State' -Value 1

# -----------------------------------------------------------------------------
# 4.13  Feature management (velocity) overrides
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Applying feature-management overrides..." -PercentComplete 82
$velocityDisableIds = @(
    '1853569164','4098520719','929719951',
    '1546588812','203105932','2381287564','3189581453','3552646797',
    '3389499533','4027803789','450471565',
    '2283032206','502943886'
)
foreach ($id in $velocityDisableIds) {
    Set-RegDword -Path "HKLM:\SYSTEM\ControlSet001\Control\FeatureManagement\Overrides\8\$id" -Name 'EnabledState' -Value 1
}
Set-RegDword -Path 'HKLM:\SYSTEM\ControlSet001\Control\FeatureManagement\Overrides\8\1646260367' -Name 'EnabledState' -Value 2

# -----------------------------------------------------------------------------
# 4.14  AI services
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Stopping and disabling all AI services..." -PercentComplete 88
$aiServices = @(
    'WSAIFabricSvc',
    'WorkloadsSessionHost',
    'WorkloadsSessionManager',
    'CoPilotLibraryBroker',
    'AarSvc',
    'IsoEnvBroker',
    'IsolationSession',
    'IsoSessionCore',
    'CopilotService',
    'WindowsCopilot',
    'AIService'
)
foreach ($svc in $aiServices) { Stop-AndDisableService -Name $svc | Out-Null }

# -----------------------------------------------------------------------------
# 4.15  AI processes
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Killing running AI processes..." -PercentComplete 91
Stop-ProcessByName -Names @('WorkloadsSessionHost','WorkloadsSessionManager','CoPilotLibraryBroker','aihost','aimgr','AIXHost')

# -----------------------------------------------------------------------------
# 4.16  AI scheduled tasks
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Disabling AI scheduled tasks..." -PercentComplete 93
$aiTasks = @(
    '\Microsoft\Windows\Windows Copilot\*',
    '\Microsoft\Windows\WindowsAI\*',
    '\Microsoft\Windows\Recall\*'
)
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
    if ($LASTEXITCODE -ne 0) {
        Add-ErrLog "Recall task ($tn) disable failed — may require SYSTEM privileges (psexec -i -s cmd.exe): $result"
    }
}

# -----------------------------------------------------------------------------
# 4.17  AI app packages
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Removing AI app packages..." -PercentComplete 95
$aiPackages = @(
    'Microsoft.Windows.Ai.Copilot.Provider',
    'Microsoft.Copilot',
    'Microsoft.WindowsRecall',
    'Microsoft.BingChat',
    'Microsoft.BingSearch'
)
foreach ($pkg in $aiPackages) {
    Get-AppxPackage -Name $pkg -AllUsers -ErrorAction SilentlyContinue |
        Remove-AppxPackage -AllUsers -ErrorAction SilentlyContinue 2>$null
}

# -----------------------------------------------------------------------------
# 4.18  Apply AI policies to all existing user hives
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Applying AI policies to all user hives..." -PercentComplete 97
$userSidKeys = @(Get-ChildItem 'Registry::HKEY_USERS' -ErrorAction SilentlyContinue |
    Where-Object { $_.PSChildName -like 'S-1-5-21*' })
foreach ($sidKey in $userSidKeys) {
    $sid = $sidKey.PSChildName
    $uRoot = "Registry::HKEY_USERS\$sid"
    Set-RegDword -Path "$uRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband\AuxilliaryPins" -Name 'CopilotPWAPin' -Value 0
    Set-RegDword -Path "$uRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband\AuxilliaryPins" -Name 'RecallPin'     -Value 0
    Set-RegDword -Path "$uRoot\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer"                  -Name 'DisableSearchBoxSuggestions' -Value 1
    Set-RegDword -Path "$uRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"                 -Name 'ShowCopilotButton'           -Value 0
}

# -----------------------------------------------------------------------------
# 4.19  Apply AI policies to Default User hive (new profiles)
# -----------------------------------------------------------------------------
Write-SubProgress -Activity "AI Removal" -Status "Applying AI policies to Default User hive..." -PercentComplete 98
[GC]::Collect()
& reg.exe unload 'HKU\DefaultUser' 2>$null | Out-Null
$defaultUserLoaded = $false
try {
    & reg.exe load 'HKU\DefaultUser' "$env:SystemDrive\Users\Default\NTUSER.DAT" 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { $defaultUserLoaded = $true }
} catch { Add-ErrLog "DefaultUser hive load: $($_.Exception.Message)" }

if ($defaultUserLoaded) {
    $du = 'Registry::HKEY_USERS\DefaultUser'
    Set-RegDword  -Path "$du\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot" -Name 'TurnOffWindowsCopilot'        -Value 1
    Set-RegDword  -Path "$du\SOFTWARE\Policies\Microsoft\Windows\WindowsAI"      -Name 'DisableAIDataAnalysis'        -Value 1
    Set-RegDword  -Path "$du\SOFTWARE\Policies\Microsoft\Windows\WindowsAI"      -Name 'AllowRecallEnablement'        -Value 0
    Set-RegDword  -Path "$du\SOFTWARE\Policies\Microsoft\Windows\WindowsAI"      -Name 'DisableClickToDo'             -Value 1
    Set-RegDword  -Path "$du\SOFTWARE\Policies\Microsoft\Windows\WindowsAI"      -Name 'TurnOffSavingSnapshots'       -Value 1
    Set-RegDword  -Path "$du\SOFTWARE\Policies\Microsoft\Windows\WindowsAI"      -Name 'DisableSettingsAgent'         -Value 1
    Set-RegDword  -Path "$du\SOFTWARE\Policies\Microsoft\Windows\WindowsAI"      -Name 'DisableAgentConnectors'       -Value 1
    Set-RegDword  -Path "$du\SOFTWARE\Policies\Microsoft\Windows\WindowsAI"      -Name 'DisableAgentWorkspaces'       -Value 1
    Set-RegDword  -Path "$du\SOFTWARE\Policies\Microsoft\Windows\WindowsAI"      -Name 'DisableRemoteAgentConnectors' -Value 1
    Set-RegDword  -Path "$du\SOFTWARE\Microsoft\Windows\Shell\Copilot\BingChat"  -Name 'IsUserEligible'               -Value 0
    Set-RegDword  -Path "$du\SOFTWARE\Microsoft\Windows\Shell\Copilot"           -Name 'IsCopilotAvailable'           -Value 0
    Set-RegString -Path "$du\SOFTWARE\Microsoft\Windows\Shell\Copilot"           -Name 'CopilotDisabledReason'        -Value 'FeatureIsDisabled'
    Set-RegString -Path "$du\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone\Microsoft.Copilot_8wekyb3d8bbwe" -Name 'Value' -Value 'Deny'
    Set-RegDword  -Path "$du\Software\Microsoft\Speech_OneCore\Settings\VoiceActivation\UserPreferenceForAllApps" -Name 'AgentActivationEnabled' -Value 0
    Set-RegDword  -Path "$du\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"                         -Name 'ShowCopilotButton'      -Value 0
    Set-RegDword  -Path "$du\Software\Microsoft\input\Settings"                                                  -Name 'InsightsEnabled'        -Value 0
    [GC]::Collect()
    & reg.exe unload 'HKU\DefaultUser' 2>$null | Out-Null
}

Write-SubProgress -Activity "AI Removal" -Status "AI Removal finishing..." -PercentComplete 100
Write-ErrorSummary
Complete-SubProgress -Activity "AI Removal"
Write-OverallProgress -Status "AI Removal complete" -SubPercent 100
Write-ResultOK "AI Removal"

# =============================================================================
# STEP 5 — GAMING OVERLAY FIX (ms-gamingoverlay popup suppression)
# -----------------------------------------------------------------------------
# 5 layers:
#   1. Disable Game DVR (per-user + machine + policy)
#   2. Redirect overlay protocols to a silent no-op (rundll32.exe)
#   3. Remove Game Bar / Xbox overlay packages
#   4. Disable Game Bar scheduled tasks
#   5. Kill Game Bar processes + disable its services
# =============================================================================
$script:CurrentStep = 5
Initialize-ErrorLog
Write-OverallProgress -Status "Gaming Overlay Fix" -SubPercent 0
Write-StepBanner -Step 5 -Total 5 -Title "Gaming Overlay Fix"
Write-ResultInfo "Applying 5-layer suppression for ms-gamingoverlay popups."

# ---------- 5a. Layer 1 — Disable Game DVR ----------
Write-SubProgress -Activity "Gaming Overlay Fix" -Status "Layer 1/5 — Disabling Game DVR..." -PercentComplete 15
Disable-GameDVR

# ---------- 5b. Layer 2 — Redirect protocols to no-op ----------
Write-SubProgress -Activity "Gaming Overlay Fix" -Status "Layer 2/5 — Redirecting overlay protocols to silent no-op..." -PercentComplete 30
Set-OverlayProtocolNoop

# ---------- 5c. Layer 3 — Remove Game Bar / overlay packages ----------
Write-SubProgress -Activity "Gaming Overlay Fix" -Status "Layer 3/5 — Removing Game Bar / overlay packages..." -PercentComplete 50
Remove-GameBarPackages

# ---------- 5d. Layer 4 — Disable Game Bar scheduled tasks ----------
Write-SubProgress -Activity "Gaming Overlay Fix" -Status "Layer 4/5 — Disabling Game Bar scheduled tasks..." -PercentComplete 70
Disable-GameBarTasks

# ---------- 5e. Layer 5 — Kill processes & disable services ----------
Write-SubProgress -Activity "Gaming Overlay Fix" -Status "Layer 5/5 — Killing processes & disabling services..." -PercentComplete 90
Stop-GameBarProcesses
Disable-GameBarServices

Write-SubProgress -Activity "Gaming Overlay Fix" -Status "Gaming Overlay Fix finishing..." -PercentComplete 100
Write-ErrorSummary
Complete-SubProgress -Activity "Gaming Overlay Fix"
Write-OverallProgress -Status "Gaming Overlay Fix complete" -SubPercent 100
Write-ResultOK "Gaming Overlay Fix"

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

$subTxt = "All debloat tasks complete"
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

Write-SummaryRow -Number "01" -Name "AppX Package Removal"     -Status "OK" -Width $innerW
Write-SummaryRow -Number "02" -Name "UI Cleanup"               -Status "OK" -Width $innerW
Write-SummaryRow -Number "03" -Name "Notifications & Suggest." -Status "OK" -Width $innerW
Write-SummaryRow -Number "04" -Name "AI Removal"               -Status "OK" -Width $innerW
Write-SummaryRow -Number "05" -Name "Gaming Overlay Fix"       -Status "OK" -Width $innerW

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
