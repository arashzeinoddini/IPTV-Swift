#!/bin/bash
set -e

cd "$(dirname "$0")/.."

echo "🔨 Building Shared framework for tvOS..."
./gradlew :shared:linkDebugFrameworkTvosSimulatorArm64

echo "✅ Framework built successfully!"
echo "📦 Location: shared/build/bin/tvosSimulatorArm64/debugFramework/Shared.framework"
