#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="$ROOT/.demo"
INFRA="$WORK/infra"
AWS_REGION="${AWS_REGION:-us-east-1}"
PROVISIONED=false

for command in aws terraform go python3 git; do
  command -v "$command" >/dev/null || {
    echo "Missing required command: $command" >&2
    exit 1
  }
done

aws sts get-caller-identity >/dev/null

rm -rf "$WORK"
mkdir -p "$INFRA"
cp "$ROOT/main.tf" "$INFRA/main.tf"

python3 -m venv "$WORK/venv"
"$WORK/venv/bin/pip" install --quiet -r "$ROOT/requirements.txt"
go build -o "$WORK/parse-plan" "$ROOT/parse_plan.go"

git -C "$INFRA" init --quiet
git -C "$INFRA" add main.tf
GIT_AUTHOR_NAME="Drift-to-PR Demo" \
GIT_AUTHOR_EMAIL="demo@local" \
GIT_COMMITTER_NAME="Drift-to-PR Demo" \
GIT_COMMITTER_EMAIL="demo@local" \
  git -C "$INFRA" commit --quiet -m "Define desired S3 bucket"

cleanup() {
  status=$?
  trap - EXIT
  if "$PROVISIONED"; then
    echo
    echo "Cleaning up the demo bucket..."
    cp "$ROOT/main.tf" "$INFRA/main.tf"
    terraform -chdir="$INFRA" destroy -auto-approve \
      -var="aws_region=$AWS_REGION" \
      -var="demo_id=$DEMO_ID" >/dev/null
  fi
  exit "$status"
}
trap cleanup EXIT

DEMO_ID="$(date +%s)"
echo "1/5 Provisioning the Terraform source of truth..."
terraform -chdir="$INFRA" init -input=false >/dev/null
terraform -chdir="$INFRA" apply -auto-approve \
  -var="aws_region=$AWS_REGION" \
  -var="demo_id=$DEMO_ID" >/dev/null
PROVISIONED=true
BUCKET="$(terraform -chdir="$INFRA" output -raw bucket_name)"
echo "    Created s3://$BUCKET"

echo
echo "2/5 Drifting the live bucket with the AWS CLI..."
aws s3api put-bucket-tagging \
  --region "$AWS_REGION" \
  --bucket "$BUCKET" \
  --tagging \
  'TagSet=[{Key=Environment,Value=manually-drifted},{Key=Owner,Value=brainboard-demo}]'
echo "    Environment: managed-by-terraform -> manually-drifted"

echo
echo "3/5 Detecting drift and extracting changed nodes with Go..."
terraform -chdir="$INFRA" plan -input=false -out=drift.tfplan \
  -var="aws_region=$AWS_REGION" \
  -var="demo_id=$DEMO_ID" >/dev/null
terraform -chdir="$INFRA" show -json drift.tfplan |
  "$WORK/parse-plan" >"$WORK/drift.json"
python3 -m json.tool "$WORK/drift.json"

echo
echo "4/5 Explaining drift and generating an HCL proposal with LangChain..."
"$WORK/venv/bin/python" "$ROOT/explain_drift.py" \
  "$WORK/drift.json" \
  "$INFRA/main.tf" \
  "$WORK/suggested_main.tf"
cp "$WORK/suggested_main.tf" "$INFRA/main.tf"
echo
echo "--- Suggested PR (accept the intentional live change) ---"
git -C "$INFRA" diff -- main.tf

echo
echo "5/5 Rejecting that proposal and reconciling AWS to the committed source..."
cp "$ROOT/main.tf" "$INFRA/main.tf"
terraform -chdir="$INFRA" apply -auto-approve drift.tfplan >/dev/null
LIVE_TAG="$(
  aws s3api get-bucket-tagging \
    --region "$AWS_REGION" \
    --bucket "$BUCKET" \
    --query "TagSet[?Key=='Environment'].Value | [0]" \
    --output text
)"
echo "    Live Environment tag: $LIVE_TAG"
echo "    Drift reconciled. Terraform remains the source of truth."
