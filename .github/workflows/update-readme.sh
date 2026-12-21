#!/usr/bin/env bash
set -euo pipefail

version=${1:?需要 Alpine 版本}
overlay=${2:?需要 s6-overlay v3 版本}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $overlay =~ ^3(\.[0-9]+){2,3}$ ]]

printf '%s\n' "$version" > version.txt
sed -i -e "s/^ARG VERSION=.*/ARG VERSION=$version/" \
       -e "s/^ARG S6_OVERLAY_VERSION=.*/ARG S6_OVERLAY_VERSION=$overlay/" Dockerfile
grep -Fxq "ARG VERSION=$version" Dockerfile
grep -Fxq "ARG S6_OVERLAY_VERSION=$overlay" Dockerfile

if ! grep -Fxq "Alpine v$version" README.md; then
    grep -Fxq '<!-- releases -->' README.md
    sed -i "/^<!-- releases -->$/a\\\n### $(date -u +%F) 更新\\nAlpine v$version" README.md
fi
