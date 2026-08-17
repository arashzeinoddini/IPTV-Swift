# Coding Standards

This document outlines the coding standards and best practices for the ZebraIPTV project.

## Kotlin Best Practices

### Null Safety

#### Never Use Force Unwrapping (!!)

**Rule:** Always use safe casting and safe call operators instead of force unwrapping.

**Why:** Force unwrapping with `!!` can cause `NullPointerException` at runtime, which crashes the app. Safe alternatives prevent crashes and make code more robust.

**Bad:**
```kotlin
val user = getUser()!!  // Will crash if getUser() returns null
val name = user.name!!

val result = value as String  // Will crash if value is not a String
```

**Good:**
```kotlin
// Use safe call operator (?.)
val user = getUser()
val name = user?.name

// Use let for non-null handling
user?.let {
    println(it.name)
}

// Use if-let pattern
val user = getUser()
if (user != null) {
    println(user.name)
}

// Use guard pattern with early return
val user = getUser() ?: return
println(user.name)

// Use Elvis operator for default values
val name = user?.name ?: "Unknown"

// Use safe cast (as?) instead of unsafe cast (as)
val result = value as? String
val result = value as? String ?: "default"
```

**Exceptions:** Force unwrapping is only acceptable when:
1. You have just null-checked the value in the line immediately above
2. You are in a test and explicitly testing null behavior
3. The value is lateinit and you can guarantee initialization (use with extreme caution)

Even in these cases, prefer safe alternatives when possible.

---

### Code Structure and Complexity

#### Avoid Nested Blocks

**Rule:** Limit nesting depth to maximum 4 levels.

**Why:** Deep nesting makes code harder to read and understand. Flattening nested structures improves readability.

**Bad:**
```kotlin
fun processData(data: List<Item>) {
    for (item in data) {
        if (item.isValid) {
            for (subItem in item.children) {
                if (subItem.isActive) {
                    for (detail in subItem.details) {
                        if (detail.shouldProcess) {
                            // 5 levels deep!
                            processDetail(detail)
                        }
                    }
                }
            }
        }
    }
}
```

**Good:**
```kotlin
fun processData(data: List<Item>) {
    data.filter { it.isValid }
        .flatMap { it.children }
        .filter { it.isActive }
        .flatMap { it.details }
        .filter { it.shouldProcess }
        .forEach { processDetail(it) }
}

// Or with early returns
fun processData(data: List<Item>) {
    for (item in data) {
        if (!item.isValid) continue
        for (subItem in item.children) {
            if (!subItem.isActive) continue
            processSubItem(subItem)
        }
    }
}
```

#### Long Files and Classes

**Rule:**
- Methods should not exceed 60 lines
- Classes should not have more than 15 functions
- Files should be focused and cohesive

**Why:** Long files and classes are hard to understand and maintain. They often violate the Single Responsibility Principle.

**Solution:**
- Extract methods to reduce method length
- Split large classes into smaller, focused classes
- Use composition over inheritance
- Consider extracting inner logic to separate files

#### Messy Functions

**Rule:**
- Maximum 6 parameters per function (7 for constructors)
- Maximum cyclomatic complexity of 15
- Maximum 3 return statements
- Avoid complex conditions (max 4 conditions combined)

**Why:** Functions with many parameters or complex logic are hard to test and understand.

**Bad:**
```kotlin
fun validateUser(
    name: String,
    email: String,
    age: Int,
    country: String,
    phone: String,
    address: String,
    zipCode: String
): Boolean {
    if (name.isEmpty() || email.isEmpty() || !email.contains("@") || age < 18 ||
        country.isEmpty() || phone.isEmpty() || address.isEmpty()) {
        return false
    }
    // Complex logic continues...
    return true
}
```

**Good:**
```kotlin
data class UserRegistration(
    val name: String,
    val email: String,
    val age: Int,
    val contact: ContactInfo
)

data class ContactInfo(
    val country: String,
    val phone: String,
    val address: String
)

fun validateUser(registration: UserRegistration): ValidationResult {
    val nameValid = validateName(registration.name)
    if (!nameValid.isValid) return nameValid

    val emailValid = validateEmail(registration.email)
    if (!emailValid.isValid) return emailValid

    val ageValid = validateAge(registration.age)
    if (!ageValid.isValid) return ageValid

    return ValidationResult.Success
}
```

---

## iOS Performance Standards

### MANDATORY: Main Thread Protection

**Rule:** Main thread is ONLY for UI rendering and user interaction. ALL heavy operations MUST run on background threads.

**Why:** Operations on the main thread block UI rendering, causing lag and dropped frames. This creates a poor user experience.

**See full documentation:** [IOS_PERFORMANCE_RULES.md](./IOS_PERFORMANCE_RULES.md)

**Critical iOS Rules:**

1. **No synchronous operations on main thread**
   - Network requests → background thread
   - Image processing → background thread
   - File I/O → background thread
   - Database operations → background thread

2. **Image loading must be async**
   ```swift
   // ✅ CORRECT
   KFImage.url(url)
       .backgroundDecode()  // MANDATORY
       .setProcessor(DownsamplingImageProcessor(...))  // MANDATORY

   // ❌ WRONG
   KFImage.url(url)
       .loadDiskFileSynchronously()  // NEVER USE
   ```

3. **GPU acceleration for scrollable items**
   ```swift
   // ✅ CORRECT
   struct CardView: View {
       var body: some View {
           VStack { ... }
           .drawingGroup()  // MANDATORY for list items
       }
   }
   ```

4. **Use Lazy containers**
   ```swift
   // ✅ CORRECT
   ScrollView(.horizontal) {
       LazyHStack { ... }  // Lazy = good performance
   }

   // ❌ WRONG
   ScrollView(.horizontal) {
       HStack { ... }  // Not lazy = poor performance
   }
   ```

5. **UI Thread Monitoring MUST be enabled**
   ```swift
   #if DEBUG
   UIThreadMonitor.shared.startMonitoring()
   #endif
   ```

**Performance Targets:**
- Main thread blocking: 0ms (max 16ms)
- Scroll FPS: 60 FPS (min 50 FPS)
- Image load time: < 100ms (max 200ms)
- App memory: < 150MB (max 250MB)

**Violations:** Any code that violates these rules will be rejected in code review.

---

## Design System Standards

### MANDATORY: Use Design System Modules

**Rule:** ALL colors, spacing, and typography MUST come from the design system modules. Never use hardcoded values.

**Why:** Using the design system ensures consistency across all platforms (Android, iOS, tvOS, Web), makes theming possible, and allows for easy updates to the visual design.

**Location:** Design system modules are located in `designSystem/` directory:
- Colors: `designSystem/theme`
- Spacing: `designSystem/spacing`
- Typography: `designSystem/typography`
- Icons: `designSystem/icons`

---

### Colors

**NEVER hardcode color values.** All colors MUST come from design system color objects.

**Bad:**
```kotlin
// ❌ WRONG - Hardcoded colors
val backgroundColor = Color(0xFFFFFFFF)
val textColor = Color(0xFF000000)
val accentColor = "#D32B4E"
```

```swift
// ❌ WRONG - Hardcoded colors
Color(red: 0.83, green: 0.17, blue: 0.31)
Color.init(hex: "#D32B4E")
```

**Good:**
```kotlin
// ✅ CORRECT - Use ColorPalettes and ColorScheme
import ir.zebraiptv.theme.ColorPalettes
import ir.zebraiptv.theme.ColorScheme

val palette = ColorPalettes.ZEBRAIPTV_DEFAULT
val scheme = ColorScheme.defaultLight()
val primaryColor = scheme.primary
```

```swift
// ✅ CORRECT - Use ZebraIPTVTheme.Colors
import Shared

ZebraIPTVTheme.Colors.background
ZebraIPTVTheme.Colors.textPrimary
ZebraIPTVTheme.Colors.accent
```

**Kotlin/Swift Interop:**
- Kotlin: `ColorPalettes.ZEBRAIPTV_DEFAULT`
- Swift: `Shared.ColorPalettes.shared.ZEBRAIPTV_DEFAULT`

---

### Spacing

**NEVER hardcode spacing values.** All padding, margins, gaps, and sizes MUST come from design system spacing objects.

**Bad:**
```kotlin
// ❌ WRONG - Hardcoded spacing
Modifier.padding(16.dp)
Modifier.size(24.dp)
Modifier.height(48.dp)
```

```swift
// ❌ WRONG - Hardcoded spacing
.padding(16)
.frame(width: 24, height: 24)
```

**Good:**
```kotlin
// ✅ CORRECT - Use Spacing, Size, CornerRadius
import ir.zebraiptv.spacing.Spacing
import ir.zebraiptv.spacing.Size
import ir.zebraiptv.spacing.CornerRadius

Modifier.padding(Spacing.medium)
Modifier.size(Size.iconMedium)
RoundedCornerShape(CornerRadius.medium)
```

```swift
// ✅ CORRECT - Use ZebraIPTVSpacing
import Shared

.padding(ZebraIPTVSpacing.medium)
.frame(width: ZebraIPTVSpacing.iconMedium, height: ZebraIPTVSpacing.iconMedium)
```

**Kotlin/Swift Interop:**
- Kotlin: `Spacing.medium`, `Size.iconMedium`, `CornerRadius.medium`
- Swift: `Shared.Spacing.shared.medium`, `Shared.Size.shared.iconMedium`

---

### Typography

**NEVER hardcode text styles.** All font sizes, weights, line heights MUST come from design system typography objects.

**Bad:**
```kotlin
// ❌ WRONG - Hardcoded typography
Text(
    text = "Hello",
    fontSize = 24.sp,
    fontWeight = FontWeight.Bold
)
```

```swift
// ❌ WRONG - Hardcoded typography
Text("Hello")
    .font(.system(size: 24, weight: .bold))
```

**Good:**
```kotlin
// ✅ CORRECT - Use TextStyle
import ir.zebraiptv.typography.TextStyle

Text(
    text = "Headline",
    style = TextStyle.HEADLINE_LARGE.toMaterial3TextStyle()
)
```

```swift
// ✅ CORRECT - Use zebraiptvTypography modifier
import Shared

Text("Headline")
    .zebraiptvTypography(.headlineLarge)
```

**Kotlin/Swift Interop:**
- Kotlin: `TextStyle.HEADLINE_LARGE`
- Swift: `.zebraiptvTypography(.headlineLarge)` (use extension modifier, not direct Shared access)

---

### Icons and Images

**NEVER reference assets directly by name.** All icons and images MUST come from `ZebraIPTVAssets`.

**Bad:**
```kotlin
// ❌ WRONG - Hardcoded asset names
Image(painter = painterResource(id = R.drawable.ic_home), ...)
```

```swift
// ❌ WRONG - Hardcoded asset names
Image("ic_home")
```

**Good:**
```kotlin
// ✅ CORRECT - Use ZebraIPTVAssets
import ir.zebraiptv.icons.ZebraIPTVAssets

val homeIcon = ZebraIPTVAssets.Icons.home
```

```swift
// ✅ CORRECT - Use ZebraIPTVAssets
import Shared

ZebraIPTVIconView(icon: Shared.ZebraIPTVAssets.Icons.shared.home)
```

**Kotlin/Swift Interop:**
- Kotlin: `ZebraIPTVAssets.Icons.home`
- Swift: `Shared.ZebraIPTVAssets.Icons.shared.home`

---

### Design System Violations

**The following practices are FORBIDDEN:**

1. Hardcoded hex colors (e.g., `#FFFFFF`, `Color(0xFFFFFFFF)`)
2. Hardcoded spacing values (e.g., `16.dp`, `padding(16)`)
3. Hardcoded font sizes (e.g., `fontSize = 24.sp`, `.font(.system(size: 24))`)
4. Direct asset references (e.g., `R.drawable.ic_home`, `Image("icon")`)
5. Magic numbers for sizes and dimensions

**Enforcement:**
- Code reviews will reject any hardcoded design values
- Design system objects are the single source of truth

---

## Enforcement

These standards are enforced automatically using [Detekt](https://detekt.dev/) for Kotlin and UIThreadMonitor for iOS.

### Running Detekt

```bash
# Run detekt on all modules
./gradlew detektAll

# Run detekt on specific module
./gradlew detekt

# Generate baseline to ignore existing issues
./gradlew detektBaseline
```

### Detekt Rules Enabled

The following Detekt rules enforce these standards:

**Null Safety:**
- `UnsafeCast` - Prevents force casting with `as`
- `SafeCast` - Encourages use of `as?`
- `UnnecessaryNotNullOperator` - Prevents unnecessary `!!`
- `UnsafeCallOnNullableType` - Prevents unsafe calls

**Code Complexity:**
- `NestedBlockDepth` - Maximum 4 levels of nesting
- `ComplexMethod` - Maximum cyclomatic complexity of 15
- `ComplexCondition` - Maximum 4 conditions combined
- `LongMethod` - Maximum 60 lines per method
- `LongParameterList` - Maximum 6 parameters per function

**Code Structure:**
- `TooManyFunctions` - Maximum 15 functions per class
- `ReturnCount` - Maximum 3 return statements
- `MaxLineLength` - Maximum 120 characters per line

### IDE Integration

Detekt integrates with Android Studio and IntelliJ IDEA:

1. Install the Detekt plugin from the marketplace
2. Configure it to use the project's `detekt.yml`
3. Issues will be highlighted in the editor in real-time

### CI/CD Integration

Detekt runs automatically on all pull requests and will fail the build if violations are found.
