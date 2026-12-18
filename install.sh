#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "error: agent-cam currently supports macOS only." >&2
  exit 1
fi

if ! command -v swiftc >/dev/null 2>&1; then
  echo "error: swiftc not found. Install Apple Command Line Tools first:" >&2
  echo "  xcode-select --install" >&2
  exit 1
fi

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
BIN_DIR="${HOME}/.local/bin"
INSTALL_SKILL=1
LINK_SKILL=0

usage() {
  cat <<'EOF'
Usage: ./install.sh [options]

Options:
  --bin-dir <dir>   Install binary to <dir> (default: ~/.local/bin)
  --no-skill        Skip installing the Agent Skill (SKILL.md)
  --link            Symlink the skill directory directly to this repo (for development)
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
    --no-skill)
      INSTALL_SKILL=0
      shift
      ;;
    --link)
      LINK_SKILL=1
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

OUT_BIN="${BIN_DIR}/cam"
mkdir -p "${BIN_DIR}"

echo "Compiling cam..."
swiftc -O \
  "${REPO_DIR}/cam.swift" \
  -o "${OUT_BIN}" \
  -framework AppKit \
  -framework AVFoundation \
  -framework CoreGraphics \
  -framework CoreImage \
  -framework CoreMedia \
  -framework CoreVideo \
  -framework Foundation \
  -framework ImageIO \
  -framework UniformTypeIdentifiers

chmod +x "${OUT_BIN}"
echo "Installed binary: ${OUT_BIN}"

if [[ "${INSTALL_SKILL}" -eq 1 ]]; then
  AGENTS_SKILLS_DIR="${HOME}/.agents/skills"
  AGENTS_SKILL_TARGET="${AGENTS_SKILLS_DIR}/cam"
  mkdir -p "${AGENTS_SKILLS_DIR}"

  if [[ "${LINK_SKILL}" -eq 1 ]]; then
    rm -rf "${AGENTS_SKILL_TARGET}"
    ln -s "${REPO_DIR}/skills/cam" "${AGENTS_SKILL_TARGET}"
    echo "Linked skill:     ${AGENTS_SKILL_TARGET} -> ${REPO_DIR}/skills/cam"
  else
    rm -rf "${AGENTS_SKILL_TARGET}"
    mkdir -p "${AGENTS_SKILL_TARGET}"
    cp "${REPO_DIR}/skills/cam/SKILL.md" "${AGENTS_SKILL_TARGET}/SKILL.md"
    echo "Installed skill:  ${AGENTS_SKILL_TARGET}/SKILL.md"
  fi

  if [[ -d "${HOME}/.claude" ]]; then
    CLAUDE_SKILLS_DIR="${HOME}/.claude/skills"
    CLAUDE_SKILL_TARGET="${CLAUDE_SKILLS_DIR}/cam"
    mkdir -p "${CLAUDE_SKILLS_DIR}"
    rm -rf "${CLAUDE_SKILL_TARGET}"
    ln -s "${AGENTS_SKILL_TARGET}" "${CLAUDE_SKILL_TARGET}"
    echo "Linked skill:     ${CLAUDE_SKILL_TARGET} -> ${AGENTS_SKILL_TARGET}"
  fi
fi

case ":${PATH}:" in
  *":${BIN_DIR}:"*) ;;
  *)
    echo ""
    echo "Note: ${BIN_DIR} is not currently on your PATH. Add it to your shell config (~/.zshrc):"
    echo "  export PATH=\"${BIN_DIR}:\$PATH\""
    ;;
esac

echo ""
echo "Done! Run 'cam doctor' to check permissions and connected cameras."
