#!/bin/bash

# Script to increment build number and archive tvOS app
# Usage: ./archive-tvos.sh

set -e

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_FILE="${PROJECT_DIR}/appleApp.xcodeproj/project.pbxproj"
XCCONFIG_DEBUG="${PROJECT_DIR}/Configuration/tvOS-Debug.xcconfig"
XCCONFIG_RELEASE="${PROJECT_DIR}/Configuration/tvOS-Release.xcconfig"
SCHEME="appleApp-tvOS"
CONFIGURATION="Release"
ARCHIVE_PATH="${HOME}/Desktop/ZebraIPTV-tvOS.xcarchive"

echo "🔍 Finding current build number..."

# Extract current build number from project file (get the first occurrence)
CURRENT_BUILD=$(grep -m 1 "CURRENT_PROJECT_VERSION = " "${PROJECT_FILE}" | sed 's/.*CURRENT_PROJECT_VERSION = \([0-9]*\);/\1/')

if [ -z "$CURRENT_BUILD" ]; then
    echo "❌ Error: Could not find CURRENT_PROJECT_VERSION in project file"
    exit 1
fi

echo "📦 Current build number: ${CURRENT_BUILD}"

# Increment build number
NEW_BUILD=$((CURRENT_BUILD + 1))
echo "🚀 Incrementing to build number: ${NEW_BUILD}"

# Update all occurrences of CURRENT_PROJECT_VERSION in project file
if [[ "$OSTYPE" == "darwin"* ]]; then
    # macOS
    sed -i '' "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD};/CURRENT_PROJECT_VERSION = ${NEW_BUILD};/g" "${PROJECT_FILE}"
    
    # Update xcconfig files if they exist
    if [ -f "${XCCONFIG_DEBUG}" ]; then
        sed -i '' "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD}/CURRENT_PROJECT_VERSION = ${NEW_BUILD}/g" "${XCCONFIG_DEBUG}"
        echo "✅ Updated ${XCCONFIG_DEBUG}"
    fi
    
    if [ -f "${XCCONFIG_RELEASE}" ]; then
        sed -i '' "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD}/CURRENT_PROJECT_VERSION = ${NEW_BUILD}/g" "${XCCONFIG_RELEASE}"
        echo "✅ Updated ${XCCONFIG_RELEASE}"
    fi
else
    # Linux
    sed -i "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD};/CURRENT_PROJECT_VERSION = ${NEW_BUILD};/g" "${PROJECT_FILE}"
    
    if [ -f "${XCCONFIG_DEBUG}" ]; then
        sed -i "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD}/CURRENT_PROJECT_VERSION = ${NEW_BUILD}/g" "${XCCONFIG_DEBUG}"
    fi
    
    if [ -f "${XCCONFIG_RELEASE}" ]; then
        sed -i "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD}/CURRENT_PROJECT_VERSION = ${NEW_BUILD}/g" "${XCCONFIG_RELEASE}"
    fi
fi

echo "✅ Updated build number to ${NEW_BUILD} in project file"

# Archive the app
echo "📦 Archiving tvOS app..."
cd "${PROJECT_DIR}"

xcodebuild archive \
    -project appleApp.xcodeproj \
    -scheme "${SCHEME}" \
    -configuration "${CONFIGURATION}" \
    -archivePath "${ARCHIVE_PATH}" \
    -sdk appletvos

if [ $? -eq 0 ]; then
    echo "✅ Archive succeeded! Build number: ${NEW_BUILD}"
    echo "📁 Archive location: ${ARCHIVE_PATH}"
else
    echo "❌ Archive failed!"
    exit 1
fi
