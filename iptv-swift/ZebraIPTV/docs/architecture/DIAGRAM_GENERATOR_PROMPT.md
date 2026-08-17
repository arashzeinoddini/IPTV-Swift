# ZebraIPTV KMP Architecture - AI Diagram Generator Prompt

Use this prompt with AI diagram generators (like Mermaid, Excalidraw AI, or Draw.io AI) to create comprehensive architecture diagrams.

---

## 🎯 Main Architecture Diagram Prompt

```
Create a comprehensive architecture diagram for ZebraIPTV, a Video on Demand (VOD) platform built with Kotlin Multiplatform (KMP). 

PROJECT OVERVIEW:
- Name: ZebraIPTV
- Type: Video on Demand (VOD) Platform
- Tech Stack: Kotlin Multiplatform (KMP)
- Package Namespace: ir.zebraiptv
- Target Platforms: iOS (SwiftUI), Android Mobile (Compose), Android TV (Compose for TV)

ARCHITECTURE STRUCTURE:

1. INFRASTRUCTURE MODULES (Bottom Layer - Foundation):
   - network: HTTP client using Ktor, provides NetworkClient, HttpClientProvider, NetworkError, safeNetworkCall
   - models: Shared data models (Category, Content, Widget, Person, etc.) and API response structures
   - designSystem/spacing: Spacing constants (small, medium, large, etc.)
   - designSystem/typography: Typography system with TextStyle enum (DISPLAY_LARGE, HEADLINE_LARGE, etc.)
   - designSystem/theme: Theme management (colors, dark mode, etc.)
   - localization: Internationalization (i18n) support with LanguageManager
   - accessibility: Accessibility features and settings
   - analytics: Analytics and tracking
   - auth: Authentication module (profiles, tokens, OTP)
   - player: Video player module
   - imagecache: Smart multi-layer image caching (memory + disk cache)

2. FEATURE MODULES (Middle Layer - Business Logic):
   Each feature follows Clean Architecture with these layers:
   - domain/: Business logic (Domain models, Repository interfaces, UseCases)
   - data/: Data layer (API interfaces/implementations, Repository implementations, DTOs, Mappers)
   - viewmodel/: Presentation layer (StateFlow, SharedFlow, ViewModels)
   - router/: Navigation interfaces
   - di/: Dependency injection (Koin modules)
   
   Current Features:
   - features:home: Hom
   ocuث
   claude screen feature with widgets (sliders, carousels, posters, etc.)

3. UMBRELLA MODULE (iOS Integration):
   - shared: Re-exports all KMP modules as single framework for iOS/tvOS
   - Depends on: network, models, features:home, and all other modules
   - Exports everything to iOS as Shared.framework

4. APP MODULES (Top Layer - Platform-Specific UI):
   - iosApp: iOS app (SwiftUI) - Full-featured implementation
   - tvOSApp: tvOS app (SwiftUI) - Full-featured implementation
   - androidMobileApp: Android mobile app (Compose Multiplatform) - Currently Hello World
   - androidTVapp: Android TV app (Compose for TV) - Currently Hello World

DEPENDENCY FLOW (Top to Bottom):
- App Modules → Feature Modules → Infrastructure Modules
- iOS App → shared (umbrella) → Features → Infrastructure
- Android Apps → Features → Infrastructure (direct)
- Features do NOT depend on other Features (use DI/events instead)
- Infrastructure modules do NOT depend on Features or Apps

CLEAN ARCHITECTURE LAYERS (within each Feature):
1. UI Layer (App Modules):
   - SwiftUI views (iOS/tvOS)
   - Compose screens (Android)
   - Observes ViewModels via StateFlow/SharedFlow

2. Presentation Layer (viewmodel/):
   - ViewModels with StateFlow (state) and SharedFlow (events)
   - Converts domain models to UI state
   - Handles user interactions

3. Domain Layer (domain/):
   - UseCases (business logic)
   - Repository interfaces (contracts)
   - Domain models (pure Kotlin data classes)

4. Data Layer (data/):
   - Repository implementations
   - API interfaces and implementations (data/config/)
   - DTOs (data/model/)
   - Mappers (DTO → Domain)

5. Infrastructure Layer:
   - Network (HTTP client)
   - Models (shared data structures)
   - Caching (image cache)

DATA FLOW:
Server (JSON API) → DTOs → Mapper → Domain Models → UseCase → ViewModel → UI

KEY TECHNOLOGIES:
- Kotlin Multiplatform (KMP)
- Ktor (HTTP client)
- Koin (Dependency Injection)
- SwiftUI (iOS/tvOS UI)
- Jetpack Compose (Android UI)
- StateFlow/SharedFlow (State management)
- Kingfisher (iOS image caching)
- Coil (Android image caching, ready for future)

VISUAL REQUIREMENTS:
- Use different colors/shapes for each module type:
  * Infrastructure: Blue rectangles
  * Features: Green rectangles with Clean Architecture layers shown inside
  * Umbrella: Orange/purple rectangle
  * Apps: Yellow/cyan rectangles
- Show dependency arrows pointing downward (Apps → Features → Infrastructure)
- Show Clean Architecture layers within Feature modules as nested boxes
- Show iOS integration path: iosApp → shared → features → infrastructure
- Show Android integration path: androidMobileApp → features → infrastructure (direct)
- Label all arrows with dependency types
- Group related modules visually
- Use clear, readable fonts and adequate spacing

Create a layered, hierarchical diagram showing:
1. Top layer: App modules (iOS, Android Mobile, Android TV, tvOS)
2. Middle layer: Umbrella module (shared) and Feature modules
3. Bottom layer: Infrastructure modules
4. Show dependency arrows flowing downward
5. Show Clean Architecture layers within Feature modules
6. Highlight iOS integration path through umbrella module
```

---

## 🏗️ Module Dependency Diagram Prompt

```
Create a module dependency diagram for ZebraIPTV KMP project showing:

MODULE HIERARCHY:

TOP LEVEL - App Modules:
- iosApp (SwiftUI)
- tvOSApp (SwiftUI)
- androidMobileApp (Compose)
- androidTVapp (Compose for TV)

MIDDLE LEVEL - Umbrella & Features:
- shared (umbrella module for iOS)
- features:home (feature module)

BOTTOM LEVEL - Infrastructure:
- network
- models
- designSystem/spacing
- designSystem/typography
- designSystem/theme
- localization
- accessibility
- analytics
- auth
- player
- imagecache

DEPENDENCY RULES:
- Apps depend on Features (and shared for iOS)
- Features depend on Infrastructure
- shared depends on Features and Infrastructure
- Features do NOT depend on other Features
- Infrastructure does NOT depend on Features or Apps

DEPENDENCY ARROWS:
- iosApp → shared → features:home → network, models
- tvOSApp → shared → features:home → network, models
- androidMobileApp → features:home → network, models
- androidTVapp → features:home → network, models
- features:home → network, models, designSystem modules, localization, accessibility, analytics, auth, player, imagecache
- shared → all Features and Infrastructure modules

Use different colors for:
- App modules: Orange/Yellow
- Umbrella: Purple
- Features: Green
- Infrastructure: Blue

Show vertical hierarchy with arrows pointing downward.
```

---

## 📊 Clean Architecture Layers Diagram Prompt

```
Create a Clean Architecture layers diagram for ZebraIPTV feature modules showing:

LAYER STRUCTURE (Bottom to Top):

1. INFRASTRUCTURE LAYER:
   - Network (HTTP client)
   - Models (DTOs)
   - Image Cache
   - Platform-specific implementations

2. DATA LAYER:
   - API Implementation (data/config/)
   - Repository Implementation (data/repository/)
   - DTOs (data/model/)
   - Mappers (DTO → Domain)

3. DOMAIN LAYER:
   - Domain Models
   - Repository Interfaces
   - UseCases (business logic)

4. PRESENTATION LAYER:
   - ViewModels
   - State (StateFlow)
   - Events (SharedFlow)
   - Errors

5. UI LAYER:
   - SwiftUI Views (iOS/tvOS)
   - Compose Screens (Android)

DATA FLOW:
1. Server sends JSON → DTOs
2. Mapper converts DTOs → Domain Models
3. UseCase processes Domain Models
4. ViewModel exposes StateFlow/SharedFlow
5. UI observes ViewModel

DEPENDENCY INJECTION:
- Koin modules wire dependencies
- All layers use interfaces (not concrete implementations)

Show as concentric circles or layers with:
- Dependency arrows pointing inward (outer layers depend on inner layers)
- Data flow arrows showing request/response path
- Different colors for each layer
- Examples from features:home module
```

---

## 🔄 Data Flow Diagram Prompt

```
Create a data flow diagram showing how data moves through ZebraIPTV app:

SCENARIO: User opens Home screen

FLOW:
1. iOS/Android UI (SwiftUI/Compose)
   - Calls: viewModel.loadHomeWidgets()
   - Observes: viewModel.state (StateFlow)

2. ViewModel (Presentation Layer)
   - Calls: fetchHomeWidgetsUseCase.execute()
   - Updates: _state.update() with new data
   - Emits: events via SharedFlow

3. UseCase (Domain Layer)
   - Calls: repository.getHomeWidgets()
   - Applies: Business logic
   - Returns: Result<HomeData>

4. Repository Implementation (Data Layer)
   - Calls: homeApi.getHomeWidgets()
   - Maps: DTO → Domain using Mapper
   - Returns: Result<HomeData>

5. API Implementation (Data Layer)
   - Makes: HTTP request via HttpClient
   - Uses: safeNetworkCall wrapper
   - Returns: Result<ApiResponse<List<Widget>>>

6. Network Module (Infrastructure)
   - Sends: HTTP GET request
   - Handles: Errors (NetworkError)
   - Returns: Response with JSON

7. Server
   - Returns: JSON response

REVERSE FLOW (Response):
Server → Network → API → Repository → Mapper → Domain → UseCase → ViewModel → UI

ERROR HANDLING:
- NetworkError → Repository → UseCase → ViewModel → UI Error State

Show as flowchart with:
- Rectangles for each component
- Arrows showing data flow direction
- Different colors for request vs response
- Error path in red
- State updates highlighted
```

---

## 📱 Platform-Specific Architecture Prompt

```
Create a platform-specific architecture diagram showing:

iOS APP ARCHITECTURE:
- iosApp (SwiftUI)
  ↓ imports
- shared.framework (umbrella)
  ↓ contains
  ├── features:home
  ├── network
  ├── models
  ├── designSystem/*
  ├── localization
  ├── accessibility
  ├── analytics
  ├── auth
  ├── player
  └── imagecache

ANDROID APP ARCHITECTURE:
- androidMobileApp/androidTVapp (Compose)
  ↓ depends on
  ├── features:home (direct)
  ├── network (direct)
  ├── models (direct)
  └── [all infrastructure modules directly]

KEY DIFFERENCES:
- iOS uses umbrella module (shared.framework)
- Android uses direct module dependencies
- iOS UI: SwiftUI
- Android UI: Compose Multiplatform
- Shared business logic: Kotlin Multiplatform
- Platform-specific: UI and some infrastructure implementations

Show side-by-side comparison with:
- iOS architecture on left
- Android architecture on right
- Highlight shared components (KMP modules)
- Highlight platform-specific components (UI)
- Show how umbrella module simplifies iOS integration
```

---

## 🎨 Visual Style Guidelines

For best results with diagram generators, use these style guidelines:

COLORS:
- Infrastructure modules: Blue (#4A90E2)
- Feature modules: Green (#50C878)
- Umbrella module: Purple (#9B59B6)
- App modules: Orange (#FF6B35)
- Error paths: Red (#E74C3C)
- Success paths: Green (#27AE60)

SHAPES:
- Modules: Rounded rectangles
- Layers: Rectangles with borders
- Processes: Ellipses
- Data stores: Cylinders
- Decisions: Diamonds

LAYOUT:
- Use hierarchical top-to-bottom layout
- Group related modules
- Use adequate spacing (minimum 20px between elements)
- Use consistent sizing (similar modules same size)
- Align elements on grid

LABELS:
- Use clear, concise labels
- Include module names
- Add dependency type labels on arrows
- Use consistent font sizes (titles larger than content)

---

## 📝 Usage Instructions

1. Copy the relevant prompt above
2. Paste into your AI diagram generator:
   - Mermaid Live Editor: https://mermaid.live/
   - Excalidraw: https://excalidraw.com/ (with AI mode)
   - Draw.io: https://app.diagrams.net/ (with AI plugins)
   - Whimsical: https://whimsical.com/ (with AI features)
   - Lucidchart: https://www.lucidchart.com/ (with AI)

3. Adjust colors and styling as needed
4. Export as PNG, SVG, or PDF

---

**Last Updated**: 2025-01-27
**Version**: 1.0
