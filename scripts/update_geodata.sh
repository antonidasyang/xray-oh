#!/usr/bin/env bash
# Refreshes the geoip.dat / geosite.dat bundled in entry/src/main/resources/rawfile/
# from the release branch of XTLS/Xray-rules-dat (the files Xray-core's own CI uses),
# checking each against its published .sha256sum. The VPN extension copies them into
# its filesDir on start (see GeoData.ets) whenever geodata.version changes.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="${ROOT_DIR}/entry/src/main/resources/rawfile"
BASE="https://raw.githubusercontent.com/XTLS/Xray-rules-dat/release"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT
mkdir -p "${DEST}"

fetch() { # <path in repo> <file name to install>
  local src="$1" name="$2" want got
  curl -fsSL --retry 3 -o "${TMP}/${name}" "${BASE}/${src}"
  want="$(curl -fsSL --retry 3 "${BASE}/${src}.sha256sum" | awk '{print $1}')"
  got="$(shasum -a 256 "${TMP}/${name}" | awk '{print $1}')"
  if [[ -z "${want}" || "${want}" != "${got}" ]]; then
    echo "ERROR: ${src}: sha256 ${got} does not match published ${want}" >&2
    exit 1
  fi
  echo "${name}: $(du -h "${TMP}/${name}" | cut -f1) sha256 ${got}"
}

fetch geoip/geoip-lite.dat geoip.dat
fetch geosite/geosite.dat geosite.dat

mv "${TMP}/geoip.dat" "${TMP}/geosite.dat" "${DEST}/"
# Content hash of both files: the extension recopies when this changes.
cat "${DEST}/geoip.dat" "${DEST}/geosite.dat" | shasum -a 256 | cut -c1-16 > "${DEST}/geodata.version"
echo "Installed into ${DEST} (version $(cat "${DEST}/geodata.version"))"
