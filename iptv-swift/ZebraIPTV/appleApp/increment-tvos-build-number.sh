#!/bin/bash

# Script to increment build number for appleApp-tvOS
# This script runs automatically when archiving the app

set -e

# Get the script directory and project root
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="${SCRIPT_DIR}"
PROJECT_FILE="${PROJECT_DIR}/appleApp.xcodeproj/project.pbxproj"

if [ ! -f "${PROJECT_FILE}" ]; then
    echo "⚠️  Error: Could not find project.pbxproj at ${PROJECT_FILE}"
    exit 1
fi

# Get current build number from project.pbxproj (tvOS Release configuration)
# Look for the Release configuration for tvOS target (TVRELEASE001)
CURRENT_BUILD=$(grep -A 50 "TVRELEASE001" "${PROJECT_FILE}" | grep -m 1 "CURRENT_PROJECT_VERSION = " | sed 's/.*CURRENT_PROJECT_VERSION = \([0-9]*\);/\1/' | tr -d ' ')

if [ -z "$CURRENT_BUILD" ]; then
    # Fallback: try to find any CURRENT_PROJECT_VERSION in tvOS configurations
    # Look for patterns around tvOS target configurations
    CURRENT_BUILD=$(grep -B 5 -A 5 "appleApp-tvOS" "${PROJECT_FILE}" | grep -m 1 "CURRENT_PROJECT_VERSION = " | sed 's/.*CURRENT_PROJECT_VERSION = \([0-9]*\);/\1/' | tr -d ' ' | head -1)
fi

if [ -z "$CURRENT_BUILD" ] || [ "$CURRENT_BUILD" = "CURRENT_PROJECT_VERSION" ]; then
    echo "⚠️  Error: Could not find CURRENT_PROJECT_VERSION in project file"
    echo "Debug: Searching for build number patterns..."
    grep "CURRENT_PROJECT_VERSION" "${PROJECT_FILE}" | head -5
    exit 1
fi

# Increment build number
NEW_BUILD=$((CURRENT_BUILD + 1))
echo "🚀 Incrementing tvOS build number from ${CURRENT_BUILD} to ${NEW_BUILD}"

# Update tvOS target build numbers (both Debug and Release should stay in sync)
# We'll update lines that are within tvOS configuration sections
if [[ "$OSTYPE" == "darwin"* ]]; then
    # macOS - use awk to update only within tvOS configuration blocks
    awk -v old="${CURRENT_BUILD}" -v new="${NEW_BUILD}" '
    /TVDEBUG001|TVRELEASE001/ { in_tvos=1 }
    in_tvos && /CURRENT_PROJECT_VERSION = / {
        gsub("CURRENT_PROJECT_VERSION = " old ";", "CURRENT_PROJECT_VERSION = " new ";")
    }
    /^[[:space:]]*};[[:space:]]*$/ && in_tvos { in_tvos=0 }
    { print }
    ' "${PROJECT_FILE}" > "${PROJECT_FILE}.tmp" && mv "${PROJECT_FILE}.tmp" "${PROJECT_FILE}"
    
    echo "✅ Build number updated to ${NEW_BUILD} in project.pbxproj"
else
    # Linux - fallback to sed (updates all occurrences, but should be fine)
    sed -i "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD};/CURRENT_PROJECT_VERSION = ${NEW_BUILD};/g" "${PROJECT_FILE}"
    
    echo "✅ Build number updated to ${NEW_BUILD} in project.pbxproj"
fi
