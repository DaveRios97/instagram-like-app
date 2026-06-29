#!/bin/bash
set -euo pipefail

export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=us-east-1
export AWS_PAGER=""

BLUE='\033[1;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "\n${BLUE}==================================================${NC}"
echo -e "${BLUE}⚖️ Inspecting ALB Traffic & Backend Logs...${NC}"
echo -e "${BLUE}==================================================${NC}\n"

echo -e "${YELLOW}[1] ALB Routing Configuration:${NC}"
TG_ARN=$(aws --endpoint-url=http://localhost:4566 elbv2 describe-target-groups --names "flocigram-backend-tg" --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null || echo "")

if [ -n "$TG_ARN" ]; then
    aws --endpoint-url=http://localhost:4566 elbv2 describe-target-health --target-group-arn "$TG_ARN" --query 'TargetHealthDescriptions[*].{TargetIP:Target.Id, Health:TargetHealth.State}' --output table
else
    echo "ALB Target Group not found."
fi

echo -e "\n${YELLOW}[2] Tailing Backend Container Logs (Live HTTP Requests):${NC}"
echo "Press Ctrl+C to exit."
docker logs -f flocigram_backend
