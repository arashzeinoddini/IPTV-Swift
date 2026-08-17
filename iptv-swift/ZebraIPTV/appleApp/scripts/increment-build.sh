#!/bin/bash
# Increment build number script for tvOS app

if [ "${ACTION}" != "install" ]; then
    exit 0
fi

PROJECT_FILE="${PROJECT_DIR}/appleApp.xcodeproj/project.pbxproj"

if [ ! -f "${PROJECT_FILE}" ]; then
    exit 0
fi

CURRENT_BUILD=$(grep -m 1 "CURRENT_PROJECT_VERSION = " "${PROJECT_FILE}" | sed 's/.*CURRENT_PROJECT_VERSION = \([0-9]*\);/\1/')

if [ -z "$CURRENT_BUILD" ] || [ "$CURRENT_BUILD" = "CURRENT_PROJECT_VERSION" ]; then
    exit 0
fi

NEW_BUILD=$((CURRENT_BUILD + 1))
echo "Incrementing build number from ${CURRENT_BUILD} to ${NEW_BUILD}"

if [ "$(uname)" = "Darwin" ]; then
    sed -i '' "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD};/CURRENT_PROJECT_VERSION = ${NEW_BUILD};/g" "${PROJECT_FILE}"
else
    sed -i "s/CURRENT_PROJECT_VERSION = ${CURRENT_BUILD};/CURRENT_PROJECT_VERSION = ${NEW_BUILD};/g" "${PROJECT_FILE}"
fi

echo "Build number updated to ${NEW_BUILD}"
