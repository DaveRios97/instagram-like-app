#!/bin/bash

# Force loading of local variables if the file exists
if [ -f "./setup-env.sh" ]; then
    source ./setup-env.sh
fi

aws_cmd() {
    aws --endpoint-url=http://localhost:4566 "$@"
}

echo "👥 [IAM] Configuring Roles and Security Policies..."

# Inline trust policies to allow services to assume the role
TRUST_EC2='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
TRUST_LAMBDA='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}'

# ---------------------------------------------------------
# 1. Configure Role for the Backend (EC2 Simulation)
# ---------------------------------------------------------
BACKEND_ROLE_ARN=$(aws_cmd iam get-role --role-name "flocigram-backend-role" 2>/dev/null | jq -r '.Role.Arn // empty')

if [ -z "$BACKEND_ROLE_ARN" ]; then
    echo "➕ Creating role: flocigram-backend-role..."
    BACKEND_ROLE_ARN=$(aws_cmd iam create-role --role-name "flocigram-backend-role" --assume-role-policy-document "$TRUST_EC2" | jq -r '.Role.Arn')
else
    echo "✅ The role flocigram-backend-role already exists."
fi

echo "📝 Applying ec2-policy.json policy to the Backend role..."
aws_cmd iam put-role-policy --role-name "flocigram-backend-role" --policy-name "BackendAccessPolicy" --policy-document file://iam-policies/ec2-policy.json

# Avoid duplicates in the .env.infra file by cleaning up old records of the same role
sed -i '' '/BACKEND_ROLE_ARN/d' .env.infra 2>/dev/null || sed -i '/BACKEND_ROLE_ARN/d' .env.infra 2>/dev/null
echo "BACKEND_ROLE_ARN=$BACKEND_ROLE_ARN" >> .env.infra


# ---------------------------------------------------------
# 2. Configure Role for the Asynchronous Worker (Lambda)
# ---------------------------------------------------------
LAMBDA_ROLE_ARN=$(aws_cmd iam get-role --role-name "flocigram-lambda-role" 2>/dev/null | jq -r '.Role.Arn // empty')

if [ -z "$LAMBDA_ROLE_ARN" ]; then
    echo "➕ Creating role: flocigram-lambda-role..."
    LAMBDA_ROLE_ARN=$(aws_cmd iam create-role --role-name "flocigram-lambda-role" --assume-role-policy-document "$TRUST_LAMBDA" | jq -r '.Role.Arn')
else
    echo "✅ The role flocigram-lambda-role already exists."
fi

echo "📝 Applying lambda-policy.json policy to the Lambda role..."
aws_cmd iam put-role-policy --role-name "flocigram-lambda-role" --policy-name "LambdaAccessPolicy" --policy-document file://iam-policies/lambda-policy.json

# Clean up old records of the same role in .env.infra
sed -i '' '/LAMBDA_ROLE_ARN/d' .env.infra 2>/dev/null || sed -i '/LAMBDA_ROLE_ARN/d' .env.infra 2>/dev/null
echo "LAMBDA_ROLE_ARN=$LAMBDA_ROLE_ARN" >> .env.infra


echo "🏁 [Phase 1 - Successfully Completed] Current structure of .env.infra:"
cat .env.infra