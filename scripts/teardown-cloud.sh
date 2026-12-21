#!/usr/bin/env bash
set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
mapfile -t IDS < <(aws ec2 describe-instances --region "$REGION" \
  --filters "Name=tag:project,Values=kafka-shift" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].InstanceId' --output text | tr '\t' '\n' | sed '/^$/d')
if [ "${#IDS[@]}" -gt 0 ]; then
  aws ec2 terminate-instances --region "$REGION" --instance-ids "${IDS[@]}"
  aws ec2 wait instance-terminated --region "$REGION" --instance-ids "${IDS[@]}"
fi
