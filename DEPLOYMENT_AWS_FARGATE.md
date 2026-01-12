# AWS Fargate Deployment Guide

This guide provides step-by-step instructions for deploying SeisComP Container on AWS Fargate with EFS (Elastic File System) for persistent storage.

## Overview

AWS Fargate is a serverless compute engine for containers that works with Amazon ECS. This deployment uses:
- **AWS Fargate**: Serverless container hosting
- **Amazon ECS**: Container orchestration
- **Amazon RDS**: Managed PostgreSQL database (production-ready)
- **Amazon EFS**: Persistent file storage for config and data
- **Application Load Balancer**: For accessing the noVNC GUI
- **VPC**: Network isolation and security

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                    AWS VPC                                   │
│                                                               │
│  ┌──────────────┐         ┌──────────────┐                 │
│  │  EFS Mount   │         │  EFS Mount   │                 │
│  │  (Config)    │         │  (Data)      │                 │
│  └──────┬───────┘         └──────┬───────┘                 │
│         │                        │                           │
│  ┌──────▼────────────────────────▼───────┐                 │
│  │         EFS File System                 │                 │
│  │  /seiscomp/config                      │                 │
│  │  /seiscomp/data                        │                 │
│  └────────────────────────────────────────┘                 │
│                                                               │
│  ┌─────────────────────────────────────────┐                │
│  │         ECS Fargate Services            │                │
│  │                                         │                │
│  │  ┌──────────┐  ┌──────────┐           │                │
│  │  │   db     │  │ scmaster │           │                │
│  │  │(Postgres)│  │(Messaging│           │                │
│  │  └────┬─────┘  └─────┬────┘           │                │
│  │       │              │                 │                │
│  │  ┌────▼──────────────▼─────┐          │                │
│  │  │ Processing Services      │          │                │
│  │  │ (scautopick, scevent,    │          │                │
│  │  │  scwfparam, etc.)        │          │                │
│  │  └──────────────────────────┘          │                │
│  │                                         │                │
│  │  ┌──────────┐                          │                │
│  │  │  novnc   │                          │                │
│  │  │  (GUI)   │                          │                │
│  │  └────┬─────┘                          │                │
│  └───────┼────────────────────────────────┘                │
│          │                                                   │
│  ┌───────▼────────┐                                         │
│  │  ALB (Port 80) │                                         │
│  └───────┬────────┘                                         │
│          │                                                   │
│  ┌───────▼─────────────────────────────────┐                │
│  │      Amazon RDS PostgreSQL              │                │
│  │      (Managed Database)                  │                │
│  │      - Multi-AZ (optional)               │                │
│  │      - Automated backups                 │                │
│  │      - High availability                 │                │
│  └─────────────────────────────────────────┘                │
└─────────────────────────────────────────────────────────────┘
           │
    ┌──────▼──────┐
    │   Internet  │
    └─────────────┘
```

## Prerequisites

### AWS Account Setup

- AWS Account with appropriate permissions
- AWS CLI installed and configured (`aws configure`)
- Docker installed locally (for building images)
- ECR repository access (or Docker Hub)

### Required AWS Services

- **ECS**: Container orchestration
- **ECR**: Container registry (or use Docker Hub)
- **RDS**: Managed PostgreSQL database
- **EFS**: File storage for config and data
- **VPC**: Network configuration
- **ALB**: Load balancer for GUI access
- **IAM**: Service roles and permissions
- **CloudWatch**: Logging and monitoring

### Required Permissions

Your AWS user/role needs permissions for:
- ECS (create clusters, services, tasks)
- ECR (push/pull images)
- RDS (create databases, security groups)
- EFS (create file systems, mount targets)
- VPC (create subnets, security groups)
- IAM (create roles and policies)
- CloudWatch (create log groups)

## Step 1: Prepare Container Images

### Option A: Push to Amazon ECR

```bash
# 1. Create ECR repository
aws ecr create-repository --repository-name seiscomp-base --region us-east-1
aws ecr create-repository --repository-name seiscomp-services --region us-east-1
aws ecr create-repository --repository-name seiscomp-novnc --region us-east-1

# 2. Get ECR login token
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin <account-id>.dkr.ecr.us-east-1.amazonaws.com

# 3. Build and tag images
docker build -f base.Dockerfile -t seiscomp-base:latest .
docker build -f Dockerfile -t seiscomp-services:latest .
docker build -f novnc.Dockerfile -t seiscomp-novnc:latest .

# 4. Tag for ECR
docker tag seiscomp-base:latest <account-id>.dkr.ecr.us-east-1.amazonaws.com/seiscomp-base:latest
docker tag seiscomp-services:latest <account-id>.dkr.ecr.us-east-1.amazonaws.com/seiscomp-services:latest
docker tag seiscomp-novnc:latest <account-id>.dkr.ecr.us-east-1.amazonaws.com/seiscomp-novnc:latest

# 5. Push to ECR
docker push <account-id>.dkr.ecr.us-east-1.amazonaws.com/seiscomp-base:latest
docker push <account-id>.dkr.ecr.us-east-1.amazonaws.com/seiscomp-services:latest
docker push <account-id>.dkr.ecr.us-east-1.amazonaws.com/seiscomp-novnc:latest
```

### Option B: Use Docker Hub

```bash
# Build and push to Docker Hub
docker build -f base.Dockerfile -t yourusername/seiscomp-base:latest .
docker build -f Dockerfile -t yourusername/seiscomp-services:latest .
docker build -f novnc.Dockerfile -t yourusername/seiscomp-novnc:latest .

docker push yourusername/seiscomp-base:latest
docker push yourusername/seiscomp-services:latest
docker push yourusername/seiscomp-novnc:latest
```

## Step 2: Create VPC and Networking

```bash
# Create VPC
aws ec2 create-vpc --cidr-block 10.0.0.0/16 --region us-east-1

# Note the VpcId from output, then:
VPC_ID="vpc-xxxxxxxxx"

# Create subnets (at least 2 for ALB)
aws ec2 create-subnet --vpc-id $VPC_ID --cidr-block 10.0.1.0/24 --availability-zone us-east-1a
aws ec2 create-subnet --vpc-id $VPC_ID --cidr-block 10.0.2.0/24 --availability-zone us-east-1b

# Create Internet Gateway
IGW_ID=$(aws ec2 create-internet-gateway --query 'InternetGateway.InternetGatewayId' --output text)
aws ec2 attach-internet-gateway --internet-gateway-id $IGW_ID --vpc-id $VPC_ID

# Create route table
ROUTE_TABLE_ID=$(aws ec2 create-route-table --vpc-id $VPC_ID --query 'RouteTable.RouteTableId' --output text)
aws ec2 create-route --route-table-id $ROUTE_TABLE_ID --destination-cidr-block 0.0.0.0/0 --gateway-id $IGW_ID
```

**Or use AWS Console**: Create VPC with public and private subnets using VPC Wizard.

## Step 3: Create EFS File System

```bash
# Create EFS file system
EFS_ID=$(aws efs create-file-system \
  --region us-east-1 \
  --performance-mode generalPurpose \
  --throughput-mode provisioned \
  --provisioned-throughput-in-mibps 100 \
  --encrypted \
  --tags Key=Name,Value=seiscomp-efs \
  --query 'FileSystemId' --output text)

echo "EFS ID: $EFS_ID"

# Create mount targets in each subnet
# Get subnet IDs first
SUBNET_1_ID="subnet-xxxxxxxxx"  # Replace with your subnet ID
SUBNET_2_ID="subnet-yyyyyyyyy"  # Replace with your subnet ID

# Get security group ID (create one if needed)
SG_ID=$(aws ec2 create-security-group \
  --group-name seiscomp-efs-sg \
  --description "Security group for EFS" \
  --vpc-id $VPC_ID \
  --query 'GroupId' --output text)

# Allow NFS traffic (port 2049) from VPC
aws ec2 authorize-security-group-ingress \
  --group-id $SG_ID \
  --protocol tcp \
  --port 2049 \
  --cidr 10.0.0.0/16

# Create mount targets
aws efs create-mount-target \
  --file-system-id $EFS_ID \
  --subnet-id $SUBNET_1_ID \
  --security-groups $SG_ID \
  --region us-east-1

aws efs create-mount-target \
  --file-system-id $EFS_ID \
  --subnet-id $SUBNET_2_ID \
  --security-groups $SG_ID \
  --region us-east-1
```

**Note**: Wait 2-3 minutes for mount targets to become available.

## Step 5: Initialize EFS Directories

Create a temporary EC2 instance or use AWS Systems Manager to initialize EFS:

```bash
# Mount EFS on a temporary instance
sudo yum install -y amazon-efs-utils
sudo mkdir -p /mnt/efs
sudo mount -t efs -o tls $EFS_ID:/ /mnt/efs

# Create directory structure (no db directory needed - using RDS)
sudo mkdir -p /mnt/efs/seiscomp/{config,data}
sudo mkdir -p /mnt/efs/seiscomp/config/{global,modules,init,descriptions}
sudo chmod -R 755 /mnt/efs/seiscomp
```

**Or use ECS task** to initialize (see Step 8).

## Step 6: Create IAM Roles

### Task Execution Role

```bash
# Create task execution role
cat > task-execution-role-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "ecr:GetAuthorizationToken",
        "ecr:BatchCheckLayerAvailability",
        "ecr:GetDownloadUrlForLayer",
        "ecr:BatchGetImage",
        "logs:CreateLogStream",
        "logs:PutLogEvents"
      ],
      "Resource": "*"
    }
  ]
}
EOF

cat > task-execution-trust-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Service": "ecs-tasks.amazonaws.com"
      },
      "Action": "sts:AssumeRole"
    }
  ]
}
EOF

aws iam create-role \
  --role-name seiscomp-task-execution-role \
  --assume-role-policy-document file://task-execution-trust-policy.json

aws iam put-role-policy \
  --role-name seiscomp-task-execution-role \
  --policy-name EcsTaskExecutionPolicy \
  --policy-document file://task-execution-role-policy.json

# Attach AWS managed policy for EFS access
aws iam attach-role-policy \
  --role-name seiscomp-task-execution-role \
  --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
```

### Task Role (for EFS access)

```bash
cat > task-role-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "elasticfilesystem:ClientMount",
        "elasticfilesystem:ClientWrite",
        "elasticfilesystem:ClientRootAccess"
      ],
      "Resource": "*"
    }
  ]
}
EOF

aws iam create-role \
  --role-name seiscomp-task-role \
  --assume-role-policy-document file://task-execution-trust-policy.json

aws iam put-role-policy \
  --role-name seiscomp-task-role \
  --policy-name EfsAccessPolicy \
  --policy-document file://task-role-policy.json
```

## Step 7: Create ECS Cluster

```bash
# Create ECS cluster
aws ecs create-cluster \
  --cluster-name seiscomp-cluster \
  --capacity-providers FARGATE FARGATE_SPOT \
  --default-capacity-provider-strategy \
    capacityProvider=FARGATE,weight=1 \
    capacityProvider=FARGATE_SPOT,weight=0 \
  --region us-east-1

# Create CloudWatch log group
aws logs create-log-group --log-group-name /ecs/seiscomp --region us-east-1
```

## Step 8: Create Task Definitions

**Quick Start**: Use the provided helper script:
```bash
chmod +x aws-fargate/ecs-task-definitions.sh
./aws-fargate/ecs-task-definitions.sh <account-id> <region> <efs-id> <rds-endpoint>
# Example:
# ./aws-fargate/ecs-task-definitions.sh 123456789012 us-east-1 fs-0123456789abcdef0 seiscomp-db.xxxxx.us-east-1.rds.amazonaws.com
```

**Manual Setup**: Follow the detailed steps below.

### scmaster Task Definition

**Note**: Database connection uses RDS endpoint instead of service discovery.

```bash
cat > task-definition-scmaster.json <<EOF
{
  "family": "seiscomp-scmaster",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "1024",
  "memory": "2048",
  "executionRoleArn": "arn:aws:iam::<account-id>:role/seiscomp-task-execution-role",
  "taskRoleArn": "arn:aws:iam::<account-id>:role/seiscomp-task-role",
  "containerDefinitions": [
    {
      "name": "scmaster",
      "image": "postgres:16",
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
      "dependsOn": [
        {
          "containerName": "db",
          "condition": "HEALTHY"
        }
      ],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/seiscomp",
          "awslogs-region": "us-east-1",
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
  --cli-input-json file://task-definition-scmaster.json \
  --region us-east-1
```

### Processing Service Task Definition (Template)

```bash
# Template for processing services (scautopick, scevent, etc.)
SERVICE_NAME="scautopick"  # Change for each service

cat > task-definition-${SERVICE_NAME}.json <<EOF
{
  "family": "seiscomp-${SERVICE_NAME}",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "512",
  "memory": "1024",
  "executionRoleArn": "arn:aws:iam::<account-id>:role/seiscomp-task-execution-role",
  "taskRoleArn": "arn:aws:iam::<account-id>:role/seiscomp-task-role",
  "containerDefinitions": [
    {
      "name": "${SERVICE_NAME}",
      "image": "postgres:16",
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
        {"name": "SC7_SERVICE", "value": "${SERVICE_NAME}"},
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
          "awslogs-region": "us-east-1",
          "awslogs-stream-prefix": "${SERVICE_NAME}"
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
  --cli-input-json file://task-definition-${SERVICE_NAME}.json \
  --region us-east-1
```

### noVNC Task Definition

```bash
cat > task-definition-novnc.json <<EOF
{
  "family": "seiscomp-novnc",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "2048",
  "memory": "4096",
  "executionRoleArn": "arn:aws:iam::<account-id>:role/seiscomp-task-execution-role",
  "taskRoleArn": "arn:aws:iam::<account-id>:role/seiscomp-task-role",
  "containerDefinitions": [
    {
      "name": "novnc",
      "image": "<account-id>.dkr.ecr.us-east-1.amazonaws.com/seiscomp-novnc:latest",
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
          "awslogs-region": "us-east-1",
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
  --cli-input-json file://task-definition-novnc.json \
  --region us-east-1
```

## Step 8: Create Security Groups

```bash
# Security group for database
DB_SG_ID=$(aws ec2 create-security-group \
  --group-name seiscomp-db-sg \
  --description "Security group for SeisComP database" \
  --vpc-id $VPC_ID \
  --query 'GroupId' --output text)

# Allow PostgreSQL from scmaster and processing services
aws ec2 authorize-security-group-ingress \
  --group-id $DB_SG_ID \
  --protocol tcp \
  --port 5432 \
  --source-group $SCMASTER_SG_ID

# Security group for scmaster
SCMASTER_SG_ID=$(aws ec2 create-security-group \
  --group-name seiscomp-scmaster-sg \
  --description "Security group for SeisComP scmaster" \
  --vpc-id $VPC_ID \
  --query 'GroupId' --output text)

# Allow messaging port from processing services and novnc
aws ec2 authorize-security-group-ingress \
  --group-id $SCMASTER_SG_ID \
  --protocol tcp \
  --port 18180 \
  --source-group $PROCESSING_SG_ID

# Update RDS security group to allow access from scmaster and processing services
aws ec2 authorize-security-group-ingress \
  --group-id $RDS_SG_ID \
  --protocol tcp \
  --port 5432 \
  --source-group $SCMASTER_SG_ID

aws ec2 authorize-security-group-ingress \
  --group-id $RDS_SG_ID \
  --protocol tcp \
  --port 5432 \
  --source-group $PROCESSING_SG_ID

aws ec2 authorize-security-group-ingress \
  --group-id $RDS_SG_ID \
  --protocol tcp \
  --port 5432 \
  --source-group $NOVNC_SG_ID

# Security group for processing services
PROCESSING_SG_ID=$(aws ec2 create-security-group \
  --group-name seiscomp-processing-sg \
  --description "Security group for SeisComP processing services" \
  --vpc-id $VPC_ID \
  --query 'GroupId' --output text)

# Security group for novnc
NOVNC_SG_ID=$(aws ec2 create-security-group \
  --group-name seiscomp-novnc-sg \
  --description "Security group for SeisComP noVNC" \
  --vpc-id $VPC_ID \
  --query 'GroupId' --output text)

# Allow HTTP from ALB
aws ec2 authorize-security-group-ingress \
  --group-id $NOVNC_SG_ID \
  --protocol tcp \
  --port 6080 \
  --source-group $ALB_SG_ID
```

## Step 10: Create ECS Services

**Note**: No database service needed - using RDS instead.

### scmaster Service

```bash
aws ecs create-service \
  --cluster seiscomp-cluster \
  --service-name seiscomp-scmaster \
  --task-definition seiscomp-scmaster \
  --desired-count 1 \
  --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[$SUBNET_1_ID,$SUBNET_2_ID],securityGroups=[$SCMASTER_SG_ID],assignPublicIp=DISABLED}" \
  --region us-east-1
```

### Processing Services

```bash
# Create services for each processing module
for SERVICE in scautopick scevent scwfparam scmag scamp scdb scimport; do
  aws ecs create-service \
    --cluster seiscomp-cluster \
    --service-name seiscomp-${SERVICE} \
    --task-definition seiscomp-${SERVICE} \
    --desired-count 1 \
    --launch-type FARGATE \
    --network-configuration "awsvpcConfiguration={subnets=[$SUBNET_1_ID,$SUBNET_2_ID],securityGroups=[$PROCESSING_SG_ID],assignPublicIp=DISABLED}" \
    --depends-on "serviceName=seiscomp-scmaster,condition=HEALTHY" \
    --region us-east-1
done
```

### noVNC Service

```bash
aws ecs create-service \
  --cluster seiscomp-cluster \
  --service-name seiscomp-novnc \
  --task-definition seiscomp-novnc \
  --desired-count 1 \
  --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[$SUBNET_1_ID,$SUBNET_2_ID],securityGroups=[$NOVNC_SG_ID],assignPublicIp=DISABLED}" \
  --load-balancers "targetGroupArn=$TARGET_GROUP_ARN,containerName=novnc,containerPort=6080" \
  --region us-east-1
```

## Step 11: Create Application Load Balancer

```bash
# Create ALB security group
ALB_SG_ID=$(aws ec2 create-security-group \
  --group-name seiscomp-alb-sg \
  --description "Security group for SeisComP ALB" \
  --vpc-id $VPC_ID \
  --query 'GroupId' --output text)

# Allow HTTP from internet
aws ec2 authorize-security-group-ingress \
  --group-id $ALB_SG_ID \
  --protocol tcp \
  --port 80 \
  --cidr 0.0.0.0/0

# Create ALB
ALB_ARN=$(aws elbv2 create-load-balancer \
  --name seiscomp-alb \
  --subnets $SUBNET_1_ID $SUBNET_2_ID \
  --security-groups $ALB_SG_ID \
  --region us-east-1 \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text)

# Create target group
TARGET_GROUP_ARN=$(aws elbv2 create-target-group \
  --name seiscomp-novnc-tg \
  --protocol HTTP \
  --port 6080 \
  --vpc-id $VPC_ID \
  --health-check-path / \
  --health-check-interval-seconds 30 \
  --health-check-timeout-seconds 5 \
  --healthy-threshold-count 2 \
  --unhealthy-threshold-count 3 \
  --region us-east-1 \
  --query 'TargetGroups[0].TargetGroupArn' --output text)

# Create listener
aws elbv2 create-listener \
  --load-balancer-arn $ALB_ARN \
  --protocol HTTP \
  --port 80 \
  --default-actions Type=forward,TargetGroupArn=$TARGET_GROUP_ARN \
  --region us-east-1

# Get ALB DNS name
ALB_DNS=$(aws elbv2 describe-load-balancers \
  --load-balancer-arns $ALB_ARN \
  --region us-east-1 \
  --query 'LoadBalancers[0].DNSName' --output text)

echo "ALB DNS: $ALB_DNS"
echo "Access GUI at: http://$ALB_DNS"
```

## Step 12: Service Discovery (Optional but Recommended)

**Note**: Service discovery is only needed for service-to-service communication (scmaster, processing services). Database connection uses RDS endpoint directly.

For services to communicate using DNS names instead of IP addresses:

```bash
# Create service discovery namespace
NAMESPACE_ID=$(aws servicediscovery create-private-dns-namespace \
  --name seiscomp.local \
  --vpc $VPC_ID \
  --region us-east-1 \
  --query 'OperationId' --output text)

# Wait for namespace to be ready, then get namespace ID
NAMESPACE_ARN=$(aws servicediscovery list-namespaces \
  --filters Name=NAME,Values=seiscomp.local \
  --region us-east-1 \
  --query 'Namespaces[0].Arn' --output text)

# Update services to use service discovery
# Add serviceDiscovery configuration to service definitions
```

## Step 13: Service Communication

### Database Connection

**RDS Endpoint**: Use the RDS endpoint directly (no service discovery needed)
- RDS provides a stable DNS endpoint
- Endpoint format: `seiscomp-db.xxxxxxxxx.us-east-1.rds.amazonaws.com`
- Set `SC7_DB_HOST` environment variable to RDS endpoint

### Service-to-Service Communication

For services communicating with each other (scmaster, processing services):

**Option 1: Use ECS Service Discovery**
- Create Cloud Map namespace
- Services register with DNS names
- Use DNS names in environment variables (e.g., `seiscomp-scmaster.seiscomp.local`)

**Option 2: Use Service Connect** (ECS Service Connect)
- Automatic service-to-service communication
- Built-in load balancing
- Health checks

**Option 3: Use Private IPs** (Not recommended)
- Hard to maintain
- IPs change on restart

## Important Configuration Notes

### Database Connection

**RDS Endpoint**: Use the RDS endpoint directly
```json
{"name": "SC7_DB_HOST", "value": "seiscomp-db.xxxxxxxxx.us-east-1.rds.amazonaws.com"}
{"name": "SC7_DB_PORT", "value": "5432"}
```

**Service Discovery** (for service-to-service communication):
```json
{"name": "SC7_MESSAGING_HOST", "value": "seiscomp-scmaster.seiscomp.local"}
```

### EFS Mount Points

EFS volumes are mounted at:
- Config: `/opt/seiscomp/etc` → EFS `/seiscomp/config`
- Data: `/opt/seiscomp/data` → EFS `/seiscomp/data`

**Note**: Database storage is handled by RDS (no EFS mount needed).

### Initialization

First-time setup requires:
1. RDS database initialization (create users - see Step 3)
2. SeisComP schema creation (scmaster will create schema on first run)
3. Configuration file generation (entrypoint.sh)

**RDS Initialization**: Run the SQL script from Step 3 to create read-only and read-write users.

**SeisComP Schema**: The `scmaster` service will automatically create the SeisComP schema when it first connects to the database.

## Monitoring and Logging

### CloudWatch Logs

All services log to CloudWatch:
- Log Group: `/ecs/seiscomp`
- Stream Prefix: Service name (e.g., `scmaster`, `db`)

View logs:
```bash
aws logs tail /ecs/seiscomp --follow --region us-east-1
```

### CloudWatch Metrics

Monitor:
- ECS service metrics (CPU, memory, task count)
- EFS metrics (IOPS, throughput, storage)
- ALB metrics (requests, latency, errors)

### Alarms

Create CloudWatch alarms for:
- Service health (unhealthy tasks)
- High CPU/memory usage
- EFS performance
- ALB 5xx errors

## Scaling

### Auto Scaling

```bash
# Register scalable target
aws application-autoscaling register-scalable-target \
  --service-namespace ecs \
  --resource-id service/seiscomp-cluster/seiscomp-scmaster \
  --scalable-dimension ecs:service:DesiredCount \
  --min-capacity 1 \
  --max-capacity 3

# Create scaling policy
aws application-autoscaling put-scaling-policy \
  --service-namespace ecs \
  --resource-id service/seiscomp-cluster/seiscomp-scmaster \
  --scalable-dimension ecs:service:DesiredCount \
  --policy-name cpu-scaling \
  --policy-type TargetTrackingScaling \
  --target-tracking-scaling-policy-configuration '{
    "TargetValue": 70.0,
    "PredefinedMetricSpecification": {
      "PredefinedMetricType": "ECSServiceAverageCPUUtilization"
    }
  }'
```

## Cost Optimization

1. **Use Fargate Spot** for non-critical services
2. **Right-size tasks** (CPU/memory)
3. **EFS Provisioned Throughput** vs Bursting
4. **Reserved Capacity** for predictable workloads
5. **Scheduled Scaling** for off-hours

## Security Best Practices

1. **Secrets Management**: Use AWS Secrets Manager for passwords
2. **Encryption**: Enable EFS encryption at rest and in transit
3. **Network**: Use private subnets, security groups, NACLs
4. **IAM**: Least privilege for task roles
5. **VPC**: Isolate services in private subnets
6. **ALB**: Use HTTPS with ACM certificates

## Troubleshooting

### Services Not Starting

```bash
# Check RDS instance status
aws rds describe-db-instances \
  --db-instance-identifier seiscomp-db \
  --region us-east-1

# Check service status
aws ecs describe-services \
  --cluster seiscomp-cluster \
  --services seiscomp-scmaster \
  --region us-east-1

# Check task status
aws ecs list-tasks \
  --cluster seiscomp-cluster \
  --service-name seiscomp-scmaster \
  --region us-east-1

# Get task details
TASK_ARN="arn:aws:ecs:us-east-1:account:task/..."
aws ecs describe-tasks \
  --cluster seiscomp-cluster \
  --tasks $TASK_ARN \
  --region us-east-1
```

### EFS Mount Issues

```bash
# Check EFS mount targets
aws efs describe-mount-targets \
  --file-system-id $EFS_ID \
  --region us-east-1

# Check security groups
aws ec2 describe-security-groups \
  --group-ids $SG_ID
```

### Network Connectivity

```bash
# Test from a task (use ECS Exec)
aws ecs execute-command \
  --cluster seiscomp-cluster \
  --task $TASK_ARN \
  --container db \
  --command "/bin/bash" \
  --interactive \
  --region us-east-1
```

## Backup and Recovery

### EFS Backup

```bash
# Enable AWS Backup for EFS
aws backup create-backup-vault \
  --backup-vault-name seiscomp-efs-backup

# Create backup plan
aws backup create-backup-plan \
  --backup-plan file://backup-plan.json
```

### Database Backup

**RDS Automated Backups**: Enabled by default (7-day retention)
- Automatic daily backups
- Point-in-time recovery
- Backup window configurable

**Manual Backup**:
```bash
# Create manual snapshot
aws rds create-db-snapshot \
  --db-snapshot-identifier seiscomp-manual-backup-$(date +%Y%m%d) \
  --db-instance-identifier seiscomp-db \
  --region us-east-1

# Export using pg_dump (from a task with database access)
pg_dump -h $RDS_ENDPOINT -U seiscomp -d seiscomp > backup.sql
```

## Cleanup

```bash
# Stop all services
aws ecs update-service --cluster seiscomp-cluster --service seiscomp-db --desired-count 0
# ... repeat for all services

# Delete services
aws ecs delete-service --cluster seiscomp-cluster --service seiscomp-db --force

# Delete task definitions
aws ecs deregister-task-definition --task-definition seiscomp-db:1

# Delete EFS
aws efs delete-file-system --file-system-id $EFS_ID

# Delete ALB
aws elbv2 delete-load-balancer --load-balancer-arn $ALB_ARN

# Delete VPC (after cleaning up all resources)
```

## Next Steps

1. **SSL/TLS**: Configure HTTPS on ALB with ACM certificate
2. **Domain**: Point your domain to ALB DNS
3. **Monitoring**: Set up CloudWatch dashboards
4. **Backup**: Configure automated backups
5. **Scaling**: Set up auto-scaling policies
6. **CI/CD**: Automate deployments with CodePipeline

## References

- [ECS Fargate Documentation](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/AWS_Fargate.html)
- [EFS Documentation](https://docs.aws.amazon.com/efs/)
- [ECS Task Definitions](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task_definitions.html)
- [Service Discovery](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/service-discovery.html)
