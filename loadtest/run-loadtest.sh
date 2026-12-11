#!/usr/bin/env bash
# run-loadtest.sh <alb-dns-or-url> [vus] [plateau]   (env P95_MS, default 1200)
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
echo "k6: $target vus=$vus plateau=$plateau p95<${P95_MS:-1200}ms start=$stamp"
docker run --rm -i \
  -e BASE_URL="$target" -e VUS="$vus" -e PLATEAU="$plateau" -e P95_MS="${P95_MS:-1200}" \
  -v "$here:/scripts" -v "$out:/out" \
  grafana/k6:latest run --summary-export "/out/load-01-k6-summary-$stamp.json" /scripts/steady.js \
  | tee "$out/load-01-k6-$stamp.txt"
