#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- Color Definitions ---
BLUE='\033[1;34m'
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
RED='\033[1;31m'
NC='\033[0m' # No Color

export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1
aws_local() { aws --endpoint-url=http://localhost:4566 "$@"; }

# Generic wait function with formatting
wait_for() { 
  local d="$1" t="$2"; shift 2; local w=0
  echo -e "${YELLOW}[⏳] Waiting for: $d...${NC}"
  until "$@" >/dev/null 2>&1; do 
    sleep 2; w=$((w+2))
    [ $w -lt $t ] || { echo -e "${RED}[❌] Timeout waiting for: $d${NC}"; exit 1; }
  done
  echo -e "${GREEN}[✅] Success: $d is ready!${NC}"
}

print_phase() {
  echo -e "\n${BLUE}==================================================${NC}"
  echo -e "${BLUE}🚀 $1${NC}"
  echo -e "${BLUE}==================================================${NC}"
}

print_step() {
  echo -e "${YELLOW}[▶] $1${NC}"
}

# 1. Prerequisites
for b in docker aws jq zip npm; do command -v $b >/dev/null || { echo -e "${RED}[❌] Missing dependency: $b${NC}"; exit 1; }; done

print_phase "PHASE 1: Booting Floci Emulator"
print_step "Starting Floci infrastructure containers..."
( cd "$ROOT/infrastructure" && docker compose up -d )
wait_for "Floci Emulator" 90 aws_local ec2 describe-vpcs

print_phase "PHASE 2: Provisioning AWS Network & Security"
print_step "Running Network Setup (VPC, Subnets)..."
( cd "$ROOT/infrastructure" && bash network-setup.sh )
print_step "Running Security Setup (KMS, Secrets)..."
( cd "$ROOT/infrastructure" && bash security-setup.sh )
print_step "Running IAM Setup (Roles & Policies)..."
( cd "$ROOT/infrastructure" && bash iam-setup.sh )
print_step "Running Services Setup (RDS, S3, SQS)..."
( cd "$ROOT/infrastructure" && bash services-setup.sh )

print_phase "PHASE 3: Deploying Backend Services"
print_step "Building and starting Backend API Docker container..."
source "$ROOT/infrastructure/.env.infra"
( cd "$ROOT/backend" && DB_HOST="$RDS_ENDPOINT" docker compose up -d --build )
wait_for "Backend API Healthcheck" 120 curl -fs -o /dev/null http://localhost:3000/posts

print_phase "PHASE 4: Finalizing Cloud Integration"
print_step "Provisioning Application Load Balancer..."
( cd "$ROOT/infrastructure" && bash alb-setup.sh )
print_step "Deploying Lambda Image Resizer..."
( cd "$ROOT/lambda-workers/image-resizer" && bash deploy.sh )
print_step "Configuring CloudWatch Alarms & Logs..."
( cd "$ROOT/infrastructure" && bash cloudwatch-setup.sh )

print_phase "PHASE 5: Starting Frontend Application"
print_step "Extracting dynamic ALB URL from infrastructure..."
source "$ROOT/infrastructure/.env.infra"
echo "PUBLIC_API_URL=$ALB_URL" > "$ROOT/frontend/.env"
print_step "Building and starting Astro Frontend container (Routing to ALB: $ALB_URL)..."
( cd "$ROOT/frontend" && PUBLIC_API_URL="$ALB_URL" INTERNAL_API_URL="http://flocigram_backend:3000" docker compose up -d --build )
wait_for "Frontend Interface Healthcheck" 120 curl -fs -o /dev/null http://localhost:4321

echo -e "\n${GREEN}==================================================${NC}"
echo -e "${GREEN}🎉 FLOCIGRAM DEPLOYMENT COMPLETE!${NC}"
echo -e "${GREEN}==================================================${NC}"
echo -e "Frontend App: ${BLUE}http://localhost:4321${NC}\n"
echo -e "${YELLOW}--- 🕵️‍♂️ MONITORING COMMANDS ---${NC}"
echo -e "To watch the magic happen when you upload an image, open a new terminal and run:"
echo -e "\n1. Watch Lambda Logs in real-time (CloudWatch):"
echo -e "   ${BLUE}./watch-logs.sh${NC}"
echo -e "\n2. Watch ALB Traffic & Backend Routing:"
echo -e "   ${BLUE}./watch-alb-traffic.sh${NC}"
echo -e "\n${YELLOW}⚠️ IMPORTANT: Before running raw AWS commands (3 & 4) in a new terminal, export the mock credentials:${NC}"
echo -e "   ${BLUE}export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1${NC}"
echo -e "\n3. List files in S3 Storage:"
echo -e "   ${BLUE}aws --endpoint-url=http://localhost:4566 s3 ls s3://flocigram-media-storage${NC}"
echo -e "\n4. Check SQS Queue Status (Should show 0 pending messages):"
echo -e "   ${BLUE}aws --endpoint-url=http://localhost:4566 sqs get-queue-attributes --queue-url http://localhost:4566/000000000000/flocigram-photo-queue --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible${NC}"
echo -e "\n5. Query RDS Database (PostgreSQL Posts Table):"
echo -e "   ${BLUE}./read-db.sh${NC}"
echo -e "\n6. Check AWS infrastructure resources (Security Groups, Subnets, IAM):"
echo -e "   ${BLUE}./check-resources.sh${NC}"
echo -e "\n7. Check CloudWatch Alarms:"
echo -e "   ${BLUE}./check-alarms.sh${NC}\n"
