#!/bin/bash

# Environment variables to intercept the AWS SDK and CLI towards Floci
export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=us-east-1
export AWS_ENDPOINT=http://localhost:4566

# Alias to facilitate manual commands
alias aws-local="aws --endpoint-url=$AWS_ENDPOINT"

echo "✅ [Floci] Environment variables loaded and 'aws-local' alias activated."