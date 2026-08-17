# Theme Manager Guide 🎨

Complete guide to using the ZebraIPTV theme management system.

## Overview

The theme system provides:
- ✅ Dark mode by default 🌙
- ✅ Theme switching (System, Light, Dark)
- ✅ RTL/LTR layout direction (RTL by default, LTR for English)
- ✅ Future-ready custom color palette support
- ✅ Material You / iOS system colors support (when enabled)
- ✅ Reactive state management with StateFlow
- ✅ Persistent theme preferences

## Module Structure

```
theme/
├── src/
│   ├── commonMain/kotlin/ir/zebraiptv/theme/
│   │   ├── ThemeMode.kt              # Light/Dark/System enum
│   │   ├── LayoutDirection.kt        # LTR/RTL enum
│   │   ├── AppTheme.kt               # Complete theme config
│   │   ├── ThemeManager.kt           # Theme manager interface
│   │   ├── ThemeManagerImpl.kt       # Implementation
│   │   ├── ThemePreferences.kt       # expect - Persistence
│   │   ├── PlatformThemeDetector.kt  # expect - OS detection
│   │   └── di/ThemeModule.kt         # Koin module
│   │
│   ├── androidMain/kotlin/ir/zebraiptv/theme/
│   │   ├── ThemePreferences.android.kt     # SharedPreferences
│   │   ├── PlatformThemeDetector.android.kt # Android config
│   │   └── di/AndroidThemeModule.kt        # Android DI
│   │
│   └── iosMain/kotlin/ir/zebraiptv/theme/
│       ├── ThemePreferences.ios.kt         # UserDefaults
│       ├── PlatformThemeDetector.ios.kt    # iOS UIKit
│       └── di/IosThemeModule.kt            # iOS DI
```

## Setup

### 1. Android Setup (Mobile & TV)

```kotlin
// In your Application class
class ZebraIPTVApp : Application() {
    override fun onCreate() {
        super.onCreate()

        startKoin {
            androidContext(this@ZebraIPTVApp)
            modules(
                networkModule,
                androidThemeModule,  // ← Android theme module
                themeModule,         // ← Core theme module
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

### 2. iOS Setup

```swift
// In your App initialization
import Shared

@main
struct ZebraIPTVApp: App {
    init() {
        KoinInitKt.doInitKoin()
        
        // Initialize theme
        Task {
            try? await ThemeModuleKt.initializeTheme(
                get() as ThemeManager
            )
        }
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

// In KoinInit.kt (shared iOS code)
fun doInitKoin() {
    startKoin {
        modules(
            networkModule,
            iosThemeModule,   // ← iOS theme module
            themeModule,      // ← Core theme module
            // ... other modules
        )
    }
}
```

## Usage in UI

### Android Compose

```kotlin
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalLayoutDirection
import ir.zebraiptv.theme.ThemeManager
import org.koin.compose.koinInject

@Composable
fun ZebraIPTVTheme(
    themeManager: ThemeManager = koinInject(),
    content: @Composable () -> Unit
) {
    val appTheme by themeManager.currentTheme.collectAsState()
    val isSystemDark = isSystemInDarkTheme()
    
    val isDark = appTheme.isDark(isSystemDark)
    
    // Set layout direction
    val layoutDirection = when (appTheme.layoutDirection) {
        ir.zebraiptv.theme.LayoutDirection.LTR -> androidx.compose.ui.unit.LayoutDirection.Ltr
        ir.zebraiptv.theme.LayoutDirection.RTL -> androidx.compose.ui.unit.LayoutDirection.Rtl
    }
    
    CompositionLocalProvider(LocalLayoutDirection provides layoutDirection) {
        MaterialTheme(
            colorScheme = if (isDark) darkColorScheme() else lightColorScheme(),
            content = content
        )
    }
}

// In your main composable
@Composable
fun App() {
    ZebraIPTVTheme {
        // Your app content
        HomeScreen()
    }
}
```

### iOS SwiftUI

```swift
import SwiftUI
import Shared

struct ContentView: View {
    @StateObject private var themeObserver = ThemeObserver()
    
    var body: some View {
        YourAppContent()
            .preferredColorScheme(themeObserver.colorScheme)
            .environment(\.layoutDirection, themeObserver.layoutDirection)
    }
}

class ThemeObserver: ObservableObject {
    @Published var colorScheme: ColorScheme? = .dark  // Default dark
    @Published var layoutDirection: LayoutDirection = .rightToLeft  // Default RTL
    
    private let themeManager: ThemeManager
    
    init() {
        themeManager = KoinKt.get(objCClass: ThemeManager.self) as! ThemeManager
        
        // Observe theme changes
        themeManager.currentTheme.collect { theme in
            self.updateTheme(theme)
        } onCancel: {}
    }
    
    private func updateTheme(_ theme: AppTheme) {
        DispatchQueue.main.async {
            // Update color scheme
            switch theme.mode {
            case .system:
                self.colorScheme = nil  // Follow system
            case .light:
                self.colorScheme = .light
            case .dark:
                self.colorScheme = .dark
            }
            
            // Update layout direction
            self.layoutDirection = theme.layoutDirection == .ltr 
                ? .leftToRight 
                : .rightToLeft
        }
    }
}
```

## Theme Manager API

### Change Theme Mode

```kotlin
val themeManager: ThemeManager = get()

// Set dark mode
themeManager.setThemeMode(ThemeMode.DARK)

// Set light mode
themeManager.setThemeMode(ThemeMode.LIGHT)

// Follow system
themeManager.setThemeMode(ThemeMode.SYSTEM)
```

### Change Layout Direction

```kotlin
// Set LTR
themeManager.setLayoutDirection(LayoutDirection.LTR)

// Set RTL
themeManager.setLayoutDirection(LayoutDirection.RTL)
```

### Update for Language Change

```kotlin
// Automatically sets appropriate layout direction
themeManager.updateForLanguage("en")  // Sets LTR
themeManager.updateForLanguage("fa")  // Sets RTL
```

### Future: Custom Color Palettes

```kotlin
// Set custom palette (when you implement palette system)
themeManager.setCustomPalette("palette_ocean_blue")

// Reset to default palette
themeManager.setCustomPalette(null)
```

### Material You / System Colors

```kotlin
// Enable system colors (Material You on Android 12+, iOS system colors)
themeManager.setUseSystemColors(true)

// Disable system colors
themeManager.setUseSystemColors(false)
```

### Reset to Defaults

```kotlin
// Reset all theme settings to defaults
themeManager.resetToDefaults()
// Result: Dark mode, RTL (or LTR if system language is English)
```

## Observing Theme State

### In ViewModels

```kotlin
class SettingsViewModel(
    private val themeManager: ThemeManager
) : ViewModel() {
    
    val currentTheme: StateFlow<AppTheme> = themeManager.currentTheme
    val systemLanguage: StateFlow<String> = themeManager.systemLanguage
    val isSystemDark: StateFlow<Boolean> = themeManager.isSystemDark
    
    fun toggleTheme() {
        viewModelScope.launch {
            val currentMode = currentTheme.value.mode
            val newMode = when (currentMode) {
                ThemeMode.DARK -> ThemeMode.LIGHT
                ThemeMode.LIGHT -> ThemeMode.DARK
                ThemeMode.SYSTEM -> ThemeMode.DARK
            }
            themeManager.setThemeMode(newMode)
        }
    }
}
```

### In Composables

```kotlin
@Composable
fun ThemeToggleButton(themeManager: ThemeManager = koinInject()) {
    val theme by themeManager.currentTheme.collectAsState()
    
    IconButton(onClick = {
        lifecycleScope.launch {
            when (theme.mode) {
                ThemeMode.DARK -> themeManager.setThemeMode(ThemeMode.LIGHT)
                ThemeMode.LIGHT -> themeManager.setThemeMode(ThemeMode.DARK)
                ThemeMode.SYSTEM -> themeManager.setThemeMode(ThemeMode.DARK)
            }
        }
    }) {
        Icon(
            imageVector = when (theme.mode) {
                ThemeMode.DARK -> Icons.Default.DarkMode
                ThemeMode.LIGHT -> Icons.Default.LightMode
                ThemeMode.SYSTEM -> Icons.Default.Brightness4
            },
            contentDescription = "Toggle theme"
        )
    }
}
```

## Data Models

### ThemeMode

```kotlin
enum class ThemeMode {
    SYSTEM,  // Follow system
    LIGHT,   // Always light
    DARK     // Always dark (DEFAULT)
}
```

### LayoutDirection

```kotlin
enum class LayoutDirection {
    LTR,  // Left-to-right (English)
    RTL   // Right-to-left (Arabic/Hebrew/Persian)
}
```

### AppTheme

```kotlin
data class AppTheme(
    val mode: ThemeMode = ThemeMode.DARK,
    val layoutDirection: LayoutDirection = LayoutDirection.RTL,
    val customPaletteId: String? = null,
    val useSystemColors: Boolean = false
)
```

## Platform-Specific Features

### Android

- **Persistence**: SharedPreferences
- **Dark mode detection**: `Configuration.UI_MODE_NIGHT_MASK`
- **Language detection**: `ConfigurationCompat.getLocales()`
- **System colors**: Material You dynamic colors (Android 12+)

### iOS

- **Persistence**: UserDefaults
- **Dark mode detection**: `UITraitCollection.userInterfaceStyle`
- **Language detection**: `NSLocale.currentLocale`
- **System colors**: iOS system color preferences

## Best Practices

1. **Initialize early**: Call `themeManager.initializeTheme()` in app startup
2. **Observe in UI layer**: Use StateFlow in composables/views
3. **Don't block UI**: Theme operations are suspend functions
4. **Language sync**: Call `updateForLanguage()` when user changes app language
5. **Test both directions**: Always test UI in both RTL and LTR
6. **Respect system**: Consider using `ThemeMode.SYSTEM` by default for some users

## Troubleshooting

### Theme not persisting
- Ensure `initializeTheme()` is called on app startup
- Check that Koin modules are loaded in correct order

### RTL not working
- Verify `LocalLayoutDirection` is provided in Compose
- Check SwiftUI environment is updated
- Test with a string that looks different in RTL (e.g., "Hello 123")

### System theme not updating
- For Android: Call `platformDetector.onConfigurationChanged()` from Activity
- For iOS: Call `platformDetector.onTraitCollectionChanged()` from SwiftUI

## Future Enhancements

This system is designed to support:
- ✨ Custom color palettes (implement palette repository)
- 🎨 Per-feature theme overrides
- 🌈 Gradient themes
- 🎭 Theme animations
- 📱 Per-screen theme preferences

---

**Last Updated**: 2025-01-27
**Version**: 1.0
**Maintained By**: ZebraIPTV Development Team
