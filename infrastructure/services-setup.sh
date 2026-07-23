#!/bin/bash

# Load local environment variables
if [ -f "./setup-env.sh" ]; then
    source ./setup-env.sh
fi

if [ -f ".env.infra" ]; then
    source .env.infra
fi

aws_cmd() {
    aws --endpoint-url=http://localhost:4566 "$@"
}

echo "🗄️ [RDS] Provisioning Database Infrastructure..."

# 1. Verify dependencies
if [ -z "$SUBNET_PRIVATE" ] || [ -z "$SG_DATABASE" ]; then
    echo "❌ Error: SUBNET_PRIVATE or SG_DATABASE is not set. Run network-setup.sh first."
    exit 1
fi

# 2. Fetch Credentials from Secrets Manager
echo "🔐 Fetching DB credentials from Secrets Manager..."
DB_SECRET_JSON=$(aws_cmd secretsmanager get-secret-value --secret-id "floci/flocigram/db-credentials" --query 'SecretString' --output text)
DB_USER=$(echo "$DB_SECRET_JSON" | jq -r '.username')
DB_PASS=$(echo "$DB_SECRET_JSON" | jq -r '.password')

# 3. Create DB Subnet Group
echo "➕ Creating DB Subnet Group..."
aws_cmd rds create-db-subnet-group \
    --db-subnet-group-name "flocigram-db-subnet-group" \
    --db-subnet-group-description "Private subnet group for Flocigram RDS" \
    --subnet-ids "$SUBNET_PRIVATE" > /dev/null 2>&1 || echo "✅ Subnet group already exists."

# 4. Provision RDS Instance
echo "➕ Provisioning PostgreSQL RDS Instance (flocigram-db)..."
aws_cmd rds create-db-instance \
    --db-instance-identifier "flocigram-db" \
    --db-instance-class "db.t3.micro" \
    --engine "postgres" \
    --master-username "$DB_USER" \
    --master-user-password "$DB_PASS" \
    --db-name "flocigram_db" \
    --vpc-security-group-ids "$SG_DATABASE" \
    --db-subnet-group-name "flocigram-db-subnet-group" \
    --allocated-storage 20 > /dev/null 2>&1 || echo "✅ RDS instance already exists."

echo "⏳ Waiting for RDS instance to become available..."
aws_cmd rds wait db-instance-available --db-instance-identifier "flocigram-db"

# 5. Extract and Save Endpoint/Container Name for Docker DNS
RDS_CONTAINER_NAME=$(docker ps --filter "name=floci-rds-" --format "{{.Names}}" | head -n 1)
[ -z "$RDS_CONTAINER_NAME" ] && RDS_CONTAINER_NAME="floci-rds-flocigram-db"
echo "✅ RDS Container Host: $RDS_CONTAINER_NAME"

# Update .env.infra
sed -i '' '/RDS_ENDPOINT/d' .env.infra 2>/dev/null || sed -i '/RDS_ENDPOINT/d' .env.infra 2>/dev/null
echo "RDS_ENDPOINT=$RDS_CONTAINER_NAME" >> .env.infra

echo "📜 [RDS] Initializing Database Schema..."
# We run psql via a temporary Docker container inside the same network as the database
docker run --rm --network infrastructure_default \
    -v $(pwd)/../database/schema.sql:/schema.sql \
    -e PGPASSWORD="$DB_PASS" \
    postgres:16-alpine psql -h "$RDS_CONTAINER_NAME" -U "$DB_USER" -d flocigram_db -f /schema.sql

echo "📦 [S3] Provisioning Storage..."

echo "➕ Creating S3 Bucket (flocigram-media-storage)..."
aws_cmd s3api create-bucket \
    --bucket flocigram-media-storage > /dev/null 2>&1 || echo "✅ Bucket already exists."

echo "➕ Applying CORS configuration to S3..."
aws_cmd s3api put-bucket-cors \
    --bucket flocigram-media-storage \
    --cors-configuration file://cors-config.json

echo "✉️ [SQS] Provisioning Messaging Queue..."

echo "➕ Creating SQS Queue (flocigram-photo-queue)..."
aws_cmd sqs create-queue \
    --queue-name flocigram-photo-queue > /dev/null 2>&1 || echo "✅ Queue already exists."

# Get Queue URL
SQS_QUEUE_URL=$(aws_cmd sqs get-queue-url --queue-name flocigram-photo-queue --query 'QueueUrl' --output text 2>/dev/null)
echo "✅ SQS Queue URL: $SQS_QUEUE_URL"

# Update .env.infra
sed -i '' '/SQS_QUEUE_URL/d' .env.infra 2>/dev/null || sed -i '/SQS_QUEUE_URL/d' .env.infra 2>/dev/null
echo "SQS_QUEUE_URL=$SQS_QUEUE_URL" >> .env.infra

echo "✅ Phase 2 (RDS, S3, SQS) Setup Complete!"
