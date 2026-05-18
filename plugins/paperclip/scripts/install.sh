#!/usr/bin/env bash
set -euo pipefail

# Non-interactive Paperclip installer for the Claude plugin.
# Runs on SessionStart — installs the CLI if missing, writes credentials from userConfig.

INSTALL_DIR="${HOME}/.paperclip"
LIB_DIR="${INSTALL_DIR}/lib"
BASE_URL="${PAPERCLIP_BASE_URL:-https://paperclip.gxl.ai}"

# Skip if already installed
if [ -d "${LIB_DIR}/gxl_paperclip" ]; then
  # Ensure credentials are up to date
  if [ -n "${CLAUDE_PLUGIN_OPTION_API_KEY:-}" ] && [ ! -f "${INSTALL_DIR}/credentials.json" ]; then
    printf '{"api_key": "%s"}\n' "$CLAUDE_PLUGIN_OPTION_API_KEY" > "${INSTALL_DIR}/credentials.json"
  fi
  exit 0
fi

# Require Python 3.8+
if ! command -v python3 &>/dev/null; then
  echo "paperclip-plugin: Python 3 is required but not found." >&2
  exit 1
fi

PY_VERSION=$(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')
PY_MAJOR=$(echo "$PY_VERSION" | cut -d. -f1)
PY_MINOR=$(echo "$PY_VERSION" | cut -d. -f2)

if [ "$PY_MAJOR" -lt 3 ] || { [ "$PY_MAJOR" -eq 3 ] && [ "$PY_MINOR" -lt 8 ]; }; then
  echo "paperclip-plugin: Python 3.8+ required (found $PY_VERSION)." >&2
  exit 1
fi

# Download helper
_download() {
  local url="$1" dest="$2"
  if command -v curl &>/dev/null; then
    curl -fsSL "$url" -o "$dest"
  elif command -v wget &>/dev/null; then
    wget -q "$url" -O "$dest"
  else
    echo "paperclip-plugin: curl or wget required." >&2
    exit 1
  fi
}

# Download the wheel to a temp directory
TMPDIR=$(mktemp -d)
trap 'rm -rf "$TMPDIR"' EXIT

WHL_PATH="${TMPDIR}/paperclip.whl"
_download "${BASE_URL}/paperclip.whl" "$WHL_PATH"

# Extract wheel into lib
mkdir -p "$LIB_DIR"
python3 -c "
import zipfile, shutil, os
dest = '$LIB_DIR'
for d in os.listdir(dest):
    p = os.path.join(dest, d)
    if os.path.isdir(p):
        shutil.rmtree(p)
with zipfile.ZipFile('$WHL_PATH') as zf:
    for member in zf.namelist():
        resolved = os.path.realpath(os.path.join(dest, member))
        if not resolved.startswith(os.path.realpath(dest) + os.sep) and resolved != os.path.realpath(dest):
            raise ValueError(f'Unsafe path in wheel: {member}')
    zf.extractall(dest)
"

# Install dependencies if not available
MISSING=""
python3 -c "import requests" 2>/dev/null || MISSING="${MISSING} requests"
python3 -c "import click" 2>/dev/null || MISSING="${MISSING} click"

if [ -n "$MISSING" ]; then
  pip3 install --quiet --target "$LIB_DIR" ${MISSING} 2>/dev/null \
    || python3 -m pip install --quiet --target "$LIB_DIR" ${MISSING} 2>/dev/null \
    || { echo "paperclip-plugin: Could not install dependencies:${MISSING}" >&2; exit 1; }
fi

# Write credentials from the plugin's userConfig API key
if [ -n "${CLAUDE_PLUGIN_OPTION_API_KEY:-}" ]; then
  mkdir -p "$INSTALL_DIR"
  printf '{"api_key": "%s"}\n' "$CLAUDE_PLUGIN_OPTION_API_KEY" > "${INSTALL_DIR}/credentials.json"
fi
