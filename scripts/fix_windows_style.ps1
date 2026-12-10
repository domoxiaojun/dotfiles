$ErrorActionPreference = 'Stop'

Write-Host "Starting Windows terminal diagnostics..." -ForegroundColor Cyan

# ================================
# 1. Check Nerd Font (Prefer Nerd Fonts v3 Meslo-NF-Mono -> MesloLGS Nerd Font Mono)
# ================================
Write-Host "`n---------- 1. Font Check ----------"
$HasMonoFont = $false
$HasRegularFont = $false
$ScoopDir = if ($env:SCOOP) { $env:SCOOP } else { "$env:USERPROFILE\scoop" }

foreach ($regPath in @('HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts', 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts')) {
    $FontsReg = Get-ItemProperty $regPath -ErrorAction SilentlyContinue
    if ($FontsReg) {
        foreach ($font in $FontsReg.PSObject.Properties) {
            if ($font.Name -like "*Meslo*Nerd*Mono*") { $HasMonoFont = $true }
            elseif ($font.Name -like "*Meslo*Nerd*") { $HasRegularFont = $true }
        }
    }
}

if (-not $HasMonoFont -and ((Test-Path "$env:LOCALAPPDATA\Microsoft\Windows\Fonts\*Meslo*NerdFontMono*") -or (Test-Path "$ScoopDir\apps\Meslo-NF-Mono"))) {
    $HasMonoFont = $true
}
if (-not $HasRegularFont -and ((Test-Path "$env:LOCALAPPDATA\Microsoft\Windows\Fonts\*Meslo*NerdFont-*") -or (Test-Path "$ScoopDir\apps\Meslo-NF"))) {
    $HasRegularFont = $true
}

$FontTargetFace = if ($HasMonoFont) {
    "MesloLGS Nerd Font Mono"
} elseif ($HasRegularFont) {
    "MesloLGS Nerd Font"
} else {
    "MesloLGS Nerd Font Mono"
}

if ($HasMonoFont -or $HasRegularFont) {
    Write-Host "[OK] Meslo Nerd Font is installed (target face: $FontTargetFace)" -ForegroundColor Green
}
else {
    Write-Host "[WARN] Meslo Nerd Font not found" -ForegroundColor Yellow
    Write-Host "   Attempting to install nerd-fonts/Meslo-NF-Mono via Scoop..." -ForegroundColor DarkGray
    if (Get-Command scoop -ErrorAction SilentlyContinue) {
        scoop bucket add nerd-fonts 2>$null
        scoop install nerd-fonts/Meslo-NF-Mono 2>$null
        Write-Host "   Install command executed. Please restart terminal to confirm." -ForegroundColor Cyan
    }
    else {
        Write-Host "   [ERROR] Scoop not installed, cannot auto-fix font." -ForegroundColor Red
    }
}

# ================================
# 2. Check Windows Terminal Config (Store Stable / Preview / Scoop Unpackaged)
# ================================
Write-Host "`n---------- 2. Windows Terminal Config ----------"
$WTCandidates = @()
$StorePaths = Get-ChildItem "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal*\LocalState\settings.json" -ErrorAction SilentlyContinue
if ($StorePaths) { $WTCandidates += $StorePaths }
$UnpackagedPath = "$env:LOCALAPPDATA\Microsoft\Windows Terminal\settings.json"
if (Test-Path $UnpackagedPath) { $WTCandidates += (Get-Item $UnpackagedPath) }

$WT_Settings = $WTCandidates | Sort-Object LastWriteTime -Descending | Select-Object -First 1

if ($WT_Settings) {
    Write-Host "[OK] Config found: $($WT_Settings.FullName)" -ForegroundColor Green
    try {
        # Always read and write explicit UTF-8 without BOM (safe on both PS 5.1 and PS 7)
        $JsonContent = [System.IO.File]::ReadAllText($WT_Settings.FullName, [System.Text.Encoding]::UTF8)
        if ($PSVersionTable.PSVersion.Major -lt 6) {
            # Strip full-line JSONC comments for Windows PowerShell 5.1 ConvertFrom-Json
            $JsonContent = (($JsonContent -split "\r?\n") | Where-Object { $_ -notmatch '^\s*//' }) -join "`n"
        }
        $Json = $JsonContent | ConvertFrom-Json

        $CurrentDefaultFont = $null
        if ($Json.profiles -and $Json.profiles.defaults) {
            if ($Json.profiles.defaults.font) { $CurrentDefaultFont = $Json.profiles.defaults.font.face }
            elseif ($Json.profiles.defaults.face) { $CurrentDefaultFont = $Json.profiles.defaults.face }
        }

        if ($CurrentDefaultFont -eq $FontTargetFace) {
            Write-Host "[OK] Default font configured: $CurrentDefaultFont" -ForegroundColor Green
        }
        else {
            Write-Host "[WARN] Default font mismatch (current: $CurrentDefaultFont, expected: $FontTargetFace)" -ForegroundColor Yellow

            if (-not $Json.profiles) {
                $Json | Add-Member -NotePropertyName "profiles" -NotePropertyValue ([pscustomobject]@{}) -Force
            }
            if (-not $Json.profiles.defaults) {
                $Json.profiles | Add-Member -NotePropertyName "defaults" -NotePropertyValue ([pscustomobject]@{}) -Force
            }
            if (-not $Json.profiles.defaults.font) {
                $Json.profiles.defaults | Add-Member -NotePropertyName "font" -NotePropertyValue ([pscustomobject]@{ "face" = $FontTargetFace }) -Force
            }
            else {
                $Json.profiles.defaults.font | Add-Member -NotePropertyName "face" -NotePropertyValue $FontTargetFace -Force
            }
            $NewJson = $Json | ConvertTo-Json -Depth 100
            [System.IO.File]::WriteAllText($WT_Settings.FullName, $NewJson, [System.Text.UTF8Encoding]::new($false))
            Write-Host "[FIXED] Default font set to $FontTargetFace" -ForegroundColor Green
        }
    }
    catch {
        Write-Host "[ERROR] Failed to parse/modify config: $_" -ForegroundColor Red
    }
}
else {
    Write-Host "[WARN] settings.json not found. Windows Terminal may not be installed." -ForegroundColor Yellow
}

# ================================
# 3. Check PowerShell 7 Profile
# ================================
Write-Host "`n---------- 3. Profile Check ----------"
$TargetProfile = $PROFILE
if ($PSVersionTable.PSVersion.Major -lt 6) {
    $MyDocs = [System.Environment]::GetFolderPath('MyDocuments')
    if ($MyDocs) {
        $TargetProfile = Join-Path $MyDocs "PowerShell\Microsoft.PowerShell_profile.ps1"
    }
}

if (Test-Path $TargetProfile) {
    Write-Host "[OK] Profile exists: $TargetProfile" -ForegroundColor Green
    $Content = [System.IO.File]::ReadAllText($TargetProfile, [System.Text.Encoding]::UTF8)
    if ($Content -match "starship") {
        Write-Host "[OK] Starship init found in profile" -ForegroundColor Green
    }
    else {
        Write-Host "[WARN] Starship init not found in profile" -ForegroundColor Yellow
    }
}
else {
    Write-Host "[ERROR] Profile not found: $TargetProfile" -ForegroundColor Red
    Write-Host "   Attempting to restore from dotfiles..." -ForegroundColor Cyan
    $RepoProfile = Join-Path (Split-Path -Parent $PSScriptRoot) "Documents\PowerShell\Microsoft.PowerShell_profile.ps1"
    $SourceProfile = "$env:USERPROFILE\Documents\PowerShell\Microsoft.PowerShell_profile.ps1"
    $ProfileCandidates = @($RepoProfile, $SourceProfile) | Select-Object -Unique

    $RestoreProfile = $ProfileCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1

    if ($RestoreProfile) {
        New-Item -ItemType Directory -Force -Path (Split-Path $TargetProfile) | Out-Null
        Copy-Item $RestoreProfile $TargetProfile -Force
        Write-Host "[FIXED] Profile restored from: $RestoreProfile" -ForegroundColor Green
    }
    else {
        Write-Host "[ERROR] Cannot find source profile. Run chezmoi apply first." -ForegroundColor Red
    }
}

# ================================
# 4. Summary
# ================================
Write-Host "`n---------- Summary ----------"
Write-Host "[OK] Diagnostics complete! Restart Windows Terminal if fixes were applied." -ForegroundColor Cyan
Write-Host ""
