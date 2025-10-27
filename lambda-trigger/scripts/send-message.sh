#!/bin/bash
set -e

# 설정
AWS_PROFILE=${AWS_PROFILE:-stephow}
AWS_REGION=${AWS_REGION:-us-west-2}
QUEUE_URL=${QUEUE_URL:-https://sqs.us-west-2.amazonaws.com/285807177829/sqs-fargate-lambda-queue}

# 인자 파싱
S3_URI=$1
CPU=${2:-256}
MEMORY=${3:-512}

if [ -z "$S3_URI" ]; then
    echo "사용법: $0 <s3_uri> [cpu] [memory]"
    echo ""
    echo "예제:"
    echo "  $0 s3://bucket/path/file.txt"
    echo "  $0 s3://bucket/path/file.txt 512 1024"
    echo ""
    echo "CPU/Memory 조합:"
    echo "  256 : 512, 1024, 2048"
    echo "  512 : 1024, 2048, 3072, 4096"
    echo "  1024: 2048 ~ 8192 (1GB 단위)"
    echo "  2048: 4096 ~ 16384"
    echo "  4096: 8192 ~ 30720"
    exit 1
fi

# 메시지 생성
MESSAGE=$(cat <<EOF
{
  "s3_uri": "$S3_URI",
  "cpu": "$CPU",
  "memory": "$MEMORY"
}
EOF
)

echo "=== SQS 메시지 전송 ==="
echo "Queue: $QUEUE_URL"
echo "S3 URI: $S3_URI"
echo "CPU: $CPU"
echo "Memory: $MEMORY"
echo ""

# 메시지 전송
RESULT=$(aws sqs send-message \
  --profile $AWS_PROFILE \
  --region $AWS_REGION \
  --queue-url "$QUEUE_URL" \
  --message-body "$MESSAGE" \
  --output json)

MESSAGE_ID=$(echo $RESULT | grep -o '"MessageId": "[^"]*"' | cut -d'"' -f4)

echo "메시지 전송 완료!"
echo "Message ID: $MESSAGE_ID"
echo ""
echo "처리 상황 확인:"
echo "  Lambda 로그: aws logs tail /aws/lambda/sqs-to-fargate-trigger --profile $AWS_PROFILE --region $AWS_REGION --follow"
echo "  Worker 로그: aws logs tail /ecs/sqs-worker-lambda --profile $AWS_PROFILE --region $AWS_REGION --follow"
