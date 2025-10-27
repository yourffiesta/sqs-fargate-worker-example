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
