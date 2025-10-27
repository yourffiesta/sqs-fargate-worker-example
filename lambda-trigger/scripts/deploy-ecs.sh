#!/bin/bash
set -e

cd "$(dirname "$0")/.."

# 설정
AWS_PROFILE=${AWS_PROFILE:-stephow}
AWS_REGION=${AWS_REGION:-ap-northeast-2}
ECR_REPOSITORY=sqs-worker-lambda
IMAGE_TAG=${IMAGE_TAG:-latest}

echo "=== Lambda → ECS 방식: Docker 이미지 빌드 및 배포 ==="

# AWS Account ID
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --profile $AWS_PROFILE --query Account --output text)
ECR_REGISTRY="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
IMAGE_URI="${ECR_REGISTRY}/${ECR_REPOSITORY}:${IMAGE_TAG}"

echo "AWS Account: $AWS_ACCOUNT_ID"
echo "Image URI: $IMAGE_URI"

# ECR 로그인
echo "ECR 로그인..."
aws ecr get-login-password --profile $AWS_PROFILE --region $AWS_REGION | \
    podman login --username AWS --password-stdin $ECR_REGISTRY

# ECR Repository 생성 (없으면)
echo "ECR Repository 확인..."
aws ecr describe-repositories \
    --profile $AWS_PROFILE \
    --region $AWS_REGION \
    --repository-names $ECR_REPOSITORY 2>/dev/null || \
aws ecr create-repository \
    --profile $AWS_PROFILE \
    --region $AWS_REGION \
    --repository-name $ECR_REPOSITORY

# Podman 빌드 (amd64 platform 명시)
echo "Podman 이미지 빌드..."
podman build --platform linux/amd64 -t $ECR_REPOSITORY:$IMAGE_TAG .
podman tag $ECR_REPOSITORY:$IMAGE_TAG $IMAGE_URI

# Podman 푸시
echo "Podman 이미지 푸시..."
podman push $IMAGE_URI

# Task Definition 수정 (ACCOUNT_ID, REGION 치환)
echo "Task Definition 업데이트..."
TEMP_TASK_DEF=$(mktemp)
sed -e "s/ACCOUNT_ID/${AWS_ACCOUNT_ID}/g" -e "s/ap-northeast-2/${AWS_REGION}/g" infra/task-definition.json > $TEMP_TASK_DEF

# Task Definition 등록
TASK_DEF_ARN=$(aws ecs register-task-definition \
    --profile $AWS_PROFILE \
    --region $AWS_REGION \
    --cli-input-json file://$TEMP_TASK_DEF \
    --query 'taskDefinition.taskDefinitionArn' \
    --output text)

rm $TEMP_TASK_DEF

echo ""
echo "=== 완료 ==="
echo "Image URI: $IMAGE_URI"
echo "Task Definition: $TASK_DEF_ARN"
