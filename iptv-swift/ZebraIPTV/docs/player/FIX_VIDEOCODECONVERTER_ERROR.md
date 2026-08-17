# Fixing VideoCodecConverter Not Found Error

## Issue
`VideoCodecConverter` cannot be found in scope. This happens when the file isn't added to the Xcode project target.

## Solution

### Option 1: Add File to Xcode Project (Recommended)

1. Open `appleApp.xcworkspace` in Xcode
2. Right-click on `appleApp-tvOS` folder in Project Navigator
3. Select "Add Files to appleApp-tvOS..."
4. Navigate to `appleApp/appleApp-tvOS/VideoCodecConverter.swift`
5. Make sure "Copy items if needed" is **unchecked**
6. Make sure "Add to targets: appleApp-tvOS" is **checked**
7. Click "Add"

### Option 2: Verify File is in Target

1. Select `VideoCodecConverter.swift` in Project Navigator
2. Open File Inspector (right panel)
3. Under "Target Membership", ensure `appleApp-tvOS` is **checked**

### Option 3: Clean Build

After adding the file:
1. Product → Clean Build Folder (Cmd+Shift+K)
2. Product → Build (Cmd+B)

## Verification

After adding the file, you should see:
- ✅ No "cannot find VideoCodecConverter in scope" errors
- ✅ File appears in Project Navigator under appleApp-tvOS
- ✅ Build succeeds

## Files That Need to Be Added

Make sure these files are in the Xcode project target:
- ✅ `VideoCodecConverter.swift`
- ✅ `FFmpegConverter.swift`
- ✅ `VLCPlayerWrapper_tvOS.swift`

All should be in `appleApp-tvOS` target.
