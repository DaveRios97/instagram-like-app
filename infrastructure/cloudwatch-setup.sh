#!/bin/bash

# Load local environment variables
if [ -f "./setup-env.sh" ]; then
    source ./setup-env.sh
fi

aws_cmd() {
    aws --endpoint-url=http://localhost:4566 "$@"
}

echo "📊 [CloudWatch] Provisioning Observability & Alarms..."

# 1. Set Log Group Retention
LOG_GROUP_NAME="/aws/lambda/instagram-image-resizer"
echo "➕ Configuring 14-day retention policy for $LOG_GROUP_NAME..."

# Create log group if it doesn't exist (LocalStack creates it on first invocation, but good practice to ensure it exists)
aws_cmd logs create-log-group --log-group-name "$LOG_GROUP_NAME" > /dev/null 2>&1 || true

aws_cmd logs put-retention-policy \
    --log-group-name "$LOG_GROUP_NAME" \
    --retention-in-days 14

echo "✅ Log retention policy set."

# 2. Create SQS Queue Depth Alarm
ALARM_NAME="sqs-photo-queue-backed-up"
echo "➕ Configuring CloudWatch Alarm for SQS Queue..."

# Check if alarm already exists (LocalStack sometimes returns 'None' or empty for missing alarms depending on version)
ALARM_EXISTS=$(aws_cmd cloudwatch describe-alarms --alarm-names "$ALARM_NAME" --query 'MetricAlarms[0].AlarmName' --output text 2>/dev/null)

if [[ "$ALARM_EXISTS" == "None" || -z "$ALARM_EXISTS" || "$ALARM_EXISTS" == "null" ]]; then
    aws_cmd cloudwatch put-metric-alarm \
        --alarm-name "$ALARM_NAME" \
        --alarm-description "Triggers if more than 5 messages are stuck in the photo processing queue for over 1 minute" \
        --metric-name "ApproximateNumberOfMessagesVisible" \
        --namespace "AWS/SQS" \
        --statistic "Maximum" \
        --period 60 \
        --threshold 5 \
        --comparison-operator "GreaterThanThreshold" \
        --evaluation-periods 1 \
        --dimensions "Name=QueueName,Value=photo-processing-queue" > /dev/null
    
    echo "✅ CloudWatch Alarm '$ALARM_NAME' successfully created!"
else
    echo "✅ CloudWatch Alarm '$ALARM_NAME' already exists."
fi

echo "✅ Phase 5 (CloudWatch) Setup Complete!"
