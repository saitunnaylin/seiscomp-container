#!/bin/bash
# Helper script to create ECS task definitions for SeisComP on AWS Fargate
# Usage: ./ecs-task-definitions.sh <account-id> <region> <efs-id> <rds-endpoint>

set -e

ACCOUNT_ID=${1:-"YOUR_ACCOUNT_ID"}
REGION=${2:-"us-east-1"}
EFS_ID=${3:-"YOUR_EFS_ID"}
RDS_ENDPOINT=${4:-"YOUR_RDS_ENDPOINT"}

if [ "$ACCOUNT_ID" == "YOUR_ACCOUNT_ID" ] || [ "$EFS_ID" == "YOUR_EFS_ID" ] || [ "$RDS_ENDPOINT" == "YOUR_RDS_ENDPOINT" ]; then
  echo "Usage: $0 <account-id> <region> <efs-id> <rds-endpoint>"
  echo "Example: $0 123456789012 us-east-1 fs-0123456789abcdef0 seiscomp-db.xxxxx.us-east-1.rds.amazonaws.com"
  exit 1
fi

EXECUTION_ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/seiscomp-task-execution-role"
TASK_ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/seiscomp-task-role"
IMAGE_BASE="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com"

echo "Creating ECS task definitions..."
echo "Account ID: $ACCOUNT_ID"
echo "Region: $REGION"
echo "EFS ID: $EFS_ID"
echo "RDS Endpoint: $RDS_ENDPOINT"
echo ""
echo "Note: Using RDS for database (no database task definition needed)"
echo ""

# scmaster Task Definition
echo "Creating scmaster task definition..."
cat > /tmp/task-definition-scmaster.json <<EOF
{
  "family": "seiscomp-scmaster",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "1024",
  "memory": "2048",
  "executionRoleArn": "${EXECUTION_ROLE_ARN}",
  "taskRoleArn": "${TASK_ROLE_ARN}",
  "containerDefinitions": [
    {
      "name": "scmaster",
      "image": "${IMAGE_BASE}/seiscomp-services:latest",
      "essential": true,
      "portMappings": [
        {
          "containerPort": 18180,
          "protocol": "tcp"
        }
      ],
      "environment": [
        {"name": "SC7_DB_HOST", "value": "${RDS_ENDPOINT}"},
        {"name": "SC7_DB_PORT", "value": "5432"},
        {"name": "SC7_DB_NAME", "value": "seiscomp"},
        {"name": "SC7_DB_USER_READ", "value": "seiscomp_ro"},
        {"name": "SC7_DB_PASS_READ", "value": "seiscomp_ro"},
        {"name": "SC7_DB_USER_WRITE", "value": "seiscomp_rw"},
        {"name": "SC7_DB_PASS_WRITE", "value": "seiscomp_rw"},
        {"name": "POSTGRES_USER", "value": "seiscomp"},
        {"name": "POSTGRES_PASSWORD", "value": "seiscomp"},
        {"name": "SC7_SERVICE", "value": "scmaster"},
        {"name": "USE_GSM", "value": "1"},
        {"name": "GSM_PACKAGES", "value": "seiscomp"}
      ],
      "mountPoints": [
        {
          "sourceVolume": "efs-config",
          "containerPath": "/opt/seiscomp/etc"
        },
        {
          "sourceVolume": "efs-data",
          "containerPath": "/opt/seiscomp/data"
        }
      ],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/seiscomp",
          "awslogs-region": "${REGION}",
          "awslogs-stream-prefix": "scmaster"
        }
      }
    }
  ],
  "volumes": [
    {
      "name": "efs-config",
      "efsVolumeConfiguration": {
        "fileSystemId": "${EFS_ID}",
        "rootDirectory": "/seiscomp/config",
        "transitEncryption": "ENABLED",
        "authorizationConfig": {
          "iam": "ENABLED"
        }
      }
    },
    {
      "name": "efs-data",
      "efsVolumeConfiguration": {
        "fileSystemId": "${EFS_ID}",
        "rootDirectory": "/seiscomp/data",
        "transitEncryption": "ENABLED",
        "authorizationConfig": {
          "iam": "ENABLED"
        }
      }
    }
  ]
}
EOF

aws ecs register-task-definition \
  --cli-input-json file:///tmp/task-definition-scmaster.json \
  --region ${REGION}

echo "✅ scmaster task definition created"

# Processing Services
for SERVICE in scautopick scevent scwfparam scmag scamp scdb scimport; do
  echo "Creating ${SERVICE} task definition..."
  cat > /tmp/task-definition-${SERVICE}.json <<EOF
{
  "family": "seiscomp-${SERVICE}",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "512",
  "memory": "1024",
  "executionRoleArn": "${EXECUTION_ROLE_ARN}",
  "taskRoleArn": "${TASK_ROLE_ARN}",
  "containerDefinitions": [
    {
      "name": "${SERVICE}",
      "image": "${IMAGE_BASE}/seiscomp-services:latest",
      "essential": true,
      "environment": [
        {"name": "SC7_DB_HOST", "value": "${RDS_ENDPOINT}"},
        {"name": "SC7_DB_PORT", "value": "5432"},
        {"name": "SC7_DB_NAME", "value": "seiscomp"},
        {"name": "SC7_DB_USER_READ", "value": "seiscomp_ro"},
        {"name": "SC7_DB_PASS_READ", "value": "seiscomp_ro"},
        {"name": "SC7_DB_USER_WRITE", "value": "seiscomp_rw"},
        {"name": "SC7_DB_PASS_WRITE", "value": "seiscomp_rw"},
        {"name": "POSTGRES_USER", "value": "seiscomp"},
        {"name": "POSTGRES_PASSWORD", "value": "seiscomp"},
        {"name": "SC7_SERVICE", "value": "${SERVICE}"},
        {"name": "SC7_MESSAGING_HOST", "value": "seiscomp-scmaster.seiscomp.local"},
        {"name": "SC7_MESSAGING_QUEUE", "value": "production"},
        {"name": "USE_GSM", "value": "1"}
      ],
      "mountPoints": [
        {
          "sourceVolume": "efs-config",
          "containerPath": "/opt/seiscomp/etc"
        },
        {
          "sourceVolume": "efs-data",
          "containerPath": "/opt/seiscomp/data"
        }
      ],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/seiscomp",
          "awslogs-region": "${REGION}",
          "awslogs-stream-prefix": "${SERVICE}"
        }
      }
    }
  ],
  "volumes": [
    {
      "name": "efs-config",
      "efsVolumeConfiguration": {
        "fileSystemId": "${EFS_ID}",
        "rootDirectory": "/seiscomp/config",
        "transitEncryption": "ENABLED",
        "authorizationConfig": {
          "iam": "ENABLED"
        }
      }
    },
    {
      "name": "efs-data",
      "efsVolumeConfiguration": {
        "fileSystemId": "${EFS_ID}",
        "rootDirectory": "/seiscomp/data",
        "transitEncryption": "ENABLED",
        "authorizationConfig": {
          "iam": "ENABLED"
        }
      }
    }
  ]
}
EOF

  aws ecs register-task-definition \
    --cli-input-json file:///tmp/task-definition-${SERVICE}.json \
    --region ${REGION}

  echo "✅ ${SERVICE} task definition created"
done

# noVNC Task Definition
echo "Creating novnc task definition..."
cat > /tmp/task-definition-novnc.json <<EOF
{
  "family": "seiscomp-novnc",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "2048",
  "memory": "4096",
  "executionRoleArn": "${EXECUTION_ROLE_ARN}",
  "taskRoleArn": "${TASK_ROLE_ARN}",
  "containerDefinitions": [
    {
      "name": "novnc",
      "image": "${IMAGE_BASE}/seiscomp-novnc:latest",
      "essential": true,
      "portMappings": [
        {
          "containerPort": 6080,
          "protocol": "tcp"
        }
      ],
      "environment": [
        {"name": "VNC_USER", "value": "novncuser"},
        {"name": "VNC_PASS", "value": "novncpass"},
        {"name": "VNC_PW", "value": "vncpassword"},
        {"name": "VNC_RESOLUTION", "value": "1920x1080"},
        {"name": "SC7_DB_HOST", "value": "seiscomp-db.seiscomp.local"},
        {"name": "SC7_DB_PORT", "value": "5432"},
        {"name": "SC7_DB_NAME", "value": "seiscomp"},
        {"name": "SC7_DB_USER_READ", "value": "seiscomp_ro"},
        {"name": "SC7_DB_PASS_READ", "value": "seiscomp_ro"},
        {"name": "SC7_DB_USER_WRITE", "value": "seiscomp_rw"},
        {"name": "SC7_DB_PASS_WRITE", "value": "seiscomp_rw"},
        {"name": "POSTGRES_USER", "value": "seiscomp"},
        {"name": "POSTGRES_PASSWORD", "value": "seiscomp"},
        {"name": "SC7_MESSAGING_HOST", "value": "seiscomp-scmaster.seiscomp.local"},
        {"name": "SC7_MESSAGING_QUEUE", "value": "production"},
        {"name": "USE_GSM", "value": "1"},
        {"name": "GSM_PACKAGES", "value": "seiscomp seiscomp-gui"}
      ],
      "mountPoints": [
        {
          "sourceVolume": "efs-config",
          "containerPath": "/opt/seiscomp/etc"
        },
        {
          "sourceVolume": "efs-data",
          "containerPath": "/opt/seiscomp/data"
        }
      ],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/seiscomp",
          "awslogs-region": "${REGION}",
          "awslogs-stream-prefix": "novnc"
        }
      }
    }
  ],
  "volumes": [
    {
      "name": "efs-config",
      "efsVolumeConfiguration": {
        "fileSystemId": "${EFS_ID}",
        "rootDirectory": "/seiscomp/config",
        "transitEncryption": "ENABLED",
        "authorizationConfig": {
          "iam": "ENABLED"
        }
      }
    },
    {
      "name": "efs-data",
      "efsVolumeConfiguration": {
        "fileSystemId": "${EFS_ID}",
        "rootDirectory": "/seiscomp/data",
        "transitEncryption": "ENABLED",
        "authorizationConfig": {
          "iam": "ENABLED"
        }
      }
    }
  ]
}
EOF

aws ecs register-task-definition \
  --cli-input-json file:///tmp/task-definition-novnc.json \
  --region ${REGION}

echo "✅ novnc task definition created"
echo ""
echo "All task definitions created successfully!"
