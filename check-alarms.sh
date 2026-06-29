#!/bin/bash
set -euo pipefail

BLUE='\033[1;34m'
GREEN='\033[1;32m'
NC='\033[0m'

# Disable pager to avoid freezing scripts
export AWS_PAGER=""

echo -e "\n${BLUE}==================================================${NC}"
echo -e "${BLUE}🚨 Checking CloudWatch Alarms...${NC}"
echo -e "${BLUE}==================================================${NC}\n"

aws --endpoint-url=http://localhost:4566 cloudwatch describe-alarms \
    --alarm-names "flocigram-sqs-backed-up" \
    --query 'MetricAlarms[*].{AlarmName:AlarmName, StateValue:StateValue, MetricName:MetricName, Threshold:Threshold, ComparisonOperator:ComparisonOperator}' \
    --output table

echo -e "\n${GREEN}✅ Done!${NC}\n"
