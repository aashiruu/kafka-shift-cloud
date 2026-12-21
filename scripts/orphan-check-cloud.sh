#!/usr/bin/env bash
set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
aws ec2 describe-instances --region "$REGION" \
  --filters "Name=tag:project,Values=kafka-shift" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].[InstanceId,InstanceType,State.Name]' --output table
aws ec2 describe-volumes --region "$REGION" \
  --filters "Name=tag:project,Values=kafka-shift" \
  --query 'Volumes[].[VolumeId,Size,State]' --output table
