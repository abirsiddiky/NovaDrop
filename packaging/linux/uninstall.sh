#!/bin/sh
# User-local uninstaller for NovaDrop Linux tar.gz bundle.
set -eu

APP_ID="io.github.abirsiddiky.NovaDrop"
DATA_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}"
INSTALL_DIR="${HOME}/.local/opt/novadrop"
BIN_DIR="${HOME}/.local/bin"
APPS_DIR="${DATA_HOME}/applications"
ICONS_DIR="${DATA_HOME}/icons/hicolor"

PURGE_FLAG=""
if [ "${1:-}" = "--purge" ]; then
  PURGE_FLAG="yes"
fi

echo "Stopping running NovaDrop processes for user $(id -un)..."
UID_NUM="$(id -u)"
for proc in novadrop_ui novadropd nmhost; do
  pkill -u "${UID_NUM}" -TERM -x "${proc}" >/dev/null 2>&1 || true
done
sleep 1
for proc in novadrop_ui novadropd nmhost; do
  pkill -u "${UID_NUM}" -KILL -x "${proc}" >/dev/null 2>&1 || true
done

if [ -x "${INSTALL_DIR}/nmhost" ]; then
  "${INSTALL_DIR}/nmhost" --unregister || true
fi

WANT_PURGE="no"
if [ "${PURGE_FLAG}" = "yes" ]; then
  WANT_PURGE="yes"
elif [ -t 0 ]; then
  printf 'Also remove per-user NovaDrop config, data, logs, and runtime files (never touches Downloads)? [y/N]: '
  read -r ANS || ANS=""
  case "${ANS}" in
    y|Y|yes|YES) WANT_PURGE="yes" ;;
  esac
fi

if [ "${WANT_PURGE}" = "yes" ] && [ -x "${INSTALL_DIR}/novadrop" ]; then
  "${INSTALL_DIR}/novadrop" purge-data --yes || true
fi

echo "Removing installed NovaDrop files..."
rm -f "${BIN_DIR}/novadrop" "${BIN_DIR}/novadrop-ui"
rm -f "${APPS_DIR}/${APP_ID}.desktop"

for sz in 16 24 32 48 64 128 256 512; do
  rm -f "${ICONS_DIR}/${sz}x${sz}/apps/${APP_ID}.png"
done
rm -f "${ICONS_DIR}/scalable/apps/${APP_ID}.svg"

rm -rf "${INSTALL_DIR}"

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "${APPS_DIR}" >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f -t "${ICONS_DIR}" >/dev/null 2>&1 || true
fi

echo "NovaDrop uninstalled."
if [ "${WANT_PURGE}" != "yes" ]; then
  echo "Per-user config/data/logs were preserved."
fi
