# tvOS App Setup 📺

## Overview

The ZebraIPTV tvOS app is a native Apple TV application that shares business logic with iOS, Android Mobile, and Android TV through Kotlin Multiplatform (KMP).

## Project Structure

```
ZebraIPTV/
├── androidMobileApp/          # Android Mobile (Phone/Tablet)
├── androidTVapp/              # Android TV
├── iosApp/                    # iOS (iPhone/iPad)
├── tvOSApp/                   # Apple TV (tvOS) ⬅️ NEW
│   ├── Configuration/
│   │   └── Config.xcconfig
│   └── tvOSApp/
│       ├── tvOSApp.swift      # App entry point
│       ├── ContentView.swift
│       ├── MainTabView.swift  # Tab-based navigation
│       ├── HomeView.swift     # Home screen with widgets
│       ├── SearchView.swift
│       ├── CategoriesView.swift
│       ├── SettingsView.swift
│       ├── WidgetView.swift   # Widget router
│       ├── MainSliderWidgetView.swift
│       ├── Info.plist
│       └── Common/
│           ├── LanguageManagerWrapper.swift
│           └── Home/
│               └── HomeViewModelWrapper.swift
├── shared/                    # Shared KMP code
├── models/                    # Data models
├── network/                   # API layer
├── theme/                     # Theme management
├── localization/              # Internationalization
└── player/                    # Media player