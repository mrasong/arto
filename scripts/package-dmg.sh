#!/usr/bin/env bash
set -euo pipefail

APP_NAME="Arto"
ARCH_ARG="${1:-universal}"
VERSION_ARG="${2:-}"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${REPO_ROOT}/dist"
INFO_PLIST_SRC="${REPO_ROOT}/Resources/Info.plist"
ICON_SRC="${REPO_ROOT}/Resources/AppIcon.icon"
DMG_BG_SRC="${REPO_ROOT}/Resources/dmg-background.png"

if [[ -n "${VERSION_ARG}" ]]; then
  VERSION="${VERSION_ARG#v}"
else
  VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${INFO_PLIST_SRC}")"
fi

case "${ARCH_ARG}" in
  arm64|x86_64|universal|all)
    ;;
  *)
    echo "Usage: $0 <arm64|x86_64|universal|all> [version]" >&2
    exit 2
    ;;
esac

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/arto-dmg.XXXXXX")"
trap 'rm -rf "${WORK_DIR}"' EXIT

mkdir -p "${DIST_DIR}"

build_universal_binary() {
  echo "==> Building universal release binary (arm64 + x86_64)…" >&2
  local bin_dir
  bin_dir="$(
    cd "${REPO_ROOT}"
    swift build -c release --arch arm64 --arch x86_64 >&2
    swift build -c release --arch arm64 --arch x86_64 --show-bin-path
  )"
  local universal_bin="${bin_dir}/${APP_NAME}"
  if [[ ! -f "${universal_bin}" ]]; then
    echo "Error: expected universal binary at ${universal_bin}" >&2
    exit 1
  fi
  lipo -info "${universal_bin}" >&2
  echo "${universal_bin}"
}

bundle_for_arch() {
  local arch="$1"
  local binary_path="$2"
  local app_bundle="${WORK_DIR}/${arch}/${APP_NAME}.app"

  rm -rf "${app_bundle}"
  mkdir -p "${app_bundle}/Contents/MacOS" "${app_bundle}/Contents/Resources"

  cp "${binary_path}" "${app_bundle}/Contents/MacOS/${APP_NAME}"
  chmod +x "${app_bundle}/Contents/MacOS/${APP_NAME}"

  cp "${INFO_PLIST_SRC}" "${app_bundle}/Contents/Info.plist"
  plutil -replace CFBundleShortVersionString -string "${VERSION}" "${app_bundle}/Contents/Info.plist"

  xcrun actool "${ICON_SRC}" \
    --compile "${app_bundle}/Contents/Resources" \
    --output-format human-readable-text \
    --notices --warnings --errors \
    --output-partial-info-plist "${WORK_DIR}/assetcatalog_generated_info_${arch}.plist" \
    --app-icon AppIcon \
    --include-all-app-icons \
    --enable-on-demand-resources NO \
    --development-region en \
    --target-device mac \
    --minimum-deployment-target 15.0 \
    --platform macosx >&2

  codesign --force --deep --sign - "${app_bundle}" >&2
  codesign --verify --deep --strict "${app_bundle}" >&2

  echo "${app_bundle}"
}

create_dmg() {
  local arch="$1"
  local app_bundle="$2"
  local dmg_path="${DIST_DIR}/${APP_NAME}-${VERSION}-${arch}.dmg"
  local rw_dmg="${WORK_DIR}/${APP_NAME}-${VERSION}-${arch}-rw.dmg"
  local staging="${WORK_DIR}/staging-${arch}"
  local mount_dir="${WORK_DIR}/mount-${arch}"

  rm -rf "${staging}" "${dmg_path}" "${rw_dmg}" "${mount_dir}"
  mkdir -p "${staging}" "${mount_dir}"

  ditto "${app_bundle}" "${staging}/${APP_NAME}.app"
  ln -s /Applications "${staging}/Applications"

  if [[ -f "${DMG_BG_SRC}" ]]; then
    mkdir -p "${staging}/.background"
    cp "${DMG_BG_SRC}" "${staging}/.background/background.png"
  fi

  echo "==> Creating writable DMG staging image for ${arch}…" >&2
  hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${staging}" \
    -fs HFS+ \
    -ov \
    -format UDRW \
    "${rw_dmg}" >&2

  local attach_output
  attach_output="$(hdiutil attach -readwrite -noverify -noautoopen "${rw_dmg}")"
  local device
  device="$(echo "${attach_output}" | awk '/^\/dev\// { print $1; exit }')"
  local mounted_volume
  mounted_volume="$(echo "${attach_output}" | awk -F'\t' '/\/Volumes\// { print $NF; exit }')"

  if [[ -n "${device}" && -n "${mounted_volume}" && -f "${mounted_volume}/.background/background.png" ]]; then
    echo "==> Applying Finder layout on ${mounted_volume} (Arto.app -> Applications)…" >&2
    local volume_name
    volume_name="$(basename "${mounted_volume}")"
    if ! osascript <<EOF >&2
tell application "Finder"
  tell disk "${volume_name}"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 800, 508}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 96
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:background.png"
    set position of item "${APP_NAME}.app" of container window to {165, 152}
    set position of item "Applications" of container window to {435, 152}
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
    then
      echo "Warning: Finder layout step skipped (headless or Automation permission unavailable)." >&2
    fi
    sync
    hdiutil detach "${device}" >&2 || hdiutil detach -force "${device}" >&2
  elif [[ -n "${device}" ]]; then
    hdiutil detach "${device}" >&2 || hdiutil detach -force "${device}" >&2
  fi

  echo "==> Compressing ${dmg_path}…" >&2
  hdiutil convert "${rw_dmg}" -format UDZO -imagekey zlib-level=9 -ov -o "${dmg_path}" >&2
  rm -f "${rw_dmg}"

  echo "${dmg_path}"
}

UNIVERSAL_BIN="$(build_universal_binary)"
BUILT_DMGS=()

package_variant() {
  local arch="$1"
  local bin_path="$UNIVERSAL_BIN"

  if [[ "${arch}" == "arm64" || "${arch}" == "x86_64" ]]; then
    bin_path="${WORK_DIR}/${APP_NAME}-${arch}"
    lipo -thin "${arch}" "${UNIVERSAL_BIN}" -output "${bin_path}"
  fi

  local app_bundle
  app_bundle="$(bundle_for_arch "${arch}" "${bin_path}")"
  local dmg_path
  dmg_path="$(create_dmg "${arch}" "${app_bundle}")"
  BUILT_DMGS+=("$(basename "${dmg_path}")")

  # Keep dist/Arto.app refreshed when building universal or all.
  if [[ "${arch}" == "universal" ]]; then
    rm -rf "${DIST_DIR}/${APP_NAME}.app"
    ditto "${app_bundle}" "${DIST_DIR}/${APP_NAME}.app"
  fi
}

if [[ "${ARCH_ARG}" == "all" ]]; then
  for arch in arm64 x86_64 universal; do
    package_variant "${arch}"
  done
else
  package_variant "${ARCH_ARG}"
fi

CHECKSUM_FILE="${DIST_DIR}/SHA256SUMS.txt"
(
  cd "${DIST_DIR}"
  shasum -a 256 "${BUILT_DMGS[@]}" > "${CHECKSUM_FILE}"
)

echo "==> Done! Artifacts in ${DIST_DIR}:"
ls -lh "${DIST_DIR}"/Arto-"${VERSION}"-*.dmg "${CHECKSUM_FILE}"
cat "${CHECKSUM_FILE}"
