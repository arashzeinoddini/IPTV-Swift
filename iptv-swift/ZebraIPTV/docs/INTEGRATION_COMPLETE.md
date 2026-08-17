# Theme & Localization Integration Guide 🎨🌍

Complete integration guide for Theme Manager + Localization system in your ZebraIPTV app.

## Overview

This guide shows how to integrate both systems together for a complete multilingual, themable app with automatic RTL/LTR handling.

## What You're Integrating

1. **Theme Manager** 🎨
   - Dark/Light/System theme modes
   - RTL/LTR layout direction
   - Custom color palettes (future)
   - System colors support

2. **Localization** 🌍
   - Centralized string resources
   - Multi-language support (Persian, English)
   - Language switching
   - Type-safe string keys

3. **Integration** 🔗
   - Language changes → Auto RTL/LTR updates
   - Persistent preferences
   - Reactive UI updates

## Complete Android Setup

### 1. Application Class

```kotlin
package ir.zebraiptv.android

import android.app.Application
import androidx.lifecycle.lifecycleScope
import ir.zebraiptv.localization.LanguageManager
import ir.zebraiptv.localization.di.androidLocalizationModule
import ir.zebraiptv.localization.di.initializeLanguage
import ir.zebraiptv.localization.di.localizationModule
import ir.zebraiptv.localization.di.observeLanguageChanges
import ir.zebraiptv.theme.ThemeManager
import ir.zebraiptv.theme.di.androidThemeModule
import ir.zebraiptv.theme.di.initializeTheme
import ir.zebraiptv.theme.di.themeModule
import kotlinx.coroutines.launch
import org.koin.android.ext.android.get
import org.koin.android.ext.koin.androidContext
import org.koin.core.context.startKoin

class ZebraIPTVApp : Application() {
    override fun onCreate() {
        super.onCreate()

        // Initialize Koin DI
        startKoin {
            androidContext(this@ZebraIPTVApp)
            modules(
                // Infrastructure modules
                networkModule,
                
                // Theme modules
                androidThemeModule,
                themeModule,
                
                // Localization modules
                androidLocalizationModule,
                localizationModule,
                
                // Feature modules
                homeModule,
                // ... other feature modules
            )
        }

        // Initialize systems
        lifecycleScope.launch {
            val languageManager = get<LanguageManager>()
            val themeManager = get<ThemeManager>()

            // Initialize both managers
            languageManager.initializeLanguage()
            themeManager.initializeTheme()

            // Wire them together: language changes → RTL/LTR updates
            observeLanguageChanges(
                languageManager = languageManager,
                scope = lifecycleScope
            ) { language ->
                themeManager.updateForLanguage(language.code)
            }
        }
    }
}
```

### 2. Main Activity

```kotlin
package ir.zebraiptv.android

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import ir.zebraiptv.android.ui.theme.ZebraIPTVTheme
import ir.zebraiptv.localization.LanguageManager
import org.koin.android.ext.android.inject

class MainActivity : ComponentActivity() {

    private val languageManager: LanguageManager by inject()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        setContent {
            ZebraIPTVTheme {
                Surface(
                    modifier = Modifier.fillMaxSize(),
                    color = MaterialTheme.colorScheme.background
                ) {
                    AppNavigation()
                }
            }
        }
    }
}
```

### 3. Theme Composable (with Localization)

```kotlin
package ir.zebraiptv.android.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection as ComposeLayoutDirection
import ir.zebraiptv.localization.LanguageManager
import ir.zebraiptv.theme.LayoutDirection
import ir.zebraiptv.theme.ThemeManager
import org.koin.compose.koinInject

@Composable
fun ZebraIPTVTheme(
    themeManager: ThemeManager = koinInject(),
    languageManager: LanguageManager = koinInject(),
    content: @Composable () -> Unit
) {
    val appTheme by themeManager.currentTheme.collectAsState()
    val currentLanguage by languageManager.currentLanguage.collectAsState()
    val isSystemDark = isSystemInDarkTheme()

    val isDark = appTheme.isDark(isSystemDark)

    // Layout direction from theme (which is synced with language)
    val layoutDirection = when (appTheme.layoutDirection) {
        LayoutDirection.LTR -> ComposeLayoutDirection.Ltr
        LayoutDirection.RTL -> ComposeLayoutDirection.Rtl
    }

    // Choose color scheme
    val colorScheme = if (isDark) DarkColorScheme else LightColorScheme

    CompositionLocalProvider(LocalLayoutDirection provides layoutDirection) {
        MaterialTheme(
            colorScheme = colorScheme,
            typography = ZebraIPTVTypography,
            content = content
        )
    }
}
```

### 4. Settings Screen Example

```kotlin
package ir.zebraiptv.android.ui.settings

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewModelScope
import ir.zebraiptv.localization.Language
import ir.zebraiptv.localization.LanguageManager
import ir.zebraiptv.localization.StringKey
import ir.zebraiptv.theme.ThemeManager
import ir.zebraiptv.theme.ThemeMode
import kotlinx.coroutines.launch
import org.koin.compose.koinInject

@Composable
fun SettingsScreen(
    themeManager: ThemeManager = koinInject(),
    languageManager: LanguageManager = koinInject()
) {
    val currentTheme by themeManager.currentTheme.collectAsState()
    val currentLanguage by languageManager.currentLanguage.collectAsState()
    val scope = rememberCoroutineScope()

    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(16.dp)
    ) {
        // Title
        Text(
            text = languageManager.getString(StringKey.Settings.Title),
            style = MaterialTheme.typography.headlineMedium
        )

        Spacer(Modifier.height(24.dp))

        // Language Section
        Text(
            text = languageManager.getString(StringKey.Settings.Language),
            style = MaterialTheme.typography.titleMedium
        )

        Spacer(Modifier.height(8.dp))

        Language.entries.forEach { language ->
            LanguageOption(
                language = language,
                isSelected = currentLanguage == language,
                onClick = {
                    scope.launch {
                        languageManager.setLanguage(language)
                    }
                }
            )
        }

        Spacer(Modifier.height(24.dp))

        // Theme Section
        Text(
            text = languageManager.getString(StringKey.Settings.Theme),
            style = MaterialTheme.typography.titleMedium
        )

        Spacer(Modifier.height(8.dp))

        ThemeOption(
            label = languageManager.getString(StringKey.Settings.ThemeLight),
            isSelected = currentTheme.mode == ThemeMode.LIGHT,
            onClick = {
                scope.launch {
                    themeManager.setThemeMode(ThemeMode.LIGHT)
                }
            }
        )

        ThemeOption(
            label = languageManager.getString(StringKey.Settings.ThemeDark),
            isSelected = currentTheme.mode == ThemeMode.DARK,
            onClick = {
                scope.launch {
                    themeManager.setThemeMode(ThemeMode.DARK)
                }
            }
        )

        ThemeOption(
            label = languageManager.getString(StringKey.Settings.ThemeSystem),
            isSelected = currentTheme.mode == ThemeMode.SYSTEM,
            onClick = {
                scope.launch {
                    themeManager.setThemeMode(ThemeMode.SYSTEM)
                }
            }
        )
    }
}

@Composable
private fun LanguageOption(
    language: Language,
    isSelected: Boolean,
    onClick: () -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        RadioButton(
            selected = isSelected,
            onClick = null
        )
        Spacer(Modifier.width(12.dp))
        Column {
            Text(
                text = language.nativeName,
                style = MaterialTheme.typography.bodyLarge
            )
            Text(
                text = language.displayName,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

@Composable
private fun ThemeOption(
    label: String,
    isSelected: Boolean,
    onClick: () -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        RadioButton(
            selected = isSelected,
            onClick = null
        )
        Spacer(Modifier.width(12.dp))
        Text(
            text = label,
            style = MaterialTheme.typography.bodyLarge
        )
    }
}
```

### 5. Using Strings in ViewModels

```kotlin
package ir.zebraiptv.features.home.viewmodel

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ir.zebraiptv.localization.LanguageManager
import ir.zebraiptv.localization.StringKey
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.launch

class HomeViewModel(
    private val fetchHomeWidgetsUseCase: FetchHomeWidgetsUseCase,
    private val languageManager: LanguageManager,
    private val router: HomeRouter
) : ViewModel() {

    private val _state = MutableStateFlow(HomeState.initial())
    val state: StateFlow<HomeState> = _state.asStateFlow()

    private val _events = MutableSharedFlow<HomeEvent>()
    val events: SharedFlow<HomeEvent> = _events.asSharedFlow()

    init {
        loadHomeWidgets()
    }

    fun loadHomeWidgets() {
        viewModelScope.launch {
            _state.update { it.copy(isLoading = true) }

            fetchHomeWidgetsUseCase.execute()
                .onSuccess { homeData ->
                    _state.update {
                        it.copy(
                            isLoading = false,
                            widgets = homeData.widgets
                        )
                    }
                }
                .onFailure { error ->
                    _state.update { it.copy(isLoading = false) }
                    
                    // Use localized error message
                    val errorMessage = languageManager.getString(
                        StringKey.Home.ErrorLoadingContent
                    )
                    _events.emit(HomeEvent.ShowError(errorMessage))
                }
        }
    }

    fun getTitle(): String {
        return languageManager.getString(StringKey.Home.Title)
    }

    fun getWelcomeMessage(): String {
        return languageManager.getString(StringKey.Home.Welcome)
    }
}
```

## iOS Setup

### SwiftUI Integration

```swift
import SwiftUI
import Shared

struct ContentView: View {
    @StateObject private var themeObserver = ThemeObserver()
    @StateObject private var languageObserver = LanguageObserver()
    
    var body: some View {
        YourAppContent()
            .preferredColorScheme(themeObserver.colorScheme)
            .environment(\.layoutDirection, themeObserver.layoutDirection)
    }
}

class ThemeObserver: ObservableObject {
    @Published var colorScheme: ColorScheme? = .dark
    @Published var layoutDirection: LayoutDirection = .rightToLeft
    
    private let themeManager: ThemeManager
    private let languageManager: LanguageManager
    
    init() {
        themeManager = KoinKt.get(objCClass: ThemeManager.self) as! ThemeManager
        languageManager = KoinKt.get(objCClass: LanguageManager.self) as! LanguageManager
        
        // Initialize
        Task {
            try? await LocalizationModuleKt.initializeLanguage(languageManager)
            try? await ThemeModuleKt.initializeTheme(themeManager)
            
            // Wire them together
            LocalizationThemeIntegrationKt.observeLanguageChanges(
                languageManager: languageManager,
                scope: ..., // Your scope
                onLanguageChanged: { [weak self] language in
                    try? await self?.themeManager.updateForLanguage(languageCode: language.code)
                }
            )
        }
        
        // Observe theme
        themeManager.currentTheme.collect { [weak self] theme in
            self?.updateTheme(theme)
        } onCancel: {}
    }
    
    private func updateTheme(_ theme: AppTheme) {
        DispatchQueue.main.async {
            // Update color scheme
            switch theme.mode {
            case .system:
                self.colorScheme = nil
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

## Summary

✅ **Theme Manager**: Dark mode by default, RTL/LTR support  
✅ **Localization**: Centralized strings, Persian by default  
✅ **Integration**: Language changes auto-update layout direction  
✅ **Cross-platform**: Works on Android Mobile, Android TV, iOS  
✅ **Reactive**: All UI updates automatically  
✅ **Persistent**: User preferences saved  

---

**Last Updated**: 2025-01-27  
**Version**: 1.0  
**Maintained By**: ZebraIPTV Development Team
