#!/bin/bash

# Force loading of local variables if the file exists
if [ -f "./setup-env.sh" ]; then
    source ./setup-env.sh
fi

aws_cmd() {
    aws --endpoint-url=http://localhost:4566 "$@"
}

echo "🔑 [KMS] Configuring Encryption Key..."

# 1. Check if the KMS key alias already exists to maintain idempotency
KMS_KEY_ID=$(aws_cmd kms list-aliases | jq -r '.Aliases[] | select(.AliasName=="alias/floci-flocigram-key") | .TargetKeyId // empty')

if [ -z "$KMS_KEY_ID" ]; then
    echo "➕ Creating new master key in KMS..."
    KMS_KEY_ID=$(aws_cmd kms create-key --description "Encryption key for Floci credentials" | jq -r '.KeyMetadata.KeyId')
    
    # Create a friendly alias to identify it
    aws_cmd kms create-alias --alias-name "alias/floci-flocigram-key" --target-key-id "$KMS_KEY_ID" > /dev/null
    echo "✅ KMS key created with ID: $KMS_KEY_ID"
else
    echo "✅ KMS key already exists (Alias: alias/floci-flocigram-key) with ID: $KMS_KEY_ID"
fi

# Save the key ID in our infrastructure file
echo "KMS_KEY_ID=$KMS_KEY_ID" >> .env.infra


echo "🤫 [Secrets Manager] Configuring Database Secret..."

# 2. Check if the secret already exists
SECRET_ARN=$(aws_cmd secretsmanager list-secrets | jq -r '.SecretList[] | select(.Name=="floci/flocigram/db-credentials") | .ARN // empty')

if [ -z "$SECRET_ARN" ]; then
    echo "➕ Creating secret in Secrets Manager..."
    # Store a JSON simulating the Postgres administrator credentials
    SECRET_ARN=$(aws_cmd secretsmanager create-secret \
        --name "floci/flocigram/db-credentials" \
        --description "Master credentials for the PostgreSQL database" \
        --kms-key-id "$KMS_KEY_ID" \
        --secret-string '{"username":"postgres_admin","password":"FlociSecurePassword2026!"}' \
        | jq -r '.ARN')
    echo "✅ Secret successfully saved."
else
    echo "✅ The secret already exists with ARN: $SECRET_ARN"
fi

# Save the secret ARN in our infrastructure file
echo "DATABASE_SECRET_ARN=$SECRET_ARN" >> .env.infra

echo "🏁 [Phase 1 - Security] Updated summary of .env.infra:"
cat .env.infra