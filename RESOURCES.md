# 생성된 AWS 리소스 목록

## 방식1: Lambda → ECS (us-west-2)

### IAM Roles
1. **lambda-ecs-runner-role**
   - Type: Lambda Execution Role
   - ARN: `arn:aws:iam::285807177829:role/lambda-ecs-runner-role`
   - Policies:
     - AWSLambdaBasicExecutionRole (managed)
     - AWSLambdaSQSQueueExecutionRole (managed)
     - ECSRunTaskPolicy (inline)
       - ecs:RunTask
       - ecs:DescribeTasks
       - ecs:DescribeTaskDefinition
       - iam:PassRole

2. **sqs-worker-lambda-task-role**
   - Type: ECS Task Role
   - ARN: `arn:aws:iam::285807177829:role/sqs-worker-lambda-task-role`
   - Policies:
     - S3AccessPolicy (inline)
       - s3:GetObject
       - s3:PutObject on stephow-knowledge-base-dev/*

3. **ecsTaskExecutionRole** (기존)
   - Type: ECS Task Execution Role
   - ARN: `arn:aws:iam::285807177829:role/ecsTaskExecutionRole`

### ECR Repository
- **sqs-worker-lambda**
  - URI: `285807177829.dkr.ecr.us-west-2.amazonaws.com/sqs-worker-lambda`
  - Image: `latest` (amd64)
  - Size: ~150MB

### ECS
1. **Cluster**: `sqs-lambda-cluster`
   - Region: us-west-2
   - Type: Fargate

2. **Task Definition**: `sqs-worker-lambda-task`
   - Latest Revision: 4
   - ARN: `arn:aws:ecs:us-west-2:285807177829:task-definition/sqs-worker-lambda-task:4`
   - CPU: 256 (overridable)
   - Memory: 512 (overridable)
   - Container: `worker`
     - Image: `285807177829.dkr.ecr.us-west-2.amazonaws.com/sqs-worker-lambda:latest`

### Lambda
- **Function**: `sqs-to-fargate-trigger`
  - ARN: `arn:aws:lambda:us-west-2:285807177829:function:sqs-to-fargate-trigger`
  - Runtime: Python 3.11
  - Timeout: 60s
  - Memory: 256MB
  - Environment Variables:
    - ECS_CLUSTER=sqs-lambda-cluster
    - TASK_DEFINITION=sqs-worker-lambda-task
    - CONTAINER_NAME=worker
    - S3_OUTPUT_BUCKET=stephow-knowledge-base-dev
    - S3_OUTPUT_PREFIX=processed/
    - SUBNETS=subnet-0b93ecb2de2456d3f
    - SECURITY_GROUPS=sg-09c062bb4414ebf57

### SQS
- **Queue**: `sqs-fargate-lambda-queue`
  - URL: `https://sqs.us-west-2.amazonaws.com/285807177829/sqs-fargate-lambda-queue`
  - Visibility Timeout: 120s

### Lambda Event Source Mapping
- **UUID**: `503abeb6-eb32-4366-9b0f-c47345d4081b`
- Source: SQS queue
- Batch Size: 1
- State: Enabled

### CloudWatch Logs
- **Log Group**: `/ecs/sqs-worker-lambda`
  - Region: us-west-2

- **Log Group**: `/aws/lambda/sqs-to-fargate-trigger`
  - Region: us-west-2

### VPC Resources (기존 사용)
- **Subnets**:
  - subnet-0b93ecb2de2456d3f
  - subnet-0d471e6dd096c7dec
- **Security Group**: sg-09c062bb4414ebf57

### S3 (기존 버킷 사용)
- **Bucket**: stephow-knowledge-base-dev
  - Input: test/
  - Output: processed/

---

## 방식2: EventBridge Pipes → ECS

### 생성된 리소스
- 없음 (코드만 작성, 미배포)

---

## 추가 생성된 리소스 (ap-northeast-2)

### ap-northeast-2에서 생성된 리소스
1. **ECS Cluster**: `sqs-lambda-cluster` (ap-northeast-2) - 테스트용, 사용하지 않음
2. **SQS Queue**: `sqs-fargate-lambda-queue` (ap-northeast-2) - 테스트용, 사용하지 않음
3. **Task Role**: `sqs-worker-lambda-task-role` (global IAM)

---

## 테스트 결과

### 성공한 테스트
- ✅ SQS 메시지 발송
- ✅ Lambda 트리거 실행
- ✅ ECS Task 생성 및 실행
- ✅ S3 파일 다운로드
- ✅ MD5 계산
- ✅ S3 파일 업로드 (MD5 파일명)
- ✅ Lambda가 SQS 메시지 자동 삭제

### 테스트 파일
- Input: `s3://stephow-knowledge-base-dev/test/test.txt`
- Output: `s3://stephow-knowledge-base-dev/processed/021690b2d35ba5ab3091eced8e02bcae.txt`

---

## 비용 발생 리소스

### 지속적 비용
- 없음 (모두 on-demand)

### 사용량 기반 비용
1. **Lambda**: 실행 시간 기반
   - 메시지당 ~1초 실행
   - $0.0000002/ms

2. **Fargate**: 실행 시간 기반 (초 단위)
   - 256 vCPU, 512MB: $0.04048/vCPU-hour
   - 테스트 실행: ~2초 → $0.000023

3. **SQS**: 메시지 요청 기반
   - 첫 100만 건 무료

4. **ECR**: 스토리지 기반
   - 월 $0.10/GB

5. **CloudWatch Logs**: 스토리지 + 수집
   - 첫 5GB 무료

---

## 리소스 삭제 방법

### 전체 정리 (방식1)
```bash
# Lambda Event Source Mapping 삭제
aws lambda delete-event-source-mapping \
  --uuid 503abeb6-eb32-4366-9b0f-c47345d4081b \
  --profile stephow --region us-west-2

# Lambda 함수 삭제
aws lambda delete-function \
  --function-name sqs-to-fargate-trigger \
  --profile stephow --region us-west-2

# ECS Task Definition 삭제 (모든 revision)
for i in 1 2 3 4; do
  aws ecs deregister-task-definition \
    --task-definition sqs-worker-lambda-task:$i \
    --profile stephow --region us-west-2
done

# ECS Cluster 삭제
aws ecs delete-cluster \
  --cluster sqs-lambda-cluster \
  --profile stephow --region us-west-2

# ECR Repository 삭제
aws ecr delete-repository \
  --repository-name sqs-worker-lambda \
  --force \
  --profile stephow --region us-west-2

# SQS Queue 삭제
aws sqs delete-queue \
  --queue-url https://sqs.us-west-2.amazonaws.com/285807177829/sqs-fargate-lambda-queue \
  --profile stephow --region us-west-2

# CloudWatch Logs 삭제
aws logs delete-log-group \
  --log-group-name /ecs/sqs-worker-lambda \
  --profile stephow --region us-west-2

aws logs delete-log-group \
  --log-group-name /aws/lambda/sqs-to-fargate-trigger \
  --profile stephow --region us-west-2

# IAM Role 삭제
aws iam delete-role-policy \
  --role-name lambda-ecs-runner-role \
  --policy-name ECSRunTaskPolicy \
  --profile stephow

aws iam detach-role-policy \
  --role-name lambda-ecs-runner-role \
  --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole \
  --profile stephow

aws iam detach-role-policy \
  --role-name lambda-ecs-runner-role \
  --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaSQSQueueExecutionRole \
  --profile stephow

aws iam delete-role \
  --role-name lambda-ecs-runner-role \
  --profile stephow

aws iam delete-role-policy \
  --role-name sqs-worker-lambda-task-role \
  --policy-name S3AccessPolicy \
  --profile stephow

aws iam delete-role \
  --role-name sqs-worker-lambda-task-role \
  --profile stephow

# S3 테스트 파일 삭제
aws s3 rm s3://stephow-knowledge-base-dev/test/test.txt --profile stephow
aws s3 rm s3://stephow-knowledge-base-dev/processed/021690b2d35ba5ab3091eced8e02bcae.txt --profile stephow
```

### ap-northeast-2 리소스 정리
```bash
# ECS Cluster (ap-northeast-2)
aws ecs delete-cluster \
  --cluster sqs-lambda-cluster \
  --profile stephow --region ap-northeast-2

# SQS Queue (ap-northeast-2)
aws sqs delete-queue \
  --queue-url https://sqs.ap-northeast-2.amazonaws.com/285807177829/sqs-fargate-lambda-queue \
  --profile stephow --region ap-northeast-2
```
