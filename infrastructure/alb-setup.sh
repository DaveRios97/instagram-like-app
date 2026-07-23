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

echo "⚖️ [ALB] Provisioning Application Load Balancer..."

# 1. Verify dependencies
if [ -z "$VPC_ID" ] || [ -z "$SUBNET_PUBLIC" ] || [ -z "$SG_ALB" ]; then
    echo "❌ Error: VPC_ID, SUBNET_PUBLIC, or SG_ALB is not set. Run network-setup.sh first."
    exit 1
fi

# 2. Get Backend IP
BACKEND_CONTAINER="flocigram_backend"
BACKEND_IP=$(docker inspect -f '{{range.NetworkSettings.Networks}}{{.IPAddress}}{{end}}' $BACKEND_CONTAINER 2>/dev/null)

if [ -z "$BACKEND_IP" ]; then
    echo "⚠️ Warning: The backend container ($BACKEND_CONTAINER) is not running."
    echo "Make sure to start it (cd ../backend && docker compose up -d) so the ALB can route to it."
    echo "The ALB will be created, but you may need to run this script again to register the target."
else
    echo "✅ Backend container found at IP: $BACKEND_IP"
fi

# 3. Create Target Group (Idempotent)
echo "➕ Checking Target Group..."
TG_ARN=$(aws_cmd elbv2 describe-target-groups --names "flocigram-backend-tg" --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null)

if [ -z "$TG_ARN" ] || [ "$TG_ARN" == "None" ] || [ "$TG_ARN" == "null" ]; then
    echo "   Creating new Target Group..."
    TG_ARN=$(aws_cmd elbv2 create-target-group \
        --name "flocigram-backend-tg" \
        --protocol HTTP \
        --port 3000 \
        --vpc-id "$VPC_ID" \
        --target-type ip \
        --query 'TargetGroups[0].TargetGroupArn' \
        --output text)
else
    echo "✅ Target Group already exists."
fi

# 4. Register Targets (Idempotent by nature, AWS ignores duplicates)
if [ -n "$BACKEND_IP" ]; then
    echo "➕ Registering Backend IP ($BACKEND_IP) to Target Group..."
    aws_cmd elbv2 register-targets \
        --target-group-arn "$TG_ARN" \
        --targets Id="$BACKEND_IP" > /dev/null 2>&1
fi

# 5. Create Load Balancer (Idempotent)
echo "➕ Checking Load Balancer..."
ALB_ARN=$(aws_cmd elbv2 describe-load-balancers --names "flocigram-alb" --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>/dev/null)

if [ -z "$ALB_ARN" ] || [ "$ALB_ARN" == "None" ] || [ "$ALB_ARN" == "null" ]; then
    echo "   Creating new Application Load Balancer..."
    ALB_ARN=$(aws_cmd elbv2 create-load-balancer \
        --name "flocigram-alb" \
        --subnets "$SUBNET_PUBLIC" \
        --security-groups "$SG_ALB" \
        --query 'LoadBalancers[0].LoadBalancerArn' \
        --output text)
else
    echo "✅ Load Balancer already exists."
fi

# Get ALB DNS Name
ALB_DNS=$(aws_cmd elbv2 describe-load-balancers --load-balancer-arns "$ALB_ARN" --query 'LoadBalancers[0].DNSName' --output text 2>/dev/null)

if [ -z "$ALB_DNS" ] || [ "$ALB_DNS" == "None" ] || [ "$ALB_DNS" == "null" ] || [ "$ALB_DNS" == "" ]; then
    ALB_URL="http://localhost:3000"
else
    ALB_URL="http://$ALB_DNS"
fi

echo "✅ ALB URL: $ALB_URL"

# 6. Create Listener (Idempotent)
echo "➕ Checking Listener..."
if [ -n "$ALB_ARN" ] && [ "$ALB_ARN" != "None" ] && [ "$ALB_ARN" != "null" ]; then
    LISTENER_ARN=$(aws_cmd elbv2 describe-listeners --load-balancer-arn "$ALB_ARN" --query "Listeners[?Port==\`80\`].ListenerArn" --output text 2>/dev/null)

    if [ -z "$LISTENER_ARN" ] || [ "$LISTENER_ARN" == "None" ] || [ "$LISTENER_ARN" == "null" ]; then
        echo "   Creating new Listener on Port 80..."
        aws_cmd elbv2 create-listener \
            --load-balancer-arn "$ALB_ARN" \
            --protocol HTTP \
            --port 80 \
            --default-actions Type=forward,TargetGroupArn="$TG_ARN" > /dev/null 2>&1
    else
        echo "✅ Listener already exists."
    fi
fi

# Update .env.infra
sed -i '' '/ALB_URL/d' .env.infra 2>/dev/null || sed -i '/ALB_URL/d' .env.infra 2>/dev/null
echo "ALB_URL=$ALB_URL" >> .env.infra

echo "✅ ALB Setup Complete! The Frontend should point to: $ALB_URL"
