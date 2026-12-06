#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

IMAGETOOL="${IMAGETOOL:-/data/weblogic/tools/imagetool/bin/imagetool.sh}"
REGISTRY_PREFIX="${REGISTRY_PREFIX:-docker.io/geraldapm}"
IMAGE_TAG="${IMAGE_TAG:-v1}"
CONTAINER_CLI="${CONTAINER_CLI:-}"
PUSH=false

ALL_DOMAINS=(apel jeruk mangga nanas)
SELECTED_DOMAINS=()

usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS] [DOMAIN...]

Build WebLogic WDT auxiliary images for one or more domains.
Defaults to all domains: ${ALL_DOMAINS[*]}

Options:
  -t, --tag TAG      Image tag version (default: ${IMAGE_TAG})
  -p, --push         Push built images to registry after building
  -h, --help         Show this help message

Environment variables:
  IMAGETOOL          Path to imagetool.sh (default: ${IMAGETOOL})
  REGISTRY_PREFIX    Registry/repo prefix (default: ${REGISTRY_PREFIX})
  IMAGE_TAG          Default image tag (default: ${IMAGE_TAG})
  CONTAINER_CLI      Container CLI for push (auto-detects podman or docker)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -t|--tag)
      if [[ $# -lt 2 ]]; then
        echo "Error: $1 requires a value" >&2
        exit 1
      fi
      IMAGE_TAG="$2"
      shift 2
      ;;
    -p|--push)
      PUSH=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *)
      SELECTED_DOMAINS+=("$1")
      shift
      ;;
  esac
done

if [[ ${#SELECTED_DOMAINS[@]} -eq 0 ]]; then
  SELECTED_DOMAINS=("${ALL_DOMAINS[@]}")
fi

if [[ ! -x "${IMAGETOOL}" ]]; then
  echo "Error: imagetool not found or not executable at ${IMAGETOOL}" >&2
  exit 1
fi

package_archive() {
  local wdt_dir="$1"
  local archive_zip="${wdt_dir}/archive.zip"

  rm -f "${archive_zip}"
  if command -v jar >/dev/null 2>&1; then
    jar cvf "${archive_zip}" -C "${wdt_dir}/archive" wlsdeploy
  elif command -v zip >/dev/null 2>&1; then
    (cd "${wdt_dir}/archive" && zip -r "${archive_zip}" wlsdeploy)
  else
    python3 -c '
import os, sys, zipfile
root, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zf:
    for dirpath, _, filenames in os.walk(os.path.join(root, "wlsdeploy")):
        for name in filenames:
            full = os.path.join(dirpath, name)
            zf.write(full, os.path.relpath(full, root))
' "${wdt_dir}/archive" "${archive_zip}"
  fi
}

build_domain() {
  local domain="$1"
  local wdt_dir="${REPO_ROOT}/domains/${domain}/wdt"
  local model_yaml="${wdt_dir}/model.yaml"
  local model_props="${wdt_dir}/model.properties"
  local archive_src="${wdt_dir}/archive/wlsdeploy"
  local archive_zip="${wdt_dir}/archive.zip"
  local image="${REGISTRY_PREFIX}/${domain}-gpmsystem-aux-image:${IMAGE_TAG}"

  for required in "${model_yaml}" "${model_props}" "${archive_src}"; do
    if [[ ! -e "${required}" ]]; then
      echo "Error: missing required path for domain '${domain}': ${required}" >&2
      exit 1
    fi
  done

  echo "==> Packaging WDT archive for '${domain}'"
  package_archive "${wdt_dir}"

  echo "==> Building auxiliary image: ${image}"
  "${IMAGETOOL}" createAuxImage \
    --tag "${image}" \
    --wdtModel "${model_yaml}" \
    --wdtVariables "${model_props}" \
    --wdtArchive "${archive_zip}"

  if [[ "${PUSH}" == "true" ]]; then
    if [[ -z "${CONTAINER_CLI}" ]]; then
      if command -v podman >/dev/null 2>&1; then
        CONTAINER_CLI="podman"
      elif command -v docker >/dev/null 2>&1; then
        CONTAINER_CLI="docker"
      else
        echo "Error: neither podman nor docker found in PATH" >&2
        exit 1
      fi
    fi
    echo "==> Pushing auxiliary image: ${image}"
    "${CONTAINER_CLI}" push "${image}"
  fi
}

for domain in "${SELECTED_DOMAINS[@]}"; do
  build_domain "${domain}"
done
