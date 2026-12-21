#!/usr/bin/env bash
# Offline fixtures exercise the workflow script without pulling or publishing images.
set -euo pipefail
script="$(pwd)/.github/workflows/version-check.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export GITHUB_OUTPUT=$tmp/outputs
echo 3.25.1 > version.txt

curl() {
    printf '{"results":[{"name":"edge"},{"name":"3.99"},{"name":"%s"},{"name":"3.9.9"}]}' "${UPSTREAM:-3.25.1}"
}
gh() { echo "${OVERLAY:-3.2.3.2}"; }
docker() {
    local result
    case " $* " in
        *" hub:latest "*) result=${HUB2:-3.25.1} ;;
        *" hub:latest-s6v3 "*) result=${HUB3:-3.25.1 3.2.3.2} ;;
        *" ghcr:latest "*) result=${GHCR2:-3.25.1} ;;
        *" ghcr:latest-s6v3 "*) result=${GHCR3:-3.25.1 3.2.3.2} ;;
        *) return 1 ;;
    esac
    case $result in
        missing) echo 'manifest unknown' >&2; return 1 ;;
        error) echo 'network timeout' >&2; return 1 ;;
    esac
    if [[ $1 == run ]]; then echo "$result"; fi
}
export -f curl gh docker

check() {
    : > "$GITHUB_OUTPUT"
    bash "$script" hub ghcr > log || { cat log; exit 1; }
    diff -u - "$GITHUB_OUTPUT" <<EXPECTED
should_build=$1
full_version=$2
minor_version=${2%.*}
s6_overlay_version=$3
EXPECTED
}
check false 3.25.1 3.2.3.2
HUB2=3.24.1 GHCR2=3.24.1 check true 3.25.1 3.2.3.2
GHCR2=missing check true 3.25.1 3.2.3.2
HUB3=missing check true 3.25.1 3.2.3.2
UPSTREAM=3.26.1 check true 3.26.1 3.2.3.2
OVERLAY=3.2.3.10 check true 3.25.1 3.2.3.10
UPSTREAM=3.24.8 HUB2=3.26.0 GHCR3='3.25.1 3.3.0.0' check true 3.26.0 3.3.0.0
UPSTREAM=3.24.1 HUB2=missing HUB3=missing GHCR2=missing GHCR3=missing check true 3.25.1 3.2.3.2
FORCE_BUILD=true check true 3.25.1 3.2.3.2

for invalid in error invalid '3.25.1 2.2.0.3'; do
    if GHCR3="$invalid" bash "$script" hub ghcr >log 2>&1; then
        echo "Expected version check to fail on $invalid" >&2
        exit 1
    fi
done
echo 'Version checks passed'
