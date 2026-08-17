# IPTV tvOS App Architecture (KMM)

This document explains the clean architecture implementation using Kotlin Multiplatform Mobile (KMM).

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────┐
│                    Swift (Platform-Specific)                 │
│                                                              │
│  ┌──────────────┐        ┌─────────────────┐               │
│  │   Views      │◄───────│  ViewModels     │               │
│  │  (SwiftUI)   │        │ (UI State Only) │               │
│  └──────────────┘        └────────┬────────┘               │
│                                    │                         │
│                          ┌─────────▼──────────┐             │
│                          │ AuthManagerWrapper │             │
│                          │  (Bridge to KMM)   │             │
│                          └─────────┬──────────┘             │
└────────────────────────────────────┼──────────────────────────┘
                                     │
                          ┌──────────▼───────────┐
                          │   Shared Framework   │
                          │   (Kotlin → Swift)   │
                          └──────────┬───────────┘
┌────────────────────────────────────┼──────────────────────────┐
│                 Kotlin Multiplatform (Shared)                 │
│                                                               │
│  ┌────────────────────────────────────────────────────────┐  │
│  │                  Domain Layer                          │  │
│  │                                                        │  │
│  │  • SendMagicLinkUseCase                              │  │
│  │  • PollMagicLinkUseCase                              │  │
│  │  • SelectProfileUseCase                              │  │
│  │  • LogoutUseCase                                     │  │
│  │  • AuthRepository (interface)                        │  │
│  │  • ProfileRepository (interface)                     │  │
│  └────────────────────────────────────────────────────────┘  │
│                                                               │
│  ┌────────────────────────────────────────────────────────┐  │
│  │                   Data Layer                          │  │
│  │                                                        │  │
│  │  • AuthRepositoryImpl                                 │  │
│  │  • ProfileRepositoryImpl                              │  │
│  │  • API DTOs / Models                                  │  │
│  │  • Ktor HTTP Client                                   │  │
│  └────────────────────────────────────────────────────────┘  │
│                                                               │
│  ┌────────────────────────────────────────────────────────┐  │
│  │                  State Management                      │  │
│  │                                                        │  │
│  │  • AuthStateManager (Kotlin StateFlow)                │  │
│  │  • AuthState (sealed class)                           │  │
│  └────────────────────────────────────────────────────────┘  │
└───────────────────────────────────────────────────────────────┘
```

## File Organization

### Kotlin Shared Module (`/auth`)

```
auth/src/
├── commonMain/kotlin/ir/zebraiptv/
│   ├── domain/
│   │   ├── AuthRepository.kt              # Repository interface
│   │   ├── ProfileRepository.kt           # Repository interface
│   │   ├── SendMagicLinkUseCase.kt       # Business logic
│   │   ├── PollMagicLinkUseCase.kt       # Business logic
│   │   ├── SelectProfileUseCase.kt       # Business logic
│   │   └── LogoutUseCase.kt              # Business logic
│   │
│   ├── data/
│   │   ├── repository/
│   │   │   ├── AuthRepositoryImpl.kt     # Repository implementation
│   │   │   └── ProfileRepositoryImpl.kt  # Repository implementation
│   │   └── dto/
│   │       └── AuthResponse.kt           # API models
│   │
│   ├── models/
│   │   ├── AuthResult.kt                 # Domain models
│   │   ├── User.kt
│   │   ├── Profile.kt
│   │   ├── Token.kt
│   │   ├── MagicLinkModels.kt
│   │   └── AuthState.kt
│   │
│   ├── state/
│   │   └── AuthStateManager.kt           # State management
│   │
│   └── di/
│       └── AuthModule.kt                 # Dependency injection
│
├── appleMain/kotlin/                      # iOS/tvOS specific
│   ├── session/
│   │   └── SecureStorage.ios.kt          # Keychain wrapper
│   └── di/
│       └── AuthModule.ios.kt             # Platform DI
│
└── androidMain/kotlin/                    # Android specific
    └── ...
```

### Swift Platform Code (`/appleApp`)

```
appleApp-tvOS/
├── Views/
│   ├── Onboarding/
│   │   └── Intro/
│   │       └── IntroView.swift           # SwiftUI View
│   └── Components/
│       ├── CustomButton.swift            # UI Component
│       └── CustomTextField.swift         # UI Component
│
├── ViewModels/
│   └── IntroViewModel.swift              # UI State Management
│
└── Managers/
    └── AuthManagerWrapper.swift          # Bridge to Kotlin
```

## Data Flow Example: Magic Link Authentication

### 1. User enters email in UI

**IntroView.swift** (SwiftUI View)
```swift
CustomTextField(
    placeholder: "Email address",
    text: $viewModel.email
)

CustomButton(
    title: "Send Magic Link",
    action: { Task { await viewModel.sendMagicLink() } }
)
```

### 2. ViewModel delegates to Kotlin

**IntroViewModel.swift** (Swift ViewModel)
```swift
func sendMagicLink() async {
    // Delegates to AuthManagerWrapper (bridge to Kotlin)
    let response = try await authManager.sendMagicLink(email: email)
}
```

### 3. Bridge calls Kotlin Use Case

**AuthManagerWrapper.swift** (Swift → Kotlin Bridge)
```swift
func sendMagicLink(email: String) async throws -> SendMagicLinkResponse {
    // Calls Kotlin SendMagicLinkUseCase via Shared framework
    let result = try await sendMagicLinkUseCase.invoke(email: email)
}
```

### 4. Use Case executes business logic

**SendMagicLinkUseCase.kt** (Kotlin)
```kotlin
suspend operator fun invoke(email: String): Result<MagicLinkResponse> {
    // Validates email (business logic in Kotlin)
    if (!isValidEmail(email)) {
        return Result.failure(IllegalArgumentException("Invalid email"))
    }

    // Delegates to repository
    return authRepository.sendMagicLink(email)
}
```

### 5. Repository calls API

**AuthRepositoryImpl.kt** (Kotlin)
```kotlin
override suspend fun sendMagicLink(email: String): Result<MagicLinkResponse> {
    return try {
        val response = apiClient.post("/auth/magic-link") {
            setBody(MagicLinkRequest(email))
        }
        Result.success(response.body())
    } catch (e: Exception) {
        Result.failure(e)
    }
}
```

## Why This Architecture?

### ✅ Shared Business Logic (Kotlin)
- **Use Cases**: Email validation, token polling logic, authentication flow
- **Repository Interfaces**: Define data contracts
- **Domain Models**: AuthResult, User, Profile, Token
- **State Management**: AuthStateManager with Kotlin StateFlow

**Benefit**: Write once, works on iOS, tvOS, Android, and Web

### ✅ Platform-Specific UI (Swift)
- **Views**: SwiftUI for native iOS/tvOS experience
- **ViewModels**: SwiftUI-specific with @Published/@StateObject
- **UI Components**: CustomButton, CustomTextField with tvOS focus
- **Platform APIs**: Keychain, URLSession (if needed)

**Benefit**: Native UI performance and platform features

### ✅ Easy API Switching
- Mock repository for development without backend
- Real repository implementation when APIs are ready
- Switch by changing one line in DI configuration

**Benefit**: Development doesn't block on backend

### ✅ Testability
- Each layer tested independently
- Mock implementations for testing
- Use cases tested once in Kotlin, work everywhere

**Benefit**: Fewer tests, better coverage

## Current Implementation Status

✅ **Kotlin Shared Module (auth)**
- All use cases implemented
- Repository pattern implemented
- State management with AuthStateManager
- Platform-specific secure storage (Keychain for iOS/tvOS)

✅ **Swift Platform Code**
- AuthManagerWrapper bridges to Kotlin
- IntroViewModel uses Kotlin via wrapper
- SwiftUI views for native UI
- Custom UI components (CustomButton, CustomTextField)

✅ **Dependency Injection**
- Koin for Kotlin DI
- DIHelper for Swift access to Kotlin dependencies

## How to Add New Features

### Adding a new authentication feature:

1. **Define Use Case in Kotlin** (`auth/src/commonMain/kotlin/domain/`)
   ```kotlin
   class NewFeatureUseCase(private val authRepository: AuthRepository) {
       suspend operator fun invoke(...): Result<...> {
           // Business logic here
       }
   }
   ```

2. **Add to Repository Interface** (if new API needed)
   ```kotlin
   interface AuthRepository {
       suspend fun newApiCall(...): Result<...>
   }
   ```

3. **Implement in Repository** (`auth/src/commonMain/kotlin/data/repository/`)
   ```kotlin
   override suspend fun newApiCall(...): Result<...> {
       // API call implementation
   }
   ```

4. **Expose via DI** (`auth/src/commonMain/kotlin/di/AuthModule.kt`)
   ```kotlin
   single { NewFeatureUseCase(get()) }
   ```

5. **Add to AuthManagerWrapper** (Swift bridge)
   ```swift
   func newFeature(...) async throws -> ... {
       let useCase = try DIHelper.shared.getNewFeatureUseCase()
       return try await useCase.invoke(...)
   }
   ```

6. **Use in ViewModel**
   ```swift
   func handleNewFeature() async {
       try await authManager.newFeature(...)
   }
   ```

All business logic stays in Kotlin, works across all platforms!

## Dependencies

### Kotlin Shared Module
- Kotlin Multiplatform
- Kotlinx Coroutines (async/await)
- Kotlinx Serialization (JSON)
- Ktor Client (HTTP)
- Koin (Dependency Injection)

### Swift Platform
- SwiftUI (UI framework)
- Shared framework (compiled from Kotlin)

## Building the Project

### Build Kotlin Framework for iOS/tvOS
```bash
cd /path/to/auth
./gradlew :auth:linkDebugFrameworkIosSimulatorArm64
./gradlew :auth:linkDebugFrameworkTvosSimulatorArm64
```

### Build tvOS App
```bash
cd /path/to/appleApp
xcodebuild -project appleApp.xcodeproj -target appleApp-tvOS -configuration Debug
```

## Key Principles

1. **Business Logic in Kotlin**: All validation, business rules, data transformation
2. **UI in Swift**: Native platform UI with SwiftUI
3. **Bridge Pattern**: AuthManagerWrapper translates between Swift and Kotlin
4. **Protocol-Oriented**: Repository interfaces allow easy mocking/testing
5. **Unidirectional Data Flow**: View → ViewModel → UseCase → Repository → API
6. **Separation of Concerns**: Each layer has single responsibility

---

**Remember**: When you need to add business logic, ask yourself:
- "Will Android need this too?" → Put it in Kotlin
- "Is this UI-specific?" → Keep it in Swift
- "Is this platform API access?" → Platform-specific implementation
