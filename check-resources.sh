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
echo -e "${BLUE}🛡️  Inspecting AWS Infrastructure Resources...${NC}"
echo -e "${BLUE}==================================================${NC}\n"

echo -e "${YELLOW}[1] Security Groups Configuration:${NC}"
aws --endpoint-url=http://localhost:4566 ec2 describe-security-groups --query "SecurityGroups[*].{Name:GroupName,ID:GroupId,Vpc:VpcId}" --output table

echo -e "\n${YELLOW}[2] Subnets Configuration (Public & Private ranges):${NC}"
aws --endpoint-url=http://localhost:4566 ec2 describe-subnets --query "Subnets[*].{SubnetID:SubnetId,CIDR:CidrBlock,Vpc:VpcId}" --output table

echo -e "\n${YELLOW}[3] IAM Roles (Assigned Identities):${NC}"
aws --endpoint-url=http://localhost:4566 iam list-roles --query "Roles[*].{RoleName:RoleName,ARN:Arn}" --output table

echo -e "\n${YELLOW}[4] Custom IAM Inline Policies (by Role):${NC}"
echo -e "${BLUE}Backend Role Policies:${NC}"
aws --endpoint-url=http://localhost:4566 iam list-role-policies --role-name "flocigram-backend-role" --output table
echo -e "\n${BLUE}Lambda Role Policies:${NC}"
aws --endpoint-url=http://localhost:4566 iam list-role-policies --role-name "flocigram-lambda-role" --output table
