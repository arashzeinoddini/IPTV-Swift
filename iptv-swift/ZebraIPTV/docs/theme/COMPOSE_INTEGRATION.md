# Compose Theme Integration Example 🎨

This guide shows how to integrate the theme manager with Jetpack Compose for Android.

## ZebraIPTVTheme Composable

Create this in your app module (NOT in the theme infrastructure module):

```kotlin
// androidMobileApp/src/androidMain/kotlin/ui/theme/ZebraIPTVTheme.kt
package ir.zebraiptv.android.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection as ComposeLayoutDirection
import ir.zebraiptv.theme.LayoutDirection
import ir.zebraiptv.theme.ThemeManager
import org.koin.compose.koinInject

/**
 * Main theme wrapper for ZebraIPTV Android app 🎨
 *
 * Observes ThemeManager and applies theme to Material3.
 * Handles dark/light mode and RTL/LTR layout direction.
 */
@Composable
fun ZebraIPTVTheme(
    themeManager: ThemeManager = koinInject(),
    content: @Composable () -> Unit
) {
    val appTheme by themeManager.currentTheme.collectAsState()
    val isSystemDark = isSystemInDarkTheme()
    
    val isDark = appTheme.isDark(isSystemDark)
    
    // Convert our LayoutDirection to Compose's LayoutDirection
    val layoutDirection = when (appTheme.layoutDirection) {
        LayoutDirection.LTR -> ComposeLayoutDirection.Ltr
        LayoutDirection.RTL -> ComposeLayoutDirection.Rtl
    }
    
    // Choose color scheme
    val colorScheme = if (appTheme.useSystemColors) {
        // TODO: Implement Material You dynamic colors
        if (isDark) DarkColorScheme else LightColorScheme
    } else {
        if (isDark) DarkColorScheme else LightColorScheme
    }
    
    CompositionLocalProvider(LocalLayoutDirection provides layoutDirection) {
        MaterialTheme(
            colorScheme = colorScheme,
            typography = ZebraIPTVTypography,
            content = content
        )
    }
}

// ZebraIPTV color schemes
private val DarkColorScheme = darkColorScheme(
    primary = Color(0xFF00BCD4),      // Cyan
    onPrimary = Color(0xFF000000),
    primaryContainer = Color(0xFF006064),
    onPrimaryContainer = Color(0xFFB2EBF2),
    
    secondary = Color(0xFFFF5722),     // Deep Orange
    onSecondary = Color(0xFFFFFFFF),
    secondaryContainer = Color(0xFFBF360C),
    onSecondaryContainer = Color(0xFFFFCCBC),
    
    background = Color(0xFF121212),    // Dark background
    onBackground = Color(0xFFFFFFFF),
    surface = Color(0xFF1E1E1E),
    onSurface = Color(0xFFFFFFFF),
    
    error = Color(0xFFCF6679),
    onError = Color(0xFF000000)
)

private val LightColorScheme = lightColorScheme(
    primary = Color(0xFF00ACC1),      // Cyan
    onPrimary = Color(0xFFFFFFFF),
    primaryContainer = Color(0xFFB2EBF2),
    onPrimaryContainer = Color(0xFF006064),
    
    secondary = Color(0xFFFF7043),    // Deep Orange
    onSecondary = Color(0xFFFFFFFF),
    secondaryContainer = Color(0xFFFFCCBC),
    onSecondaryContainer = Color(0xFFBF360C),
    
    background = Color(0xFFFAFAFA),   // Light background
    onBackground = Color(0xFF000000),
    surface = Color(0xFFFFFFFF),
    onSurface = Color(0xFF000000),
    
    error = Color(0xFFB00020),
    onError = Color(0xFFFFFFFF)
)
```

## Typography

```kotlin
// androidMobileApp/src/androidMain/kotlin/ui/theme/Typography.kt
package ir.zebraiptv.android.ui.theme

import androidx.compose.material3.Typography
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

val ZebraIPTVTypography = Typography(
    displayLarge = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Bold,
        fontSize = 57.sp,
        lineHeight = 64.sp,
        letterSpacing = (-0.25).sp
    ),
    displayMedium = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Bold,
        fontSize = 45.sp,
        lineHeight = 52.sp,
        letterSpacing = 0.sp
    ),
    displaySmall = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Bold,
        fontSize = 36.sp,
        lineHeight = 44.sp,
        letterSpacing = 0.sp
    ),
    headlineLarge = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.SemiBold,
        fontSize = 32.sp,
        lineHeight = 40.sp,
        letterSpacing = 0.sp
    ),
    headlineMedium = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.SemiBold,
        fontSize = 28.sp,
        lineHeight = 36.sp,
        letterSpacing = 0.sp
    ),
    headlineSmall = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.SemiBold,
        fontSize = 24.sp,
        lineHeight = 32.sp,
        letterSpacing = 0.sp
    ),
    titleLarge = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.SemiBold,
        fontSize = 22.sp,
        lineHeight = 28.sp,
        letterSpacing = 0.sp
    ),
    titleMedium = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.SemiBold,
        fontSize = 16.sp,
        lineHeight = 24.sp,
        letterSpacing = 0.15.sp
    ),
    titleSmall = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Medium,
        fontSize = 14.sp,
        lineHeight = 20.sp,
        letterSpacing = 0.1.sp
    ),
    bodyLarge = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Normal,
        fontSize = 16.sp,
        lineHeight = 24.sp,
        letterSpacing = 0.5.sp
    ),
    bodyMedium = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Normal,
        fontSize = 14.sp,
        lineHeight = 20.sp,
        letterSpacing = 0.25.sp
    ),
    bodySmall = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Normal,
        fontSize = 12.sp,
        lineHeight = 16.sp,
        letterSpacing = 0.4.sp
    ),
    labelLarge = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Medium,
        fontSize = 14.sp,
        lineHeight = 20.sp,
        letterSpacing = 0.1.sp
    ),
    labelMedium = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Medium,
        fontSize = 12.sp,
        lineHeight = 16.sp,
        letterSpacing = 0.5.sp
    ),
    labelSmall = TextStyle(
        fontFamily = FontFamily.Default,
        fontWeight = FontWeight.Medium,
        fontSize = 11.sp,
        lineHeight = 16.sp,
        letterSpacing = 0.5.sp
    )
)
```

## Usage in App

```kotlin
// androidMobileApp/src/androidMain/kotlin/MainActivity.kt
package ir.zebraiptv.android

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.lifecycle.lifecycleScope
import ir.zebraiptv.android.ui.theme.ZebraIPTVTheme
import ir.zebraiptv.theme.ThemeManager
import kotlinx.coroutines.launch
import org.koin.android.ext.android.inject

class MainActivity : ComponentActivity() {
    
    private val themeManager: ThemeManager by inject()
    
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        
        setContent {
            ZebraIPTVTheme {
                Surface(
                    modifier = Modifier.fillMaxSize(),
                    color = MaterialTheme.colorScheme.background
                ) {
                    HomeScreen()
                }
            }
        }
    }
}
```

## Theme Toggle Example

```kotlin
@Composable
fun ThemeToggle(themeManager: ThemeManager = koinInject()) {
    val theme by themeManager.currentTheme.collectAsState()
    val scope = rememberCoroutineScope()
    
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(16.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = "Dark Mode",
            style = MaterialTheme.typography.bodyLarge
        )
        
        Switch(
            checked = theme.mode == ThemeMode.DARK,
            onCheckedChange = { isDark ->
                scope.launch {
                    themeManager.setThemeMode(
                        if (isDark) ThemeMode.DARK else ThemeMode.LIGHT
                    )
                }
            }
        )
    }
}
```

## RTL/LTR Toggle Example

```kotlin
@Composable
fun LayoutDirectionToggle(themeManager: ThemeManager = koinInject()) {
    val theme by themeManager.currentTheme.collectAsState()
    val scope = rememberCoroutineScope()
    
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(16.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = "RTL Layout",
            style = MaterialTheme.typography.bodyLarge
        )
        
        Switch(
            checked = theme.layoutDirection == LayoutDirection.RTL,
            onCheckedChange = { isRtl ->
                scope.launch {
                    themeManager.setLayoutDirection(
                        if (isRtl) LayoutDirection.RTL else LayoutDirection.LTR
                    )
                }
            }
        )
    }
}
```

## Testing RTL/LTR

```kotlin
@Composable
fun RTLTestScreen() {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(16.dp)
    ) {
        // This text should flow right-to-left in RTL mode
        Text("Hello World 123")
        
        // This row should reverse in RTL mode
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Text("Start")
            Text("End")
        }
        
        // Button icon placement should switch in RTL
        Button(
            onClick = {},
            modifier = Modifier.fillMaxWidth()
        ) {
            Icon(Icons.Default.ArrowForward, contentDescription = null)
            Spacer(Modifier.width(8.dp))
            Text("Next")
        }
    }
}
```

---

**Last Updated**: 2025-01-27
**Version**: 1.0
