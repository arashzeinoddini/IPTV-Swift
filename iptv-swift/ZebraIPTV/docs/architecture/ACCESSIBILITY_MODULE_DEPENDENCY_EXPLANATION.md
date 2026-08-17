# Accessibility Module Dependency Architecture 📚

## How Accessibility Module Manages Features & Other Modules Depend On It

### Overview

The **Accessibility Module** is the **single source of truth** for all accessibility functionality. Other modules (Typography, Theme, etc.) **consume** accessibility data but **never implement** accessibility logic themselves.

---

## Architecture Pattern

```
┌─────────────────────────────────────────────────────────────┐
│                  Accessibility Module                         │
│  ┌──────────────────────────────────────────────────┐      │
│  │  AccessibilityManager (Interface)                  │      │
│  │  - getCurrentFontScale(): Float                    │      │
│  │  - isHighContrastEnabled(): Boolean               │      │
│  │  - prefersReducedMotion(): Boolean                 │      │
│  │  - isScreenReaderEnabled(): Boolean                │      │
│  └──────────────────────────────────────────────────┘      │
│                        ↓                                      │
│  Platform Implementations:                                   │
│  - AndroidAccessibilityManager                               │
│  - IosAccessibilityManager                                   │
└─────────────────────────────────────────────────────────────┘
                        ↓ consumed by
┌─────────────────────────────────────────────────────────────┐
│                  Typography Module                           │
│  ┌──────────────────────────────────────────────────┐      │
│  │  TypographyManagerImpl                            │      │
│  │  - Inject: AccessibilityManager                   │      │
│  │  - Uses: accessibilityManager.getCurrentFontScale()│      │
│  │  - Does NOT implement font scaling logic          │      │
│  └──────────────────────────────────────────────────┘      │
└─────────────────────────────────────────────────────────────┘
                        ↓ consumed by
┌─────────────────────────────────────────────────────────────┐
│                  Theme Module                                │
│  ┌──────────────────────────────────────────────────┐      │
│  │  ThemeManagerImpl                                │      │
│  │  - Inject: AccessibilityManager                 │      │
│  │  - Uses: accessibilityManager.isHighContrastEnabled()│    │
│  │  - Does NOT implement high contrast detection    │      │
│  └──────────────────────────────────────────────────┘      │
└─────────────────────────────────────────────────────────────┘
```

---

## Example: Typography Module

### ✅ CORRECT Pattern

**Typography Module Structure:**
```
typography/
├── build.gradle.kts
│   └── dependencies {
│       implementation(project(":accessibility"))  // ✅ Depends on accessibility
│   }
└── src/commonMain/kotlin/ir/zebraiptv/typography/
    ├── TypographyManager.kt         # Interface
    └── TypographyManagerImpl.kt     # Implementation
```

**TypographyManagerImpl.kt:**
```kotlin
package ir.zebraiptv.typography

import ir.zebraiptv.accessibility.AccessibilityManager  // ✅ Import accessibility

class TypographyManagerImpl(
    private val accessibilityManager: AccessibilityManager  // ✅ Inject dependency
) : TypographyManager {

    override fun getFontSize(style: TextStyle): Float {
        val baseFontSize = when (style) {
            TextStyle.BODY_MEDIUM -> 14f
            // ... other styles
        }

        // ✅ Get font scale from AccessibilityManager (don't implement it!)
        val fontScale = accessibilityManager.getCurrentFontScale()
        return baseFontSize * fontScale  // ✅ Apply scale
    }
}
```

**Why this is correct:**
- ✅ Typography module **doesn't know HOW** to get font scale
- ✅ Typography module **doesn't query** system settings
- ✅ Typography module **simply uses** the value from AccessibilityManager
- ✅ If accessibility implementation changes, Typography doesn't need updates
- ✅ Single source of truth for accessibility logic

---

## Dependency Flow

### 1. Module Dependencies (build.gradle.kts)

```kotlin
// typography/build.gradle.kts
kotlin {
    sourceSets {
        commonMain.dependencies {
            implementation(project(":accessibility"))  // ✅ Typography depends on Accessibility
        }
    }
}
```

**Dependency Rule:**
- ✅ Infrastructure modules can depend on other infrastructure modules
- ✅ Consumer modules depend on provider modules
- ✅ One-way dependency: Typography → Accessibility (never reverse)

### 2. Runtime Dependency Injection (Koin)

```kotlin
// DIHelper.kt
startKoin {
    modules(
        accessibilityModule(accessibilityConfig),  // ✅ Must be registered first
        // ... other modules
    )
}
```

**Initialization Order:**
1. **Accessibility Module** registered first (provider)
2. **Typography Module** can use AccessibilityManager (consumer)
3. **Theme Module** can use AccessibilityManager (consumer)

### 3. Usage in Code

```kotlin
// In app code
val typographyManager = getKoin().get<TypographyManager>()
val fontSize = typographyManager.getFontSize(TextStyle.BODY_MEDIUM)
// Font size automatically scales with user's accessibility settings!
```

---

## Key Principles

### ✅ DO:

1. **Consume Accessibility Data:**
   ```kotlin
   class TypographyManagerImpl(
       private val accessibilityManager: AccessibilityManager  // ✅ Inject
   ) {
       fun getFontSize(): Float {
           return baseFontSize * accessibilityManager.getCurrentFontScale()  // ✅ Use
       }
   }
   ```

2. **Depend on Accessibility Module:**
   ```kotlin
   // build.gradle.kts
   dependencies {
       implementation(project(":accessibility"))  // ✅ Add dependency
   }
   ```

3. **Use Dependency Injection:**
   ```kotlin
   // DI Module
   single<TypographyManager> {
       TypographyManagerImpl(
           accessibilityManager = get()  // ✅ Get from DI
       )
   }
   ```

### ❌ DON'T:

1. **Implement Accessibility Logic:**
   ```kotlin
   // ❌ WRONG: Typography implementing font scaling
   class TypographyManagerImpl(
       private val context: Context  // ❌ Platform dependency
   ) {
       fun getFontSize(): Float {
           val fontScale = context.resources.configuration.fontScale  // ❌ Direct access!
           return baseFontSize * fontScale
       }
   }
   ```

2. **Query System Settings Directly:**
   ```kotlin
   // ❌ WRONG: Theme checking high contrast directly
   fun isHighContrast(): Boolean {
       return Settings.System.getInt(context.contentResolver, ...)  // ❌ Direct query!
   }
   ```

3. **Create Circular Dependencies:**
   ```kotlin
   // ❌ WRONG: Accessibility depending on Typography
   // accessibility/build.gradle.kts
   dependencies {
       implementation(project(":typography"))  // ❌ Never do this!
   }
   ```

---

## Benefits of This Architecture

### 1. **Single Source of Truth**
- All accessibility logic in one place
- Changes to accessibility don't require updating multiple modules
- Consistent behavior across all consumers

### 2. **Testability**
- Typography module can be tested with mock AccessibilityManager
- No need to mock platform-specific APIs
- Easy to test different accessibility scenarios

### 3. **Maintainability**
- Clear separation of concerns
- Easy to understand dependencies
- Changes are localized

### 4. **Reusability**
- Multiple modules can use the same AccessibilityManager
- No code duplication
- Consistent accessibility support

---

## Summary

**Accessibility Module Role:**
- 🎯 **Provider**: Supplies accessibility data and functionality
- 🎯 **Platform-Aware**: Handles iOS/Android differences
- 🎯 **Centralized**: Single source of truth

**Consumer Modules (Typography, Theme, etc.) Role:**
- 🎯 **Consumer**: Uses accessibility data
- 🎯 **Platform-Agnostic**: Doesn't know about platform APIs
- 🎯 **Delegation**: Delegates accessibility logic to AccessibilityManager

**Dependency Rule:**
```
Consumer Modules → Accessibility Module → Platform APIs
```

**Never:** Accessibility Module → Consumer Modules (creates circular dependency!)

---

**Last Updated**: 2025-01-27
**Version**: 1.0