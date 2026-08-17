# Apple App Setup Guide

This directory contains the unified Apple app project with both tvOS and iOS targets.

## Structure

```
appleApp/
├── appleApp.xcodeproj/           # Xcode project
├── appleApp-tvOS/               # tvOS target (PRIMARY FOCUS)
│   ├── tvOSApp.swift           # App entry point
│   ├── ContentView.swift        # Main view
│   └── Info.plist              # App configuration
├── appleApp-iOS/                # iOS target (secondary)
│   ├── iOSApp.swift            # App entry point
│   ├── ContentView.swift       # Main view
│   └── Info.plist              # App configuration
├── Shared/                      # Shared Swift code
│   ├── Components/            # Shared UI components
│   └── ViewModels/            # Shared view models
└── Configuration/              # Build configuration files
```

## Setup

### 1. Build the Shared Framework

Before opening in Xcode, build the KMP framework:

```bash
cd appleApp
./build-framework.sh
```

Or manually:
```bash
# For tvOS
./gradlew :shared:linkDebugFrameworkTvosSimulatorArm64

# For iOS
./gradlew :shared:linkDebugFrameworkIosSimulatorArm64
```

### 2. Open in Xcode

```bash
open appleApp/appleApp.xcodeproj
```

### 3. Select Target

- **tvOS**: Select "appleApp-tvOS" scheme (PRIMARY FOCUS)
- **iOS**: Select "appleApp-iOS" scheme (optional)

### 4. Configure Framework Path

The project is already configured to look for the Shared framework in:
- `../shared/build/bin/tvosSimulatorArm64/debugFramework` (tvOS)
- `../shared/build/bin/iosSimulatorArm64/debugFramework` (iOS)

Make sure the framework is built before running the app.

## Deployment Targets

- **tvOS**: 18.0 (minimum)
- **iOS**: 18.0 (minimum)

## Framework Integration

The app uses the umbrella `Shared.framework` which exports all KMP modules:
- `network`
- `models`
- `features:home`
- `designSystem:*`
- `localization`
- `auth`
- And more...

Import in Swift:
```swift
import Shared

// Use KMP code
let homeViewModel = SharedHomeViewModel(...)
```

## Building

### From Command Line

```bash
# Build tvOS
xcodebuild -project appleApp.xcodeproj \
  -scheme appleApp-tvOS \
  -sdk appletvsimulator \
  -configuration Debug \
  build

# Build iOS
xcodebuild -project appleApp.xcodeproj \
  -scheme appleApp-iOS \
  -sdk iphonesimulator \
  -configuration Debug \
  build
```

### From Xcode

1. Select scheme (appleApp-tvOS or appleApp-iOS)
2. Select simulator/device
3. Press Cmd+R to build and run

## Notes

- tvOS is the **primary focus** - iOS target is minimal for now
- Both targets share the same `Shared.framework` (built separately for each platform)
- Shared Swift code can be added to `Shared/` directory
- Framework must be rebuilt after KMP code changes
