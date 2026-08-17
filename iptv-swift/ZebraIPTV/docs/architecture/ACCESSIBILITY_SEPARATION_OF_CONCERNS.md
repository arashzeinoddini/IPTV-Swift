# Accessibility Separation of Concerns - Architecture Rule

## Overview

This document establishes a critical architecture rule for the ZebraIPTV project:

**ALL accessibility-related functionality MUST be handled exclusively by the Accessibility module.**

Other modules (Typography, Theme, etc.) should **consume** accessibility data from the Accessibility module but should **never implement** accessibility logic themselves.

## The Rule

### Core Principle

```
┌─────────────────────────────────────────────────────────────┐
│  Accessibility Module = SINGLE SOURCE OF TRUTH              │
│                                                               │
│  All modules consume accessibility data from here            │
│  No module implements accessibility logic independently      │
└─────────────────────────────────────────────────────────────┘
```

### What This Means

**DO:**
- ✅ Use `AccessibilityManager` to get font scale
- ✅ Use `AccessibilityManager` to check high contrast mode
- ✅ Use `AccessibilityManager` to check reduced motion preferences
- ✅ Use `AccessibilityManager` to check screen reader status
- ✅ Inject `AccessibilityManager` as a dependency when needed

**DON'T:**
- ❌ Implement font scaling logic in Typography module
- ❌ Implement high contrast detection in Theme module
- ❌ Implement reduced motion detection in UI modules
- ❌ Query system accessibility settings directly from non-Accessibility modules
- ❌ Duplicate accessibility logic across modules

## Architecture Diagram

```
┌──────────────────────────────────────────────────────────┐
│                  Accessibility Module                      │
│  ┌──────────────────────────────────────────────────┐   │
│  │  AccessibilityManager (Single Source of Truth)   │   │
│  │  - getCurrentFontScale()                          │   │
│  │  - isHighContrastEnabled()                        │   │
│  │  - prefersReducedMotion()                         │   │
│  │  - isScreenReaderEnabled()                        │   │
│  │  - getCaptionStyle()                              │   │
│  └──────────────────────────────────────────────────┘   │
└───────────────────────┬──────────────────────────────────┘
                        │
                        │ (consumed by)
                        │
        ┌───────────────┼───────────────┐
        │               │               │
        ▼               ▼               ▼
┌──────────────┐ ┌──────────┐ ┌──────────────┐
│  Typography  │ │  Theme   │ │  Features    │
│    Module    │ │  Module  │ │  (UI/Player) │
│              │ │          │ │              │
│  Uses:       │ │  Uses:   │ │  Uses:       │
│  fontScale   │ │  high    │ │  reduced     │
│              │ │  contrast│ │  motion      │
└──────────────┘ └──────────┘ └──────────────┘
```

## Implementation Examples

### ✅ CORRECT: Typography Module

The Typography module correctly delegates to AccessibilityManager:

```kotlin
// typography/src/commonMain/kotlin/ir/zebraiptv/typography/TypographyManagerImpl.kt
class TypographyManagerImpl(
    private val accessibilityManager: AccessibilityManager  // ✅ Inject dependency
) : TypographyManager {

    override fun getFontSize(style: TextStyle): Float {
        val baseFontSize = when (style) {
            TextStyle.DISPLAY_LARGE -> 57f
            // ... other styles
        }

        // ✅ Get font scale from AccessibilityManager
        val fontScale = accessibilityManager.getCurrentFontScale()
        return baseFontSize * fontScale  // ✅ Apply scale
    }
}
```

**Why this is correct:**
- Typography module doesn't know HOW to get font scale
- Typography module doesn't query system settings
- Typography module simply uses the value from AccessibilityManager
- If accessibility implementation changes, Typography doesn't need updates

### ✅ CORRECT: Theme Module

The Theme module correctly delegates to AccessibilityManager:

```kotlin
// theme/src/commonMain/kotlin/ir/zebraiptv/theme/ThemeManagerImpl.kt
class ThemeManagerImpl(
    private val preferences: ThemePreferences,
    private val platformDetector: PlatformThemeDetector,
    private val accessibilityManager: AccessibilityManager  // ✅ Inject dependency
) : ThemeManager {

    override fun shouldUseHighContrast(): Boolean {
        // ✅ Delegate to AccessibilityManager
        return accessibilityManager.isHighContrastEnabled()
    }
}
```

**Why this is correct:**
- Theme module doesn't implement high contrast detection
- Theme module doesn't know about platform-specific APIs
- Theme module simply asks AccessibilityManager for the answer
- Centralized accessibility logic ensures consistency

### ❌ INCORRECT: Typography Module (Anti-pattern)

**DON'T DO THIS:**

```kotlin
// ❌ WRONG: Typography handling accessibility directly
class TypographyManagerImpl(
    private val context: Context  // ❌ Platform dependency
) : TypographyManager {

    override fun getFontSize(style: TextStyle): Float {
        val baseFontSize = when (style) {
            TextStyle.DISPLAY_LARGE -> 57f
            // ...
        }

        // ❌ WRONG: Typography querying system settings directly
        val fontScale = context.resources.configuration.fontScale
        return baseFontSize * fontScale
    }
}
```

**Why this is wrong:**
- Typography module has platform-specific dependencies
- Accessibility logic is scattered across modules
- Hard to test (requires mocking Context)
- Not cross-platform (won't work on iOS)
- Violates separation of concerns
- If we need to change font scaling logic, we have to update multiple modules

### ❌ INCORRECT: Theme Module (Anti-pattern)

**DON'T DO THIS:**

```kotlin
// ❌ WRONG: Theme handling accessibility directly
class ThemeManagerImpl(
    private val preferences: ThemePreferences,
    private val platformDetector: PlatformThemeDetector
) : ThemeManager {

    override fun shouldUseHighContrast(): Boolean {
        // ❌ WRONG: Theme querying system settings directly
        val accessibilityManager = context.getSystemService(
            Context.ACCESSIBILITY_SERVICE
        ) as AccessibilityManager

        return accessibilityManager.isEnabled &&
               // ... more platform-specific checks
    }
}
```

**Why this is wrong:**
- Theme module becomes platform-specific
- Duplicates accessibility logic
- Hard to maintain consistency
- Not cross-platform

## Benefits of This Architecture

### 1. Single Source of Truth

- All accessibility settings come from one place
- Consistency across the entire app
- Easy to change behavior globally

### 2. Easier Testing

```kotlin
// Testing Typography with mock AccessibilityManager
class TypographyManagerTest {
    @Test
    fun `font size should scale with accessibility settings`() {
        val mockAccessibility = mockk<AccessibilityManager>()
        every { mockAccessibility.getCurrentFontScale() } returns 2.0f

        val typography = TypographyManagerImpl(mockAccessibility)

        val fontSize = typography.getFontSize(TextStyle.BODY_LARGE)
        assertEquals(32f, fontSize) // 16f base * 2.0f scale
    }
}
```

### 3. Cross-Platform Consistency

- Accessibility module handles platform differences
- Other modules use a common interface
- iOS and Android behavior is consistent

### 4. Maintainability

- Changes to accessibility logic happen in one place
- Other modules don't need updates when accessibility changes
- Clear dependency graph

### 5. Compliance

- Centralized accessibility makes it easier to audit for WCAG compliance
- All accessibility features are documented in one module
- Feature flags are consistent across platforms

## Module Dependency Rules

### Allowed Dependencies

```
Typography → Accessibility ✅
Theme → Accessibility ✅
Features → Accessibility ✅
Player → Accessibility ✅
```

### Forbidden Dependencies

```
Typography → System Accessibility APIs ❌
Theme → System Accessibility APIs ❌
Any Module → Platform-specific accessibility code ❌
```

## Code Review Checklist

When reviewing code that touches accessibility, check for:

- [ ] Is accessibility logic in the Accessibility module only?
- [ ] Do other modules inject `AccessibilityManager` as a dependency?
- [ ] Are there any direct system accessibility API calls outside Accessibility module?
- [ ] Are accessibility settings being queried from the centralized manager?
- [ ] Are new accessibility features added to `AccessibilityManager` interface?
- [ ] Is platform-specific accessibility code in `androidMain` or `appleMain` folders?

## Migration Guide

If you find accessibility code outside the Accessibility module:

### Step 1: Add Method to AccessibilityManager

```kotlin
// accessibility/src/commonMain/kotlin/ir/zebraiptv/accessibility/AccessibilityManager.kt
interface AccessibilityManager {
    // ... existing methods

    fun getNewAccessibilitySetting(): Boolean  // Add new method
}
```

### Step 2: Implement in AccessibilityManagerImpl

```kotlin
// accessibility/src/commonMain/kotlin/ir/zebraiptv/accessibility/AccessibilityManagerImpl.kt
override fun getNewAccessibilitySetting(): Boolean {
    return _settings.value.newSetting &&
           config.isFeatureEnabled(AccessibilityFeature.NEW_FEATURE)
}
```

### Step 3: Update Other Module to Use It

```kotlin
// Other module
class SomeManager(
    private val accessibilityManager: AccessibilityManager
) {
    fun doSomething() {
        if (accessibilityManager.getNewAccessibilitySetting()) {
            // Use the setting
        }
    }
}
```

### Step 4: Remove Old Implementation

Delete any direct accessibility queries from the other module.

## Enforcement

This architecture rule should be enforced through:

1. **Code Reviews** - Reviewers should check for violations
2. **Dependency Rules** - Build scripts should prevent direct dependencies
3. **Documentation** - This document serves as the reference
4. **Linting** - Consider adding custom lint rules to detect violations

## Examples in ZebraIPTV Codebase

### Typography Module

**File:** `typography/src/commonMain/kotlin/ir/zebraiptv/typography/TypographyManagerImpl.kt`

**Line:** 28-30
```kotlin
// Apply accessibility font scale from AccessibilityManager
val fontScale = accessibilityManager.getCurrentFontScale()
return baseFontSize * fontScale
```

### Theme Module

**File:** `theme/src/commonMain/kotlin/ir/zebraiptv/theme/ThemeManagerImpl.kt`

**Line:** 71-74
```kotlin
override fun shouldUseHighContrast(): Boolean {
    // Delegate to AccessibilityManager - theme does not handle accessibility directly
    return accessibilityManager.isHighContrastEnabled()
}
```

## Related Documentation

- [Accessibility Module Proposal](./ACCESSIBILITY_MODULE_PROPOSAL.md)
- [Accessibility Module Implementation](./ACCESSIBILITY_MODULE_IMPLEMENTATION.md)
- [Theme Manager Guide](../theme/THEME_MANAGER_GUIDE.md)

## Summary

**Remember:** The Accessibility module is the ONLY place where accessibility logic should live. All other modules should consume accessibility data from this single source of truth.

This architecture ensures:
- Consistency across platforms
- Easier testing and maintenance
- WCAG compliance
- Clear separation of concerns
- Single source of truth for accessibility

---

**Last Updated:** 2025-11-01
**Status:** Enforced
**Version:** 1.0.0
