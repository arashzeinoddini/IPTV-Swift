# tvOS Xcode Project Setup Guide 📺

## Quick Setup (5 minutes)

The tvOS app Swift files exist but need an Xcode project. Follow these steps:

### Option 1: Create New Xcode Project (Recommended)

1. **Open Xcode**
   - Launch Xcode

2. **Create New Project**
   - File → New → Project
   - Choose **tvOS** → **App**
   - Click **Next**

3. **Project Settings**
   - **Product Name**: `tvOSApp`
   - **Team**: Your Apple Developer Team
   - **Organization Identifier**: `ir.zebraiptv`
   - **Bundle Identifier**: `ir.zebraiptv.tvos`
   - **Interface**: **SwiftUI**
   - **Language**: **Swift**
   - Click **Next**

4. **Save Location**
   - Navigate to: `/Users/benji/AndroidStudioProjects/ZebraIPTV/`
   - **IMPORTANT**: Uncheck "Create Git repository"
   - Click **Create**

5. **Replace Files**
   - Delete the auto-generated `ContentView.swift` and other template files
   - In Xcode, right-click on the `tvOSApp` folder → **Add Files to "tvOSApp"...**
   - Navigate to: `/Users/benji/AndroidStudioProjects/ZebraIPTV/tvOSApp/tvOSApp/`
   - Select all `.swift` files
   - Make sure "Copy items if needed" is **UNCHECKED**
   - Click **Add**

6. **Add Shared Framework**
   - In Xcode, select the **tvOSApp** target
   - Go to **General** tab
   - Scroll to **Frameworks, Libraries, and Embedded Content**
   - Click **+** button
   - Click **Add Other...** → **Add Files...**
   - Navigate to: `/Users/benji/AndroidStudioProjects/ZebraIPTV/shared/build/bin/tvosSimulatorArm64/debugFramework/Shared.framework`
   - Select **Shared.framework**
   - Set **Embed** to **Embed & Sign**

7. **Add Build Script** (Optional - Auto-build framework)
   - Select **tvOSApp** target
   - Go to **Build Phases** tab
   - Click **+** → **New Run Script Phase**
   - Drag it to be **before** "Compile Sources"
   - Add this script:
   ```bash
   #!/bin/sh
   cd "$SRCROOT/.."
   ./gradlew :shared:linkDebugFrameworkTvosSimulatorArm64
   ```

8. **Build & Run**
   - Select a tvOS Simulator (e.g., "Apple TV 4K")
   - Press **Cmd + R** to build and run

---

### Option 2: Use Existing iOS Project (Multi-Target)

You can also add tvOS as a target to the existing iOS project:

1. **Open iOS Project**
   - Open `/Users/benji/AndroidStudioProjects/ZebraIPTV/iosApp/iosApp.xcodeproj`

2. **Add tvOS Target**
   - Click on the project (blue icon) in the navigator
   - At the bottom of the targets list, click **+**
   - Choose **tvOS** → **App**
   - **Product Name**: `tvOSApp`
   - Click **Finish**

3. **Configure Target**
   - Select the new **tvOSApp** target
   - Go to **Build Settings**
   - Search for **Info.plist File**
   - Set to: `../tvOSApp/tvOSApp/Info.plist`

4. **Add Source Files**
   - Right-click **tvOSApp** folder → **Add Files...**
   - Select all Swift files from `/Users/benji/AndroidStudioProjects/ZebraIPTV/tvOSApp/tvOSApp/`
   - In **Target Membership**, check **tvOSApp** (not iosApp)

5. **Add Framework** (same as Option 1, step 6)

6. **Create Scheme**
   - Product → Scheme → Manage Schemes
   - Make sure **tvOSApp** scheme is checked
   - You can now select **tvOSApp** from the scheme picker

---

## Building tvOS Framework

Before running the tvOS app, build the framework:

```bash
cd /Users/benji/AndroidStudioProjects/ZebraIPTV
./gradlew :shared:linkDebugFrameworkTvosSimulatorArm64
```

Or for device:
```bash
./gradlew :shared:linkDebugFrameworkTvosArm64
```

---

## Troubleshooting

### "Shared.framework not found"
**Solution**: Build the framework first:
```bash
./gradlew :shared:linkDebugFrameworkTvosSimulatorArm64
```

### "Module 'Shared' not found"
**Solution**: 
1. Check that framework is embedded in **General** → **Frameworks, Libraries, and Embedded Content**
2. Clean build folder: **Product** → **Clean Build Folder** (Cmd + Shift + K)
3. Rebuild

### "No such file or directory"
**Solution**: Make sure you added files **without** copying them (reference only)

---

## What You'll Have

After setup, you can select **tvOSApp** from the scheme picker in Xcode:

```
┌─────────────────────────┐
│ tvOSApp > Apple TV 4K   │  ← Choose this
└─────────────────────────┘
```

Then build with **Cmd + R** and it will run on the tvOS simulator! 🎉

---

## Quick Command Reference

```bash
# Build tvOS framework (Simulator)
./gradlew :shared:linkDebugFrameworkTvosSimulatorArm64

# Build tvOS framework (Device)
./gradlew :shared:linkDebugFrameworkTvosArm64

# Build all frameworks
./gradlew :shared:linkDebugFrameworkIosSimulatorArm64 :shared:linkDebugFrameworkTvosSimulatorArm64 --parallel

# Clean Xcode build
# In Xcode: Cmd + Shift + K
```

---

**Last Updated**: 2025-10-29
