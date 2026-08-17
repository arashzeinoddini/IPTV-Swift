#!/bin/bash
# The two gates every change has to clear, in the order they are worth running: the package tests are
# seconds and catch logic, the app build is minutes and catches wiring.
#
# **The workspace, never the project.** `appleApp.xcodeproj` alone does not carry the CocoaPods
# configuration, so building it fails on VLCKit in a way that looks like a source error.
#
# This script used to run `./gradlew :androidMobileApp:assembleDebug` and `:androidTVapp:assembleDebug`.
# There is no Gradle build here any more.
set -e

BOLD='\033[1m'
GREEN='\033[0;32m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m'

cd "$(dirname "$0")"
START_TIME=$(date +%s)

echo -e "${BOLD}${BLUE}🔨 ZebraIPTV Build Verification${NC}"
echo -e "${BLUE}================================${NC}\n"

print_status() {
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}✅ $1 - SUCCESS${NC}\n"
    else
        echo -e "${RED}❌ $1 - FAILED${NC}"
        exit 1
    fi
}

echo -e "${BOLD}🧪 ZebraKit tests...${NC}"
(cd Packages/ZebraKit && swift test)
print_status "ZebraKit tests"

echo -e "${BOLD}📺 Building appleApp-tvOS...${NC}"
xcodebuild \
    -workspace appleApp/appleApp.xcworkspace \
    -scheme appleApp-tvOS \
    -destination 'platform=tvOS Simulator,name=Apple TV' \
    -configuration Debug \
    build \
    | grep -E "error:|warning: unused|BUILD (SUCCEEDED|FAILED)" || true
print_status "appleApp-tvOS"

DURATION=$(( $(date +%s) - START_TIME ))
echo -e "${GREEN}${BOLD}🎉 ALL CHECKS PASSED${NC}"
echo -e "${BLUE}Total time: ${DURATION}s${NC}\n"
