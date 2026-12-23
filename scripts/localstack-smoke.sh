#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${LOCALSTACK_AUTH_TOKEN:?Set a LocalStack auth token in the environment}"
docker compose -f compose.localstack.yaml up -d --wait
terraform -chdir=infra/localstack init -input=false
terraform -chdir=infra/localstack apply -input=false -auto-approve
local_aws=(
    docker compose -f compose.localstack.yaml exec -T
    -e AWS_ACCESS_KEY_ID=test -e AWS_SECRET_ACCESS_KEY=test
    localstack aws --endpoint-url http://127.0.0.1:4566 --region us-east-1
)
"${local_aws[@]}" s3api get-bucket-versioning \
    --bucket three-tier-lab-release-manifests --query Status --output text | grep -Fx Enabled
"${local_aws[@]}" s3 cp \
    s3://three-tier-lab-release-manifests/releases/smoke.json - | grep -F '"service":"three-tier-demo"'
