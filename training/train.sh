#!/bin/zsh
# 이미지 비밀번호 찾기를 다시 학습할 때: ./train.sh [작업 폴더]
set -euo pipefail
cd "${0:A:h}"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
renice 10 -p $$ >/dev/null   # 다른 작업에 양보한다
WORK=${1:-$(mktemp -d)}; mkdir -p "$WORK"
build() { xcrun swiftc -swift-version 5 -O -parse-as-library -target arm64-apple-macosx26.0 ../Words.swift ../Core.swift ../ImageSecret.swift ../SecretTrees.swift ../Quick.swift Generate.swift Mix.swift Train.swift -o "$WORK/trainer"; }
[ -f ../SecretTrees.swift ] || printf 'enum SecretTrees { static let base: Float = 0; static let threshold: Float = 0.5; static let trees: [[ImageSecret.Node]] = [] }\n' > ../SecretTrees.swift
build
[ -f "$WORK/train.json" ] || "$WORK/trainer" make "$WORK" ${TRAIN:-6000} same 0 train
[ -f "$WORK/tune.json" ] || "$WORK/trainer" make "$WORK" ${CHECK:-1000} same 2000000 tune
[ -f "$WORK/same.json" ] || "$WORK/trainer" make "$WORK" ${CHECK:-1000} same 4000000 same
[ -f "$WORK/new.json" ] || "$WORK/trainer" make "$WORK" ${CHECK:-1000} new 0 new
[ -f "$WORK/mix.json" ] || "$WORK/trainer" make "$WORK" ${MIX:-4000} mix 0 mix
[ -f "$WORK/fresh.json" ] || "$WORK/trainer" make "$WORK" ${CHECK:-1000} fresh 0 fresh
[ -f "$WORK/last.json" ] || "$WORK/trainer" make "$WORK" ${CHECK:-1000} last 0 last
[ -f "$WORK/wide.json" ] || "$WORK/trainer" make "$WORK" ${WIDE:-500} wide 0 wide
"$WORK/trainer" train "$WORK" ../SecretTrees.swift
build
"$WORK/trainer" test "$WORK" same new fresh last wide
