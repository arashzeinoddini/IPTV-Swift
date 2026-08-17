#!/bin/bash

# Script to increment build number for tvOS app
# This script can be used as:
# 1. A pre-action script in the Archive scheme (for current archive)
# 2. A build phase script (for next archive)

set -e

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_FILE="${PROJECT_DIR}/appleApp.xcodeproj/project.pbxproj"

if [ ! -f "${PROJECT_FILE}" ]; then
    echo "⚠️  Error: Could not find project.pbxproj at ${PROJECT_FILE}"
    exit 1
fi

# Get current build number (get the first occurrence)
CURRENT_BUILD=$(grep -m 1 "CURRENT_PROJECT_VERSION = " "${PROJECT_FILE}" | sed 's/.*CURRENT_PROJECT_VERSION = \([0-9]*\);/\1/')

if [ -z "$CURRENT_BUILD" ] || [ "$CURRENT_BUILD" = "CURRENT_PROJECT_VERSION" ]; then
    echo "⚠️  Error: Could not find CURRENT_PROJECT_VERSION in project file"
    exit 1
fi

# Increment build number
NEW_BUILD=$((CURRENT_BUILD + 1))
echo "🚀 Incrementing build number from ${CURRENT_BUILD} to ${NEW_BUILD}"

# Update all occurrences of CURRENT_PROJECT_VERSION in project file
if [[ "$OSTYPE" == "darwin"* ]]; then
    # macOS
    sed -i '' "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD};/CURRENT_PROJECT_VERSION = ${NEW_BUILD};/g" "${PROJECT_FILE}"
    
    # Also update xcconfig files if they exist
    if [ -f "${PROJECT_DIR}/Configuration/tvOS-Debug.xcconfig" ]; then
        sed -i '' "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD}/CURRENT_PROJECT_VERSION = ${NEW_BUILD}/g" "${PROJECT_DIR}/Configuration/tvOS-Debug.xcconfig" 2>/dev/null || true
    fi
    
    if [ -f "${PROJECT_DIR}/Configuration/tvOS-Release.xcconfig" ]; then
        sed -i '' "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD}/CURRENT_PROJECT_VERSION = ${NEW_BUILD}/g" "${PROJECT_DIR}/Configuration/tvOS-Release.xcconfig" 2>/dev/null || true
    fi
else
    # Linux
    sed -i "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD};/CURRENT_PROJECT_VERSION = ${NEW_BUILD};/g" "${PROJECT_FILE}"
    
    if [ -f "${PROJECT_DIR}/Configuration/tvOS-Debug.xcconfig" ]; then
        sed -i "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD}/CURRENT_PROJECT_VERSION = ${NEW_BUILD}/g" "${PROJECT_DIR}/Configuration/tvOS-Debug.xcconfig" 2>/dev/null || true
    fi
    
    if [ -f "${PROJECT_DIR}/Configuration/tvOS-Release.xcconfig" ]; then
        sed -i "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD}/CURRENT_PROJECT_VERSION = ${NEW_BUILD}/g" "${PROJECT_DIR}/Configuration/tvOS-Release.xcconfig" 2>/dev/null || true
    fi
fi

echo "✅ Build number updated to ${NEW_BUILD}"
