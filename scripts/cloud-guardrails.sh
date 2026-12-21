#!/usr/bin/env bash
set -euo pipefail

: "${AWS_REGION:=us-east-1}"
: "${BUDGET_AMOUNT:=30}"
: "${BUDGET_NAME:=kafka-shift-30usd}"
: "${ALERT_EMAIL:?Set ALERT_EMAIL for budget notifications}"

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"

cat > /tmp/kafka-shift-budget.json <<JSON
{
  "BudgetName": "${BUDGET_NAME}",
  "BudgetLimit": { "Amount": "${BUDGET_AMOUNT}", "Unit": "USD" },
  "TimeUnit": "MONTHLY",
  "BudgetType": "COST",
  "CostFilters": { "TagKeyValue": ["user:project\$kafka-shift"] }
}
JSON

cat > /tmp/kafka-shift-notifications.json <<JSON
[
  {
    "Notification": { "ComparisonOperator": "GREATER_THAN", "Threshold": 50, "NotificationType": "ACTUAL", "ThresholdType": "PERCENTAGE" },
    "Subscribers": [{ "SubscriptionType": "EMAIL", "Address": "${ALERT_EMAIL}" }]
  },
  {
    "Notification": { "ComparisonOperator": "GREATER_THAN", "Threshold": 80, "NotificationType": "ACTUAL", "ThresholdType": "PERCENTAGE" },
    "Subscribers": [{ "SubscriptionType": "EMAIL", "Address": "${ALERT_EMAIL}" }]
  },
  {
    "Notification": { "ComparisonOperator": "GREATER_THAN", "Threshold": 100, "NotificationType": "ACTUAL", "ThresholdType": "PERCENTAGE" },
    "Subscribers": [{ "SubscriptionType": "EMAIL", "Address": "${ALERT_EMAIL}" }]
  }
]
JSON

aws budgets create-budget \
  --account-id "${ACCOUNT_ID}" \
  --budget file:///tmp/kafka-shift-budget.json \
  --notifications-with-subscribers file:///tmp/kafka-shift-notifications.json
