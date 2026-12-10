# =========================
# PowerShell 7 Profile - Domo's Dotfiles
# 由 chezmoi 管理，功能对标 .zshrc
# =========================


# =========================
# Locale / Encoding & 跨平台配置路径共享
# =========================
$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

# 让 Windows 上的 bat / delta / yazi 直接复用 ~/.config 下的 Catppuccin Mocha 配置
if (-not $env:BAT_CONFIG_PATH) {
    $env:BAT_CONFIG_PATH = Join-Path $env:USERPROFILE '.config\bat\config'
}
if (-not $env:YAZI_CONFIG_HOME) {
    $env:YAZI_CONFIG_HOME = Join-Path $env:USERPROFILE '.config\yazi'
}


# =========================
# PATH 扩展（前置执行，确保后续工具探测能命中 ~/.local/bin 与 ~/bin）
# =========================
$ExtraPaths = @(
    "$env:USERPROFILE\bin",
    "$env:USERPROFILE\.local\bin"
)
$pathsToAdd = $ExtraPaths | Where-Object { (Test-Path $_) -and ($env:PATH -notlike "*$_*") }
if ($pathsToAdd) {
    $env:PATH = "$($pathsToAdd -join ';');$env:PATH"
}


# =========================
# PSReadLine (自动补全和语法高亮，需要 2.3+ 才支持 ListView 预测)
# =========================
if (Get-Module -ListAvailable -Name PSReadLine) {
    try {
        Set-PSReadLineOption -PredictionSource History
        Set-PSReadLineOption -PredictionViewStyle ListView
        Set-PSReadLineOption -EditMode Windows
        Set-PSReadLineOption -HistorySearchCursorMovesToEnd
        Set-PSReadLineOption -MaximumHistoryCount 4096
        Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
        Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
        Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete
    } catch {
        # PSReadLine 版本过旧不支持某些选项，忽略错误
    }
}


# =========================
# fzf 默认行为（Catppuccin Mocha 配色 / fd 后端 / bat & lsd 预览）
# 必须在 PSFzf 加载前设置环境变量；用数组 -join ' ' 避免 .ps1 CRLF 把 \r 带入参数
# =========================
$HasFd = [bool](Get-Command fd -ErrorAction SilentlyContinue)
if (Get-Command fzf -ErrorAction SilentlyContinue) {
    $env:FZF_DEFAULT_OPTS = @(
        '--height 60% --layout=reverse --border=rounded --info=inline',
        '--color=bg+:#313244,bg:#1e1e2e,spinner:#f5e0dc,hl:#f38ba8',
        '--color=fg:#cdd6f4,header:#f38ba8,info:#cba6f7,pointer:#f5e0dc',
        '--color=marker:#b4befe,fg+:#cdd6f4,prompt:#cba6f7,hl+:#f38ba8'
    ) -join ' '

    if ($HasFd) {
        $env:FZF_DEFAULT_COMMAND = 'fd --type f --hidden --follow --exclude .git'
        $env:FZF_CTRL_T_COMMAND  = $env:FZF_DEFAULT_COMMAND
        $env:FZF_ALT_C_COMMAND   = 'fd --type d --hidden --follow --exclude .git'
    }

    if (Get-Command bat -ErrorAction SilentlyContinue) {
        $env:FZF_CTRL_T_OPTS = '--preview "bat --color=always --style=numbers --line-range=:200 {}" --preview-window=right:60%:wrap'
    }

    if (Get-Command lsd -ErrorAction SilentlyContinue) {
        $env:FZF_ALT_C_OPTS = '--preview "lsd --tree --depth 2 --color=always {}" --preview-window=right:50%'
    }

    $env:FZF_CTRL_R_OPTS = '--preview "echo {}" --preview-window=down:3:hidden:wrap --bind "?:toggle-preview"'
}


# =========================
# PSFzf - fzf 集成（Ctrl+R 历史 / Ctrl+T 文件 / Alt+C 目录跳转）
# =========================
if (Get-Module -ListAvailable PSFzf) {
    try {
        Import-Module PSFzf
        $psFzfParams = @{
            PSReadlineChordProvider       = 'Ctrl+t'
            PSReadlineChordReverseHistory = 'Ctrl+r'
            PSReadlineChordSetLocation    = 'Alt+c'
        }
        if ($HasFd) { $psFzfParams['EnableFd'] = $true }
        Set-PsFzfOption @psFzfParams
    } catch {
        # PSFzf 加载失败不影响其他功能
    }
}


# =========================
# 工具 init 缓存（追踪 Scoop .shim 指向的真实二进制时间戳，免除每次新开标签页的子进程开销）
# =========================
function Invoke-DotfilesCachedInit {
    param(
        [Parameter(Mandatory = $true)][string]$Tool,
        [Parameter(Mandatory = $true)][string[]]$InitArgs,
        [Parameter(Mandatory = $true)][string]$CacheFile
    )
    $cmd = Get-Command $Tool -ErrorAction SilentlyContinue
    if (-not $cmd -or -not $cmd.Source) { return }
    try {
        $binPath = $cmd.Source
        # Scoop 升级通常不重写 shims\*.exe，优先追踪旁边 .shim 文件里的真实二进制路径
        $shimFile = [System.IO.Path]::ChangeExtension($binPath, '.shim')
        if (Test-Path -LiteralPath $shimFile) {
            $shimLine = Get-Content -LiteralPath $shimFile -ErrorAction SilentlyContinue |
                Where-Object { $_ -match '^\s*path\s*=\s*(.+)$' } | Select-Object -First 1
            if ($shimLine -and ($shimLine -match '^\s*path\s*=\s*"?([^"]+)"?\s*$')) {
                $realBin = $Matches[1].Trim()
                if (Test-Path -LiteralPath $realBin) { $binPath = $realBin }
            }
        }
        $binTime = (Get-Item -LiteralPath $binPath).LastWriteTimeUtc
        $needRefresh = (-not (Test-Path -LiteralPath $CacheFile)) -or
                       ((Get-Item -LiteralPath $CacheFile).LastWriteTimeUtc -lt $binTime) -or
                       ((Get-Item -LiteralPath $CacheFile).Length -eq 0)
        if ($needRefresh) {
            $cacheDir = Split-Path -Parent $CacheFile
            if (-not (Test-Path -LiteralPath $cacheDir)) {
                New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null
            }
            $scriptText = (& $cmd.Source @InitArgs 2>$null | Out-String)
            if ($scriptText -and $scriptText.Trim().Length -gt 0) {
                [System.IO.File]::WriteAllText($CacheFile, $scriptText, [System.Text.UTF8Encoding]::new($false))
            }
        }
        if (Test-Path -LiteralPath $CacheFile) {
            . $CacheFile
        }
    } catch {
        # 缓存异常时回退为直接内存初始化，绝不阻塞终端启动
        try { Invoke-Expression (& $cmd.Source @InitArgs | Out-String) } catch { }
    }
}

$DotfilesCacheDir = if ($env:LOCALAPPDATA) {
    Join-Path $env:LOCALAPPDATA 'chezmoi-cache'
} else {
    Join-Path $env:USERPROFILE '.cache\powershell'
}

# Starship Prompt (starship init powershell --print-full-init)
Invoke-DotfilesCachedInit -Tool 'starship' -InitArgs @('init', 'powershell', '--print-full-init') -CacheFile (Join-Path $DotfilesCacheDir 'starship-init.ps1')

# zoxide（智能 cd，'z foo' 跳到含 foo 的常用目录）
Invoke-DotfilesCachedInit -Tool 'zoxide' -InitArgs @('init', 'powershell') -CacheFile (Join-Path $DotfilesCacheDir 'zoxide-init.ps1')


# =========================
# EDITOR 智能选择（code --wait > nvim > vim > notepad）
# =========================
if (-not $env:EDITOR) {
    if (Get-Command code -ErrorAction SilentlyContinue) {
        $env:EDITOR = 'code --wait'
    } elseif (Get-Command nvim -ErrorAction SilentlyContinue) {
        $env:EDITOR = 'nvim'
    } elseif (Get-Command vim -ErrorAction SilentlyContinue) {
        $env:EDITOR = 'vim'
    } else {
        $env:EDITOR = 'notepad'
    }
    $env:VISUAL = $env:EDITOR
}


# =========================
# 别名 - 终端美化工具 & Git 快捷命令
# 注：使用 Remove-Item Alias:\<name> -Force 兼容 PS 5.1 / 7 并清除 ReadOnly/AllScope 内置别名遮蔽
# =========================

# lsd - 彩色 ls（带图标和文件类型）
if (Get-Command lsd -ErrorAction SilentlyContinue) {
    Remove-Item Alias:\ls -Force -ErrorAction SilentlyContinue
    function ls { lsd @args }
    function ll { lsd -l @args }
    function la { lsd -la @args }
    function lt { lsd --tree @args }
}

# bat - 彩色 cat（语法高亮）
if (Get-Command bat -ErrorAction SilentlyContinue) {
    Remove-Item Alias:\cat -Force -ErrorAction SilentlyContinue
    function cat { bat --style=plain --paging=never @args }
    function catt { bat --paging=never @args }
    function batp { bat @args }
}

# glow - Markdown 渲染（清除 Windows 内置 AllScope 别名 md=mkdir；建目录仍用 mkdir）
if (Get-Command glow -ErrorAction SilentlyContinue) {
    Remove-Item Alias:\md -Force -ErrorAction SilentlyContinue
    function md { glow @args }
}

# btop - 系统监控（替代 top/htop）
if (Get-Command btop -ErrorAction SilentlyContinue) {
    function top { btop @args }
}

# Git 快捷命令（清除内置 ReadOnly 别名 gcm=Get-Command，保留 gl=Get-Location / gp=Get-ItemProperty / gm=Get-Member 不覆盖；
# 如需覆盖 gl/gp/gm 可在 ~/.profile.local.ps1 中自行 Remove-Item Alias:\... -Force 后重定义）
if (Get-Command git -ErrorAction SilentlyContinue) {
    Remove-Item Alias:\gcm -Force -ErrorAction SilentlyContinue
    function g   { git @args }
    function ga  { git add @args }
    function gcm { git commit -m @args }
    function gst { git status @args }
}


# =========================
# 本机专属扩展钩子（不纳入 chezmoi，等价于 Unix 的 ~/.zshrc.local）
# =========================
$LocalProfile = Join-Path $env:USERPROFILE '.profile.local.ps1'
if (Test-Path -LiteralPath $LocalProfile) {
    . $LocalProfile
}
