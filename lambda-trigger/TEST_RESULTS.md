# 테스트 결과

테스트 일시: 2025-10-26 12:18-12:24 KST
Region: us-west-2
VPC: vpc-0bbf44240132bffdd (default)

---

## 테스트 1: 정상 호출

### 입력
```json
{
  "s3_uri": "s3://stephow-knowledge-base-dev/users/11/projects/659/documents/9236/files/539208272-HowToCreateYourFirstBoardGame-3rd-Edition.pdf",
  "cpu": "256",
  "memory": "512"
}
```

### 결과

**Message ID**: `ee5082c6-6eb2-4ff8-91e8-0bee2c0eb1de`

**Lambda 실행**:
- Request ID: `70a0ecd3-2b73-54a9-9e73-8dab38c278e2`
- Duration: 790ms (청구: 1234ms)
- Memory: 256MB (사용: 84MB)
- Task ARN: `809e295deed34ddab69a5437c2c1ae8b`
- 상태: **성공** ✅

**Fargate 실행**:
- 시작: 12:18:28 UTC
- 종료: 12:18:31 UTC
- 실행 시간: **3초**
- 파일 크기: 861,357 bytes
- MD5: `c29d174766efed1b64d342d993452456`
- 상태: **성공** ✅

**처리 흐름**:
```
00:00 - SQS 메시지 전송
00:01 - Lambda 트리거 (0.79초)
00:02 - SQS 메시지 삭제 + Fargate Task 시작
00:16 - Fargate Task 실행 시작 (컨테이너 준비 14초)
00:17 - S3 다운로드 (1.5초, 861KB)
00:18 - MD5 계산 (0.002초)
00:19 - S3 업로드 (1.3초)
00:20 - Task 종료

총 소요 시간: 약 20초
```

---

## 테스트 2: Lambda 호출 시 에러

### 입력
```json
{
  "s3_uri": "s3://stephow-knowledge-base-dev/test-lambda-error.pdf",
  "cpu": "256",
  "memory": "512"
}
```

### 테스트 조건
Lambda 환경변수를 잘못된 Security Group으로 변경:
```
SECURITY_GROUPS=sg-invalid123456789
```

### 결과

**Message ID**: `104039db-2539-45f9-a893-a326ef4ff5db`

**Lambda 실행**:
- Request ID: `66b90494-7fe5-5ee7-ab6d-65ec6bf702ac`
- Duration: 613ms
- 에러: `InvalidParameterException` - Invalid security group ID
- 상태: **실패** ❌

**Lambda 에러 로그**:
```
[ERROR] Task 시작 실패: An error occurred (InvalidParameterException)
when calling the RunTask operation: Error retrieving security group
information for [sg-invalid123456789]: Invalid id
```

**SQS 처리**:
- Lambda Exception 발생으로 SQS 메시지 삭제되지 않음
- SQS가 자동으로 재시도 (VisibilityTimeout 후)
- MaxReceiveCount 3회 도달 시 → **DLQ 자동 이동** ✅

**처리 흐름**:
```
00:00 - SQS 메시지 전송
00:01 - Lambda 트리거 시도 (0.6초)
00:02 - Lambda Exception 발생 ❌
00:03 - SQS 메시지 유지 (삭제 안됨)
06:00 - SQS 자동 재시도 (VisibilityTimeout 후)
12:00 - 2차 재시도
18:00 - 3차 재시도
18:01 - MaxReceiveCount 도달, DLQ로 자동 이동 ✅
```

---

## 테스트 3: Fargate 내부 에러

### 입력
```json
{
  "s3_uri": "s3://stephow-knowledge-base-dev/nonexistent/fargate-error-test.pdf",
  "cpu": "256",
  "memory": "512"
}
```

### 결과

**Message ID**: `f2082a04-8382-4b99-aaa4-3eb5f0e5a492`

**Lambda 실행**:
- Request ID: `ff06935d-3c5d-56f3-a0d4-f2252956077f`
- Duration: 862ms (청구: 1283ms)
- Memory: 256MB (사용: 85MB)
- Task ARN: `05d7aa3fcdcb4689a76af2b92e768bb1`
- 상태: **성공** ✅ (Task 시작만 확인)

**Fargate 실행**:
- 시작: 12:24:18 UTC
- S3 다운로드 시도
- 에러: `403 Forbidden` (파일 없음)
- Exit Code: 1
- 상태: **실패** ❌

**Fargate 에러 로그**:
```
[ERROR] 처리 실패: An error occurred (403) when calling the
HeadObject operation: Forbidden
```

**DLQ 전송**:
```python
[INFO] DLQ 전송 중: retry_count=1
[INFO] DLQ 전송 완료
[INFO] === 실패, DLQ 전송 완료, 종료 ===
```

**DLQ 메시지**:
```json
{
  "s3_uri": "s3://stephow-knowledge-base-dev/nonexistent/fargate-error-test.pdf",
  "message_id": "f2082a04-8382-4b99-aaa4-3eb5f0e5a492",
  "error": "An error occurred (403) when calling the HeadObject operation: Forbidden",
  "retry_count": 1,
  "cpu": "256",
  "memory": "512"
}
```

**처리 흐름**:
```
00:00 - SQS 메시지 전송
00:01 - Lambda 트리거 (0.86초)
00:02 - SQS 메시지 삭제 ✅ + Fargate Task 시작
00:27 - Fargate Task 실행 시작
00:28 - S3 다운로드 시도
00:29 - 403 Forbidden 에러 발생 ❌
00:30 - Fargate가 직접 DLQ로 메시지 전송 ✅
00:31 - Task 종료 (Exit Code 1)

주의: SQS 메시지는 이미 삭제되었으므로 자동 재시도 없음
```

---

## 테스트 결과 요약

| 항목 | 테스트 1 (정상) | 테스트 2 (Lambda 에러) | 테스트 3 (Fargate 에러) |
|------|----------------|----------------------|----------------------|
| **시나리오** | 정상 PDF 파일 | 잘못된 SG | 존재하지 않는 S3 파일 |
| **Lambda 실행 시간** | 0.79초 | 0.61초 | 0.86초 |
| **Lambda 결과** | 성공 ✅ | 실패 ❌ | 성공 ✅ |
| **Fargate 실행 시간** | 3초 | - | 1초 |
| **Fargate 결과** | 성공 ✅ | 시작 안됨 | 실패 ❌ |
| **SQS 메시지** | 삭제됨 | 유지됨 | 삭제됨 |
| **DLQ 이동** | - | SQS 자동 이동 | Fargate 직접 전송 |
| **재시도 가능** | - | ✅ (SQS 자동) | ❌ (수동 처리) |

---

## 아키텍처 동작 분석

### 1. 정상 처리 흐름
```
SQS Queue → Lambda (0.8초, 트리거만) → Fargate (3초, 처리) → 성공
                ↓
           메시지 삭제
```

### 2. Lambda 실패 흐름 (Task 시작 실패)
```
SQS Queue → Lambda Exception ❌
     ↓
메시지 유지 (삭제 안됨)
     ↓
SQS 자동 재시도 (VisibilityTimeout 후)
     ↓
3회 재시도 후 → DLQ 자동 이동 ✅
```

**Lambda 실패 케이스**:
- 잘못된 Task Definition
- 잘못된 Subnet/Security Group
- ECS Cluster 없음
- IAM 권한 부족

### 3. Fargate 실패 흐름 (Task 실행 중 실패)
```
SQS Queue → Lambda 성공 (Task 시작) → Fargate Exception ❌
                ↓                              ↓
           메시지 삭제됨                    DLQ 직접 전송 ✅
```

**Fargate 실패 케이스**:
- S3 파일 없음 (403 Forbidden)
- S3 권한 부족
- 메모리 부족 (OOM)
- 애플리케이션 로직 에러

---

## 핵심 발견

### ✅ 정상 동작
1. Lambda 트리거만 수행 (1초 이내)
2. Fargate Task 독립 실행
3. 정상 파일 처리 성공
4. Lambda 실패 시 SQS 자동 재시도
5. Fargate 실패 시 DLQ 직접 전송

### ⚠️ 제한사항
1. **Fargate 실패는 SQS 자동 재시도 불가**
   - Lambda가 이미 성공했으므로 SQS 메시지 삭제됨
   - Fargate가 직접 DLQ로 전송해야 함

2. **DLQ 메시지는 수동 처리 필요**
   - DLQ 메시지 읽기 → 원인 분석 → 수정 후 재전송

3. **Lambda와 Fargate의 실패 처리 방식 다름**
   - Lambda 실패: SQS가 자동 재시도
   - Fargate 실패: 코드로 DLQ 전송

---

## 로그 확인 방법

### Lambda 로그
```bash
aws logs tail /aws/lambda/sqs-to-fargate-trigger \
  --profile stephow \
  --region us-west-2 \
  --follow
```

### Fargate 로그
```bash
aws logs tail /ecs/sqs-worker-lambda \
  --profile stephow \
  --region us-west-2 \
  --follow
```

### 특정 Message ID 필터링
```bash
aws logs tail /ecs/sqs-worker-lambda \
  --profile stephow \
  --region us-west-2 \
  --filter-pattern "f2082a04-8382-4b99-aaa4-3eb5f0e5a492"
```

### CloudWatch Logs 링크
- Lambda: https://us-west-2.console.aws.amazon.com/cloudwatch/home?region=us-west-2#logsV2:log-groups/log-group/$252Faws$252Flambda$252Fsqs-to-fargate-trigger
- Fargate: https://us-west-2.console.aws.amazon.com/cloudwatch/home?region=us-west-2#logsV2:log-groups/log-group/$252Fecs$252Fsqs-worker-lambda

---

## 결론

### 정상 동작 확인 ✅
- SQS → Lambda → Fargate 파이프라인 정상
- Lambda 트리거 전용 (1초 이내, 비용 절감)
- Fargate 독립 실행 (3초 처리)
- Lambda 실패 시 SQS 자동 재시도
- Fargate 실패 시 DLQ 직접 전송

### 권장사항
1. **현재 아키텍처 유지**: Lambda는 트리거만, 비용 효율적
2. **DLQ 모니터링**: CloudWatch Alarms 설정
3. **수동 재처리**: DLQ 메시지 확인 후 재전송
4. **Fargate 메모리 여유**: OOM 방지
