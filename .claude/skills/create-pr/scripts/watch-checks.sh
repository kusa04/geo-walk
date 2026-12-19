#!/usr/bin/env bash
# PR の checks を見張り、終わった check を 1 行ずつ出して、全部終わったら DONE 行を出して終了する。
# Monitor ツールから呼ぶ前提（stdout の 1 行 = 1 通知）。
#
#   watch-checks.sh <PR番号> [間隔秒=30]
#
# 出力:
#   <check名>: pass|fail|cancel|skipping   … check が 1 つ終わるたび
#   DONE: all-pass                          … 全部通った（skipping は通過扱い）
#   DONE: failed <check名>...               … 落ちた / キャンセルされたものがある
#   DONE: no-checks                         … 3 分待っても check が 1 つも登録されない
set -u

pr=${1:?PR 番号を渡す}
interval=${2:-30}
seen=""
empty_polls=0

while true; do
  # pending が残っていると gh は 0 以外で終わるが、stdout には一覧が出る。終了コードは見ない。
  rows=$(gh pr checks "$pr" --json name,bucket --jq '.[] | "\(.name)\t\(.bucket)"' 2>/dev/null || true)

  if [ -z "$rows" ]; then
    # PR を作った直後や push の直後は、まだ check が登録されていないことがある
    empty_polls=$((empty_polls + 1))
    if [ $((empty_polls * interval)) -ge 180 ]; then
      echo "DONE: no-checks"
      exit 0
    fi
    sleep "$interval"
    continue
  fi
  empty_polls=0

  pending=0
  failed=""
  while IFS=$'\t' read -r name bucket; do
    [ -z "$name" ] && continue
    case "$bucket" in
      pending) pending=$((pending + 1)); continue ;;
      fail | cancel) failed="$failed $name" ;;
    esac
    key="$name=$bucket"
    case "$seen" in
      *"|$key|"*) ;;
      *)
        echo "$name: $bucket"
        seen="$seen|$key|"
        ;;
    esac
  done <<EOF
$rows
EOF

  if [ "$pending" -eq 0 ]; then
    if [ -n "$failed" ]; then
      echo "DONE: failed$failed"
    else
      echo "DONE: all-pass"
    fi
    exit 0
  fi
  sleep "$interval"
done
