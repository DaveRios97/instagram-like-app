#!/bin/bash
echo "🔍 Fetching recent Lambda execution logs from the AWS Emulator..."
echo "================================================================"
docker logs floci_local | grep -i lambda | tail -n 50
echo "================================================================"
