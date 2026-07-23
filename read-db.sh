#!/bin/bash
set -euo pipefail

export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=us-east-1
export AWS_PAGER=""

BLUE='\033[1;34m'
NC='\033[0m'

echo -e "\n${BLUE}==================================================${NC}"
echo -e "${BLUE}🗄️  Querying RDS Database (Posts Table)...${NC}"
echo -e "${BLUE}==================================================${NC}\n"

echo "🔐 Fetching DB credentials from Secrets Manager..."
DB_SECRET_JSON=$(aws --endpoint-url=http://localhost:4566 secretsmanager get-secret-value --secret-id "floci/flocigram/db-credentials" --query 'SecretString' --output text)
DB_USER=$(echo "$DB_SECRET_JSON" | jq -r '.username')
DB_PASS=$(echo "$DB_SECRET_JSON" | jq -r '.password')

RDS_CONTAINER_NAME=$(docker ps --filter "name=floci-rds-" --format "{{.Names}}" | head -n 1)
[  -z "$RDS_CONTAINER_NAME" ] && RDS_CONTAINER_NAME="floci-rds-flocigram-db"

# Run a temporary postgres container connected to the internal Floci network
docker run --rm --network infrastructure_default \
    -e PGPASSWORD="$DB_PASS" \
    postgres:16-alpine \
    psql -h "$RDS_CONTAINER_NAME" -U "$DB_USER" -d flocigram_db -x \
    -c "SELECT id, user_id, image_key, thumbnail_key, date_trunc('second', created_at) AS created_at FROM posts ORDER BY created_at DESC;"
