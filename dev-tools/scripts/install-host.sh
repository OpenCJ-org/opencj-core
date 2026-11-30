#!/usr/bin/env bash
# Host prerequisites for the operational server installer.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
if [[ ${1:-} == --if-needed ]] && command -v docker >/dev/null && docker compose version >/dev/null 2>&1; then
    exit 0
fi
source /etc/os-release
case "${ID:-}:${VERSION_ID:-}" in
    ubuntu:24.04)
        docker_distribution=ubuntu
        docker_suite=noble
        ;;
    debian:13)
        docker_distribution=debian
        docker_suite=trixie
        ;;
    *)
        echo 'This installer supports Ubuntu 24.04 LTS and Debian 13 (trixie).' >&2
        exit 1
        ;;
esac
if [[ "$(uname -m)" != x86_64 ]]; then
    echo 'An x86_64 host is required.' >&2
    exit 1
fi
privilege=()
if [[ $(id -u) != 0 ]]; then
    privilege=(sudo)
fi
"${privilege[@]}" apt-get update
"${privilege[@]}" apt-get install -y git python3 ca-certificates curl rsync openssh-client passwd adduser gnupg sudo tzdata
if ! command -v docker >/dev/null; then
    "${privilege[@]}" install -m 0755 -d /etc/apt/keyrings
    "${privilege[@]}" curl --proto '=https' --tlsv1.2 -fsSL \
        "https://download.docker.com/linux/$docker_distribution/gpg" -o /etc/apt/keyrings/docker.asc
    "${privilege[@]}" chmod a+r /etc/apt/keyrings/docker.asc
    printf '%s\n' 'Types: deb' "URIs: https://download.docker.com/linux/$docker_distribution" \
        "Suites: $docker_suite" 'Components: stable' 'Architectures: amd64' \
        'Signed-By: /etc/apt/keyrings/docker.asc' \
        | "${privilege[@]}" tee /etc/apt/sources.list.d/docker.sources >/dev/null
    "${privilege[@]}" apt-get update
    "${privilege[@]}" apt-get install -y docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin
fi
if ! docker compose version >/dev/null 2>&1; then
    echo 'Existing Docker lacks Compose v2+. Install its matching Compose plugin; existing packages were preserved.' >&2
    exit 1
fi
if ! docker info >/dev/null 2>&1; then
    echo 'Docker is installed but not accessible. Run setup as root or configure Docker access and reconnect.' >&2
    echo 'See https://docs.docker.com/engine/install/linux-postinstall/ (Docker access grants root-level power).' >&2
    exit 1
fi
