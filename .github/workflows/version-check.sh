#!/usr/bin/env bash
set -euo pipefail

hub_image=${1:?需要 Docker Hub 的镜像仓库名}
ghcr_image=${2:?需要 GHCR 的镜像仓库名}
alpine_pattern='^[0-9]+\.[0-9]+\.[0-9]+$'
overlay_pattern='^3(\.[0-9]+){2,3}$'

latest_alpine=$(
    curl -fsSL --retry 3 'https://hub.docker.com/v2/repositories/library/alpine/tags/?page_size=100&ordering=last_updated' |
        jq -r --arg pattern "$alpine_pattern" '.results[].name | select(test($pattern))' |
        sort -Vr | sed -n '1p'
)
latest_overlay=$(
    gh api --paginate 'repos/just-containers/s6-overlay/releases?per_page=100' \
        --jq '.[] | select(.draft == false and .prerelease == false) | .tag_name | ltrimstr("v") | select(test("^3(\\.[0-9]+){2,3}$"))' |
        sort -Vr | sed -n '1p'
)

if [[ ! $latest_alpine =~ $alpine_pattern || ! $latest_overlay =~ $overlay_pattern ]]; then
    echo '::error::未找到可用的 Alpine 或 s6-overlay v3 稳定版本' >&2
    exit 1
fi

read_image_versions() {
    local image=$1 variant=$2 pull_output
    if pull_output=$(docker pull --quiet --platform linux/amd64 "$image" 2>&1); then
        # 读取已安装的版本，兼容没有版本标签的镜像。
        docker run --rm --pull=never --platform linux/amd64 --network none \
            --entrypoint /bin/sh "$image" -ec '
                alpine=$(cat /etc/alpine-release)
                if [ "$1" = s6v2 ]; then
                    echo "$alpine"
                    exit 0
                fi
                overlay=$(readlink /package/admin/s6-overlay)
                overlay=$(basename "$overlay")
                printf "%s %s\n" "$alpine" "${overlay#s6-overlay-}"
            ' sh "$variant"
    elif [[ $pull_output == *'manifest unknown'* ||
            $pull_output == *'Error response from daemon:'*' not found'* ]]; then
        echo "$image 尚未发布" >&2
    else
        printf '::error::无法检查 %s\n%s\n' "$image" "$pull_output" >&2
        return 1
    fi
}

version_is_newer() {
    [[ $1 != "$2" && $(printf '%s\n' "$1" "$2" | sort -V | tail -n 1) == "$1" ]]
}

# 两条发布线和两个仓库共用同一 Alpine 版本，避免上游标签回退导致降级。
alpine=$(<version.txt)
overlay=$latest_overlay
[[ $alpine =~ $alpine_pattern ]] || { echo '::error::version.txt 格式无效' >&2; exit 1; }
if version_is_newer "$latest_alpine" "$alpine"; then
    alpine=$latest_alpine
fi
echo "上游版本：Alpine $latest_alpine，s6-overlay $latest_overlay"

v2_versions=()
v3_versions=()
for repo in "$hub_image" "$ghcr_image"; do
    v2=$(read_image_versions "$repo:latest" s6v2)
    v3=$(read_image_versions "$repo:latest-s6v3" s6v3)
    echo "$repo：s6v2 ${v2:-未发布}，s6v3 ${v3:-未发布}"
    v2_versions+=("$v2")
    v3_versions+=("$v3")
    if [[ -n $v3 ]]; then
        published_overlay=${v3#* }
        if [[ $v3 != *" "* || ! $published_overlay =~ $overlay_pattern ]]; then
            echo "::error::无法解析 $repo:latest-s6v3 版本：$v3" >&2
            exit 1
        fi
        if version_is_newer "$published_overlay" "$overlay"; then
            overlay=$published_overlay
        fi
    fi
    for published in "$v2" "${v3%% *}"; do
        [[ -n $published ]] || continue
        if [[ ! $published =~ $alpine_pattern ]]; then
            echo "::error::无法解析 $repo Alpine 版本：$published" >&2
            exit 1
        fi
        if version_is_newer "$published" "$alpine"; then
            alpine=$published
        fi
    done
done

should_build=false
if [[ ${FORCE_BUILD:-false} == true ||
      ${v2_versions[0]} != "$alpine" || ${v2_versions[1]} != "$alpine" ||
      ${v3_versions[0]} != "$alpine $overlay" || ${v3_versions[1]} != "$alpine $overlay" ]]; then
    should_build=true
fi
echo "构建：$should_build，Alpine $alpine，s6-overlay v3 $overlay"

{
    printf 'should_build=%s\n' "$should_build"
    printf 'full_version=%s\n' "$alpine"
    printf 'minor_version=%s\n' "${alpine%.*}"
    printf 's6_overlay_version=%s\n' "$overlay"
} >> "${GITHUB_OUTPUT:?需要设置 GITHUB_OUTPUT}"
