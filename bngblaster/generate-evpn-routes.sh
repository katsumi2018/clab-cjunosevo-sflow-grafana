#!/usr/bin/env bash
set -euo pipefail
IMAGE="ghcr.io/rtbrick/bngblaster:1.3.0"
LOCAL_PREF=100
VNI_LIST=(5100 5200 5300 5400 5500 5600)
cd -- "$(dirname -- "$0")"
mkdir -p routes
args=()
files=()
for i in {1..20}; do
    nh="10.0.$(( (i-1)/10 + 1 )).$(( (i-1)%10 + 2 ))"
    output=vtep$i.bgp
    files+=("$output")
    k=100
    for vni in "${VNI_LIST[@]}"; do
        k=$((k+1))
        printf -v mac '02:00:00:00:%02x:%02x' "$i" "$k"
        args+=("$nh" "10.$k.$i.0/24" 1 "$nh:$vni" "65000:$vni" "$vni" "$mac" "$output")
    done
done
runner=(docker)
if ! docker info >/dev/null 2>&1 && (( EUID != 0 )); then
    runner=(sudo docker)
fi
tmp=$(mktemp -d "$PWD/.routes.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
"${runner[@]}" run --rm -i --network none --user "$(id -u):$(id -g)" \
    --mount "type=bind,src=$tmp,dst=/out" --workdir /out \
    --entrypoint /bin/sh "$IMAGE" -eu -s -- "$LOCAL_PREF" "${args[@]}" <<'CONTAINER'
command -v bgpupdate >/dev/null || { echo 'bgpupdate not found' >&2; exit 1; }
pref=$1
shift
while [ "$#" -gt 0 ]; do
    append=
    if [ -s "$8" ]; then append=--append; fi
    bgpupdate --evpn-prefix -l "$pref" -n "$1" -p "$2" -P "$3" \
        --rd "$4" --rt "$5" --vni "$6" --router-mac "$7" -f "$8" $append
    shift 8
done
CONTAINER
for f in "${files[@]}"; do
    [[ -s "$tmp/$f" ]] || { echo "$f の生成失敗" >&2; exit 1; }
done
# Preserve the inodes of files already bind-mounted by containerlab.
for f in "${files[@]}"; do
    cat "$tmp/$f" > "routes/$f"
done
wc -c routes/*.bgp
