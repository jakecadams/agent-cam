#!/usr/bin/env bash
set -euo pipefail

BIN_DIR="${HOME}/.local/bin"
PURGE=0

usage() {
  cat <<'EOF'
Usage: ./uninstall.sh [options]

Options:
  --bin-dir <dir>   Binary directory to remove cam from (default: ~/.local/bin)
  --purge           Also delete config (~/.config/cam) and cached captures (~/.cache/cam)
  -h, --help        Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bin-dir)
      [[ $# -ge 2 ]] || { echo "error: --bin-dir requires a path" >&2; exit 1; }
      BIN_DIR="$2"
      shift 2
      ;;
    --purge)
      PURGE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ -f "${BIN_DIR}/cam" || -L "${BIN_DIR}/cam" ]]; then
  rm -f "${BIN_DIR}/cam"
  echo "Removed ${BIN_DIR}/cam"
fi

for skill_path in "${HOME}/.claude/skills/cam" "${HOME}/.agents/skills/cam"; do
  if [[ -e "${skill_path}" || -L "${skill_path}" ]]; then
    rm -rf "${skill_path}"
    echo "Removed ${skill_path}"
  fi
done

if [[ "${PURGE}" -eq 1 ]]; then
  CONFIG_DIR="${XDG_CONFIG_HOME:-${HOME}/.config}/cam"
  CACHE_DIR="${XDG_CACHE_HOME:-${HOME}/.cache}/cam"
  for dir in "${CONFIG_DIR}" "${CACHE_DIR}"; do
    if [[ -d "${dir}" ]]; then
      rm -rf "${dir}"
      echo "Removed ${dir}"
    fi
  done
else
  echo "Kept config and cache directories. Re-run with --purge to delete them."
fi
