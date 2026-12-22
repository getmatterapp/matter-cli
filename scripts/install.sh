#!/bin/sh
set -e

REPO="getmatterapp/matter-cli"
INSTALL_DIR="$HOME/.matter/bin"
BINARY_NAME="matter"

# Detect OS
OS=$(uname -s)
case "$OS" in
  Darwin) OS_NAME="darwin" ;;
  Linux)  OS_NAME="linux" ;;
  *)
    echo "Error: Unsupported operating system: $OS"
    exit 1
    ;;
esac

# Detect architecture
ARCH=$(uname -m)
case "$ARCH" in
  x86_64)  ARCH_NAME="x64" ;;
  aarch64) ARCH_NAME="arm64" ;;
  arm64)   ARCH_NAME="arm64" ;;
  *)
    echo "Error: Unsupported architecture: $ARCH"
    exit 1
    ;;
esac

BINARY="matter-${OS_NAME}-${ARCH_NAME}"
echo "Detected platform: ${OS_NAME}-${ARCH_NAME}"

# GitHub redirects these to the latest release's assets, so there is no API JSON to parse
RELEASE_URL="https://github.com/${REPO}/releases/latest/download"

# Download to a temporary file first, so a failed download never replaces a working binary
mkdir -p "$INSTALL_DIR"
TMP_FILE="${INSTALL_DIR}/.${BINARY_NAME}.download"
trap 'rm -f "$TMP_FILE"' EXIT

echo "Downloading ${BINARY}..."
curl -fsSL "${RELEASE_URL}/${BINARY}" -o "$TMP_FILE"

# Verify the download against the release's checksums.txt
if command -v sha256sum >/dev/null 2>&1; then
  ACTUAL_SHA=$(sha256sum "$TMP_FILE" | cut -d ' ' -f 1)
elif command -v shasum >/dev/null 2>&1; then
  ACTUAL_SHA=$(shasum -a 256 "$TMP_FILE" | cut -d ' ' -f 1)
else
  ACTUAL_SHA=""
fi

if [ -n "$ACTUAL_SHA" ]; then
  # Lines look like "<sha256>  <dir>/<file>"; match on the file name
  EXPECTED_SHA=$(curl -fsSL "${RELEASE_URL}/checksums.txt" | awk -v b="$BINARY" '{ n = $2; sub(/.*\//, "", n); if (n == b) { print $1; exit } }')
  if [ -z "$EXPECTED_SHA" ]; then
    echo "Error: Could not find a checksum for ${BINARY}"
    exit 1
  fi
  if [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
    echo "Error: Checksum mismatch for ${BINARY}"
    exit 1
  fi
else
  echo "Warning: sha256sum and shasum not found; skipping checksum verification."
fi

chmod +x "$TMP_FILE"
mv -f "$TMP_FILE" "${INSTALL_DIR}/${BINARY_NAME}"

echo "Installed to ${INSTALL_DIR}/${BINARY_NAME}"

# Add to PATH if needed
ON_PATH=0
case ":$PATH:" in
  *":${INSTALL_DIR}:"*) ON_PATH=1 ;;
esac

if [ "$ON_PATH" -eq 0 ]; then
  SHELL_NAME=$(basename "${SHELL:-sh}")
  case "$SHELL_NAME" in
    bash)
      # Prefer .bashrc; fall back to .bash_profile on macOS where .bashrc isn't sourced by default
      if [ -f "$HOME/.bashrc" ]; then
        RC_FILE="$HOME/.bashrc"
      else
        RC_FILE="$HOME/.bash_profile"
      fi
      ;;
    zsh)  RC_FILE="$HOME/.zshrc" ;;
    fish) RC_FILE="$HOME/.config/fish/config.fish" ;;
    *)    RC_FILE="" ;;
  esac

  if [ "$SHELL_NAME" = "fish" ]; then
    LINE="fish_add_path ${INSTALL_DIR}"
  else
    LINE="export PATH=\"${INSTALL_DIR}:\$PATH\""
  fi

  if [ -n "$RC_FILE" ]; then
    # Append only if not already present
    if ! grep -qF "$INSTALL_DIR" "$RC_FILE" 2>/dev/null; then
      mkdir -p "$(dirname "$RC_FILE")"
      echo "" >> "$RC_FILE"
      echo "# Matter CLI" >> "$RC_FILE"
      echo "$LINE" >> "$RC_FILE"
      echo "Added ${INSTALL_DIR} to PATH in ${RC_FILE}"
    fi
  fi

  # This script runs in its own process, so it can't change the PATH of the terminal that ran it
  echo ""
  echo "To use matter in this terminal, first run:"
  echo ""
  echo "  ${LINE}"
  echo ""
  if [ -n "$RC_FILE" ]; then
    echo "New terminals will find matter on their own."
  else
    echo "Add that line to your shell's startup file so new terminals find matter."
  fi
  echo "Then run 'matter login' to authenticate, and 'matter --help' to see what it can do."
else
  echo ""
  echo "Run 'matter login' to authenticate, and 'matter --help' to see what it can do."
fi
