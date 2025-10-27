# EventBridge Pipes → ECS Fargate (컨셉)

EventBridge Pipes로 SQS를 ECS에 직접 연결하는 방식 (Lambda 없이)

> **주의**: 현재 코드만 있고 실제 배포는 안됨
> Lambda 비용이 월 670원으로 너무 저렴해서 복잡도 증가 대비 이득 없음

## 아키텍처 개요

Lambda 없이 EventBridge Pipes가 SQS와 ECS를 직접 연결

### 전체 플로우

```
┌─────────────────────────────────────────────────────────────────┐
│                     EventBridge Pipes 플로우                      │
└─────────────────────────────────────────────────────────────────┘

1. 메시지 전송
   └─> SQS Queue에 메시지 추가
       {
         "s3_uri": "s3://bucket/file.txt",
         "cpu": "256",
         "memory": "512"
       }

2. EventBridge Pipe (자동)
   └─> SQS 메시지 폴링 (AWS 내부)
   └─> 메시지 변환 (JSON Path 사용)
       - <$.body.s3_uri> → S3_URI 환경변수
       - <$.receiptHandle> → SQS_RECEIPT_HANDLE
   └─> ECS RunTask API 호출
   └─> Fargate Task 시작

3. Fargate Task 실행
   └─> app.py 실행
       - S3 파일 다운로드
       - MD5 해시 계산
       - MD5 이름으로 S3 업로드
       - **SQS 메시지 직접 삭제 (Receipt Handle 사용)**
   └─> Task 자동 종료


2. 복잡도 증가
   - JSON Path 표현식 제한적
   - Worker가 SQS 메시지 직접 삭제 필요
   - 오류 처리 로직 복잡
   - 디버깅 어려움

3. 기능 제약
   - 동적 CPU/Memory 설정 어려움
   - 복잡한 메시지 변환 불가
   - DLQ 연결 복잡

