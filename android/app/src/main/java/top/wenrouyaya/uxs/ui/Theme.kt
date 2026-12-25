package top.wenrouyaya.uxs.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// Android 1.0 Alpha: a custom, light "soft glass" palette on top of stock Compose.
// No dynamic system colors: every phone gets the same indigo + mint look, with a dark counterpart.

private val LightColors = lightColorScheme(
    primary = Color(0xFF5265F2),
    onPrimary = Color.White,
    primaryContainer = Color(0xFFE1E6FF),
    onPrimaryContainer = Color(0xFF1B2672),
    secondary = Color(0xFF11A68C),
    onSecondary = Color.White,
    secondaryContainer = Color(0xFFD4F4ED),
    onSecondaryContainer = Color(0xFF073F36),
    tertiary = Color(0xFFF0784B),
    onTertiary = Color.White,
    tertiaryContainer = Color(0xFFFFE4D8),
    onTertiaryContainer = Color(0xFF5A2410),
    background = Color(0xFFF3F5FC),
    onBackground = Color(0xFF161B2C),
    surface = Color(0xFFFFFFFF),
    onSurface = Color(0xFF161B2C),
    surfaceVariant = Color(0xFFE8ECF7),
    onSurfaceVariant = Color(0xFF5B6478),
    outline = Color(0xFFBCC5D9),
    outlineVariant = Color(0xFFDFE5F1),
    error = Color(0xFFD93E4B),
    onError = Color.White,
    errorContainer = Color(0xFFFFE2E4),
    onErrorContainer = Color(0xFF5E1017),
)

private val DarkColors = darkColorScheme(
    primary = Color(0xFF8E9EFF),
    onPrimary = Color(0xFF0D153B),
    primaryContainer = Color(0xFF2B3970),
    onPrimaryContainer = Color(0xFFDDE3FF),
    secondary = Color(0xFF4CD6BA),
    onSecondary = Color(0xFF053B33),
    secondaryContainer = Color(0xFF104D43),
    onSecondaryContainer = Color(0xFFC6F5EC),
    tertiary = Color(0xFFFF9D7A),
    onTertiary = Color(0xFF4C1D0D),
    tertiaryContainer = Color(0xFF5A2D1B),
    onTertiaryContainer = Color(0xFFFFDCCE),
    background = Color(0xFF0B0F19),
    onBackground = Color(0xFFEDF0FA),
    surface = Color(0xFF151B2A),
    onSurface = Color(0xFFEDF0FA),
    surfaceVariant = Color(0xFF20283B),
    onSurfaceVariant = Color(0xFFA9B3C9),
    outline = Color(0xFF3B4963),
    outlineVariant = Color(0xFF253048),
    error = Color(0xFFFF7B84),
    onError = Color(0xFF4A0A12),
    errorContainer = Color(0xFF5C1A22),
    onErrorContainer = Color(0xFFFFDADC),
)

private val UxsTypography: Typography = Typography().let { base ->
    base.copy(
        headlineSmall = base.headlineSmall.copy(fontSize = 28.sp, fontWeight = FontWeight.Bold, letterSpacing = (-0.3).sp),
        titleLarge = base.titleLarge.copy(fontSize = 21.sp, fontWeight = FontWeight.SemiBold),
        titleMedium = base.titleMedium.copy(fontWeight = FontWeight.SemiBold),
        titleSmall = base.titleSmall.copy(fontWeight = FontWeight.SemiBold, letterSpacing = 0.2.sp),
        bodyLarge = base.bodyLarge.copy(lineHeight = 23.sp),
        bodyMedium = base.bodyMedium.copy(lineHeight = 21.sp),
        labelLarge = base.labelLarge.copy(fontWeight = FontWeight.Medium),
        labelMedium = base.labelMedium.copy(fontWeight = FontWeight.Medium),
    )
}

private val UxsShapes = Shapes(
    extraSmall = RoundedCornerShape(14.dp),
    small = RoundedCornerShape(16.dp),
    medium = RoundedCornerShape(22.dp),
    large = RoundedCornerShape(28.dp),
    extraLarge = RoundedCornerShape(32.dp),
)

/** Stock Material 3 components restyled by the 1.0 Alpha palette, type and shapes. */
@Composable
fun UxsTheme(content: @Composable () -> Unit) {
    val scheme = if (isSystemInDarkTheme()) DarkColors else LightColors
    MaterialTheme(colorScheme = scheme, typography = UxsTypography, shapes = UxsShapes) {
        content()
    }
}
