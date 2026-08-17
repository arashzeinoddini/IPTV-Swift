#!/bin/bash

# Script to increment build number for appleApp-tvOS
# This script should be used as a pre-action script in the Archive scheme
# Pre-actions run outside the build phase sandbox

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJECT_FILE="${PROJECT_DIR}/appleApp.xcodeproj/project.pbxproj"

if [ ! -f "${PROJECT_FILE}" ]; then
    echo "⚠️  Error: Could not find project.pbxproj at ${PROJECT_FILE}"
    exit 1
fi

# Get current build number from tvOS Release configuration
CURRENT_BUILD=$(grep -A 50 "TVRELEASE001" "${PROJECT_FILE}" | grep "CURRENT_PROJECT_VERSION = " | awk '{print $3}' | tr -d ';' | tr -d ' ')

if [ -z "$CURRENT_BUILD" ]; then
    # Fallback: try Debug configuration
    CURRENT_BUILD=$(grep -A 50 "TVDEBUG001" "${PROJECT_FILE}" | grep "CURRENT_PROJECT_VERSION = " | awk '{print $3}' | tr -d ';' | tr -d ' ')
fi

if [ -z "$CURRENT_BUILD" ] || [ "$CURRENT_BUILD" = "CURRENT_PROJECT_VERSION" ]; then
    echo "⚠️  Error: Could not find CURRENT_PROJECT_VERSION in project file"
    exit 1
fi

# Increment build number
NEW_BUILD=$((CURRENT_BUILD + 1))
echo "🚀 Incrementing tvOS build number from ${CURRENT_BUILD} to ${NEW_BUILD}"

# Update tvOS target build numbers - update both Debug and Release configs
if [[ "$OSTYPE" == "darwin"* ]]; then
    # macOS - use sed with backup
    sed -i '' "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD};/CURRENT_PROJECT_VERSION = ${NEW_BUILD};/g" "${PROJECT_FILE}"
else
    # Linux
    sed -i "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD};/CURRENT_PROJECT_VERSION = ${NEW_BUILD};/g" "${PROJECT_FILE}"
fi

echo "✅ Build number updated to ${NEW_BUILD} in project.pbxproj"
