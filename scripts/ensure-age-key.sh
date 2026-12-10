#!/usr/bin/env bash
# ============================================================
# chezmoi read-source-state.pre hook
# - 老机器（已有 ~/.config/chezmoi/key.txt）：O(1) 秒退，零开销、无需解锁 Bitwarden
# - CI / 只读命令（diff/status/execute-template 等）：绝不阻塞，直接放行
# - 新机器（init/apply/update 且缺少 key.txt）：交互引导安装/配置/登录 rbw
#   （支持官方与自托管 Vaultwarden/Bitwarden），拉取 chezmoi-age-key 恢复私钥；
#   若用户跳过或失败，友好提示并 exit 0（配合 .chezmoiignore 跳过加密文件，
#   保证首轮装包脚本与普通 dotfiles 顺利完成，不产生时序死锁）
# ============================================================

set -euo pipefail

KEY_FILE="${HOME}/.config/chezmoi/key.txt"
ITEM_NAME="${CHEZMOI_AGE_KEY_ITEM:-chezmoi-age-key}"

# 1. 热路径：已有非空私钥文件，或处于 CI / 显式跳过环境，直接秒退
if [[ -s "${KEY_FILE}" || -n "${CI:-}" || -n "${GITHUB_ACTIONS:-}" || -n "${CHEZMOI_SKIP_AGE_KEY:-}" ]]; then
  exit 0
fi

# 2. 仅在写/同步类命令（init / apply / update）触发自动拉取或交互引导；
#    diff / status / execute-template / managed / cat 等只读命令不阻塞
cmd="${CHEZMOI_COMMAND:-}"
case "${cmd}" in
  ""|init|apply|update)
    ;;
  *)
    exit 0
    ;;
esac

# 兼容非登录/非交互环境下的常见 PATH
export PATH="/opt/homebrew/bin:/usr/local/bin:${HOME}/.cargo/bin:${HOME}/.local/bin:${HOME}/bin:${PATH}"

has_tty() {
  [[ -t 0 && -t 2 && -r /dev/tty && -w /dev/tty ]]
}

setup_gpg_tty() {
  if [[ -t 0 ]]; then
    local tty_dev=""
    tty_dev="$(tty 2>/dev/null || true)"
    if [[ -n "${tty_dev}" && "${tty_dev}" != "not a tty" ]]; then
      export GPG_TTY="${tty_dev}"
    fi
  fi
}

prompt_tty() {
  local prompt="$1"
  local var_name="$2"
  local value=""
  printf '%s' "${prompt}" >&2
  IFS= read -r value < /dev/tty || value=""
  printf -v "${var_name}" '%s' "${value}"
}

write_key_atomic() {
  local content="$1"
  # 兼容经典 age (AGE-SECRET-KEY-1...) 与后量子 age (AGE-SECRET-KEY-PQ-1...)
  if ! grep -q "AGE-SECRET-KEY-" <<< "${content}"; then
    return 1
  fi
  mkdir -p "$(dirname "${KEY_FILE}")"
  umask 077
  local tmp_file=""
  tmp_file="$(mktemp "${KEY_FILE}.tmp.XXXXXX")"
  if printf '%s\n' "${content}" > "${tmp_file}" && chmod 600 "${tmp_file}" && mv -f "${tmp_file}" "${KEY_FILE}"; then
    echo "[chezmoi] 已从 Bitwarden (${ITEM_NAME}) 自动恢复 age 私钥 -> ${KEY_FILE}" >&2
    return 0
  fi
  rm -f "${tmp_file}"
  return 1
}

ensure_rbw_installed() {
  if command -v rbw >/dev/null 2>&1; then
    return 0
  fi

  if command -v brew >/dev/null 2>&1 && has_tty; then
    echo "" >&2
    echo "[chezmoi] 检测到缺少 age 私钥 (${KEY_FILE})，且未安装 rbw (Bitwarden CLI)。" >&2
    local ans=""
    prompt_tty "是否现在通过 Homebrew 安装 rbw 并引导登录? [Y/n]: " ans
    if [[ -z "${ans}" || "${ans}" =~ ^[Yy]$ ]]; then
      brew install rbw >&2 || return 1
      command -v rbw >/dev/null 2>&1 && return 0
    fi
  fi

  return 1
}

rbw_has_email() {
  local cfg=""
  cfg="$(rbw config show 2>/dev/null || true)"
  [[ -n "${cfg}" ]] && grep -qE '"email"[[:space:]]*:[[:space:]]*"[^"]+"' <<< "${cfg}"
}

guided_rbw_setup() {
  has_tty || return 1

  echo "" >&2
  echo "============================================================" >&2
  echo "  Bitwarden (rbw) 首次登录引导（用于恢复 chezmoi age 私钥）" >&2
  echo "============================================================" >&2
  local proceed=""
  prompt_tty "是否现在配置 rbw 并拉取私钥?（选 n 跳过，稍后再执行 chezmoi apply）[Y/n]: " proceed
  if [[ -n "${proceed}" && ! "${proceed}" =~ ^[Yy]$ ]]; then
    return 1
  fi

  local base_url="${RBW_BASE_URL:-}"
  if [[ -z "${base_url}" ]]; then
    echo "1) 服务器地址：" >&2
    echo "   - 自托管 Vaultwarden / Bitwarden：请输入完整地址（如 https://bw.example.com）" >&2
    echo "   - Bitwarden 官方默认服务器：直接按回车跳过" >&2
    prompt_tty "   服务器 URL（留空=官方）: " base_url
  fi
  if [[ -n "${base_url}" ]]; then
    base_url="${base_url%/}"
    rbw config set base_url "${base_url}" >&2 || return 1
    echo "   ✓ 已设置自托管地址: ${base_url}" >&2
  fi

  local email="${RBW_EMAIL:-}"
  while [[ -z "${email}" ]]; do
    prompt_tty "2) Bitwarden 登录邮箱: " email
  done
  rbw config set email "${email}" >&2 || return 1
  echo "   ✓ 已设置登录邮箱: ${email}" >&2

  if [[ "$(uname -s)" == "Darwin" ]] && command -v pinentry-mac >/dev/null 2>&1; then
    rbw config set pinentry "$(command -v pinentry-mac)" >&2 || true
  fi

  # 重启旧 agent，避免沿用旧服务器配置
  rbw stop-agent >/dev/null 2>&1 || true
  setup_gpg_tty

  echo "3) 正在启动 rbw login（按提示完成主密码 / 2FA 登录）..." >&2
  rbw login < /dev/tty >&2 || return 1
  return 0
}

fetch_via_rbw() {
  ensure_rbw_installed || return 1

  if ! rbw_has_email; then
    guided_rbw_setup || return 1
  fi

  setup_gpg_tty
  if ! rbw unlocked >/dev/null 2>&1; then
    echo "[chezmoi] 正在通过 rbw 解锁 Bitwarden..." >&2
    if has_tty; then
      if ! rbw unlock < /dev/tty >&2; then
        echo "[chezmoi] rbw unlock 未成功，尝试重新执行 rbw login..." >&2
        rbw login < /dev/tty >&2 || return 1
      fi
    else
      rbw unlock >&2 || return 1
    fi
  fi

  # 登录/解锁后先同步再读取，避免新机本地缓存为空
  rbw sync >/dev/null 2>&1 || true
  local content=""
  content="$(rbw get "${ITEM_NAME}" 2>/dev/null)" || return 1

  write_key_atomic "${content}"
}

fetch_via_bw() {
  command -v bw >/dev/null 2>&1 || return 1
  [[ -n "${BW_SESSION:-}" ]] || return 1

  local content=""
  content="$(bw get notes "${ITEM_NAME}" 2>/dev/null)" || return 1
  write_key_atomic "${content}"
}

if fetch_via_rbw || fetch_via_bw; then
  exit 0
fi

# 优雅降级：不中断首轮 apply（.chezmoiignore 会在缺少 key.txt 时自动跳过加密文件）
cat >&2 <<EOF
[chezmoi] 提示：未找到 age 私钥 (${KEY_FILE})，本轮将先跳过加密文件（如 ~/.pi/agent/models.json）。
如需恢复加密配置，完成下面任一步后重新运行 \`chezmoi apply\` 即可：
  方式 1（通过 rbw 自动拉取，支持自托管）：
    rbw config set base_url https://<你的自托管域名>   # 官方服务器可跳过
    rbw config set email <你的Bitwarden邮箱>
    rbw login && chezmoi apply
  方式 2（手动粘贴）：
    从 Bitwarden 复制安全笔记 "${ITEM_NAME}" 到 ${KEY_FILE}，然后执行 chmod 600 ${KEY_FILE} && chezmoi apply
EOF
exit 0
