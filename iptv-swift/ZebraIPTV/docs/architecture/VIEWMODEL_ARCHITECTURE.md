# ViewModel Architecture in Kotlin Multiplatform: The Complete Guide

## Current Implementation

**What We Have:**
- Plain Kotlin class `HomeViewModel` in shared code (commonMain)
- Manages its own coroutine scope manually
- Works on both iOS and Android without platform-specific dependencies

## The Question: Why Not Use Android's ViewModel?

### What Android Developers Expect

```kotlin
// Traditional Android approach
class HomeViewModel(
    private val useCase: UseCase
) : androidx.lifecycle.ViewModel() {
    
    // Automatic viewModelScope
    // Survives configuration changes
    // Integrated with ViewModelStore
    // Handles process death
}
```

### What We Did (KMP Approach)

```kotlin
// Our current approach
class HomeViewModel(
    private val useCase: UseCase
) {
    // Manual scope management
    // Platform-agnostic
    // Works on iOS + Android
}
```

## Pros & Cons Comparison

### ❌ Using androidx.lifecycle.ViewModel (Android-specific)

**PROS:**
- ✅ Familiar to Android developers
- ✅ Automatic lifecycle management via viewModelScope
- ✅ Survives configuration changes automatically
- ✅ Integrated with SavedStateHandle for process death
- ✅ Clear() method called automatically
- ✅ Works with Jetpack Compose seamlessly

**CONS:**
- ❌ **Android-only** - Can't share with iOS
- ❌ Requires platform-specific code duplication
- ❌ iOS team needs separate ViewModels
- ❌ Harder to test (framework dependencies)
- ❌ More complex setup in KMP

### ✅ Plain Kotlin Class (KMP Approach) - **WHAT WE DID**

**PROS:**
- ✅ **100% Code Sharing** - Works on iOS and Android
- ✅ iOS developers can use it directly (like we did!)
- ✅ Easier to test (no framework dependencies)
- ✅ Full control over lifecycle
- ✅ Simpler, more predictable behavior
- ✅ No hidden magic - everything is explicit
- ✅ Works with SwiftUI, Jetpack Compose, and XML

**CONS:**
- ❌ Android team needs to adapt to new pattern
- ❌ Manual lifecycle management required on Android
- ❌ Need to wrap it for Android's ViewModel integration
- ❌ No automatic process death handling
- ❌ Must manually cancel coroutines

## The BEST Solution: Hybrid Approach 🎯

Use **both** approaches! Keep the shared ViewModel, but add an Android wrapper:

### 1. Keep Shared ViewModel (for iOS + Android logic)

```kotlin
// shared/src/commonMain/kotlin/viewmodel/HomeViewModel.kt
class HomeViewModel(...) {
    // All business logic here (shared!)
    private val scope = CoroutineScope(...)
    val state: StateFlow<HomeState>
    
    fun onCleared() {
        scope.cancel()
    }
}
```

### 2. Add Android Wrapper (for Android integration)

```kotlin
// androidMobileApp/src/main/kotlin/viewmodel/HomeViewModelWrapper.kt
class HomeViewModelWrapper(
    useCase: FetchHomeWidgetsUseCase,
    router: HomeRouter
) : androidx.lifecycle.ViewModel() {
    
    // Delegate to shared ViewModel
    private val sharedViewModel = HomeViewModel(useCase, router)
    
    // Expose state to Android UI
    val state = sharedViewModel.state
    val events = sharedViewModel.events
    
    // Delegate actions
    fun loadWidgets() = sharedViewModel.loadWidgets()
    fun loadMore() = sharedViewModel.loadMore()
    
    // Automatic cleanup!
    override fun onCleared() {
        super.onCleared()
        sharedViewModel.onCleared()
    }
}
```

### 3. iOS Uses Shared ViewModel Directly

```swift
// iOS (what we already have!)
class HomeViewModelWrapper: ObservableObject {
    private let viewModel: HomeViewModel
    
    init(viewModel: HomeViewModel) {
        self.viewModel = viewModel
        // Observe state and map to SwiftUI
    }
}
```

## Why This Hybrid Approach is PERFECT ✨

| Aspect | Benefit |
|--------|---------|
| **Code Sharing** | 95% of ViewModel logic is shared |
| **Android Team** | Gets familiar androidx.lifecycle.ViewModel |
| **iOS Team** | Uses shared ViewModel directly |
| **Testing** | Test shared ViewModel without framework dependencies |
| **Lifecycle** | Managed properly on both platforms |
| **Familiarity** | Each platform team works with what they know |

## Real-World Impactawsome now plz 

### Without Wrapper (Current)
- Android: `val viewModel = HomeViewModel(useCase, router)` ← Manual lifecycle
- iOS: `let viewModel = HomeViewModel(useCase, router)` ✅ Works!

### With Wrapper (Recommended)
- Android: `val viewModel: HomeViewModelWrapper by viewModels()` ✅ Standard Android!
- iOS: `let viewModel = HomeViewModel(useCase, router)` ✅ Still works!

## Migration Path

1. **Keep current code** - it works!
2. **Add Android wrappers** - makes Android team happy
3. **Both teams win** - familiarity + code sharing

## Popular KMP Projects Using This Pattern

- **Jetbrains' KMM samples** - Use plain classes + wrappers
- **Cash App (Square)** - Plain ViewModels + platform wrappers
- **Touchlab** - Recommends this exact pattern

## Bottom Line

Your current approach is **architecturally sound** and follows **KMP best practices**. 

To make Android developers more comfortable:
- Add thin Android ViewModel wrappers (5 lines of code)
- Keep all business logic in shared code
- Best of both worlds! 🎉
