#!/usr/bin/env bash
# Build on a development machine. The Pi only needs the resulting arm64 binary.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=${1:-"$here/upsnap-linux-arm64"}
[[ $out == /* ]] || out="$PWD/$out"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
git -c advice.detachedHead=false clone -q --depth 1 --branch 5.7.3 https://github.com/seriousm4x/UpSnap.git "$work/src"
cd "$work/src"
[[ $(git rev-parse HEAD) == 14b9e031d5a97728820fd978dac2fd78fc457005 ]]
git apply --unidiff-zero "$here/upstream.patch"
cp "$here"/wan*.go backend/pb/
cp "$here/WanPriority.svelte" frontend/src/lib/components/
(
    cd frontend
    CI=true HUSKY=0 pnpm install --frozen-lockfile --ignore-scripts
    PUBLIC_VERSION=5.7.3 pnpm run build
)
cp -R frontend/build/. backend/pb_public/
cd backend
go test ./pb -run 'TestOrder|TestSamples'
CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -trimpath \
    -ldflags='-s -w -X github.com/seriousm4x/upsnap/pb.Version=5.7.3' -o "$out" .
echo "Built $out"
