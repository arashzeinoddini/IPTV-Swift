# iOS/tvOS Build Configuration for Android Studio 🍎

**Created**: 2025-01-27  
**Status**: ✅ Ready to Use

---

## 🎯 Overview

You can now build and run iOS/tvOS frameworks directly from Android Studio using run configurations! No need to switch to Xcode or use terminal commands.

---

## 📋 Available Run Configurations

### **Gradle Build Configurations** (Build Frameworks)

These configurations build the Kotlin Multiplatform frameworks that are used by the iOS/tvOS apps:

1. **Build iOS Simulator Framework** 📱
   - Builds: `Shared.framework` for iOS Simulator
   - Task: `:shared:linkDebugFrameworkIosSimulatorArm64`
   - Use when: Developing/testing on iOS Simulator

2. **Build iOS Device Framework** 📱
   - Builds: `Shared.framework` for iOS Device
   - Task: `:shared:linkDebugFrameworkIosArm64`
   - Use when: Building for physical iOS devices

3. **Build tvOS Simulator Framework** 📺
   - Builds: `Shared.framework` for tvOS Simulator
   - Task: `:shared:linkDebugFrameworkTvosSimulatorArm64`
   - Use when: Developing/testing on Apple TV Simulator

4. **Build tvOS Device Framework** 📺
   - Builds: `Shared.framework` for tvOS Device
   - Task: `:shared:linkDebugFrameworkTvosArm64`
   - Use when: Building for physical Apple TV devices

5. **Build All Apple Frameworks** 🚀
   - Builds all iOS and tvOS frameworks (simulator + device)
   - Uses parallel builds for speed
   - Use when: You want to build everything at once

### **Xcode Run Configurations** (Run Apps)

These configurations launch the iOS/tvOS apps in Xcode:

1. **appleApp-iOS** 📱
   - Runs iOS app from `appleApp/appleApp.xcodeproj`
   - Target: `appleApp-iOS`
   - Scheme: `appleApp-iOS`

2. **appleApp-tvOS** 📺
   - Runs tvOS app from `appleApp/appleApp.xcodeproj`
   - Target: `appleApp-tvOS`
   - Scheme: `appleApp-tvOS`

3. **tvOSApp** 📺
   - Runs tvOS app from `tvOSApp/tvOSApp.xcodeproj`
   - Target: `tvOSApp`
   - Scheme: `tvOSApp`

---

## 🚀 How to Use

### **Step 1: Build Framework**

1. **Open Android Studio**
2. **Select Run Configuration** from dropdown (top toolbar)
3. **Choose one of:**
   - `Build iOS Simulator Framework` (most common)
   - `Build tvOS Simulator Framework`
   - `Build All Apple Frameworks`
4. **Click Run** (▶️ button or `Shift+F10`)

**Expected Output:**
```
BUILD SUCCESSFUL in Xs
Framework created at: shared/build/bin/iosSimulatorArm64/debugFramework/Shared.framework
```

### **Step 2: Run iOS/tvOS App**

1. **Select Xcode Run Configuration** from dropdown:
   - `appleApp-iOS` for iOS
   - `appleApp-tvOS` or `tvOSApp` for tvOS
2. **Click Run** (▶️ button)

**Note:** Xcode will open automatically and launch the app in the simulator.

---

## 📁 Framework Output Locations

After building, frameworks are located at:

```
shared/build/bin/
├── iosSimulatorArm64/debugFramework/Shared.framework    ← iOS Simulator
├── iosArm64/debugFramework/Shared.framework              ← iOS Device
├── tvosSimulatorArm64/debugFramework/Shared.framework    ← tvOS Simulator
└── tvosArm64/debugFramework/Shared.framework            ← tvOS Device
```

---

## 🔄 Typical Workflow

### **During Development:**

1. **Make changes** to Kotlin code in Android Studio
2. **Build framework** using run configuration:
   - `Build iOS Simulator Framework` (for iOS)
   - `Build tvOS Simulator Framework` (for tvOS)
3. **Framework auto-updates** in Xcode (if using build scripts)
4. **Run app** from Android Studio or Xcode

### **Before Committing:**

1. **Build all frameworks**:
   - Select `Build All Apple Frameworks`
   - Verify all platforms build successfully
2. **Run apps** to verify:
   - iOS Simulator
   - tvOS Simulator

---

## ⚙️ Configuration Details

### **Gradle Tasks**

All configurations use Gradle tasks from the `shared` module:

- `:shared:linkDebugFrameworkIosSimulatorArm64`
- `:shared:linkDebugFrameworkIosArm64`
- `:shared:linkDebugFrameworkTvosSimulatorArm64`
- `:shared:linkDebugFrameworkTvosArm64`

### **Build Settings**

- **Type**: Debug (default)
- **Static Framework**: Yes (`isStatic = true`)
- **Base Name**: `Shared`
- **Parallel Builds**: Enabled for "Build All" configuration

---

## ✅ Verification

### **Test Build:**

Run this command to verify everything works:

```bash
./gradlew :shared:linkDebugFrameworkIosSimulatorArm64 :shared:linkDebugFrameworkTvosSimulatorArm64 --parallel
```

**Expected:** `BUILD SUCCESSFUL`

### **Check Framework:**

```bash
ls -la shared/build/bin/iosSimulatorArm64/debugFramework/Shared.framework
```

**Expected:** Framework directory exists with binary, headers, and modulemap

---

## 🐛 Troubleshooting

### **Build Fails:**

1. **Clean build:**
   ```bash
   ./gradlew clean
   ```

2. **Rebuild:**
   - Use `Build All Apple Frameworks` configuration
   - Check error messages in Build output

### **Framework Not Found:**

1. **Verify framework exists:**
   ```bash
   ls shared/build/bin/*/debugFramework/Shared.framework
   ```

2. **Rebuild specific target:**
   - Use appropriate run configuration
   - Check Build output for errors

### **Xcode Run Fails:**

1. **Build framework first:**
   - Use Gradle build configuration
   - Wait for `BUILD SUCCESSFUL`

2. **Check Xcode project:**
   - Framework path is correct
   - Build scripts are set up

---

## 📝 Notes

- **First build** may take longer (compiles all modules)
- **Subsequent builds** are faster (incremental compilation)
- **Parallel builds** speed up "Build All" configuration
- **Xcode integration** requires Xcode to be installed
- **Simulator** builds are faster than device builds

---

## 🎯 Quick Reference

| Configuration | What It Does | When to Use |
|--------------|--------------|-------------|
| Build iOS Simulator Framework | Builds iOS framework for simulator | iOS development |
| Build iOS Device Framework | Builds iOS framework for device | iOS device testing |
| Build tvOS Simulator Framework | Builds tvOS framework for simulator | tvOS development |
| Build tvOS Device Framework | Builds tvOS framework for device | tvOS device testing |
| Build All Apple Frameworks | Builds all frameworks in parallel | Before committing |
| appleApp-iOS | Runs iOS app | Launch iOS app |
| appleApp-tvOS | Runs tvOS app | Launch tvOS app |
| tvOSApp | Runs tvOS app | Launch tvOS app |

---

**Happy Building! 🚀**
