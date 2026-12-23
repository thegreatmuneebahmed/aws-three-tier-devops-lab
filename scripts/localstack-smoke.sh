#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${LOCALSTACK_AUTH_TOKEN:?Set a LocalStack auth token in the environment}"
docker compose -f compose.localstack.yaml up -d --wait
terraform -chdir=infra/localstack init -input=false
terraform -chdir=infra/localstack apply -input=false -auto-approve
docker compose -f compose.localstack.yaml exec -T localstack awslocal s3api get-bucket-versioning \
    --bucket three-tier-lab-release-manifests --query Status --output text | grep -Fx Enabled
docker compose -f compose.localstack.yaml exec -T localstack awslocal s3 cp \
    s3://three-tier-lab-release-manifests/releases/smoke.json - | grep -F '"service":"three-tier-demo"'
