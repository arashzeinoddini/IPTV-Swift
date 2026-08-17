#!/bin/bash
set -e

BOLD='\033[1m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${BOLD}${BLUE}🚀 Fast CocoaPods Install (Skip Repo Update)${NC}"
echo -e "${BLUE}===========================================${NC}\n"

cd "$(dirname "$0")"

echo -e "${YELLOW}Installing pods WITHOUT updating repo (much faster)...${NC}\n"

# Install without repo update - uses existing local repo
pod install --no-repo-update

echo -e "\n${GREEN}${BOLD}✅ Done!${NC}"
echo -e "${BLUE}If this still hangs, try Option 2: Remove VLCKit dependency${NC}"
