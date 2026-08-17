# Theme Module - Complete Reference Guide 🎨

> **Super Comprehensive Documentation** covering all edge cases, gray areas, and platform specifics.

---

## Table of Contents

1. [Overview](#overview)
2. [Module Structure](#module-structure)
3. [Core Components](#core-components)
4. [Setup & Initialization](#setup--initialization)
5. [API Reference](#api-reference)
6. [Usage Examples](#usage-examples)
7. [Platform-Specific Implementation](#platform-specific-implementation)
8. [Edge Cases & Gray Areas](#edge-cases--gray-areas)
9. [Integration with Other Modules](#integration-with-other-modules)
10. [Troubleshooting](#troubleshooting)
11. [FAQ](#faq)

---

## Overview

### What This Module Does

The `theme` module provides comprehensive theme management for the ZebraIPTV app across all platforms (Android Mobile, Android TV, iOS). It handles:

- **Theme modes** (System, Light, Dark)
- **Layout direction** (LTR, RTL)
- **Custom color palettes** (future extensibility)
- **System colors integration** (Material You, iOS system colors)
- **Persistent user preferences**
- **Reactive state management**

### Key Features

✅ Dark mode by default 🌙  
✅ RTL layout by default (LTR for English) 🇮🇷  
✅ Automatic layout direction updates based on language  
✅ System theme following (optional)  
✅ Persistent theme preferences  
✅ Cross-platform (Android Mobile, Android TV, iOS)  
✅ Reactive StateFlow-based updates  
✅ Material You dynamic colors support (Android 12+)  
✅ iOS system color preferences support  

### When to Use

Use this module when you need to:
- Change app theme (light/dark)
- Handle RTL/LTR layouts
- Follow system theme preferences
- Integrate with language changes
- Provide user theme customization

---

## Module Structure

```
theme/
├── build.gradle.kts                          # Module build configuration
└── src/
    ├── commonMain/kotlin/ir/zebraiptv/theme/
    │   ├── ThemeMode.kt                      # Theme mode enum (System/Light/Dark)
    │   ├── LayoutDirection.kt                # Layout direction enum (LTR/RTL)
    │   ├── AppTheme.kt                       # Complete theme configuration
    │   ├── ThemeManager.kt                   # Theme manager interface
    │   ├── ThemeManagerImpl.kt               # Implementation
    │   ├── ThemePreferences.kt               # expect - Persistence
    │   ├── PlatformThemeDetector.kt          # expect - OS detection
    │   └── di/
    │       └── ThemeModule.kt                # Koin DI module
    │
    ├── androidMain/kotlin/ir/zebraiptv/theme/
    │   ├── ThemePreferences.android.kt       # SharedPreferences impl
    │   ├── PlatformThemeDetector.android.kt  # Android configuration
    │   └── di/
    │       └── AndroidThemeModule.kt         # Android DI
    │
    └── iosMain/kotlin/ir/zebraiptv/theme/
        ├── ThemePreferences.ios.kt           # UserDefaults impl
        ├── PlatformThemeDetector.ios.kt      # iOS UIKit
        └── di/
            └── IosThemeModule.kt             # iOS DI
```

### File Responsibilities

| File | Purpose | Lines | Platform |
|------|---------|-------|----------|
| `ThemeMode.kt` | Enum for theme modes | ~30 | Common |
| `LayoutDirection.kt` | Enum for layout directions | ~40 | Common |
| `AppTheme.kt` | Theme configuration data class | ~70 | Common |
| `ThemeManager.kt` | Theme manager interface | ~80 | Common |
| `ThemeManagerImpl.kt` | Core implementation | ~90 | Common |
| `ThemePreferences.kt` | Persistence interface | ~20 | Common (expect) |
| `PlatformThemeDetector.kt` | OS detection interface | ~30 | Common (expect) |
| `ThemePreferences.android.kt` | Android persistence | ~40 | Android |
| `PlatformThemeDetector.android.kt` | Android OS detection | ~70 | Android |
| `ThemePreferences.ios.kt` | iOS persistence | ~35 | iOS |
| `PlatformThemeDetector.ios.kt` | iOS OS detection | ~60 | iOS |
| `ThemeModule.kt` | Koin module | ~25 | Common |
| `AndroidThemeModule.kt` | Android DI | ~20 | Android |
| `IosThemeModule.kt` | iOS DI | ~20 | iOS |

---

## Core Components

### 1. ThemeMode

**Purpose:** Defines which theme appearance mode the app uses.

**Values:**
- `SYSTEM`: Follow OS/system theme settings
- `LIGHT`: Always use light theme
- `DARK`: Always use dark theme **(DEFAULT)**

**Source:**
```kotlin
enum class ThemeMode {
    SYSTEM,  // Follow system
    LIGHT,   // Always light
    DARK     // Always dark (DEFAULT)
}
```

**Edge Cases:**
- **System mode on unsupported OS**: Falls back to dark mode
- **System mode when OS theme unavailable**: Uses dark mode
- **Switching modes rapidly**: Last call wins, intermediate states ignored

---

### 2. LayoutDirection

**Purpose:** Defines text and layout flow direction.

**Values:**
- `LTR`: Left-to-right (English, French, etc.)
- `RTL`: Right-to-left (Persian, Arabic, etc.) **(DEFAULT)**

**Language Detection:**
```kotlin
companion object {
    fun fromLanguageCode(languageCode: String): LayoutDirection {
        return when (languageCode.lowercase()) {
            "en", "english" -> LTR
            else -> RTL  // Default for Persian, Arabic, etc.
        }
    }
}
```

**Edge Cases:**
- **Unknown language code**: Returns RTL (safe default for primary audience)
- **Empty language code**: Returns RTL
- **Null language code**: Shouldn't happen (type-safe), but would crash - handle at call site
- **Mixed-case codes**: Normalized to lowercase automatically

---

### 3. AppTheme

**Purpose:** Complete theme configuration containing all theme-related settings.

**Properties:**
```kotlin
data class AppTheme(
    val mode: ThemeMode = ThemeMode.DARK,                    // Theme mode
    val layoutDirection: LayoutDirection = LayoutDirection.RTL,  // Layout direction
    val customPaletteId: String? = null,                     // Custom palette (future)
    val useSystemColors: Boolean = false                     // Material You/iOS colors
)
```

**Default Behavior:**
- On first launch: Dark mode, RTL layout
- After language detection: RTL for Persian, LTR for English
- Custom palette: None (uses default colors)
- System colors: Disabled (uses app's color scheme)

**Edge Cases:**
- **Null custom palette ID**: Uses default app colors
- **Invalid custom palette ID**: Falls back to default (future: palette validation)
- **useSystemColors on unsupported OS**: Ignored silently, uses app colors
- **Conflicting settings** (e.g., custom palette + system colors): Custom palette takes precedence

---

### 4. ThemeManager Interface

**Purpose:** Public API for theme management throughout the app.

**Functions:**

#### `currentTheme: StateFlow<AppTheme>`
- **Type:** Read-only StateFlow
- **Purpose:** Reactive theme state
- **Thread-safe:** Yes
- **Initial value:** Default theme (dark, RTL)
- **Updates:** Whenever theme changes via any setter

#### `systemLanguage: StateFlow<String>`
- **Type:** Read-only StateFlow  
- **Purpose:** Current OS language code
- **Updates:** When OS language changes (if observer enabled)
- **Format:** ISO 639-1 code ("en", "fa", etc.)

#### `isSystemDark: StateFlow<Boolean>`
- **Type:** Read-only StateFlow
- **Purpose:** Whether OS is in dark mode
- **Updates:** When OS theme changes (if observer enabled)
- **Edge case:** Always `false` if OS doesn't support dark mode

#### `suspend fun setThemeMode(mode: ThemeMode)`
- **Purpose:** Change theme mode
- **Thread-safe:** Yes (uses coroutines)
- **Persistence:** Automatic
- **Emits update:** Yes
- **Edge cases:**
  - Setting same mode twice: No-op, but still persists
  - Calling before initialization: Works, but overwrites uninitialized state
  - Calling from multiple coroutines: Last call wins (atomic update)

#### `suspend fun setLayoutDirection(direction: LayoutDirection)`
- **Purpose:** Change layout direction
- **Thread-safe:** Yes
- **Persistence:** Automatic
- **Emits update:** Yes
- **Edge cases:**
  - Setting same direction: No-op, but still persists
  - Setting direction that conflicts with language: Allowed (manual override respected)
  - UI not recomposing: UI must observe `currentTheme` StateFlow

#### `suspend fun setCustomPalette(paletteId: String?)`
- **Purpose:** Set custom color palette (future feature)
- **Thread-safe:** Yes
- **Persistence:** Automatic
- **Current behavior:** Saves ID but doesn't apply colors (feature not implemented)
- **Future behavior:** Will load and apply custom palette
- **Edge cases:**
  - Null ID: Clears custom palette, uses default
  - Invalid ID: Currently saves anyway (future: validation)
  - ID doesn't exist: Future: fallback to default

#### `suspend fun setUseSystemColors(enabled: Boolean)`
- **Purpose:** Enable/disable Material You or iOS system colors
- **Thread-safe:** Yes
- **Persistence:** Automatic
- **Platform support:**
  - Android 12+: Material You dynamic colors
  - Android < 12: Ignored, uses app colors
  - iOS 13+: System color preferences
  - iOS < 13: Ignored, uses app colors
- **Edge cases:**
  - Enabling on unsupported platform: Saved but ignored
  - Conflicts with custom palette: Custom palette takes precedence

#### `suspend fun updateForLanguage(languageCode: String)`
- **Purpose:** Update layout direction based on language
- **Thread-safe:** Yes
- **Behavior:** Automatically determines RTL/LTR from language code
- **Does NOT change:** Theme mode or other settings
- **Edge cases:**
  - Empty string: Sets RTL (default)
  - Unknown language: Sets RTL (default)
  - Case-insensitive: "EN" == "en"

#### `suspend fun resetToDefaults()`
- **Purpose:** Reset all theme settings to defaults
- **Thread-safe:** Yes
- **Result:** Dark mode, RTL/LTR based on system language
- **Clears:** Custom palette
- **Resets:** System colors to disabled
- **Edge cases:**
  - Called before initialization: Works, sets to defaults
  - Called during language change: Last operation wins

---

## Setup & Initialization

### Android Setup

#### 1. Add Dependencies

In `build.gradle.kts`:
```kotlin
dependencies {
    implementation(projects.theme)
    implementation(libs.koin.android)
}
```

#### 2. Initialize Koin

In `Application` class:
```kotlin
class ZebraIPTVApp : Application() {
    override fun onCreate() {
        super.onCreate()

        startKoin {
            androidContext(this@ZebraIPTVApp)
            modules(
                androidThemeModule,  // Platform-specific
                themeModule,         // Core module
                // ... other modules
            )
        }

        // Initialize theme
        lifecycleScope.launch {
            get<ThemeManager>().initializeTheme()
        }
    }
}
```

**Edge Cases:**
- **Koin already started**: Will throw exception - ensure single initialization
- **Modules loaded in wrong order**: May cause crashes - load platform module first
- **initializeTheme() not called**: Theme manager works but uses defaults, no saved preferences loaded

#### 3. Handle Configuration Changes

In `MainActivity`:
```kotlin
override fun onConfigurationChanged(newConfig: Configuration) {
    super.onConfigurationChanged(newConfig)
    
    // Update detector with new configuration
    val detector = get<PlatformThemeDetector>()
    detector.onConfigurationChanged(newConfig)
}
```

**Why needed:** Android doesn't automatically notify about config changes to non-Activity components.

**Edge cases:**
- **Detector not found**: App will crash - ensure Koin is initialized
- **Called before detector initialized**: No effect, but safe
- **Not called**: Theme won't react to OS theme/language changes

---

### iOS Setup

#### 1. Add to Koin

In iOS initialization:
```kotlin
fun initKoin() {
    startKoin {
        modules(
            iosThemeModule,  // Platform-specific
            themeModule,     // Core module
            // ... other modules
        )
    }
}
```

#### 2. Initialize in App

```swift
@main
struct ZebraIPTVApp: App {
    init() {
        KoinInitKt.doInitKoin()
        
        Task {
            let themeManager = KoinKt.get(objCClass: ThemeManager.self) as! ThemeManager
            try? await ThemeModuleKt.initializeTheme(themeManager)
        }
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
```

**Edge Cases:**
- **Async initialization incomplete**: UI may render before theme loaded - shows default theme briefly
- **Initialization fails**: App uses defaults, no crash
- **Multiple initializations**: Last one wins, but wastes resources

---

## API Reference

*(See Core Components section above for detailed API reference)*

---

## Usage Examples

### Basic Usage - Change Theme

```kotlin
val themeManager: ThemeManager = get()

// Set dark mode
themeManager.setThemeMode(ThemeMode.DARK)

// Set light mode
themeManager.setThemeMode(ThemeMode.LIGHT)

// Follow system
themeManager.setThemeMode(ThemeMode.SYSTEM)
```

### Observe Theme in Composable

```kotlin
@Composable
fun ZebraIPTVTheme(
    themeManager: ThemeManager = koinInject(),
    content: @Composable () -> Unit
) {
    val appTheme by themeManager.currentTheme.collectAsState()
    val isSystemDark = isSystemInDarkTheme()
    
    val isDark = appTheme.isDark(isSystemDark)
    
    val layoutDirection = when (appTheme.layoutDirection) {
        LayoutDirection.LTR -> ComposeLayoutDirection.Ltr
        LayoutDirection.RTL -> ComposeLayoutDirection.Rtl
    }
    
    CompositionLocalProvider(LocalLayoutDirection provides layoutDirection) {
        MaterialTheme(
            colorScheme = if (isDark) darkColorScheme() else lightColorScheme(),
            content = content
        )
    }
}
```

### Change Layout Direction

```kotlin
// Set LTR
themeManager.setLayoutDirection(LayoutDirection.LTR)

// Set RTL
themeManager.setLayoutDirection(LayoutDirection.RTL)

// Based on language
themeManager.updateForLanguage("en")  // Sets LTR
themeManager.updateForLanguage("fa")  // Sets RTL
```

### Reset to Defaults

```kotlin
themeManager.resetToDefaults()
// Result: Dark mode, RTL (or LTR if system language is English)
```

---

## Platform-Specific Implementation

### Android

**Persistence:** SharedPreferences  
**Location:** `"zebraiptv_theme_prefs"` file  
**Key:** `"app_theme"`  
**Format:** JSON serialized `AppTheme`  

**Detection:**
- Dark mode: `Configuration.UI_MODE_NIGHT_MASK`
- Language: `ConfigurationCompat.getLocales()`

**Edge Cases:**
- **SharedPreferences corrupted**: Returns null, uses defaults
- **JSON deserialization fails**: Returns null, uses defaults
- **Configuration null**: Uses Locale.getDefault()

### iOS

**Persistence:** UserDefaults  
**Key:** `"zebraiptv_app_theme"`  
**Format:** JSON serialized `AppTheme`  

**Detection:**
- Dark mode: `UITraitCollection.userInterfaceStyle`
- Language: `NSLocale.currentLocale.languageCode`

**Edge Cases:**
- **UserDefaults synchronize fails**: Preference may not persist
- **TraitCollection unavailable**: Returns system default
- **Language code null**: Falls back to "en"

---

## Edge Cases & Gray Areas

### 1. First Launch Behavior

**Scenario:** User launches app for first time

**Behavior:**
1. No saved theme exists
2. System language detected
3. Theme created with: Dark mode + RTL/LTR based on language
4. Theme saved automatically

**Edge Case:** System language detection fails  
**Fallback:** Uses English → LTR layout

---

### 2. Rapid Theme Changes

**Scenario:** User rapidly toggles theme

**Behavior:**
- Each call to `setThemeMode()` is atomic
- Last call wins
- Intermediate states may not trigger UI recomposition
- All states are persisted (last one remains after restart)

**Performance:** No throttling/debouncing - each call persists

---

### 3. Theme vs Language Direction Conflicts

**Scenario:** User sets RTL manually, then app language changes to English

**Question:** Should theme override or language override?

**Answer:** Language overrides when using `updateForLanguage()`, but manual `setLayoutDirection()` is respected if called after.

**Recommendation:** Always use `updateForLanguage()` when language changes to keep them in sync.

---

### 4. System Theme Detection on Unsupported Platforms

**Scenario:** User sets `ThemeMode.SYSTEM` on platform that doesn't support dark mode detection

**Behavior:**
- `isSystemDark` returns `false`
- App shows light theme
- Setting is still saved as SYSTEM

**Recommendation:** Check platform capabilities before offering SYSTEM mode

---

### 5. Custom Palette + System Colors Enabled

**Scenario:** Both `customPaletteId` and `useSystemColors` are set

**Behavior:**
- Custom palette takes precedence
- System colors ignored
- Both settings saved

**Future:** May add preference order or conflict resolution

---

### 6. Theme Persistence Failure

**Scenario:** SharedPreferences or UserDefaults write fails

**Behavior:**
- Theme still updates in memory (`StateFlow` emits)
- UI shows new theme
- After app restart, reverts to previous theme

**Detection:** Silent failure (no exception thrown)

**Mitigation:** Add error callback in future version

---

### 7. Concurrent Theme Updates

**Scenario:** Multiple coroutines call `setThemeMode()` simultaneously

**Behavior:**
- Updates are atomic (uses `update {}` on `MutableStateFlow`)
- Last write wins
- No crashes or corruption
- All writes are persisted (last one remains)

**Performance Impact:** Minimal - multiple disk writes

---

### 8. ThemeManager Before Initialization

**Scenario:** `setThemeMode()` called before `initializeTheme()`

**Behavior:**
- Works fine
- Sets theme in memory
- Persists to storage
- When `initializeTheme()` called later, loads from storage (gets the new theme)

**Edge Case:** If theme is set, then initializeTheme() called immediately, the set theme is loaded back

---

### 9. iOS Trait Collection Changes Not Notified

**Scenario:** iOS user changes system theme, but app doesn't update

**Cause:** `PlatformThemeDetector` not receiving trait collection updates

**Solution:** Call `onTraitCollectionChanged()` from SwiftUI environment observer

**Workaround:** User can manually refresh app or change theme in-app

---

### 10. RTL Layout Not Applying in Compose

**Scenario:** `LayoutDirection` is RTL but UI still shows LTR

**Cause:** `LocalLayoutDirection` not provided in Compose hierarchy

**Solution:** Wrap app in `CompositionLocalProvider` with `LocalLayoutDirection`

**Debug:** Check `LocalLayoutDirection.current` value in composable

---

## Integration with Other Modules

### Integration with Localization Module

**Purpose:** Automatically update RTL/LTR when language changes

**Setup:**
```kotlin
// In Application class
observeLanguageChanges(
    languageManager = get(),
    scope = lifecycleScope
) { language ->
    get<ThemeManager>().updateForLanguage(language.code)
}
```

**Behavior:**
- Language changes → `updateForLanguage()` called
- Layout direction updates automatically
- Theme mode unchanged
- User can still manually override direction

**Edge Cases:**
- **Language change before theme initialized**: Works, direction updated
- **Theme manager not available**: Crash - ensure Koin modules loaded
- **Rapid language changes**: Each triggers direction update, last wins

---

## Troubleshooting

### Problem: Theme not persisting after app restart

**Causes:**
1. `initializeTheme()` not called
2. SharedPreferences/UserDefaults write failure
3. Koin modules not loaded

**Solutions:**
1. Call `initializeTheme()` in `Application.onCreate()` (Android) or `App.init()` (iOS)
2. Check file permissions (Android)
3. Verify Koin module order: platform module before core module

---

### Problem: RTL not working in Compose

**Causes:**
1. `LocalLayoutDirection` not provided
2. Theme not being observed
3. Hard-coded layout direction in composables

**Solutions:**
1. Wrap app in `ProvideLayoutDirection` or `CompositionLocalProvider`
2. Collect `currentTheme` StateFlow in root composable
3. Remove hard-coded `LayoutDirection` from modifiers

---

### Problem: System theme not updating

**Causes:**
1. Configuration changes not forwarded (Android)
2. Trait collection observer not set up (iOS)
3. `PlatformThemeDetector` not started

**Solutions:**
1. Override `onConfigurationChanged()` and call detector
2. Set up SwiftUI environment observer
3. Ensure `startObserving()` is called (happens in `init {}`)

---

### Problem: Crash on Koin injection

**Causes:**
1. Modules not loaded
2. Wrong module order
3. Koin not initialized

**Solutions:**
1. Add `androidThemeModule` and `themeModule` to Koin
2. Load platform module before core module
3. Call `startKoin {}` in `Application.onCreate()`

---

## FAQ

**Q: Can I use both custom palette and system colors?**  
A: You can enable both, but custom palette takes precedence. System colors are ignored if custom palette is set.

**Q: What happens if I change language without updating theme?**  
A: Layout direction won't update automatically. You must call `updateForLanguage()` or integrate with localization module.

**Q: Is theme thread-safe?**  
A: Yes, all operations use coroutines and `StateFlow.update {}` which is atomic.

**Q: Can I set theme before initialization?**  
A: Yes, it works but the theme will be loaded from persistence on initialization, potentially overwriting your changes.

**Q: How do I check if system supports dark mode?**  
A: Check `isSystemDark` flow. If it never changes from false, system doesn't support it.

**Q: What's the performance impact of rapid theme changes?**  
A: Minimal. Each change writes to disk, but it's async and non-blocking.

**Q: Can I skip persistence and use in-memory only?**  
A: Not currently supported. Would need custom implementation without `ThemePreferences`.

**Q: How do I migrate from old theme system?**  
A: Load old preferences in `initializeTheme()`, create `AppTheme` from them, save with new system.

**Q: Does theme work in preview/tests?**  
A: Yes for previews (inject mock). Tests need Koin test framework setup.

**Q: Can I extend with more theme modes?**  
A: Yes, add values to `ThemeMode` enum, but ensure all switch statements handle new cases.

---

**Last Updated:** 2025-01-27  
**Version:** 1.0  
**Author:** ZebraIPTV Development Team  
**Completeness:** Super Complete ✅
