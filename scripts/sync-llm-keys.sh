#!/usr/bin/env bash
# 開發者自用：把本機 env 檔裡的 API key 寫成 Parleur/Resources/LLMKeys.plist
# （gitignored），build 時打包進 App，省得每次重裝都要在 App 裡重新貼 key。
#
#   bash scripts/sync-llm-keys.sh path/to/keys.env
#
# env 檔格式（有哪個填哪個）：
#   ANTHROPIC_API_KEY=...
#   OPENAI_API_KEY=...
#   GEMINI_API_KEY=...
#
# ⚠️ 帶有 LLMKeys.plist 的 build 只能自己用，不要散佈。
# 一般使用者不需要這個腳本：直接在 App 的「API」分頁貼 key 即可（存 Keychain）。
set -euo pipefail

MAC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${1:?用法：bash scripts/sync-llm-keys.sh path/to/keys.env}"
OUT="${MAC_DIR}/Parleur/Resources/LLMKeys.plist"

[[ -f "${ENV_FILE}" ]] || { echo "找不到 ${ENV_FILE}" >&2; exit 1; }

read_key() {
  grep -E "^[[:space:]]*$1=" "${ENV_FILE}" | tail -n1 | cut -d= -f2- \
    | sed -E 's/^[[:space:]]*["'\'']?//; s/["'\'']?[[:space:]]*$//'
}

umask 077
rm -f "${OUT}"
/usr/libexec/PlistBuddy -c "Clear dict" "${OUT}" >/dev/null 2>&1 || true
found=0
for name in ANTHROPIC_API_KEY OPENAI_API_KEY GEMINI_API_KEY; do
  value="$(read_key "${name}" || true)"
  if [[ -n "${value}" ]]; then
    /usr/libexec/PlistBuddy -c "Add :${name} string ${value}" "${OUT}" >/dev/null
    echo "  ${name}: 有"
    found=1
  fi
done
[[ "${found}" == 1 ]] || { rm -f "${OUT}"; echo "${ENV_FILE} 裡沒有任何 API key" >&2; exit 1; }
echo "已寫入 ${OUT}"
