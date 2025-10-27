#!/usr/bin/env python3
"""
Lambda → ECS Fargate Worker
환경변수로 전달받은 S3 파일 처리 후 종료
"""
import os
import json
import hashlib
import tempfile
import logging
from pathlib import Path

import boto3
from botocore.exceptions import ClientError

# 로깅 설정
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)

# 환경변수
AWS_REGION = os.getenv('AWS_REGION', 'ap-northeast-2')
S3_URI = os.getenv('S3_URI')
S3_OUTPUT_BUCKET = os.getenv('S3_OUTPUT_BUCKET')
S3_OUTPUT_PREFIX = os.getenv('S3_OUTPUT_PREFIX', 'processed/')
MESSAGE_ID = os.getenv('MESSAGE_ID', 'unknown')
DLQ_URL = os.getenv('DLQ_URL')  # DLQ URL
RETRY_COUNT = int(os.getenv('RETRY_COUNT', '0'))  # 재시도 횟수

# AWS 클라이언트
s3 = boto3.client('s3', region_name=AWS_REGION)
sqs = boto3.client('sqs', region_name=AWS_REGION)


def calculate_md5(file_path: str) -> str:
    """파일의 MD5 해시 계산"""
    md5_hash = hashlib.md5()
    with open(file_path, 'rb') as f:
        for chunk in iter(lambda: f.read(4096), b''):
            md5_hash.update(chunk)
    return md5_hash.hexdigest()


def parse_s3_uri(s3_uri: str) -> tuple[str, str]:
    """S3 URI를 bucket과 key로 파싱"""
    if s3_uri.startswith('s3://'):
        s3_uri = s3_uri[5:]
    parts = s3_uri.split('/', 1)
    bucket = parts[0]
    key = parts[1] if len(parts) > 1 else ''
    return bucket, key


def download_s3_file(bucket: str, key: str, local_path: str):
    """S3에서 파일 다운로드"""
    logger.info(f"다운로드 시작: s3://{bucket}/{key}")
    s3.download_file(bucket, key, local_path)
    file_size = os.path.getsize(local_path)
    logger.info(f"다운로드 완료: {local_path} ({file_size:,} bytes)")


def upload_s3_file(local_path: str, bucket: str, key: str):
    """S3에 파일 업로드"""
    logger.info(f"업로드 시작: s3://{bucket}/{key}")
    s3.upload_file(local_path, bucket, key)
    logger.info(f"업로드 완료: s3://{bucket}/{key}")


def process_file():
    """S3 파일 처리"""
    if not S3_URI:
        raise ValueError("S3_URI 환경변수 필요")

    # S3 URI 파싱
    source_bucket, source_key = parse_s3_uri(S3_URI)
    file_extension = Path(source_key).suffix

    # 임시 파일로 다운로드
    with tempfile.NamedTemporaryFile(delete=False, suffix=file_extension) as tmp_file:
        tmp_path = tmp_file.name

    try:
        # 다운로드
        download_s3_file(source_bucket, source_key, tmp_path)

        # MD5 계산
        md5_hash = calculate_md5(tmp_path)
        logger.info(f"MD5 계산 완료: {md5_hash}")

        # 새 파일명으로 업로드
        output_bucket = S3_OUTPUT_BUCKET or source_bucket
        output_key = f"{S3_OUTPUT_PREFIX}{md5_hash}{file_extension}"
        upload_s3_file(tmp_path, output_bucket, output_key)

        logger.info(f"처리 완료: {S3_URI} -> s3://{output_bucket}/{output_key}")
        return {
            'success': True,
            'source': S3_URI,
            'destination': f"s3://{output_bucket}/{output_key}",
            'md5': md5_hash
        }

    finally:
        # 임시 파일 삭제
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)


def send_to_dlq(error_message: str):
    """실패 시 DLQ로 메시지 전송"""
    if not DLQ_URL:
        logger.warning("DLQ_URL 없음, DLQ 전송 스킵")
        return

    try:
        # 원본 메시지 + 에러 정보 + 재시도 횟수
        dlq_message = {
            's3_uri': S3_URI,
            'message_id': MESSAGE_ID,
            'error': error_message,
            'retry_count': RETRY_COUNT + 1,
            'cpu': os.getenv('CPU', '256'),
            'memory': os.getenv('MEMORY', '512')
        }

        logger.info(f"DLQ 전송 중: retry_count={RETRY_COUNT + 1}")
        sqs.send_message(
            QueueUrl=DLQ_URL,
            MessageBody=json.dumps(dlq_message)
        )
        logger.info("DLQ 전송 완료")
    except Exception as dlq_error:
        logger.error(f"DLQ 전송 실패: {dlq_error}", exc_info=True)


def main():
    """메인 엔트리포인트"""
    logger.info("=== Lambda → ECS Fargate Worker 시작 ===")
    logger.info(f"AWS Region: {AWS_REGION}")
    logger.info(f"S3 URI: {S3_URI}")
    logger.info(f"Message ID: {MESSAGE_ID}")
    logger.info(f"Retry Count: {RETRY_COUNT}")
    logger.info(f"Output Bucket: {S3_OUTPUT_BUCKET or '(소스와 동일)'}")
    logger.info(f"Output Prefix: {S3_OUTPUT_PREFIX}")
    logger.info(f"DLQ URL: {DLQ_URL or '(미설정)'}")

    try:
        result = process_file()
        logger.info(f"결과: {json.dumps(result, ensure_ascii=False)}")
        logger.info("=== 처리 완료, 종료 ===")
        return 0
    except Exception as e:
        error_msg = str(e)
        logger.error(f"처리 실패: {error_msg}", exc_info=True)

        # DLQ로 전송
        send_to_dlq(error_msg)

        logger.info("=== 실패, DLQ 전송 완료, 종료 ===")
        return 1


if __name__ == '__main__':
    exit(main())
