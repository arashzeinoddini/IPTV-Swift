# Detekt - Static Code Analysis Guide

This guide explains how to use Detekt for automated code quality checks in the ZebraIPTV project.

## What is Detekt?

Detekt is a static code analysis tool for Kotlin that helps maintain code quality by detecting:
- Code smells
- Complex code
- Potential bugs
- Style violations
- Best practice violations

## Running Detekt

### Command Line

```bash
# Run detekt on all modules
./gradlew detektAll

# Run detekt with automatic fixes (where possible)
./gradlew detekt --auto-correct

# Generate a baseline to ignore existing issues
./gradlew detektBaseline
```

### IDE Integration

1. **Install Detekt Plugin:**
   - Open Android Studio/IntelliJ IDEA
   - Go to `Settings > Plugins`
   - Search for "Detekt"
   - Install and restart IDE

2. **Configure Plugin:**
   - Go to `Settings > Tools > Detekt`
   - Set configuration file to: `<project-root>/detekt.yml`
   - Enable "Run detekt on the fly"

3. **View Issues:**
   - Issues will be highlighted in the editor
   - Check the "Detekt" tool window for a summary

## Rules Enforced

### Null Safety
- **UnsafeCast**: Never use `as` for casting, use `as?` instead
- **UnsafeCallOnNullableType**: Avoid using `!!`
- **UnnecessaryNotNullOperator**: Remove unnecessary `!!`

### Code Complexity
- **NestedBlockDepth**: Maximum 4 levels of nesting
- **ComplexMethod**: Maximum cyclomatic complexity of 15
- **ComplexCondition**: Maximum 4 conditions combined
- **LongMethod**: Maximum 60 lines per method
- **LongParameterList**: Maximum 6 parameters (7 for constructors)

### Code Structure
- **TooManyFunctions**: Maximum 15 functions per class
- **ReturnCount**: Maximum 3 return statements
- **MaxLineLength**: Maximum 120 characters per line

## Suppressing Issues

Sometimes you need to suppress a specific issue. Use `@Suppress` annotation:

```kotlin
@Suppress("ComplexMethod")
fun complexLegacyMethod() {
    // Complex logic that can't be easily refactored
}

@Suppress("MagicNumber")
val TIMEOUT = 5000 // milliseconds
```

**Important:** Only suppress issues when absolutely necessary and document why.

## Baseline File

The baseline file (`detekt-baseline.xml`) contains issues from existing code that are ignored.
This allows you to:
- Start using Detekt without fixing all existing issues
- Focus on preventing new issues
- Gradually fix old issues

**Do not commit the baseline file to git** (it's in `.gitignore`).

## CI/CD Integration

Detekt runs automatically in CI/CD:

```bash
# In your CI pipeline
./gradlew detektAll
```

The build will fail if any issues are found (that aren't in the baseline).

## Common Issues and Solutions

### Issue: "Nested block depth exceeded"
**Solution:** Extract nested logic into separate functions or use functional approaches.

**Before:**
```kotlin
for (item in items) {
    if (item.isValid) {
        for (child in item.children) {
            if (child.isActive) {
                // Too nested!
            }
        }
    }
}
```

**After:**
```kotlin
items.filter { it.isValid }
    .flatMap { it.children }
    .filter { it.isActive }
    .forEach { processChild(it) }
```

### Issue: "Long parameter list"
**Solution:** Group related parameters into data classes.

**Before:**
```kotlin
fun createUser(name: String, email: String, age: Int,
               country: String, city: String, phone: String)
```

**After:**
```kotlin
data class UserInfo(val name: String, val email: String, val age: Int)
data class ContactInfo(val country: String, val city: String, val phone: String)

fun createUser(userInfo: UserInfo, contactInfo: ContactInfo)
```

### Issue: "Unsafe cast"
**Solution:** Use safe cast with null handling.

**Before:**
```kotlin
val user = obj as User
val name = user.name
```

**After:**
```kotlin
val user = obj as? User ?: return
val name = user.name

// Or
val name = (obj as? User)?.name
```

### Issue: "Complex method"
**Solution:** Break down into smaller functions.

**Before:**
```kotlin
fun processOrder(order: Order): Result {
    // 50 lines of complex logic
}
```

**After:**
```kotlin
fun processOrder(order: Order): Result {
    val validated = validateOrder(order) ?: return Result.Invalid
    val processed = processPayment(validated) ?: return Result.PaymentFailed
    return finalizeOrder(processed)
}

private fun validateOrder(order: Order): ValidatedOrder? { /* ... */ }
private fun processPayment(order: ValidatedOrder): ProcessedOrder? { /* ... */ }
private fun finalizeOrder(order: ProcessedOrder): Result { /* ... */ }
```

## Best Practices

1. **Run Detekt Before Committing:**
   ```bash
   ./gradlew detektAll
   ```

2. **Fix Issues Immediately:**
   - Don't let issues accumulate
   - Fix issues as you write code

3. **Review Detekt Reports:**
   - Check generated reports in `build/reports/detekt/`
   - Understand why rules are triggered

4. **Educate Team:**
   - Share this guide with team members
   - Discuss complex issues in code reviews

5. **Keep Configuration Updated:**
   - Review `detekt.yml` periodically
   - Adjust thresholds if needed

## Resources

- [Detekt Documentation](https://detekt.dev/)
- [Detekt Rules](https://detekt.dev/docs/rules/complexity)
- [ZebraIPTV Coding Standards](./CODING_STANDARDS.md)
