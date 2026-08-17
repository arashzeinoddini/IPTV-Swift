# Theme & Typography Accessibility Dependencies - Architecture Analysis

## Current State

### 1. How Theme Depends on Accessibility

**Dependency:**
```kotlin
// theme/build.gradle.kts
implementation(project(":accessibility"))
```

**Usage:**
```kotlin
// ThemeManagerImpl.kt
class ThemeManagerImpl(
    private val accessibilityManager: AccessibilityManager  // ← Only used here
) {
    override fun shouldUseHighContrast(): Boolean {
        return accessibilityManager.isHighContrastEnabled()  // ← ONE method call
    }
}
```

**What it does:**
- Theme module calls `accessibilityManager.isHighContrastEnabled()`
- Returns `Boolean` - simple query
- Used to determine if high contrast colors should be applied

### 2. How Typography Depends on Accessibility

**Dependency:**
```kotlin
// typography/build.gradle.kts
implementation(project(":accessibility"))
```

**Usage:**
```kotlin
// TypographyManagerImpl.kt
class TypographyManagerImpl(
    private val accessibilityManager: AccessibilityManager  // ← Only used here
) {
    override fun getFontSize(style: TextStyle): Float {
        val baseFontSize = /* ... base sizes ... */
        val fontScale = accessibilityManager.getCurrentFontScale()  // ← ONE method call
        return baseFontSize * fontScale
    }
}
```

**What it does:**
- Typography module calls `accessibilityManager.getCurrentFontScale()`
- Returns `Float` (e.g., 1.2 for 20% larger)
- Multiplies base font sizes by this scale

### 3. DIHelper Including themeModule

**Current:**
```kotlin
// DIHelper.kt
startKoin {
    modules(
        networkModule(baseUrl),
        themeModule,        // ← Included here
        localizationModule,
        // ...
    )
}
```

**Dependency Chain:**
```
DIHelper
  └── themeModule
        └── accessibilityModule (via ThemeManagerImpl)
```

---

## Analysis: Should We Hardcode Accessibility in Theme/Typography?

### Option A: Keep Current (DI Dependency) ✅ RECOMMENDED

**Current Architecture:**
- Theme/Typography depend on `AccessibilityManager` interface
- Injected via DI
- Single source of truth in Accessibility module

**Pros:**
1. ✅ **SOLID - Dependency Inversion Principle (DIP)**
   - Depends on abstraction (`AccessibilityManager` interface), not concrete implementation
   - Easy to mock for testing
   - Can swap implementations without changing code

2. ✅ **Single Responsibility Principle (SRP)**
   - Accessibility module handles ALL accessibility logic
   - Theme/Typography only consume, don't implement
   - Clear separation of concerns

3. ✅ **DRY (Don't Repeat Yourself)**
   - Font scale logic in ONE place (Accessibility module)
   - High contrast logic in ONE place
   - No duplication

4. ✅ **Testability**
   - Can inject mock `AccessibilityManager` in tests
   - Easy to test different accessibility scenarios
   - Unit tests are isolated

5. ✅ **Flexibility**
   - Can change accessibility implementation without touching theme/typography
   - Can add new accessibility features without breaking existing code
   - Platform-specific implementations handled in accessibility module

6. ✅ **Maintainability**
   - When accessibility logic changes, update ONE module
   - Other modules automatically get updates
   - Easier to debug (single source of truth)

**Cons:**
1. ❌ **Dependency Chain**
   - DIHelper → themeModule → accessibilityModule
   - Creates coupling between modules
   - More complex initialization

2. ❌ **Build Dependency**
   - Must include accessibility module in builds
   - Larger dependency graph
   - Slower build times (minimal impact)

3. ❌ **Over-Engineering for Simple Queries**
   - Only 2 method calls across 2 modules
   - Could be seen as unnecessary abstraction

---

### Option B: Hardcode Accessibility Logic ❌ NOT RECOMMENDED

**Proposed Architecture:**
- Remove accessibility dependency from theme/typography
- Implement font scale/high contrast directly in theme/typography modules
- Each module queries system settings independently

**Pros:**
1. ✅ **Simpler Dependency Graph**
   - No dependency chain
   - Modules are standalone
   - Faster builds (marginally)

2. ✅ **No DI Required**
   - Simpler initialization
   - Less coupling

**Cons:**
1. ❌ **Violates SOLID - Single Responsibility Principle**
   - Theme module would handle accessibility logic
   - Typography module would handle accessibility logic
   - Accessibility module becomes redundant for these features

2. ❌ **Violates DRY**
   - Font scale logic duplicated in Typography module
   - High contrast logic duplicated in Theme module
   - Any changes require updates in multiple places

3. ❌ **Poor Testability**
   - Hard to test without actual system settings
   - Can't mock accessibility behavior
   - Integration tests become harder

4. ❌ **Platform-Specific Code Duplication**
   - iOS font scale detection in Typography module
   - Android font scale detection in Typography module
   - tvOS font scale detection in Typography module
   - Same for high contrast in Theme module

5. ❌ **Maintenance Nightmare**
   - Bug fix in font scale? Update 3 platform implementations
   - New accessibility feature? Update multiple modules
   - Higher risk of inconsistencies

6. ❌ **Violates Separation of Concerns**
   - Theme module should focus on colors/themes
   - Typography module should focus on fonts/text
   - Accessibility is a cross-cutting concern

7. ❌ **Difficult to Extend**
   - Adding new accessibility features requires touching multiple modules
   - Changes ripple through codebase
   - Higher risk of bugs

---

### Option C: Minimal Interface (Hybrid) ⚠️ COMPROMISE

**Proposed Architecture:**
- Create minimal interfaces in theme/typography modules
- Accessibility module implements these interfaces
- Remove direct dependency on full `AccessibilityManager`

**Example:**
```kotlin
// theme/src/commonMain/kotlin/ir/zebraiptv/theme/ThemeAccessibility.kt
interface ThemeAccessibility {
    fun isHighContrastEnabled(): Boolean
}

// theme/src/commonMain/kotlin/ir/zebraiptv/theme/ThemeManagerImpl.kt
class ThemeManagerImpl(
    private val themeAccessibility: ThemeAccessibility  // ← Minimal interface
)

// accessibility/src/commonMain/kotlin/ir/zebraiptv/accessibility/AccessibilityManager.kt
class AccessibilityManagerImpl : AccessibilityManager, ThemeAccessibility {
    override fun isHighContrastEnabled() = /* ... */
}
```

**Pros:**
1. ✅ **Interface Segregation Principle (ISP)**
   - Theme only depends on what it needs
   - Smaller, focused interface

2. ✅ **Loose Coupling**
   - Theme doesn't depend on full AccessibilityManager
   - Can swap implementations easily

**Cons:**
1. ❌ **More Complex**
   - Need to create interfaces for each use case
   - More code to maintain
   - Still has dependency chain

2. ❌ **Over-Engineering**
   - For 2 simple method calls, interface segregation might be overkill
   - Adds complexity without significant benefit

---

## SOLID Principles Analysis

### Single Responsibility Principle (SRP) ✅

**Current (DI Dependency):**
- ✅ Accessibility module: Handles ALL accessibility concerns
- ✅ Theme module: Handles colors/themes, consumes accessibility data
- ✅ Typography module: Handles fonts/text, consumes accessibility data

**Hardcoded:**
- ❌ Theme module: Handles colors/themes AND accessibility logic
- ❌ Typography module: Handles fonts/text AND accessibility logic
- ❌ Violates SRP - modules have multiple responsibilities

### Open/Closed Principle (OCP) ✅

**Current (DI Dependency):**
- ✅ Can extend accessibility features without modifying theme/typography
- ✅ Closed for modification, open for extension

**Hardcoded:**
- ❌ Adding new accessibility features requires modifying theme/typography
- ❌ Violates OCP - must modify existing code

### Liskov Substitution Principle (LSP) ✅

**Current (DI Dependency):**
- ✅ Can substitute mock AccessibilityManager in tests
- ✅ Any implementation of AccessibilityManager works

**Hardcoded:**
- ❌ No abstraction to substitute
- ❌ Can't easily swap implementations

### Interface Segregation Principle (ISP) ⚠️

**Current (DI Dependency):**
- ⚠️ Theme depends on full AccessibilityManager interface
- ⚠️ Only uses 1 method out of many

**Hardcoded:**
- ✅ No interface dependency
- ✅ But loses all benefits of abstraction

### Dependency Inversion Principle (DIP) ✅

**Current (DI Dependency):**
- ✅ Depends on abstraction (AccessibilityManager interface)
- ✅ Not dependent on concrete implementation

**Hardcoded:**
- ❌ Depends directly on system APIs
- ❌ Violates DIP - depends on concrete implementation

---

## Recommendation: Keep Current Architecture ✅

### Why Keep DI Dependency?

1. **SOLID Compliance** ✅
   - Follows all 5 SOLID principles
   - Professional, maintainable architecture

2. **Single Source of Truth** ✅
   - All accessibility logic in one place
   - Easier to maintain and debug

3. **Testability** ✅
   - Easy to test with mocks
   - Isolated unit tests

4. **Extensibility** ✅
   - Easy to add new accessibility features
   - Changes don't ripple through codebase

5. **Platform Support** ✅
   - Platform-specific implementations handled in accessibility module
   - No duplication across platforms

### About DIHelper Including themeModule

**Current State:**
```kotlin
DIHelper.initialize(
    baseUrl = "...",
    accessibilityConfig = ...,
    analyticsProvider = ...
)
```

**Issue:** DIHelper is meant to be a convenience helper for app initialization. Including themeModule is actually appropriate because:
- ✅ Theme is a core infrastructure module (like network, localization)
- ✅ Most apps will need theme
- ✅ DIHelper provides convenient access to managers
- ✅ Reduces boilerplate in app initialization

**However:** If you want to decouple DIHelper from theme, you could:

**Option 1: Remove themeModule from DIHelper**
```kotlin
// App initializes theme separately
startKoin {
    modules(
        networkModule(baseUrl),
        themeModule,  // ← App includes directly
        // ...
    )
}
```

**Option 2: Make themeModule optional**
```kotlin
// DIHelper.kt
fun initialize(
    baseUrl: String,
    includeTheme: Boolean = true,  // ← Make optional
    // ...
) {
    val modules = mutableListOf(
        networkModule(baseUrl),
        // ...
    )
    if (includeTheme) {
        modules.add(themeModule)
    }
    // ...
}
```

**Recommendation:** Keep themeModule in DIHelper because:
- Theme is core infrastructure (like network, localization)
- Most apps need it
- DIHelper is already a convenience helper
- Removing it adds boilerplate without significant benefit

---

## Conclusion

**✅ Keep Current Architecture (DI Dependency)**

The current architecture with DI dependencies is:
- ✅ SOLID compliant
- ✅ Maintainable
- ✅ Testable
- ✅ Extensible
- ✅ Professional

**Don't hardcode accessibility** because:
- ❌ Violates SOLID principles
- ❌ Creates code duplication
- ❌ Harder to maintain
- ❌ Poor testability

**DIHelper including themeModule is fine** because:
- ✅ Theme is core infrastructure
- ✅ Convenience helper reduces boilerplate
- ✅ Most apps need theme anyway

The current architecture is well-designed and follows best practices. The small dependency overhead is worth the benefits of proper separation of concerns and maintainability.
