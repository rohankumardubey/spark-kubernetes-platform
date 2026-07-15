#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

TOOLS_DIR="${ROOT_DIR}/.tools"
BIN_DIR="${TOOLS_DIR}/bin"
DOWNLOAD_DIR="${TOOLS_DIR}/downloads"
mkdir -p "${BIN_DIR}" "${DOWNLOAD_DIR}"

os=$(uname -s | tr '[:upper:]' '[:lower:]')
arch=$(uname -m)
case "${arch}" in
    x86_64) arch=amd64 ;;
    arm64 | aarch64) arch=arm64 ;;
    *) die "Unsupported architecture for tool bootstrap: ${arch}" ;;
esac
case "${os}" in
    darwin | linux) ;;
    *) die "Unsupported operating system for tool bootstrap: ${os}" ;;
esac

sha256() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}

download() {
    local url=$1
    local output=$2
    local expected=$3
    if [[ ! -f "${output}" ]]; then
        log "Downloading $(basename "${output}")"
        curl -fL --retry 3 --retry-delay 2 "${url}" -o "${output}"
    fi
    local actual
    actual=$(sha256 "${output}")
    [[ "${actual}" == "${expected}" ]] || die "Checksum mismatch for ${output}: ${actual}"
}

case "${os}-${arch}" in
    darwin-amd64)
        kind_sha=a8b3cf77b2ad77aec5bf710d1a2589d9117576132af812885cad41e9dede4d4e
        helm_sha=8bc0c1f85f8738cc3cda4a2cc73047145bcdcb1f4d9cdcc29073037bfb22fa2e
        kubeconform_sha=c6771cc894d82e1b12f35ee797dcda1f7da6a3787aa30902a15c264056dd40d4
        gitleaks_sha=edf5a507008b0d2ef4959575772772770586409c1f6f74dabf19cbe7ec341ced
        shfmt_sha=b6890a0009abf71d36d7c536ad56e3132c547ceb77cd5d5ee62b3469ab4e9417
        trivy_sha=ee5e60df8a98e5b89fd74a6d86f9e5c7e9a266a35002cb1e43291698b3bfee08
        ;;
    darwin-arm64)
        kind_sha=88bf554fe9da6311c9f8c2d082613c002911a476f6b5090e9420b35d84e70c5c
        helm_sha=68bfbdc022c543a2a022597b20298216877e98abe6e4a345d3ecf114d79cae5f
        kubeconform_sha=b5d32b2cb77f9c781c976b20a85e2d0bc8f9184d5d1cfe665a2f31a19f99eeb9
        gitleaks_sha=d942f3ad147250c9edbaab3fed9e482f98d3b59ba10ae97b8d75647e3ade492c
        shfmt_sha=650970603b5946dc6041836ddcfa7a19d99b5da885e4687f64575508e99cf718
        trivy_sha=88f208680dc05da2b459e19b4f5aa2b4dc7c2117892ba4aab2ae63baba330016
        ;;
    linux-amd64)
        kind_sha=eb244cbafcc157dff60cf68693c14c9a75c4e6e6fedaf9cd71c58117cb93e3fa
        helm_sha=0093eb572e3d2380f094df162ddb525e219249de88957afe24cfbb19632acd36
        kubeconform_sha=c31518ddd122663b3f3aa874cfe8178cb0988de944f29c74a0b9260920d115d3
        gitleaks_sha=a65b5253807a68ac0cafa4414031fd740aeb55f54fb7e55f386acb52e6a840eb
        shfmt_sha=70aa99784703a8d6569bbf0b1e43e1a91906a4166bf1a79de42050a6d0de7551
        trivy_sha=bbb64b9695866ce4a7a8f5c9592002c5961cab378577fa3f8a040df362b9b2ea
        ;;
    linux-arm64)
        kind_sha=8e1014e87c34901cc422a1445866835d1e666f2a61301c27e722bdeab5a1f7e4
        helm_sha=8de5a0c9a47431e59fd560e91e0779c8cf9316c383da7efb84128a4c339ecb2d
        kubeconform_sha=cc907ccf9e3c34523f0f32b69745265e0a6908ca85b92f41931d4537860eb83c
        gitleaks_sha=eff65261156100e5d94a6b3dec313d532fddfe19ae1590bf7a2b4f2699128356
        shfmt_sha=2091a31afd47742051a77bf7cfd175533ab07e924c20ef3151cd108fa1cab5b0
        trivy_sha=2ca2c023109c2db6b2b77366b6717291452d4531167377d95c79547f0c8e3467
        ;;
esac

kind_file="${DOWNLOAD_DIR}/kind-${os}-${arch}"
download "https://kind.sigs.k8s.io/dl/v${KIND_VERSION}/kind-${os}-${arch}" "${kind_file}" "${kind_sha}"
install -m 0755 "${kind_file}" "${BIN_DIR}/kind"

helm_archive="${DOWNLOAD_DIR}/helm-v${HELM_VERSION}-${os}-${arch}.tar.gz"
download "https://get.helm.sh/helm-v${HELM_VERSION}-${os}-${arch}.tar.gz" "${helm_archive}" "${helm_sha}"
tar -xzf "${helm_archive}" -C "${DOWNLOAD_DIR}"
install -m 0755 "${DOWNLOAD_DIR}/${os}-${arch}/helm" "${BIN_DIR}/helm"

kubeconform_archive="${DOWNLOAD_DIR}/kubeconform-${os}-${arch}.tar.gz"
download "https://github.com/yannh/kubeconform/releases/download/v${KUBECONFORM_VERSION}/kubeconform-${os}-${arch}.tar.gz" "${kubeconform_archive}" "${kubeconform_sha}"
tar -xzf "${kubeconform_archive}" -C "${BIN_DIR}" kubeconform
chmod 0755 "${BIN_DIR}/kubeconform"

gitleaks_archive="${DOWNLOAD_DIR}/gitleaks_${GITLEAKS_VERSION}_${os}_${arch}.tar.gz"
download "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_${os}_${arch}.tar.gz" "${gitleaks_archive}" "${gitleaks_sha}"
tar -xzf "${gitleaks_archive}" -C "${BIN_DIR}" gitleaks
chmod 0755 "${BIN_DIR}/gitleaks"

shfmt_file="${DOWNLOAD_DIR}/shfmt-v${SHFMT_VERSION}-${os}-${arch}"
download "https://github.com/mvdan/sh/releases/download/v${SHFMT_VERSION}/shfmt_v${SHFMT_VERSION}_${os}_${arch}" "${shfmt_file}" "${shfmt_sha}"
install -m 0755 "${shfmt_file}" "${BIN_DIR}/shfmt"

case "${os}" in
    darwin) trivy_os=macOS ;;
    linux) trivy_os=Linux ;;
esac
case "${arch}" in
    amd64) trivy_arch=64bit ;;
    arm64) trivy_arch=ARM64 ;;
esac
trivy_archive="${DOWNLOAD_DIR}/trivy_${TRIVY_VERSION}_${trivy_os}-${trivy_arch}.tar.gz"
download \
    "https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_${trivy_os}-${trivy_arch}.tar.gz" \
    "${trivy_archive}" "${trivy_sha}"
tar -xzf "${trivy_archive}" -C "${BIN_DIR}" trivy
chmod 0755 "${BIN_DIR}/trivy"

if [[ ! -x "${BIN_DIR}/kubectl" && -x /Applications/Docker.app/Contents/Resources/bin/kubectl ]]; then
    ln -sf /Applications/Docker.app/Contents/Resources/bin/kubectl "${BIN_DIR}/kubectl"
fi

require_command uv
uv sync --frozen

log "Pinned tools installed under ${TOOLS_DIR}; no global packages were changed"
