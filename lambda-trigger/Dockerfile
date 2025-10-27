FROM python:3.11-slim

WORKDIR /app

# 의존성 설치
RUN pip install --no-cache-dir boto3

# Worker 코드 복사
COPY worker/app.py .

# 실행
CMD ["python", "app.py"]
