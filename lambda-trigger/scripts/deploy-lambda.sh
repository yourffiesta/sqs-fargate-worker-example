#!/bin/bash
set -e

cd "$(dirname "$0")/.."

# 설정
AWS_PROFILE=${AWS_PROFILE:-stephow}
AWS_REGION=${AWS_REGION:-ap-northeast-2}
FUNCTION_NAME=sqs-to-fargate-trigger
ROLE_NAME=lambda-ecs-runner-role

echo "=== Lambda 함수 배포 ==="

# AWS Account ID
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --profile $AWS_PROFILE --query Account --output text)

# IAM Role ARN
ROLE_ARN="arn:aws:iam::${AWS_ACCOUNT_ID}:role/${ROLE_NAME}"

# Lambda 배포 패키지 생성
echo "Lambda 배포 패키지 생성..."
TEMP_DIR=$(mktemp -d)
cp lambda/trigger.py $TEMP_DIR/
cd $TEMP_DIR
zip -r lambda.zip trigger.py
cd -

# Lambda 함수 존재 확인
FUNCTION_EXISTS=$(aws lambda get-function \
    --profile $AWS_PROFILE \
    --region $AWS_REGION \
    --function-name $FUNCTION_NAME 2>/dev/null || echo "not_found")

if [[ "$FUNCTION_EXISTS" == "not_found" ]]; then
    echo "Lambda 함수 생성..."
    aws lambda create-function \
        --profile $AWS_PROFILE \
        --region $AWS_REGION \
        --function-name $FUNCTION_NAME \
        --runtime python3.11 \
        --role $ROLE_ARN \
        --handler trigger.lambda_handler \
        --zip-file fileb://$TEMP_DIR/lambda.zip \
        --timeout 60 \
        --memory-size 256 \
        --environment "Variables={
            ECS_CLUSTER=sqs-lambda-cluster,
            TASK_DEFINITION=sqs-worker-lambda-task,
            CONTAINER_NAME=worker,
            S3_OUTPUT_BUCKET=stephow-knowledge-base-dev,
            S3_OUTPUT_PREFIX=processed/
        }"
else
    echo "Lambda 함수 업데이트..."
    aws lambda update-function-code \
        --profile $AWS_PROFILE \
        --region $AWS_REGION \
        --function-name $FUNCTION_NAME \
        --zip-file fileb://$TEMP_DIR/lambda.zip

    aws lambda update-function-configuration \
        --profile $AWS_PROFILE \
        --region $AWS_REGION \
        --function-name $FUNCTION_NAME \
        --timeout 60 \
        --memory-size 256 \
        --environment "Variables={
            ECS_CLUSTER=sqs-lambda-cluster,
            TASK_DEFINITION=sqs-worker-lambda-task,
            CONTAINER_NAME=worker,
            S3_OUTPUT_BUCKET=stephow-knowledge-base-dev,
            S3_OUTPUT_PREFIX=processed/
        }"
fi

rm -rf $TEMP_DIR

echo ""
echo "=== 완료 ==="
echo "Lambda 함수: $FUNCTION_NAME"
echo ""
echo "다음 단계:"
echo "1. Lambda 환경변수에서 SUBNETS, SECURITY_GROUPS 설정"
echo "2. SQS 트리거 연결"
