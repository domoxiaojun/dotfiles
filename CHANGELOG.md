# Changelog

本项目采用 [Keep a Changelog](https://keepachangelog.com/) 格式记录变更。

## [Unreleased]

### Added
- `~/.ssh` 关键 SSH 配置改为 age 加密纳管：`private_dot_ssh/encrypted_config.age`、`private_dot_ssh/private_config.d/*`（20 台主机片段）与 `private_dot_ssh/bin/encrypted_executable_*.age`（DoH ProxyCommand 脚本）；`.chezmoiignore` 由整目录 `.ssh/` 改为仅放行 config/config.d/bin，私钥、`known_hosts`、`authorized_keys` 等继续忽略，缺 age 私钥时与 `models.json` 一并跳过
- `~/.ssh/config` 与 `~/.ssh/bin/ssh-doh-proxy.sh` 去除硬编码 `/Users/kkl`：ProxyCommand 改用 `~/.ssh/bin/...`（`%d` 不被 ProxyCommand 支持），脚本改用 `${HOME}`
- `age` 加密集成 + Bitwarden (`rbw`) 自动拉取钩子（`scripts/ensure-age-key.sh`，挂载为 `hooks.read-source-state.pre`）：老机器零开销秒退，新机器交互引导自托管/官方 Bitwarden 登录并自动恢复 `~/.config/chezmoi/key.txt`；配合 `.chezmoiignore` 在缺少私钥时自动跳过加密文件，彻底避免首轮 `init --apply` 与 CI 死锁
- Pi & CortexKit 完整配置纳管：`dot_pi/agent/`（含 `age` 加密的 `encrypted_models.json.age`、扩展配置、本地 `.ts` 扩展及自动补丁脚本）、`private_dot_config/cortexkit/`（`aft.jsonc`、`magic-context.jsonc`）以及 `run_onchange_after_90-install-pi-packages.sh.tmpl` 自动装包脚本
- 全局 `.gitignore_global` 并在 `dot_gitconfig.tmpl` 配置 `core.excludesfile`
- Tmux 扩展按键转发（`extended-keys` / `csi-u`，适配 Pi / Claude Code 等 TUI 工具的 `Shift+Enter` / `Alt+Enter`）
- `.chezmoitemplates/shell-aliases` 新增 Git 极简别名（`g`/`ga`/`gcm`/`gl`/`gm`/`gp`/`gst`）与防误删 `rm='trash'`（zsh/bash 共享）；`dot_zshrc.tmpl` 新增 `typeset -U path PATH` 去重
- `.chezmoidata/tools.yaml` 新增 `age`、`rbw`、`zsh-fast-syntax-highlighting`
- `chezmoi-check` 工具（部署到 `~/.local/bin/`）：检测被本地手改、`chezmoi apply` 会静默覆盖的文件，识别安装器自动追加的块，并支持一键搬进 `~/.zshrc.local`；同时检查 `.zshrc.local` 中失效的 `source` 路径。无 TTY 时降级为只报告，退出码 0/1 便于脚本判断
- `~/.zshrc.local` 钩子：`.zshrc` 末尾加载该文件，不纳入 chezmoi 管理，供安装器追加的内容长期存放
- Bitwarden SSH agent 配置收进 `dot_zshrc.tmpl` 的 macOS 段（此前只在本机 `~/.zshrc` 里，apply 会覆盖导致 `SSH_AUTH_SOCK` 丢失）
- CI 的 shellcheck 覆盖 `dot_local/bin/` 下的纯 shell 脚本（此前只检查 `*.sh.tmpl` 渲染结果）
- fzf 体验：Catppuccin Mocha 配色、Ctrl+T 用 bat 预览文件 / Alt+C 用 lsd 树状预览目录、Ctrl+R 长命令可展开；后端优先用 fd（尊重 `.gitignore`，比 find 快），并兼容 Ubuntu 的 fdfind / batcat 命令名
- bat 配置 `.config/bat/config`：模板在 apply 时探测本机 bat 是否内置 Catppuccin（bat ≥ 0.25）再决定是否写入 `--theme`，旧版 bat 上不会每次 cat 都打印 "Unknown theme" 警告
- btop 配置与 Catppuccin Mocha 主题：btop 内置主题不含 Catppuccin，主题文件随仓库部署；`btop.conf` 用 chezmoi 的 `create_` 前缀（btop 退出会回写完整配置，持续管理会让 `chezmoi diff` 永远有差异）
- delta 显式指定 `syntax-theme = "Catppuccin Mocha"`，git diff 配色与 bat 统一
- zsh 补全增强：大小写不敏感与中划线/下划线互通、方向键菜单选择、候选项按 LS_COLORS 上色（macOS 无 dircolors，补了兜底配色否则该项静默失效）、分组标题、补全结果缓存
- zsh 目录栈：`AUTO_CD` / `AUTO_PUSHD` + `d` 别名（`dirs -v`），配合 `cd -<数字>` 快速跳回
- bash 交互增强：`HISTTIMEFORMAT` 历史时间戳（对齐 zsh 的 EXTENDED_HISTORY）、`checkwinsize` / `globstar` / `autocd` / `cdspell`
- `.chezmoitemplates/bash-config` 共享模板：bash 配置主体抽出，同时部署到 `~/.bash_aliases`（Debian/Ubuntu 默认 bashrc 加载）与 `~/.bashrc.d/10-dotfiles.sh`（Fedora/RHEL 默认 bashrc 加载），带 `__DOTFILES_BASH_LOADED` 双重加载防护
- Windows 安装脚本嵌入 PowerShell profile 的 sha256（profile 内容变更时 run_onchange 重跑，重新同步 Documents 重定向位置）
- CI 增加仓库内非模板 `.ps1`（Documents/、scripts/）的 PowerShell 解析检查
- starship 补回 `$cmd_duration` 模块（自定义 format 会关闭默认模块），命令超 2s 显示耗时
- LICENSE / .editorconfig / .gitattributes / CHANGELOG.md 项目元数据
- shell-tools-init 跨 shell 共享模板（提取 starship/fzf/zoxide/aliases 等共享逻辑）
- dot_zprofile.tmpl（macOS 登录 shell 加载 brew shellenv）
- gh (GitHub CLI) 加入工具清单
- shell history 配置（HISTSIZE / SHARE_HISTORY 等）
- export EDITOR 智能选择（nvim > vim > vi）
- gitconfig 加 git aliases (co/br/st/lg/...) + diff.algorithm + blame.coloring
- gitconfig Windows editor 智能选择 (code -w > nvim > vim > notepad)
- starship/zoxide/fzf init 输出缓存（按 binary mtime 失效，shell 启动加速）
- CI 加 shellcheck / yamllint / 语法检查 / 配置加载验证
- tmux TPM 未装时友好提示

### Removed
- 移除 `@cortexkit/aft-pi`（AFT）Pi 插件及其全部配置/脚本/数据：`private_dot_config/cortexkit/aft.jsonc`、`dot_pi/agent/scripts/patch-aft-pi.mjs`、`modify_settings.json` / `patch-all.mjs` / `test.yml` 中的引用，以及本机 `~/.cache/aft`（1.0G）与 `~/.local/share/cortexkit/aft`（13G）；上游 0.73.0 callgraph 解析在 magpie 仓库上内存失控并写 12G 溢写文件，导致整机卡死

### Fixed
- 修复 Pi Sumpter `models.json` 中 `thinkingLevelMap` 手写漂移（如 `deepseek-v4.1-flash` 误开 7 级、`claude-opus-5-5-high`/`hy4` 虚标、`codex-auto-review` 漏掉 `max`）：
  - 新增本地 Pi 扩展 `dot_pi/agent/extensions/sumpter-models.ts`（含 `/sumpter-models` 命令）：零阻塞读取 `models.json` 与独立缓存 `~/.pi/agent/sumpter-models-cache.json`，在 `refreshModels` 时自动从 Sumpter `/v1/models` 的 `reasoning_levels` 生成精确 `thinkingLevelMap`，同时严格保留 `models.json` 中策划的模型清单、分模型 `api`、`contextWindow`、`maxTokens`、`cost.tiers` 与 `compat`
  - 重加密更新 `dot_pi/agent/encrypted_models.json.age`：移除 `Sumpter.models[]` 中硬编码的 `thinkingLevelMap`，并为 `/v1/models` 漏报思考能力的 `qwen4` 在 `modelOverrides` 中显式锁定可用思考级别（含 `minimal: null`）
- `dot_pi/agent/scripts/patch-pi-magic-context.mjs`：为 models-dev 窗口/限额模块的 `modelKeyLookupOrder(providerID, modelID)` 补上路由分组感知补丁（模型族按 `-`/`:` 回溯、剥离路由分组前缀、补 `provider/*` 通配），修复 `output_reserve` 对 `Sumpter/*` 与 `agent/*` 等路由模型命中不到族级配置的问题；`extractFunction` 改为先消费 `//` 与 `/* */` 注释，避免注释里的斜杠被误判为正则起始而吞掉函数闭合大括号
- 全仓跨平台审计修复（Linux / Starship / Pi 补丁 / CI / 文档）：
  - `.chezmoiscripts/run_onchange_linux_install-packages.sh.tmpl`（v3.2.0）：修复 `fx` 下载 URL 404 死链改为裸二进制 `fx_linux_${ARCH_SUFFIX}`；无桌面服务器/容器跳过 Ghostty COPR、Ghostty 与 Nerd Font 安装；Ubuntu `apt` 补齐 `gnupg` 并为 `gh`/`glow` 源配置增加容错避免 `set -e` 中断；`zsh` 插件改为按文件路径判重；收尾补充二次 `chezmoi apply` 提示
  - `.chezmoitemplates/shell-tools-init`：`fzf` 初始化缓存兼容 Ubuntu 22.04/24.04 等旧版 `fzf < 0.48`（`--bash`/`--zsh` 失败时自动回退发行版自带 `completion` + `key-bindings` 脚本）
  - `.chezmoitemplates/bash-config`：末尾新增 `~/.bashrc.local` 本机专属配置钩子，实现 macOS / Linux / Windows 三端对称
  - `private_dot_config/starship.toml`（由 `starship.toml.tmpl` 转为静态文件）：恢复 `git_branch`/`python`/`lua`/`nodejs`/`rust`/`golang`/`java`/`docker_context` 8 处丢失为空格的官方 Nerd Font v3 图标
  - `dot_pi/agent/scripts/patch-pi-magic-context.mjs` & `run_onchange_after_90-install-pi-packages.sh.tmpl`：识别 `@cortexkit/pi-magic-context >= 0.49.127` 上游原生 `piFitMessageBytesPricingImages()` 并干净跳过，消除 `chezmoi apply` / `pi update` 红字报错；将 5 个 `patch-*.mjs` 哈希全部纳入 `run_onchange` 触发源
  - `.github/workflows/test.yml`：渲染产物保留目录层级防止 `bat/config.tmpl` 与 `ghostty/config.tmpl` 撞名互覆；补齐 `macos-latest` 专属脚本 `shellcheck` 与 `dot_bash_aliases` 检查；新增 `.mjs` / JSON / JSONC / TOML 静态语法校验
  - `README.md` & `CLAUDE.md`：Ubuntu 一键安装补齐 `-b "$HOME/.local/bin"` 与二次 `chezmoi apply` 指引，修正 `chezmoi add` 示例与 Tmux 分屏方向描述
- macOS 新装 / 更新 / 兼容性全面加固：
  - `.chezmoi.yaml.tmpl` & `dot_pi/agent/modify_settings.json`：跳过全新 macOS 未装 Xcode CLT 时的 `/usr/bin/git` 与 `/usr/bin/python3` xcrun 占位桩，消除首次 `chezmoi init --apply` 弹窗崩溃；`README.md` macOS 一键安装命令改用 `-b "$HOME/.local/bin"` 并补全二次 `chezmoi apply` 指引
  - `dot_zshrc.tmpl`：修复 `[[ -n ~/.zcompdump(#qN.mh+24) ]]` 在 `[[ ... ]]` 内不展开通配符导致 24h `compinit` 缓存彻底失效的 Bug（改用数组通配，启动跳过全量 `compinit` 提速 ~200ms）；非登录交互式 shell 下自动零子进程补齐 Homebrew `PATH` 与 `share/zsh/site-functions` 补全目录；将 `zsh-fast-syntax-highlighting` 移至文件末尾以确保包裹 `fzf` 等所有 `zle` widget；`bash5` 别名增加可执行文件存在性检查
  - `run_onchange_darwin_install-packages.sh.tmpl`（v3.2.0）：将 `brew shellenv` 探测前置到安装检查前避免误重装，设置 `HOMEBREW_NO_AUTO_UPDATE=1` 提速批量装包，跳过 `/Applications/Ghostty.app` 已有安装，收尾提示二次 `chezmoi apply` 激活 `delta`/`bat`/`gh`/`rbw`
  - `.chezmoitemplates/shell-aliases`：macOS 上用 `_macos_trash_rm()` + `alias rm='_macos_trash_rm'` 包装内置 `/usr/bin/trash`，既完整兼容 `rm -rf`/`rm -f`/`rm -- -file`，又保留 `\rm` 永久删除且不劫持 `autoload -Uz`/插件内部函数
  - `dot_tmux.conf.tmpl` & `tools.yaml`：`if-shell` 补齐 Apple Silicon/Intel Homebrew `PATH` 并为 `tmux-thumbs.tmux` 补充文件存在守护；macOS 停装互斥冗余的 `zsh-syntax-highlighting`（仅装 `zsh-fast-syntax-highlighting`）
- Windows 全面适配加固（`run_onchange_windows_install-packages.ps1.tmpl` v3.3.0 / `scripts/fix_windows_style.ps1` / `Documents/PowerShell/Microsoft.PowerShell_profile.ps1` / `dot_gitconfig.tmpl` / `yazi.toml` / `tools.yaml`）：
  - 消除 PS 7+ 专属语法（`??`、`?:`）与 PS 5.1 向 `pwsh.exe -Command` 传参的嵌套双引号问题，并在渲染出的 Windows 安装脚本首字节注入 UTF-8 BOM；修复 CI 渲染目录跨 MSYS2/PowerShell 不一致导致漏检的问题（统一 `$RUNNER_TEMP/rendered` 并强制断言命中），确保 `pwsh 7` 与 `powershell.exe 5.1` 真实解析渲染产物
  - 统一安装 `nerd-fonts/Meslo-NF-Mono` 对应 `MesloLGS Nerd Font Mono`（与 macOS Ghostty 一致），补齐 `HKCU:` 字体注册表检测，兼容 `Meslo-NF` 存量字体与企业 GPO 下的 `Set-ExecutionPolicy`
  - `dot_gitconfig.tmpl` 末尾新增 `[include] path = ~/.gitconfig.local` 并为 `gh` 凭据助手路径补齐单引号转义；Windows Scoop `safe.directory` 改写至 `~/.gitconfig.local` 彻底消除 `~/.gitconfig` 漂移
  - 安装 `PSFzf` 与 `PSReadLine 2.3+` 时优先委托刚装好的 `pwsh` 进程执行，确保模块落入 PowerShell 7 目录并避开 PS 5.1 `-NonInteractive` 下的 NuGet/TLS 1.2 阻塞
  - 兼容以管理员权限首次安装 Scoop（自动传 `-RunAsAdmin`）、落实 `tools.yaml` 的 `bucket` 字段（`age` 标明 `extras`）、兼容 Windows Terminal 商店版/Preview/解包版路径与 JSONC 注释、用 `Add-Member -Force` 安全写入 `defaultProfile` 并强制 UTF-8 无 BOM 读写
  - PowerShell Profile 对齐 Unix 体验：用 `Remove-Item Alias:\... -Force` 清除 `ls`/`cat`/`md`/`gcm` 内置别名遮蔽、单行化 `FZF_DEFAULT_OPTS` 避免 CRLF 污染、`PSFzf` 开启 `-EnableFd:$true`、`starship`/`zoxide` 缓存追踪 Scoop `.shim` 真实二进制时间戳、`BAT_CONFIG_PATH` & `YAZI_CONFIG_HOME` 共享配置、新增 `~/.profile.local.ps1` 本机扩展钩子
  - `private_dot_config/yazi/yazi.toml` `[opener]` 升级为 Yazi 26+ 官方 `%s`/`%s1` 语法（消除 Windows 下双重引号问题），`theme.toml` 同步 `[mgr]` 段名
- `dot_pi/agent/modify_settings.json`：将静态 `settings.json` 改为 `chezmoi` `modify_` 合并脚本，仓库统一托管 `packages`/`skills`/`modelThinkingLevels`/功能开关，同时保留本机 Pi 动态写入的 `extensionChangelogVersions` 等运行时字段，彻底消除 `chezmoi status` 与 `chezmoi-check` 的常态漂移
- `run_onchange_after_90-install-pi-packages.sh.tmpl`：判断已安装 npm 扩展目录时自动剥离 `@version` 版本号后缀，兼容锁版本写法
- `.chezmoiignore` & `private_dot_config/ghostty/config.tmpl`：Windows 平台补齐忽略 `.config/yazi/`、`.config/cortexkit/`、`.pi/`；移除 Ghostty 旧版 `shift+enter=text:\n` 降级映射以完整保留 CSI-u `Shift+Enter` 事件转发
- `.github/workflows/test.yml`：升级至 `actions/checkout@v5`（Node 24 运行时，消除 Node 20 弃用告警），并将 `modify_settings.json` 纳入 `bash -n` 与阻断式 `shellcheck`；移除已完成的历史临时文件 `todos.md`
- `run_onchange_darwin_install-packages.sh.tmpl`（v3.1.0）：全新 Mac 装完 Homebrew 后立即 `eval brew shellenv` 避免找不到 `brew`；将 `tools.yaml` 中 `ghostty.brew` 留空，统一由下方 `install_cask ghostty` 安装，消除重复以 formula 尝试安装的问题
- `dot_gitconfig.tmpl`：通过 `lookPath "gh"` 条件生成 GitHub / Gist 的 `gh auth git-credential` 配置，消除本机 `chezmoi-check` 对 `.gitconfig` 的常态漂移告警

### Changed
- `.chezmoitemplates/shell-tools-init`：macOS 上将 `~/.local/bin` 改为追加到 `PATH` 末尾以保持 Homebrew 优先（避免 `~/.local/bin` 里 uv/WorkBuddy 遗留的 `python*` 遮蔽 `brew` 命令），Linux/Windows 保持前置；同步收编 12-20 本机手改 `~/.zshrc` 造成的漂移
- Pi / CortexKit 配置同步到本机最新状态：
  - 新增 `Sumpter/kimi-k3.2-flash`（Kimi K3.2 Flash，1M 上下文 / 128k 输出，支持 reasoning 与图片输入）
  - 新增 `Sumpter/agent/gpt-6.3-astra`（GPT-6.3 Astra (Agent)，922k 上下文 / 128k 输出，支持 reasoning 与图片输入）
  - `dot_pi/agent/advisor.json`：`advisorToolsEnabled` 关闭（对齐本机 Pi UI 改动）
  - `dot_pi/agent/advisor.json`：advisor 改回 `Sumpter/gemini-4-carbon`，fallback 升至 `Sumpter/gpt-6.3-astra`
  - `dot_pi/agent/modify_settings.json`：新增 `npm:pi-codeblocks`；`modelThinkingLevels` 对齐 `Sumpter/*` 与 `google-ai-ultra/*` 当前模型清单（新增 `gpt-6.3-astra`/`qwen4`/`hy4`/`hy4flash-free` 等并修正若干档位）；`defaultProvider`/`defaultModel`/`defaultThinkingLevel` 显式写入 `Sumpter/deepseek-v4.1-flash` + `high`；关闭 `cacheWarming`（idle → off）及对应通知
  - `private_dot_config/cortexkit/magic-context.jsonc`：`execute_threshold_percentage` 32 → 45，`execute_threshold_tokens` 改为 450k/380k/420k/200k 口径并补 `gpt-6.3`/`qwen4`/`hy4`/`hy4flash`；historian/dreamer 固定 `thinking_level`（`medium`/`low`）并关闭 dreamer 的 `compress-cues` 定时；`embedding` 本地模型改为 `Xenova/bge-small-zh-v1.5`（`q8`）；`cache_ttl` 补 `codex`/`qwen4`/`hy4`/`hy4flash`/`claude`/`gemini`
  - `dot_pi/agent/web-search.json`、`dot_pi/agent/extensions/pi-automode/config.json`：provider 前缀 `kekulv/*` → `Sumpter/*`
- Linux 安装脚本改为遍历 `.chezmoidata/tools.yaml`（`apt`/`dnf`/`apt_cmd` 字段首次真正生效，与 darwin/windows 一致）；yaml 变更即触发脚本重跑；`install_pkg` 增加 alt_command 参数与 `-` 空值哨兵
- `install_deb_from_release` 版本号改经 `releases/latest` 的 302 重定向获取，避开 GitHub API 匿名限流（60 次/小时）
- gitconfig 的 delta 检测改为模板内 `lookPath`：配置数据只在 init 时渲染并冻结，文件模板每次 apply 重新求值，首装装完 delta 后再 apply 一次即自愈
- `.chezmoi.yaml.tmpl` 精简为仅保留模板真正消费的 `git.user`，移除死数据（`tools.*` / `system.*` / `shell.starship.enabled` / `git.delta.*` / 顶层 name+email）；Windows interpreters 加 `-NoProfile -NonInteractive`
- CI shellcheck 由 `|| true` 改为阻断式（跳过跨平台渲染出的空文件）
- tools.yaml 中 gh 的 `apt` 字段置空：Ubuntu 统一走 cli/cli 官方源（universe 版本偏旧）
- zshrc 复用 `.zprofile` 导出的 `HOMEBREW_PREFIX`，避免每次启动派生 brew 子进程
- 安装脚本第三方脚本的安全提示改为直述校验方法（原 `DOTFILES_VERIFY` 提示与实现不符）

### Fixed
- ghostty `scrollback-limit` 10000 → 1000000000：该项单位是**字节**不是行数（ghostty 默认 10000000 = 10MB），原值 10KB 形同没有回滚缓冲
- ghostty `shell-integration-features` 补 `ssh-env,ssh-terminfo`：ssh 到远端时传递终端环境并安装 terminfo，避免远端不认识 `xterm-ghostty`
- ghostty 配置里 `copy-on-select` 的注释错位（原注释描述的是下一行的 `clipboard-trim-trailing-spaces`）
- Fedora/RHEL 上 bash 配置完全不生效：其默认 `~/.bashrc` 不加载 `~/.bash_aliases`，改为同时部署 `~/.bashrc.d/10-dotfiles.sh`
- tmux-resurrect 默认保存键 `prefix + Ctrl-s` 与 `bind C-s send-prefix` 冲突（TPM 在配置末尾运行，插件绑定覆盖了前面的 bind），保存键改为 `prefix + S`
- compinit 走全量检查分支后 `touch` dump 文件：dump 内容未变时 compinit 不重写文件，导致超过 24h 后每次启动都走慢路径
- shell-tools-init 中 `__DOTFILES_SHELL=sh` 未加引号被 shellcheck 判为 SC2209
- tmux `status-left-length` / `status-right-length` 重复设置清理
- gitconfig `wip` alias 注释与实际行为不符
- ZSH_AUTOSUGGEST_STRATEGY/HIGHLIGHT_STYLE 配置位置错位（之前在 plugin source 之后，配置实际不生效）
- LANG/LC_ALL 强制覆盖系统 locale 改为 fallback 模式
- tmux status-interval 1s → 5s（CPU 唤醒过频）

### Removed
- 废弃文件 .chezmoidata.yaml（早期遗留，现使用 .chezmoidata/tools.yaml 目录）

## [0.4.0] - 2026-05-01

### Added
- 工具清单数据化（.chezmoidata/tools.yaml 集中管理）
- vim 跨平台最小配置（dot_vimrc.tmpl）
- GitHub Actions CI（跨平台 chezmoi 模板渲染校验）
- zoxide 集成（智能 cd）
- fzf shell 集成（Ctrl+R / Ctrl+T / Alt+C 快捷键）
- PowerShell PSFzf 模块支持
- gitconfig 现代化：zdiff3、rerere、autosquash、autoStash、prune、autoSetupRemote
- chezmoiignore 默认忽略 .ssh / .gnupg

### Changed
- Linux 安装脚本重构：提取 install_pkg / install_deb_from_release 函数（393 → 270 行）
- macOS 安装脚本：brew list 一次拉到 set，避免每包重复 grep
- Windows 安装报告：去除 ASCII 框（中文宽度对不齐），改竖向列表
- PowerShell PATH 注入：从 profile 每次循环改为安装脚本一次性写入用户 PATH
- compinit 改用 24h 缓存检查（启动加速 ~50%）
- git user 交互改为 promptStringOnce + promptChoiceOnce 菜单模式

### Fixed
- git user 交互失效（首次 init 写入占位符后，后续 init 永远跳过菜单）
- yazi v25.x 兼容性（[mgr]/[pick] 段名 + create_title 数组化 + previewers url 字段）
- Windows fix_windows_style.ps1 的 Set-Content 编码（改用 .NET API 写 UTF-8 无 BOM）
- Linux 安装脚本 apt 索引未更新导致后续安装 404
- Nerd Font 解压污染 ~/.local/share/fonts 根目录（改解压到 Meslo/ 子目录）
- tmux terminal-overrides 通配（覆盖 tmux-256color 和 xterm-256color）

## [0.3.0] - 2026-04-15

### Added
- PowerShell Profile 同步（处理 Documents 重定向）

### Fixed
- Scoop safe.directory 和路径检测
- 跨平台安装脚本可靠性问题
- Windows 平台兼容性

## [0.2.0] - 2026-04-14

### Changed
- 项目全面优化和问题修复

## [0.1.0] - 2026-02-05

### Added
- 项目首版：跨平台 dotfiles（macOS/Linux/Windows）
- chezmoi 模板化配置：zsh / bash / PowerShell / tmux / git / starship / yazi / ghostty
