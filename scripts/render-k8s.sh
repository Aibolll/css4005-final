#!/usr/bin/env bash
# render-k8s.sh <out-dir>: render k8s/*.yaml with SAMPLE values (CI + local
# validation only; the real values are filled in by deploy.sh on the server).
set -euo pipefail
out=${1:?usage: render-k8s.sh <out-dir>}
export IMAGE=123456789012.dkr.ecr.us-east-1.amazonaws.com/ci-aibol-amantai-2384-app:0123abc
export GIT_SHA=0123abc SECRET_VERSION=0000000000000000 APP_NAME="Student Startups"
export APP_OWNER="Aibol Amantai (student ID: S23067378)" BUCKET=ci-aibol-amantai-2384-files
export DB_HOST=10.204.20.10 DB_NAME=campus AWS_REGION=us-east-1 HPA_CPU_TARGET=50
export PASSWORD_MIN_LENGTH=13 PASSWORD_REQUIRE_SYMBOL=false PRESIGN_EXPIRES_SECONDS=300 PREFIX=ci-aibol-amantai-2384
VARS='${IMAGE} ${GIT_SHA} ${SECRET_VERSION} ${APP_NAME} ${APP_OWNER} ${BUCKET} ${DB_HOST} ${DB_NAME} ${AWS_REGION} ${HPA_CPU_TARGET} ${PASSWORD_MIN_LENGTH} ${PASSWORD_REQUIRE_SYMBOL} ${PRESIGN_EXPIRES_SECONDS} ${PREFIX}'
cd "$(dirname "$0")/../k8s"
find . -name '*.yaml' | while read -r f; do
  mkdir -p "$out/$(dirname "$f")"
  envsubst "$VARS" < "$f" > "$out/$f"
done
echo "rendered into $out"
