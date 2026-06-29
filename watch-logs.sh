#!/bin/bash
set -euo pipefail

export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=us-east-1
export AWS_PAGER=""

BLUE='\033[1;34m'
NC='\033[0m'

echo -e "\n${BLUE}==================================================${NC}"
echo -e "${BLUE}📡 Listening to CloudWatch Logs (Lambda: Image Resizer)...${NC}"
echo -e "${BLUE}==================================================${NC}\n"

# We use filter-log-events in a loop to bypass the 'logStreamName' bug in the AWS CLI tail command with LocalStack
LAST_TIMESTAMP=0

# Clean exits on Ctrl+C
trap "echo -e '\n👋 Stopping log watcher.'; exit 0" SIGINT SIGTERM

while true; do
  # Fetch all events (timestamp and message)
  EVENTS=$(aws --endpoint-url=http://localhost:4566 logs filter-log-events --log-group-name /aws/lambda/flocigram-image-resizer --query 'events[*].[timestamp,message]' --output text 2>/dev/null || echo "")
  
  if [ -n "$EVENTS" ]; then
    # Sort events by timestamp and print only new ones
    echo "$EVENTS" | sort -n | while read -r ts msg; do
      if [ "$ts" -gt "$LAST_TIMESTAMP" ]; then
        echo -e "$msg"
      fi
    done
    
    # Update last timestamp to the latest event's timestamp
    LATEST=$(echo "$EVENTS" | sort -n | tail -n 1 | cut -f1)
    if [ -n "$LATEST" ] && [ "$LATEST" -gt "$LAST_TIMESTAMP" ]; then
      LAST_TIMESTAMP=$LATEST
    fi
  fi
  sleep 2
done
