#!/bin/bash
set -e

# 설정
AWS_PROFILE=${AWS_PROFILE:-stephow}
AWS_REGION=${AWS_REGION:-us-west-2}
QUEUE_NAME=sqs-fargate-lambda-queue
DLQ_NAME=sqs-fargate-lambda-dlq
VISIBILITY_TIMEOUT=120  # Lambda timeout(60초)보다 길게 설정
MESSAGE_RETENTION=345600  # 4일 (초 단위)

echo "=== SQS Queue 초기 설정 ==="
echo "Profile: $AWS_PROFILE"
echo "Region: $AWS_REGION"
echo ""

# Main Queue 생성
echo "Main Queue 생성 중: $QUEUE_NAME"
MAIN_QUEUE_URL=$(aws sqs create-queue \
  --profile $AWS_PROFILE \
  --region $AWS_REGION \
  --queue-name $QUEUE_NAME \
  --attributes \
    VisibilityTimeout=$VISIBILITY_TIMEOUT,\
MessageRetentionPeriod=$MESSAGE_RETENTION \
  --query 'QueueUrl' \
  --output text 2>/dev/null || \
aws sqs get-queue-url \
  --profile $AWS_PROFILE \
  --region $AWS_REGION \
  --queue-name $QUEUE_NAME \
  --query 'QueueUrl' \
  --output text)

echo "Main Queue URL: $MAIN_QUEUE_URL"

# Main Queue ARN 가져오기
MAIN_QUEUE_ARN=$(aws sqs get-queue-attributes \
  --profile $AWS_PROFILE \
  --region $AWS_REGION \
  --queue-url $MAIN_QUEUE_URL \
  --attribute-names QueueArn \
  --query 'Attributes.QueueArn' \
  --output text)

echo "Main Queue ARN: $MAIN_QUEUE_ARN"
echo ""

# DLQ 생성
echo "DLQ 생성 중: $DLQ_NAME"
DLQ_URL=$(aws sqs create-queue \
  --profile $AWS_PROFILE \
  --region $AWS_REGION \
  --queue-name $DLQ_NAME \
  --attributes MessageRetentionPeriod=$MESSAGE_RETENTION \
  --query 'QueueUrl' \
  --output text 2>/dev/null || \
aws sqs get-queue-url \
  --profile $AWS_PROFILE \
  --region $AWS_REGION \
  --queue-name $DLQ_NAME \
  --query 'QueueUrl' \
  --output text)

echo "DLQ URL: $DLQ_URL"

# DLQ ARN 가져오기
DLQ_ARN=$(aws sqs get-queue-attributes \
  --profile $AWS_PROFILE \
  --region $AWS_REGION \
  --queue-url $DLQ_URL \
  --attribute-names QueueArn \
  --query 'Attributes.QueueArn' \
  --output text)

echo "DLQ ARN: $DLQ_ARN"
echo ""

# Main Queue에 DLQ 연결 (최대 3회 재시도)
echo "Main Queue에 DLQ 설정 중 (최대 재시도 3회)..."
cat > /tmp/redrive-attrs.json << EOF
{
  "RedrivePolicy": "{\"deadLetterTargetArn\":\"$DLQ_ARN\",\"maxReceiveCount\":3}"
}
EOF

aws sqs set-queue-attributes \
  --profile $AWS_PROFILE \
  --region $AWS_REGION \
  --queue-url $MAIN_QUEUE_URL \
  --attributes file:///tmp/redrive-attrs.json

rm /tmp/redrive-attrs.json

echo ""
echo "=== SQS 설정 완료 ==="
echo "Main Queue: $MAIN_QUEUE_NAME"
echo "  - URL: $MAIN_QUEUE_URL"
echo "  - ARN: $MAIN_QUEUE_ARN"
echo "  - Visibility Timeout: ${VISIBILITY_TIMEOUT}초"
echo "  - Message Retention: ${MESSAGE_RETENTION}초 (4일)"
echo ""
echo "Dead Letter Queue: $DLQ_NAME"
echo "  - URL: $DLQ_URL"
echo "  - ARN: $DLQ_ARN"
echo "  - 최대 재시도: 3회"
echo ""
echo "다음 단계:"
echo "  1. Lambda에 SQS 트리거 연결 필요"
echo "  2. Lambda 환경변수에 QUEUE_URL 설정 필요"
echo ""
