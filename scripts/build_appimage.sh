#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

APP_NAME="Smart-Git-Client"
ARCH="$(uname -m)"
VERSION=""
SKIP_FLUTTER_BUILD=0
REFRESH_CACHE=0
DRY_RUN=0
OUTPUT_DIR="${PROJECT_ROOT}/dist"

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]

Options:
  --arch <x86_64|aarch64>   Target AppImage architecture (default: uname -m)
  --version <semver>        App version override (default: parsed from pubspec.yaml)
  --skip-flutter-build      Package existing build/linux/<arch>/release/bundle
  --refresh-cache           Force re-download of cached AppImage tooling binaries
  --output-dir <dir>        Output directory (default: ./dist)
  --dry-run                 Validate inputs and print planned build steps
  -h, --help                Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --arch)
      ARCH="${2:?Missing --arch value}"
      shift 2
      ;;
    --version)
      VERSION="${2:?Missing --version value}"
      shift 2
      ;;
    --skip-flutter-build)
      SKIP_FLUTTER_BUILD=1
      shift
      ;;
    --refresh-cache)
      REFRESH_CACHE=1
      shift
      ;;
    --output-dir)
      OUTPUT_DIR="${2:?Missing --output-dir value}"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

case "${ARCH}" in
  x86_64|amd64)
    APPIMAGE_ARCH="x86_64"
    FLUTTER_ARCH="x64"
    ;;
  aarch64|arm64)
    APPIMAGE_ARCH="aarch64"
    FLUTTER_ARCH="arm64"
    ;;
  *)
    echo "Unsupported architecture: ${ARCH}" >&2
    exit 1
    ;;
esac

if [[ -z "${VERSION}" ]]; then
  VERSION="$(
    grep -E '^version:' "${PROJECT_ROOT}/pubspec.yaml" \
      | head -n 1 \
      | sed -E 's/^version:[[:space:]]*([^+[:space:]]+).*/\1/'
  )"
fi
if [[ -z "${VERSION}" ]]; then
  VERSION="1.0.0"
fi

BUNDLE_DIR="${PROJECT_ROOT}/build/linux/${FLUTTER_ARCH}/release/bundle"
APPDIR="${PROJECT_ROOT}/build/appimage/${APP_NAME}.AppDir"
TOOLING_DIR="${APPIMAGE_TOOLING_DIR:-${PROJECT_ROOT}/.tooling}"
RUNTIME_FILE="${TOOLING_DIR}/runtime-${APPIMAGE_ARCH}"
OUT_FILE="${OUTPUT_DIR}/${APP_NAME}-${VERSION}-${APPIMAGE_ARCH}.AppImage"

download_cached() {
  local url="$1"
  local dest="$2"
  local mode="$3"
  local tmp="${dest}.tmp.$$"

  mkdir -p "$(dirname "${dest}")"
  rm -f "${tmp}"
  echo "==> Downloading $(basename "${dest}") from ${url}..."
  if ! curl -fL --retry 3 --retry-delay 2 "${url}" -o "${tmp}"; then
    rm -f "${tmp}"
    return 1
  fi
  if [[ ! -s "${tmp}" ]]; then
    rm -f "${tmp}"
    echo "Error: Downloaded file is empty: ${url}" >&2
    return 1
  fi
  chmod "${mode}" "${tmp}"
  mv -f "${tmp}" "${dest}"
}

echo "==> AppImage Plan:"
echo "    Project Root : ${PROJECT_ROOT}"
echo "    Version      : ${VERSION}"
echo "    Arch         : ${APPIMAGE_ARCH} (Flutter: ${FLUTTER_ARCH})"
echo "    Bundle Dir   : ${BUNDLE_DIR}"
echo "    AppDir       : ${APPDIR}"
echo "    Output File  : ${OUT_FILE}"
echo "    Bundled git  : none (uses system git >= 2.30 per D7)"

if [[ "${DRY_RUN}" -eq 1 ]]; then
  echo "==> Dry run complete."
  exit 0
fi

if [[ "${SKIP_FLUTTER_BUILD}" -eq 0 ]]; then
  command -v flutter >/dev/null 2>&1 || {
    echo "Error: 'flutter' not found on PATH." >&2
    exit 1
  }
  echo "==> Running flutter build linux --release..."
  (
    cd "${PROJECT_ROOT}"
    SMART_GIT_SKIP_APPIMAGE_HOOK=1 flutter build linux --release
  )
fi

if [[ ! -x "${BUNDLE_DIR}/smart_git_client" ]]; then
  echo "Error: Expected compiled bundle at ${BUNDLE_DIR}/smart_git_client" >&2
  exit 1
fi

echo "==> Staging AppDir at ${APPDIR}..."
rm -rf "${APPDIR}"
mkdir -p \
  "${APPDIR}/usr/bin" \
  "${APPDIR}/usr/share/applications" \
  "${APPDIR}/usr/share/icons/hicolor/scalable/apps" \
  "${APPDIR}/usr/share/icons/hicolor/256x256/apps"

cp -a "${BUNDLE_DIR}/." "${APPDIR}/usr/bin/"

install -m 0755 "${PROJECT_ROOT}/linux/packaging/AppRun" "${APPDIR}/AppRun"
install -m 0644 "${PROJECT_ROOT}/linux/packaging/smart-git-client.desktop" \
  "${APPDIR}/smart-git-client.desktop"
install -m 0644 "${PROJECT_ROOT}/linux/packaging/smart-git-client.desktop" \
  "${APPDIR}/usr/share/applications/smart-git-client.desktop"

install -m 0644 "${PROJECT_ROOT}/linux/packaging/smart-git-client.svg" \
  "${APPDIR}/usr/share/icons/hicolor/scalable/apps/smart-git-client.svg"

if [[ -f "${PROJECT_ROOT}/linux/packaging/smart-git-client.png" ]]; then
  install -m 0644 "${PROJECT_ROOT}/linux/packaging/smart-git-client.png" \
    "${APPDIR}/smart-git-client.png"
  install -m 0644 "${PROJECT_ROOT}/linux/packaging/smart-git-client.png" \
    "${APPDIR}/.DirIcon"
  install -m 0644 "${PROJECT_ROOT}/linux/packaging/smart-git-client.png" \
    "${APPDIR}/usr/share/icons/hicolor/256x256/apps/smart-git-client.png"
elif command -v rsvg-convert >/dev/null 2>&1; then
  rsvg-convert -w 256 -h 256 \
    "${PROJECT_ROOT}/linux/packaging/smart-git-client.svg" \
    -o "${APPDIR}/smart-git-client.png"
  cp "${APPDIR}/smart-git-client.png" "${APPDIR}/.DirIcon"
  cp "${APPDIR}/smart-git-client.png" \
    "${APPDIR}/usr/share/icons/hicolor/256x256/apps/smart-git-client.png"
fi

APPIMAGETOOL_BIN="$(command -v appimagetool || true)"
if [[ -z "${APPIMAGETOOL_BIN}" ]]; then
  APPIMAGETOOL_BIN="${TOOLING_DIR}/appimagetool-${APPIMAGE_ARCH}.AppImage"
  if [[ "${REFRESH_CACHE}" -eq 1 || ! -x "${APPIMAGETOOL_BIN}" ]]; then
    TOOL_URL="https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-${APPIMAGE_ARCH}.AppImage"
    download_cached "${TOOL_URL}" "${APPIMAGETOOL_BIN}" 0755
  else
    echo "==> Using cached appimagetool: ${APPIMAGETOOL_BIN}"
  fi
fi

APPIMAGETOOL_RUN_MODE=()
APPIMAGETOOL_ARGS=(--no-appstream)
if APPIMAGETOOL_HELP="$("${APPIMAGETOOL_BIN}" --help 2>&1)"; then
  :
else
  APPIMAGETOOL_RUN_MODE=(--appimage-extract-and-run)
  APPIMAGETOOL_HELP="$("${APPIMAGETOOL_BIN}" --appimage-extract-and-run --help 2>&1 || true)"
fi

if printf '%s\n' "${APPIMAGETOOL_HELP}" | grep -q -- '--runtime-file'; then
  if [[ "${REFRESH_CACHE}" -eq 1 || ! -s "${RUNTIME_FILE}" ]]; then
    RUNTIME_URL="https://github.com/AppImage/type2-runtime/releases/download/continuous/runtime-${APPIMAGE_ARCH}"
    download_cached "${RUNTIME_URL}" "${RUNTIME_FILE}" 0644
  else
    echo "==> Using cached AppImage runtime: ${RUNTIME_FILE}"
  fi
  APPIMAGETOOL_ARGS+=(--runtime-file "${RUNTIME_FILE}")
fi

mkdir -p "${OUTPUT_DIR}"
rm -f "${OUT_FILE}" "${OUT_FILE}.sha256"

echo "==> Packaging ${OUT_FILE}..."
ARCH="${APPIMAGE_ARCH}" "${APPIMAGETOOL_BIN}" \
  "${APPIMAGETOOL_RUN_MODE[@]}" \
  "${APPIMAGETOOL_ARGS[@]}" \
  "${APPDIR}" "${OUT_FILE}"

chmod 0755 "${OUT_FILE}"
(
  cd "${OUTPUT_DIR}"
  sha256sum "$(basename "${OUT_FILE}")" > "$(basename "${OUT_FILE}").sha256"
)

echo "==> AppImage built successfully:"
ls -lh "${OUT_FILE}" "${OUT_FILE}.sha256"
