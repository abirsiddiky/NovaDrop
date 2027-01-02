#!/usr/bin/env bash
# Packages build/linux-amd64/stage/ into:
#   1. dist/novadrop-<ver>-linux-amd64.tar.gz  (with install.sh / uninstall.sh)
#   2. dist/novadrop_<ver>_amd64.deb           (via nfpm)
#   3. dist/NovaDrop-<ver>-x86_64.AppImage     (via appimagetool --appimage-extract-and-run)
#   4. dist/SHA256SUMS.linux.txt
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

VERSION="${NOVADROP_VERSION_OVERRIDE:-$(tr -d '[:space:]' < "${REPO_ROOT}/VERSION")}"
if [[ -z "${VERSION}" ]]; then
  echo "ERROR: VERSION is empty" >&2
  exit 1
fi

STAGE_DIR="${REPO_ROOT}/build/linux-amd64/stage"
if [[ ! -x "${STAGE_DIR}/novadrop_ui" || ! -x "${STAGE_DIR}/novadropd" ]]; then
  echo "ERROR: staged Linux build not found at ${STAGE_DIR}. Run tools/build-linux.sh first." >&2
  exit 1
fi

DIST_DIR="${REPO_ROOT}/dist"
WORK_DIR="${REPO_ROOT}/build/linux-amd64/pkg-work"
rm -rf "${WORK_DIR}"
mkdir -p "${DIST_DIR}" "${WORK_DIR}"

export PATH="${HOME}/.local/bin:${PATH}"

# 1. Build tar.gz archive
TAR_NAME="novadrop-${VERSION}-linux-amd64"
TAR_STAGE="${WORK_DIR}/${TAR_NAME}"
TAR_OUT="${DIST_DIR}/${TAR_NAME}.tar.gz"
echo "=== Creating ${TAR_OUT} ==="
mkdir -p "${TAR_STAGE}"
cp -a "${STAGE_DIR}/." "${TAR_STAGE}/"
cp -f "${REPO_ROOT}/packaging/linux/install.sh" "${TAR_STAGE}/install.sh"
cp -f "${REPO_ROOT}/packaging/linux/uninstall.sh" "${TAR_STAGE}/uninstall.sh"
chmod 0755 "${TAR_STAGE}/install.sh" "${TAR_STAGE}/uninstall.sh"
mkdir -p "${WORK_DIR}/icons/hicolor"
cp -a "${REPO_ROOT}/packaging/linux/icons/hicolor/." "${WORK_DIR}/icons/hicolor/"
find "${WORK_DIR}/icons/hicolor" -type d -exec chmod 0755 {} +
find "${WORK_DIR}/icons/hicolor" -type f -exec chmod 0644 {} +
mkdir -p "${TAR_STAGE}/icons"
cp -a "${WORK_DIR}/icons/hicolor" "${TAR_STAGE}/icons/hicolor"
tar -czf "${TAR_OUT}" -C "${WORK_DIR}" "${TAR_NAME}"

# 2. Build .deb package via nfpm
DEB_OUT="${DIST_DIR}/novadrop_${VERSION}_amd64.deb"
echo "=== Creating ${DEB_OUT} ==="
if ! command -v nfpm >/dev/null 2>&1; then
  echo "ERROR: nfpm not found in PATH or ~/.local/bin" >&2
  exit 1
fi
cat > "${WORK_DIR}/changelog" <<EOF
novadrop (${VERSION}) unstable; urgency=medium

  * Release v${VERSION} for Linux x86_64.

 -- NovaDrop Contributors <abirsiddiky@users.noreply.github.com>  $(date -R)
EOF
gzip -9n -c "${WORK_DIR}/changelog" > "${WORK_DIR}/changelog.gz"
pushd "${REPO_ROOT}" >/dev/null
VERSION="${VERSION}" nfpm package --config packaging/linux/nfpm.yaml --packager deb --target "${DEB_OUT}"
popd >/dev/null

# 3. Build AppImage via appimagetool
APPDIR="${WORK_DIR}/NovaDrop.AppDir"
APPIMAGE_OUT="${DIST_DIR}/NovaDrop-${VERSION}-x86_64.AppImage"
echo "=== Creating ${APPIMAGE_OUT} ==="
if ! command -v appimagetool >/dev/null 2>&1; then
  echo "ERROR: appimagetool not found in PATH or ~/.local/bin" >&2
  exit 1
fi
mkdir -p "${APPDIR}/usr/bin" "${APPDIR}/usr/share/applications" "${APPDIR}/usr/share/metainfo" "${APPDIR}/usr/share/icons/hicolor"
cp -a "${STAGE_DIR}/." "${APPDIR}/usr/bin/"
cp -f "${REPO_ROOT}/packaging/linux/AppRun" "${APPDIR}/AppRun"
chmod 0755 "${APPDIR}/AppRun"
cp -f "${REPO_ROOT}/packaging/linux/io.github.abirsiddiky.NovaDrop.desktop" "${APPDIR}/io.github.abirsiddiky.NovaDrop.desktop"
cp -f "${REPO_ROOT}/packaging/linux/io.github.abirsiddiky.NovaDrop.desktop" "${APPDIR}/usr/share/applications/io.github.abirsiddiky.NovaDrop.desktop"
cp -f "${REPO_ROOT}/packaging/linux/io.github.abirsiddiky.NovaDrop.metainfo.xml" "${APPDIR}/usr/share/metainfo/io.github.abirsiddiky.NovaDrop.metainfo.xml"
cp -a "${REPO_ROOT}/packaging/linux/icons/hicolor/." "${APPDIR}/usr/share/icons/hicolor/"
cp -f "${REPO_ROOT}/packaging/linux/icons/hicolor/256x256/apps/io.github.abirsiddiky.NovaDrop.png" "${APPDIR}/io.github.abirsiddiky.NovaDrop.png"
ln -sfn "io.github.abirsiddiky.NovaDrop.png" "${APPDIR}/.DirIcon"

rm -f "${APPIMAGE_OUT}"
ARCH=x86_64 appimagetool --appimage-extract-and-run --no-appstream "${APPDIR}" "${APPIMAGE_OUT}"
chmod 0755 "${APPIMAGE_OUT}"

# 4. Compute SHA-256 checksums
pushd "${DIST_DIR}" >/dev/null
sha256sum "$(basename "${TAR_OUT}")" "$(basename "${DEB_OUT}")" "$(basename "${APPIMAGE_OUT}")" > SHA256SUMS.linux.txt
echo "=== Linux packages complete ==="
ls -lh "$(basename "${TAR_OUT}")" "$(basename "${DEB_OUT}")" "$(basename "${APPIMAGE_OUT}")"
cat SHA256SUMS.linux.txt
popd >/dev/null
