#!/bin/sh
# User-local installer for NovaDrop Linux tar.gz bundle.
# Installs to ~/.local/opt/novadrop, symlinks in ~/.local/bin, desktop entry,
# hicolor icons, and per-user native messaging manifests.
set -eu

SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
APP_ID="io.github.abirsiddiky.NovaDrop"
DATA_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}"
INSTALL_DIR="${HOME}/.local/opt/novadrop"
BIN_DIR="${HOME}/.local/bin"
APPS_DIR="${DATA_HOME}/applications"
ICONS_DIR="${DATA_HOME}/icons/hicolor"

if [ ! -x "${SCRIPT_DIR}/novadrop_ui" ] || [ ! -x "${SCRIPT_DIR}/novadropd" ]; then
  echo "ERROR: run install.sh from the extracted NovaDrop directory." >&2
  exit 1
fi

echo "Installing NovaDrop to ${INSTALL_DIR}..."

# Stop any existing user daemon cleanly before replacing binaries.
if [ -x "${INSTALL_DIR}/novadrop" ]; then
  "${INSTALL_DIR}/novadrop" --version >/dev/null 2>&1 || true
fi
pkill -u "$(id -u)" -x novadropd >/dev/null 2>&1 || true
pkill -u "$(id -u)" -x nmhost >/dev/null 2>&1 || true

mkdir -p "${INSTALL_DIR}" "${BIN_DIR}" "${APPS_DIR}" "${ICONS_DIR}"
rm -rf "${INSTALL_DIR:?}/lib" "${INSTALL_DIR:?}/data" "${INSTALL_DIR:?}/extension"

for item in novadrop_ui novadropd novadrop nmhost novadrop-mcp lib data extension LICENSE THIRD_PARTY_NOTICES.md VERSION; do
  if [ -e "${SCRIPT_DIR}/${item}" ]; then
    cp -a "${SCRIPT_DIR}/${item}" "${INSTALL_DIR}/"
  fi
done

chmod 0755 "${INSTALL_DIR}/novadrop_ui" "${INSTALL_DIR}/novadropd" "${INSTALL_DIR}/novadrop" "${INSTALL_DIR}/nmhost" "${INSTALL_DIR}/novadrop-mcp"

ln -sfn "${INSTALL_DIR}/novadrop" "${BIN_DIR}/novadrop"
ln -sfn "${INSTALL_DIR}/novadrop_ui" "${BIN_DIR}/novadrop-ui"

# Install hicolor icons.
if [ -d "${SCRIPT_DIR}/icons/hicolor" ]; then
  cp -a "${SCRIPT_DIR}/icons/hicolor/." "${ICONS_DIR}/"
fi

# Install user .desktop entry pointing to the installed novadrop-ui path.
cat > "${APPS_DIR}/${APP_ID}.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=NovaDrop
GenericName=Download Manager
Comment=Fast, open-source multi-segment desktop download manager
Exec=${BIN_DIR}/novadrop-ui %U
Icon=${APP_ID}
Terminal=false
Categories=Network;FileTransfer;P2P;
MimeType=x-scheme-handler/magnet;application/x-bittorrent;
StartupNotify=true
StartupWMClass=${APP_ID}
Keywords=download;manager;torrent;magnet;video;http;
EOF
chmod 0644 "${APPS_DIR}/${APP_ID}.desktop"

# Refresh desktop and icon caches (best-effort).
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "${APPS_DIR}" >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f -t "${ICONS_DIR}" >/dev/null 2>&1 || true
fi

# Register per-user native messaging host manifests.
"${INSTALL_DIR}/nmhost" --register

echo ""
echo "NovaDrop installed successfully."
echo "  UI launcher: ${BIN_DIR}/novadrop-ui"
echo "  CLI tool:    ${BIN_DIR}/novadrop"
case ":${PATH}:" in
  *":${BIN_DIR}:"*) ;;
  *)
    echo "Note: add ${BIN_DIR} to your PATH to run 'novadrop' from a terminal."
    ;;
esac
