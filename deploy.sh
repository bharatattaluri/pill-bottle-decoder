#!/usr/bin/env bash
# Deploys Pill Bottle Decoder: Lambda + Function URL (Bedrock) and the web page on Amplify Hosting.
# Usage: AWS_PROFILE=<profile> AWS_REGION=us-west-2 ./deploy.sh
set -euo pipefail
cd "$(dirname "$0")"

APP=pill-bottle-decoder
REGION="${AWS_REGION:-us-west-2}"
MODEL_ID="${MODEL_ID:-us.anthropic.claude-sonnet-4-5-20250929-v1:0}"
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
ROLE_ARN="arn:aws:iam::${ACCOUNT}:role/${APP}-lambda"
echo "Deploying to account ${ACCOUNT} in ${REGION}"

# 1. IAM role
if ! aws iam get-role --role-name "${APP}-lambda" >/dev/null 2>&1; then
  aws iam create-role --role-name "${APP}-lambda" --assume-role-policy-document '{
    "Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
  aws iam attach-role-policy --role-name "${APP}-lambda" \
    --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole
  aws iam put-role-policy --role-name "${APP}-lambda" --policy-name bedrock-invoke --policy-document '{
    "Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["bedrock:InvokeModel"],"Resource":"*"}]}'
  echo "Waiting for IAM role to propagate..."; sleep 10
fi

# 2. Lambda
rm -f /tmp/${APP}.zip && (cd lambda && zip -q /tmp/${APP}.zip handler.py)
if aws lambda get-function --function-name "$APP" --region "$REGION" >/dev/null 2>&1; then
  aws lambda update-function-code --function-name "$APP" --zip-file fileb:///tmp/${APP}.zip --region "$REGION" >/dev/null
else
  aws lambda create-function --function-name "$APP" --runtime python3.12 --handler handler.handler \
    --role "$ROLE_ARN" --zip-file fileb:///tmp/${APP}.zip --timeout 30 --memory-size 512 \
    --environment "Variables={MODEL_ID=${MODEL_ID}}" --region "$REGION" >/dev/null
  aws lambda wait function-active --function-name "$APP" --region "$REGION"
  aws lambda create-function-url-config --function-name "$APP" --auth-type NONE --region "$REGION" \
    --cors '{"AllowOrigins":["*"],"AllowMethods":["POST"],"AllowHeaders":["content-type"]}' >/dev/null
  aws lambda add-permission --function-name "$APP" --statement-id public-url --action lambda:InvokeFunctionUrl \
    --principal '*' --function-url-auth-type NONE --region "$REGION" >/dev/null
  # Cap concurrency so a public URL can't run up a Bedrock bill
  aws lambda put-function-concurrency --function-name "$APP" --reserved-concurrent-executions 5 --region "$REGION" >/dev/null || true
fi
API_URL=$(aws lambda get-function-url-config --function-name "$APP" --region "$REGION" --query FunctionUrl --output text)
echo "API: $API_URL"

# 3. Web page on Amplify Hosting
mkdir -p dist && sed "s#__API_URL__#${API_URL}#" web/index.html > dist/index.html
rm -f /tmp/${APP}-web.zip && (cd dist && zip -q /tmp/${APP}-web.zip index.html)
APP_ID=$(aws amplify list-apps --region "$REGION" --query "apps[?name=='${APP}'].appId | [0]" --output text)
if [ "$APP_ID" = "None" ] || [ -z "$APP_ID" ]; then
  APP_ID=$(aws amplify create-app --name "$APP" --region "$REGION" --query app.appId --output text)
  aws amplify create-branch --app-id "$APP_ID" --branch-name main --region "$REGION" >/dev/null
fi
read -r JOB_ID UPLOAD_URL < <(aws amplify create-deployment --app-id "$APP_ID" --branch-name main --region "$REGION" \
  --query '[jobId, zipUploadUrl]' --output text)
curl -s -T /tmp/${APP}-web.zip "$UPLOAD_URL" >/dev/null
aws amplify start-deployment --app-id "$APP_ID" --branch-name main --job-id "$JOB_ID" --region "$REGION" >/dev/null
echo "Live: https://main.${APP_ID}.amplifyapp.com"
