#!/usr/bin/env bash
# run-loadtest.sh <alb-dns-or-url> [vus] [plateau]
# Runs k6 in Docker (no install needed) from the student's laptop and saves the
# summary to evidence/. Watch the cluster at the same time (see README.md here).
set -euo pipefail
target=${1:?usage: run-loadtest.sh <alb-dns|https://alb-dns> [vus] [plateau]}
[[ "$target" == https://* ]] || target="https://$target"
vus=${2:-40}
plateau=${3:-10m}
here=$(cd "$(dirname "$0")" && pwd)
out="$here/../evidence"
stamp=$(date -u +%Y%m%dT%H%M%SZ)
echo "k6: $target vus=$vus plateau=$plateau start=$stamp"
docker run --rm -i \
  -e BASE_URL="$target" -e VUS="$vus" -e PLATEAU="$plateau" \
  -v "$here:/scripts" -v "$out:/out" \
  grafana/k6:latest run --summary-export "/out/load-01-k6-summary-$stamp.json" /scripts/steady.js \
  | tee "$out/load-01-k6-$stamp.txt"
