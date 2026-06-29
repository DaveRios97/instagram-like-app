#!/bin/bash

# 1. Force loading of local variables if the file exists
if [ -f "./setup-env.sh" ]; then
    source ./setup-env.sh
fi

# 2. Define explicit command for the script (avoids alias issue)
aws_cmd() {
    aws --endpoint-url=http://localhost:4566 "$@"
}

echo "🔍 Checking if the VPC for Floci already exists..."

# VPC validation and idempotency
EXISTING_VPC=$(aws_cmd ec2 describe-vpcs --filters "Name=cidr,Values=10.0.0.0/16" | jq -r '.Vpcs[0].VpcId // empty')

if [ -z "$EXISTING_VPC" ]; then
    echo "➕ Creating new VPC (10.0.0.0/16)..."
    VPC_ID=$(aws_cmd ec2 create-vpc --cidr-block 10.0.0.0/16 | jq -r '.Vpc.VpcId')
else
    echo "✅ The VPC already exists with ID: $EXISTING_VPC"
    VPC_ID=$EXISTING_VPC
fi

# Save or initialize the temporary infrastructure file
echo "VPC_ID=$VPC_ID" > .env.infra

# Internal function to create subnets idempotently (Improved for Floci)
create_subnet_idempotent() {
    local cidr=$1
    local name=$2
    local var_name=$3

    # Get all subnets in the VPC and let jq filter strictly by the CIDR block
    local existing_subnet=$(aws_cmd ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC_ID" | jq -r --arg cidr "$cidr" '.Subnets[] | select(.CidrBlock==$cidr) | .SubnetId // empty' | head -n 1)

    if [ -z "$existing_subnet" ]; then
        echo "➕ Creating Subnet $name ($cidr)..."
        local subnet_id=$(aws_cmd ec2 create-subnet --vpc-id $VPC_ID --cidr-block $cidr | jq -r '.Subnet.SubnetId')
        aws_cmd ec2 create-tags --resources $subnet_id --tags "Key=Name,Value=$name" > /dev/null
    else
        echo "✅ The Subnet $name ($cidr) already exists with ID: $existing_subnet"
        local subnet_id=$existing_subnet
    fi

    echo "${var_name}=${subnet_id}" >> .env.infra
}

# Provisioning of the 2 Logical Subnets (Architecture Decision: EC2 + RDS share the Private Subnet)
create_subnet_idempotent "10.0.1.0/24" "Subnet-Public-ALB" "SUBNET_PUBLIC"
create_subnet_idempotent "10.0.2.0/24" "Subnet-Private" "SUBNET_PRIVATE"

echo "🏁 Network configuration completed. IDs saved in .env.infra"
cat .env.infra


# ==========================================
# 3. Provisioning of Security Groups (Firewalls)
# ==========================================

echo "🔒 Configuring Security Groups..."

# --- SG ALB ---
SG_ALB_ID=$(aws_cmd ec2 describe-security-groups --filters "Name=vpc-id,Values=$VPC_ID" "Name=group-name,Values=flocigram-sg-alb" | jq -r '.SecurityGroups[0].GroupId // empty')
if [ -z "$SG_ALB_ID" ]; then
    echo "➕ Creating flocigram-sg-alb..."
    SG_ALB_ID=$(aws_cmd ec2 create-security-group --group-name "flocigram-sg-alb" --description "Security Group for the ALB" --vpc-id $VPC_ID | jq -r '.GroupId')
    # Allow public traffic on port 80
    aws_cmd ec2 authorize-security-group-ingress --group-id $SG_ALB_ID --protocol tcp --port 80 --cidr 0.0.0.0/0 > /dev/null
else
    echo "✅ flocigram-sg-alb already exists with ID: $SG_ALB_ID"
fi
echo "SG_ALB=$SG_ALB_ID" >> .env.infra

# --- SG BACKEND ---
SG_BACKEND_ID=$(aws_cmd ec2 describe-security-groups --filters "Name=vpc-id,Values=$VPC_ID" "Name=group-name,Values=flocigram-sg-backend" | jq -r '.SecurityGroups[0].GroupId // empty')
if [ -z "$SG_BACKEND_ID" ]; then
    echo "➕ Creating flocigram-sg-backend..."
    SG_BACKEND_ID=$(aws_cmd ec2 create-security-group --group-name "flocigram-sg-backend" --description "Security Group for the Backend" --vpc-id $VPC_ID | jq -r '.GroupId')
    # Allow traffic ONLY if it comes from the ALB Security Group
    aws_cmd ec2 authorize-security-group-ingress --group-id $SG_BACKEND_ID --protocol tcp --port 80 --source-group $SG_ALB_ID > /dev/null
else
    echo "✅ flocigram-sg-backend already exists with ID: $SG_BACKEND_ID"
fi
echo "SG_BACKEND=$SG_BACKEND_ID" >> .env.infra

# --- SG DATABASE ---
SG_DATABASE_ID=$(aws_cmd ec2 describe-security-groups --filters "Name=vpc-id,Values=$VPC_ID" "Name=group-name,Values=flocigram-sg-database" | jq -r '.SecurityGroups[0].GroupId // empty')
if [ -z "$SG_DATABASE_ID" ]; then
    echo "➕ Creating flocigram-sg-database..."
    SG_DATABASE_ID=$(aws_cmd ec2 create-security-group --group-name "flocigram-sg-database" --description "Security Group for the Database" --vpc-id $VPC_ID | jq -r '.GroupId')
    # Allow traffic on port 5432 ONLY if it comes from the Backend Security Group
    aws_cmd ec2 authorize-security-group-ingress --group-id $SG_DATABASE_ID --protocol tcp --port 5432 --source-group $SG_BACKEND_ID > /dev/null
else
    echo "✅ flocigram-sg-database already exists with ID: $SG_DATABASE_ID"
fi
echo "SG_DATABASE=$SG_DATABASE_ID" >> .env.infra

# Print current state of infrastructure environment file
echo "🏁 [Phase 1 - Network Complete] Updated summary of .env.infra:"
cat .env.infra