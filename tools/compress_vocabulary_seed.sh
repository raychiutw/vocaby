#!/bin/sh
# 把詞庫原檔壓成 App 內的 LZFSE 檔,並寫出原檔的 SHA-256 供 App 載入時比對(LZFSE 本身沒有校驗碼)。
# Xcode 的「Compress Vocabulary Seed」建置階段呼叫;原檔 VocabularySeed.json 是唯一來源,產物不進 repo。
# 用法:compress_vocabulary_seed.sh <原檔> <輸出的 .lzfse> <輸出的 .sha256>
set -eu

source_file=$1
archive=$2
checksum=$3

rm -f "$archive" "$checksum"
[ -s "$source_file" ] || { echo "error: 詞庫原檔不存在或是空的:$source_file" >&2; exit 1; }

# 中途失敗不留下半成品。
trap 'rm -f "$archive" "$checksum"' EXIT

/usr/bin/compression_tool -encode -a lzfse -i "$source_file" -o "$archive"
# 出貨前先解回來比對,壓壞就讓建置失敗,不要等到使用者手機上才發現。
/usr/bin/compression_tool -decode -a lzfse -i "$archive" | /usr/bin/cmp - "$source_file" \
  || { echo "error: 詞庫壓縮後無法還原成原檔" >&2; exit 1; }
# 不用 pipe:sh 沒有 pipefail,shasum 失敗會寫出空的雜湊。
digest=$(/usr/bin/shasum -a 256 "$source_file")
printf '%s\n' "${digest%% *}" > "$checksum"

trap - EXIT
