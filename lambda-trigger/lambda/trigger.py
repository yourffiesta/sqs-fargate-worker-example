"""
SQS → ECS Fargate Trigger Lambda
SQS 메시지를 받아 ECS RunTask 실행
"""
import json
import os
import boto3
import logging

logger = logging.getLogger()
logger.setLevel(logging.INFO)

# 환경변수
ECS_CLUSTER = os.getenv('ECS_CLUSTER', 'sqs-lambda-cluster')
TASK_DEFINITION = os.getenv('TASK_DEFINITION', 'sqs-worker-lambda-task')
SUBNETS = [s.strip() for s in os.getenv('SUBNETS', '').split(',') if s.strip()]  # subnet-xxx,subnet-yyy
SECURITY_GROUPS = [s.strip() for s in os.getenv('SECURITY_GROUPS', '').split(',') if s.strip()]  # sg-xxx
CONTAINER_NAME = os.getenv('CONTAINER_NAME', 'worker')
S3_OUTPUT_BUCKET = os.getenv('S3_OUTPUT_BUCKET', '')
S3_OUTPUT_PREFIX = os.getenv('S3_OUTPUT_PREFIX', 'processed/')

ecs = boto3.client('ecs')


def lambda_handler(event, context):
    """Lambda 핸들러"""
    logger.info(f"받은 이벤트: {json.dumps(event)}")

    results = []

    for record in event['Records']:
        try:
            # SQS 메시지 파싱
            message = json.loads(record['body'])
            s3_uri = message.get('s3_uri')
            cpu = message.get('cpu', '256')
            memory = message.get('memory', '512')
            message_id = record.get('messageId', 'unknown')

            if not s3_uri:
                logger.error(f"s3_uri 없음: {message}")
                results.append({'success': False, 'error': 'no s3_uri'})
                continue

            logger.info(f"ECS Task 실행: s3_uri={s3_uri}, cpu={cpu}, memory={memory}")

            # ECS RunTask (LATEST revision 사용)
            # Task Definition family:revision 형식으로 명시
            task_def_response = ecs.describe_task_definition(taskDefinition=TASK_DEFINITION)
            task_def_arn = task_def_response['taskDefinition']['taskDefinitionArn']

            logger.info(f"사용할 Task Definition: {task_def_arn}")

            response = ecs.run_task(
                cluster=ECS_CLUSTER,
                taskDefinition=task_def_arn,
                launchType='FARGATE',
                platformVersion='LATEST',
                count=1,
                networkConfiguration={
                    'awsvpcConfiguration': {
                        'subnets': SUBNETS,
                        'securityGroups': SECURITY_GROUPS,
                        'assignPublicIp': 'ENABLED'
                    }
                },
                overrides={
                    'cpu': cpu,
                    'memory': memory,
                    'containerOverrides': [
                        {
                            'name': CONTAINER_NAME,
                            'environment': [
                                {'name': 'S3_URI', 'value': s3_uri},
                                {'name': 'MESSAGE_ID', 'value': message_id},
                                {'name': 'S3_OUTPUT_BUCKET', 'value': S3_OUTPUT_BUCKET},
                                {'name': 'S3_OUTPUT_PREFIX', 'value': S3_OUTPUT_PREFIX}
                            ]
                        }
                    ]
                }
            )

            task_arn = response['tasks'][0]['taskArn'] if response['tasks'] else None
            logger.info(f"Task 시작 완료: {task_arn}")

            results.append({
                'success': True,
                'task_arn': task_arn,
                's3_uri': s3_uri
            })

        except Exception as e:
            logger.error(f"Task 시작 실패: {e}", exc_info=True)
            results.append({
                'success': False,
                'error': str(e)
            })

    # 결과 반환
    success_count = sum(1 for r in results if r['success'])
    logger.info(f"처리 완료: {success_count}/{len(results)} 성공")

    return {
        'statusCode': 200,
        'body': json.dumps({
            'total': len(results),
            'success': success_count,
            'results': results
        })
    }
