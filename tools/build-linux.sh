#!/usr/bin/env bash
# Builds NovaDrop for Linux x86_64:
#   - Go binaries: novadropd, novadrop, nmhost, novadrop-mcp (CGO_ENABLED=0)
#   - Flutter Linux desktop release: novadrop_ui + lib/ + data/
#   - Assembles build/linux-amd64/stage/ and records ldd output into build/linux-amd64/ldd.txt
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

VERSION_FILE="${REPO_ROOT}/VERSION"
if [[ ! -f "${VERSION_FILE}" ]]; then
  echo "ERROR: VERSION file not found at ${VERSION_FILE}" >&2
  exit 1
fi
VERSION="$(tr -d '[:space:]' < "${VERSION_FILE}")"
if [[ -z "${VERSION}" ]]; then
  echo "ERROR: VERSION file is empty" >&2
  exit 1
fi

ARCH="$(uname -m)"
if [[ "${ARCH}" != "x86_64" ]]; then
  echo "WARNING: building on ${ARCH}; target stage dir is build/linux-amd64" >&2
fi

BUILD_ROOT="${REPO_ROOT}/build/linux-amd64"
STAGE_DIR="${BUILD_ROOT}/stage"
LDD_FILE="${BUILD_ROOT}/ldd.txt"

echo "=== Building NovaDrop v${VERSION} (linux-amd64) ==="
rm -rf "${STAGE_DIR}"
mkdir -p "${STAGE_DIR}"

# 1. Build all 4 Go binaries (pure Go, CGO_ENABLED=0).
LDFLAGS="-s -w -X main.version=${VERSION} -X novadrop/internal/devdiag.DisableInRelease=true"
export CGO_ENABLED=0

pushd "${REPO_ROOT}" >/dev/null
for bin in novadropd novadrop nmhost novadrop-mcp; do
  echo "Building ${bin}..."
  go build -trimpath -ldflags "${LDFLAGS}" -o "${STAGE_DIR}/${bin}" "./cmd/${bin}"
  chmod 0755 "${STAGE_DIR}/${bin}"
done
popd >/dev/null

# 2. Build Flutter Linux desktop release.
pushd "${REPO_ROOT}/app" >/dev/null
echo "Running flutter pub get & gen-l10n..."
flutter pub get
flutter gen-l10n
echo "Building Flutter Linux release..."
flutter build linux --release
popd >/dev/null

FLUTTER_BUNDLE="${REPO_ROOT}/app/build/linux/x64/release/bundle"
if [[ ! -x "${FLUTTER_BUNDLE}/novadrop_ui" ]]; then
  echo "ERROR: Flutter release bundle not found at ${FLUTTER_BUNDLE}" >&2
  exit 1
fi

echo "Assembling stage directory ${STAGE_DIR}..."
cp -a "${FLUTTER_BUNDLE}/novadrop_ui" "${STAGE_DIR}/"
cp -a "${FLUTTER_BUNDLE}/lib" "${STAGE_DIR}/"
cp -a "${FLUTTER_BUNDLE}/data" "${STAGE_DIR}/"

# Copy MV3 browser extension (excluding any local keys/temp files).
cp -a "${REPO_ROOT}/extension" "${STAGE_DIR}/extension"
find "${STAGE_DIR}/extension" -type f \( -name '*.pem' -o -name '*.key' \) -delete

# Strip Flutter plugin shared libraries and normalize non-executable file permissions.
if command -v strip >/dev/null 2>&1; then
  strip --strip-unneeded "${STAGE_DIR}/novadrop_ui" || true
  for so in "${STAGE_DIR}"/lib/*_plugin.so; do
    if [[ -f "${so}" ]]; then
      strip --strip-unneeded "${so}" || true
    fi
  done
fi
find "${STAGE_DIR}/extension" "${STAGE_DIR}/data" -type d -exec chmod 0755 {} +
find "${STAGE_DIR}/extension" "${STAGE_DIR}/data" -type f -exec chmod 0644 {} +

# Copy LICENSE, THIRD_PARTY_NOTICES.md, and VERSION.
cp -f "${REPO_ROOT}/LICENSE" "${STAGE_DIR}/LICENSE"
cp -f "${REPO_ROOT}/THIRD_PARTY_NOTICES.md" "${STAGE_DIR}/THIRD_PARTY_NOTICES.md"
cp -f "${VERSION_FILE}" "${STAGE_DIR}/VERSION"
chmod 0644 "${STAGE_DIR}/LICENSE" "${STAGE_DIR}/THIRD_PARTY_NOTICES.md" "${STAGE_DIR}/VERSION"

# Record shared library dependencies for packaging/auditing.
echo "Recording shared library dependencies to ${LDD_FILE}..."
{
  echo "# Shared library dependencies for NovaDrop v${VERSION} ($(uname -m))"
  echo "# Generated on $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo ""
  echo "## novadrop_ui"
  ldd "${STAGE_DIR}/novadrop_ui"
  for so in "${STAGE_DIR}"/lib/*.so; do
    if [[ -f "${so}" ]]; then
      echo ""
      echo "## lib/$(basename "${so}")"
      ldd "${so}"
    fi
  done
} > "${LDD_FILE}"

echo "=== Linux build complete ==="
echo "Stage dir: ${STAGE_DIR}"
ls -lh "${STAGE_DIR}"
