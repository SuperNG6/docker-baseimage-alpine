#!/usr/bin/env bash
set -euo pipefail

dir=${1:?需要下载的 digest 目录}
variants=(s6v2 s6v3)
# 两个变体必须各自包含全部平台。两组检查完成前不更新公开标签。
for variant in "${variants[@]}"; do
    refs=()
    for file in "$dir"/digests-"$variant"-*/*; do
        digest=${file##*/}
        [[ -f $file && $digest =~ ^[0-9a-f]{64}$ ]]
        refs+=("$DOCKER_IMAGE@sha256:$digest")
    done
    docker buildx imagetools create --dry-run "${refs[@]}" | jq -e --argjson expected "$PLATFORMS" '
        [.manifests[]
          | select(.annotations["vnd.docker.reference.type"] != "attestation-manifest")
          | .platform
          | if .architecture == "arm64" and .variant == "v8" then del(.variant) else . end
          | [.os, .architecture, .variant // empty] | join("/")
        ] | sort == ($expected | sort)
    '
    printf '%s\n' "${refs[@]}" > "$dir/$variant.refs"
done

for variant in "${variants[@]}"; do
    mapfile -t refs < "$dir/$variant.refs"
    suffix=
    if [[ $variant == s6v3 ]]; then suffix=-s6v3; fi
    tags=()
    for repo in "$DOCKER_IMAGE" "$GHCR_IMAGE"; do
        tags+=(-t "$repo:$VERSION$suffix" -t "$repo:$MINOR$suffix" -t "$repo:latest$suffix")
    done
    docker buildx imagetools create "${tags[@]}" "${refs[@]}"
    for repo in "$DOCKER_IMAGE" "$GHCR_IMAGE"; do
        docker buildx imagetools inspect "$repo:$VERSION$suffix"
    done
done
