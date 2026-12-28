#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
PLUGIN_ID="calebhat.voice-hud"
SRC_DIR="${REPO_ROOT}/plugin/${PLUGIN_ID}"
DEST_BASE="${XDG_CONFIG_HOME:-${HOME}/.config}/omarchy/plugins"
DEST_DIR="${DEST_BASE}/${PLUGIN_ID}"

if [[ ! -f "${SRC_DIR}/manifest.json" ]]; then
  echo "Error: plugin manifest not found at ${SRC_DIR}/manifest.json" >&2
  exit 1
fi

if command -v omarchy >/dev/null 2>&1; then
  echo "Validating plugin manifest with omarchy..."
  omarchy plugin validate "${SRC_DIR}"
fi

mkdir -p "${DEST_BASE}"
rm -rf "${DEST_DIR}"
cp -R "${SRC_DIR}" "${DEST_DIR}"
echo "Installed ${PLUGIN_ID} -> ${DEST_DIR}"

if command -v omarchy >/dev/null 2>&1; then
  echo ""
  echo "Next steps:"
  echo "  1. Enable the plugin:  omarchy plugin enable ${PLUGIN_ID}"
  echo "  2. Start the daemon:   voice-hud-daemon --agent-cmd 'claude -p {prompt}'"
else
  echo ""
  echo "Reload your Quickshell / Omarchy shell and start voice-hud-daemon."
fi
