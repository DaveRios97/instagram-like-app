#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- Color Definitions ---
BLUE='\033[1;34m'
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
RED='\033[1;31m'
NC='\033[0m' # No Color

print_phase() {
  echo -e "\n${BLUE}==================================================${NC}"
  echo -e "${BLUE}🛑 $1${NC}"
  echo -e "${BLUE}==================================================${NC}"
}

print_step() {
  echo -e "${YELLOW}[▶] $1${NC}"
}

print_phase "Initiating Flocigram Teardown"

print_step "Stopping Frontend containers..."
( cd "$ROOT/frontend" && docker compose down ) || true
echo -e "${GREEN}[✅] Frontend offline.${NC}"

print_step "Stopping Backend API containers..."
( cd "$ROOT/backend" && docker compose down ) || true
echo -e "${GREEN}[✅] Backend offline.${NC}"

print_step "Stopping Floci AWS Emulator & destroying networks..."
( cd "$ROOT/infrastructure" && docker compose down ) || true
echo -e "${GREEN}[✅] Infrastructure offline.${NC}"

echo -e "\n${GREEN}==================================================${NC}"
echo -e "${GREEN}✅ TEARDOWN COMPLETE. ALL CONTAINERS STOPPED.${NC}"
echo -e "${GREEN}==================================================${NC}\n"
