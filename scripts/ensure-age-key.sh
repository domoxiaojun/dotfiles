#!/usr/bin/env bash
# ============================================================
# chezmoi read-source-state.pre hook
# - 老机器（已有 ~/.config/chezmoi/key.txt）：直接秒退，零开销、无需解锁 Bitwarden
# - 新机器（缺少 key.txt）：自动通过 rbw（Bitwarden CLI）拉取名为 chezmoi-age-key 的安全笔记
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

fetch_via_rbw() {
  command -v rbw >/dev/null 2>&1 || return 1

  if ! rbw unlocked >/dev/null 2>&1; then
    echo "[chezmoi] 检测到缺少 ${KEY_FILE}，正在通过 rbw 解锁 Bitwarden..." >&2
    rbw unlock || return 1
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
  方式 1（推荐，自动通过 rbw 拉取）：
    brew install rbw
    rbw config set email <你的Bitwarden邮箱>
    rbw login
    chezmoi apply

  方式 2（手动粘贴）：
    从 Bitwarden 桌面端复制 "${ITEM_NAME}" 内容，保存到 ${KEY_FILE} 并执行：
    chmod 600 ${KEY_FILE}
EOF
exit 1
