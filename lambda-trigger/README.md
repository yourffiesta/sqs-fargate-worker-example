# SQS → Lambda → Fargate 아키텍처

SQS 메시지 도착 시 Lambda가 Fargate Task 실행. Fargate 실패 시 DLQ 자동 전송.

## 아키텍처

```
Main Queue
  └─> Lambda (트리거, 1초)
      └─> Fargate Task 실행
          ├─> 성공: 종료
          └─> 실패: DLQ 전송 ✅

DLQ
  └─> Lambda (선택, 미구현)
      └─> 메모리 증가 재시도 가능
```

### 핵심 특징
- **Lambda는 트리거만**: Task 시작 확인 후 즉시 종료 (1초)
- **Fargate가 DLQ 전송**: 실패 시 코드에서 직접 DLQ로 send_message
- **비용 효율**: Lambda 비용 월 670원 (100k 메시지)
- **동적 리소스**: 메시지별 CPU/Memory 지정 가능

## 빠른 시작

### 1. 환경변수 설정
```bash
cp .env.example .env
# .env 편집
```

### 2. SQS 생성
```bash
./scripts/setup-sqs.sh
```

생성 리소스:
- Main Queue: `sqs-fargate-lambda-queue`
- DLQ: `sqs-fargate-lambda-dlq`
- Visibility Timeout: 360초

### 3. Fargate 배포
```bash
./scripts/deploy-ecs.sh
```

### 4. Lambda 배포
```bash
./scripts/deploy-lambda.sh
```

### 5. 테스트
```bash
# 기본 (CPU 256, Memory 512)
./scripts/send-message.sh s3://bucket/file.pdf

# CPU/Memory 지정
./scripts/send-message.sh s3://bucket/large.pdf 512 1024
```

## 주요 파일

```
lambda-trigger/
├── worker/
│   └── app.py                 # Fargate worker (DLQ 전송 로직 포함)
├── lambda/
│   └── trigger.py             # Lambda 트리거 (Task 시작만)
├── scripts/
│   ├── setup-sqs.sh          # SQS + DLQ 생성
│   ├── deploy-ecs.sh         # Fargate 배포
│   ├── deploy-lambda.sh      # Lambda 배포
│   └── send-message.sh       # 메시지 전송
└── infra/
    └── task-definition.json  # ECS Task Definition
```

## 실패 처리 플로우

### Lambda 실패 (Task 시작 실패)
```
Main Queue → Lambda Exception
          → SQS가 메시지 유지
          → 360초 후 재시도
          → 4회 실패 → DLQ 자동 이동
```

**발생 원인**:
- IAM 권한 오류
- Subnet/SG 오류
- Task Definition 오류

### Fargate 실패 (Task 실행 중 오류)
```
Main Queue → Lambda 성공 (Task 시작)
          → SQS 메시지 삭제
          → Fargate 실행 중 오류
          → Fargate가 DLQ로 send_message ✅
```

**발생 원인**:
- S3 파일 없음 (403/404)
- 메모리 부족 (OOM)
- 애플리케이션 로직 오류

### DLQ 처리

DLQ 메시지 형식:
```json
{
  "s3_uri": "s3://bucket/file.pdf",
  "message_id": "...",
  "error": "403 Forbidden",
  "retry_count": 1,
  "cpu": "256",
  "memory": "512"
}
```

**옵션 1**: 수동 재처리
```bash
# DLQ 확인
aws sqs receive-message \
  --queue-url <DLQ_URL> \
  --region us-west-2

# Main Queue 재전송
aws sqs send-message \
  --queue-url <MAIN_QUEUE_URL> \
  --message-body <수정된_메시지>
```

**옵션 2**: DLQ Lambda 연결 (미구현)
- DLQ에 Lambda 연결
- retry_count 확인
- 메모리 2배 증가하여 재실행
- 3회 재시도

## 로그 확인

```bash
# Lambda 로그
aws logs tail /aws/lambda/sqs-to-fargate-trigger \
  --region us-west-2 --follow

# Fargate 로그
aws logs tail /ecs/sqs-worker-lambda \
  --region us-west-2 --follow
```

## CPU/Memory 조합

| CPU  | Memory (MB) |
|------|-------------|
| 256  | 512, 1024, 2048 |
| 512  | 1024, 2048, 3072, 4096 |
| 1024 | 2048 ~ 8192 (1GB 단위) |

## 생성 리소스

### IAM Roles
- `lambda-ecs-runner-role`: Lambda 실행 Role
  - ECS RunTask 권한
  - SQS 읽기 권한

- `sqs-worker-lambda-task-role`: Fargate Task Role
  - S3 GetObject/PutObject
  - SQS SendMessage (DLQ 전송)

### ECS
- Cluster: `sqs-lambda-cluster`
- Task Definition: `sqs-worker-lambda-task`
- ECR: `sqs-worker-lambda`

### SQS
- Main Queue: `sqs-fargate-lambda-queue`
- DLQ: `sqs-fargate-lambda-dlq`

### Lambda
- Function: `sqs-to-fargate-trigger`
- Timeout: 60초
- Memory: 256MB

## 문제 해결

### Task 시작 실패
- IAM Role 권한 확인
- Subnet이 Public인지 확인
- Task Definition ARN 확인

### Fargate 실패
- CloudWatch Logs 확인
- S3 권한 확인
- Task Role SQS 권한 확인

### DLQ 메시지 확인
```bash
aws sqs get-queue-attributes \
  --queue-url <DLQ_URL> \
  --attribute-names ApproximateNumberOfMessages
```

## 참고

- 테스트 결과: `TEST_RESULTS.md`
- Lambda 비용: 월 670원 (100k 메시지)
- Fargate 비용: 파일 크기/처리 시간에 따라 다름
