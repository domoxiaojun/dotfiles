#!/usr/bin/env bash
# ============================================================
# chezmoi read-source-state.pre hook
# - 老机器（已有 ~/.config/chezmoi/key.txt）：直接秒退，零开销、无需解锁 Bitwarden
# - 新机器（缺少 key.txt）：自动引导安装/配置/登录 rbw（支持官方与自托管），
#   然后拉取 Bitwarden 安全笔记 chezmoi-age-key 自动恢复 age 私钥
# ============================================================

set -euo pipefail

KEY_FILE="${HOME}/.config/chezmoi/key.txt"
ITEM_NAME="${CHEZMOI_AGE_KEY_ITEM:-chezmoi-age-key}"

# 已有有效私钥文件，直接放行
if [[ -s "${KEY_FILE}" ]]; then
  exit 0
fi

# 兼容非交互环境下的 Homebrew PATH
export PATH="/opt/homebrew/bin:/usr/local/bin:${HOME}/.local/bin:${HOME}/bin:${PATH}"

has_tty() {
  [[ -r /dev/tty && -w /dev/tty ]]
}

prompt_tty() {
  local prompt="$1"
  local var_name="$2"
  local value=""
  printf '%s' "${prompt}" > /dev/tty
  IFS= read -r value < /dev/tty || value=""
  printf -v "${var_name}" '%s' "${value}"
}

write_key_atomic() {
  local content="$1"
  if ! grep -q "AGE-SECRET-KEY-" <<< "${content}"; then
    return 1
  fi
  mkdir -p "$(dirname "${KEY_FILE}")"
  umask 077
  local tmp_file
  tmp_file="$(mktemp "${KEY_FILE}.tmp.XXXXXX")"
  printf '%s\n' "${content}" > "${tmp_file}"
  chmod 600 "${tmp_file}"
  mv -f "${tmp_file}" "${KEY_FILE}"
  echo "[chezmoi] 已从 Bitwarden (${ITEM_NAME}) 自动恢复 age 私钥 -> ${KEY_FILE}" >&2
  return 0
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

  local base_url="${RBW_BASE_URL:-}"
  if [[ -z "${base_url}" ]]; then
    echo "1) 服务器地址：" >&2
    echo "   - 自托管 Vaultwarden / Bitwarden：请输入完整地址（如 https://bw.example.com）" >&2
    echo "   - Bitwarden 官方默认服务器：直接按回车跳过" >&2
    prompt_tty "   服务器 URL（留空=官方）: " base_url
  fi
  if [[ -n "${base_url}" ]]; then
    # 去掉末尾多余斜杠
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

  # 如本机已装 pinentry-mac，在 macOS 图形环境下体验更好；未装则保持默认
  if [[ "$(uname -s)" == "Darwin" ]] && command -v pinentry-mac >/dev/null 2>&1; then
    rbw config set pinentry pinentry-mac >&2 || true
  fi

  echo "3) 正在启动 rbw login（按提示输入 API Key / 主密码 / 2FA）..." >&2
  rbw login < /dev/tty > /dev/tty 2>&1 || return 1
  return 0
}

fetch_via_rbw() {
  ensure_rbw_installed || return 1

  if ! rbw_has_email; then
    guided_rbw_setup || return 1
  fi

  if ! rbw unlocked >/dev/null 2>&1; then
    echo "[chezmoi] 正在通过 rbw 解锁 Bitwarden..." >&2
    if has_tty; then
      if ! rbw unlock < /dev/tty > /dev/tty 2>&1; then
        echo "[chezmoi] rbw unlock 未成功，尝试重新执行 rbw login..." >&2
        rbw login < /dev/tty > /dev/tty 2>&1 || return 1
      fi
    else
      rbw unlock || return 1
    fi
  fi

  local content=""
  if ! content="$(rbw get "${ITEM_NAME}" 2>/dev/null)" || [[ -z "${content}" ]]; then
    rbw sync >/dev/null 2>&1 || true
    content="$(rbw get "${ITEM_NAME}" 2>/dev/null)" || return 1
  fi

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

cat >&2 <<EOF
[chezmoi] 未找到 age 私钥 (${KEY_FILE})，且无法自动从 Bitwarden 获取条目 "${ITEM_NAME}"。

请任选以下一种方式恢复私钥后重试：
  方式 1（推荐，通过 rbw 拉取，支持自托管）：
    brew install rbw
    rbw config set base_url https://<你的自托管域名>   # 官方服务器可跳过
    rbw config set email <你的Bitwarden邮箱>
    rbw login
    chezmoi apply

  方式 2（手动粘贴）：
    从 Bitwarden 桌面端复制安全笔记 "${ITEM_NAME}" 的备注内容，
    保存到 ${KEY_FILE} 并执行：chmod 600 ${KEY_FILE}
EOF
exit 1
