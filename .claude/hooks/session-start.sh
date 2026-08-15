#!/bin/bash
# Installs the GitHub CLI (gh) so it is on PATH for every session.
#
# Note: the agent proxy blocks cli.github.com, so the official apt repo is not
# reachable here. We install the release tarball from github.com instead.
set -euo pipefail

# Only needed in the remote (Claude Code on the web) containers, which are
# ephemeral and start without gh.
if [ "${CLAUDE_CODE_REMOTE:-}" != "true" ]; then
  exit 0
fi

GH_VERSION="2.83.0"
INSTALL_DIR="/usr/local/bin"

# Idempotent: nothing to do if the pinned version is already installed.
if command -v gh >/dev/null 2>&1 && gh --version 2>/dev/null | grep -q "gh version ${GH_VERSION}"; then
  echo "gh ${GH_VERSION} already installed at $(command -v gh)"
  exit 0
fi

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  if command -v sudo >/dev/null 2>&1; then
    SUDO="sudo"
  else
    INSTALL_DIR="$HOME/.local/bin"
    mkdir -p "$INSTALL_DIR"
  fi
fi

TMPDIR_GH="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_GH"' EXIT

case "$(uname -m)" in
  x86_64)  ARCH="amd64" ;;
  aarch64|arm64) ARCH="arm64" ;;
  *) echo "gh install: unsupported architecture $(uname -m), skipping" >&2; exit 0 ;;
esac

TARBALL="gh_${GH_VERSION}_linux_${ARCH}.tar.gz"
URL="https://github.com/cli/cli/releases/download/v${GH_VERSION}/${TARBALL}"

echo "Installing gh ${GH_VERSION} (${ARCH})..."
if ! curl -fsSL --retry 3 --retry-delay 2 -o "${TMPDIR_GH}/${TARBALL}" "$URL"; then
  echo "gh install: download failed from ${URL}, skipping" >&2
  exit 0
fi

tar -xzf "${TMPDIR_GH}/${TARBALL}" -C "$TMPDIR_GH"
EXTRACTED="${TMPDIR_GH}/gh_${GH_VERSION}_linux_${ARCH}"

$SUDO install -m 755 "${EXTRACTED}/bin/gh" "${INSTALL_DIR}/gh"

# Man pages are best-effort.
if [ -d "${EXTRACTED}/share/man/man1" ]; then
  $SUDO mkdir -p /usr/local/share/man/man1 2>/dev/null || true
  $SUDO cp -f "${EXTRACTED}/share/man/man1/"*.1 /usr/local/share/man/man1/ 2>/dev/null || true
fi

# Make sure the install dir is on PATH for the session when it is non-standard.
case ":${PATH}:" in
  *":${INSTALL_DIR}:"*) ;;
  *)
    if [ -n "${CLAUDE_ENV_FILE:-}" ]; then
      echo "export PATH=\"${INSTALL_DIR}:\$PATH\"" >> "$CLAUDE_ENV_FILE"
    fi
    ;;
esac

echo "Installed: $("${INSTALL_DIR}/gh" --version | head -1)"
