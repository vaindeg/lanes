package app.lanes.android.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.lanes.android.R

/** The macOS palette (App/Theme.swift), one to one. */
object Lanes {
    val bg = Color(0xFF071012)
    val panel = Color(0xFF0B1517)
    val field = Color(0xFF0E1B1E)
    val line = Color(0xFF17272A)
    val lineStrong = Color(0xFF22383C)
    val accent = Color(0xFF2EE6B6)
    val danger = Color(0xFFFF6B78)
    val warning = Color(0xFFFFA24C)
    val text = Color(0xFFE6EEEC)
    val text2 = Color(0xFF8A9A9A)
    val onAccent = Color(0xFF04130E)
    val cardShape = RoundedCornerShape(10.dp)
    /** Small buttons and tags: cut like the macOS CHECK button. Never capsules. */
    val smallShape = RoundedCornerShape(5.dp)
}

@OptIn(androidx.compose.ui.text.ExperimentalTextApi::class)
private fun variable(res: Int, w: Int) =
    Font(res, FontWeight(w), variationSettings = FontVariation.Settings(FontVariation.weight(w)))

val Montserrat = FontFamily(listOf(400, 500, 600, 700).map { variable(R.font.montserrat, it) })
val Oswald = FontFamily(listOf(400, 500, 600, 700).map { variable(R.font.oswald, it) })

/** Captions in caps with tracking, as on macOS («SERVERS», «KILL SWITCH»). */
val CapsStyle = TextStyle(fontFamily = Montserrat, fontWeight = FontWeight.SemiBold, fontSize = 11.sp, letterSpacing = 1.sp)

@Composable
fun LanesTheme(content: @Composable () -> Unit) {
    val scheme = darkColorScheme(
        primary = Lanes.accent, onPrimary = Lanes.onAccent,
        background = Lanes.bg, onBackground = Lanes.text,
        surface = Lanes.bg, onSurface = Lanes.text,
        surfaceContainer = Lanes.panel, surfaceVariant = Lanes.panel, onSurfaceVariant = Lanes.text2,
        secondaryContainer = Lanes.accent.copy(alpha = 0.14f), onSecondaryContainer = Lanes.accent,
        outline = Lanes.lineStrong, outlineVariant = Lanes.line, error = Lanes.danger,
    )
    val base = MaterialTheme.typography
    val typography = base.copy(
        bodyLarge = base.bodyLarge.copy(fontFamily = Montserrat),
        bodyMedium = base.bodyMedium.copy(fontFamily = Montserrat),
        bodySmall = base.bodySmall.copy(fontFamily = Montserrat),
        labelLarge = base.labelLarge.copy(fontFamily = Montserrat, fontWeight = FontWeight.SemiBold),
        labelMedium = base.labelMedium.copy(fontFamily = Montserrat, fontWeight = FontWeight.SemiBold),
        labelSmall = base.labelSmall.copy(fontFamily = Montserrat, fontWeight = FontWeight.SemiBold),
        titleMedium = base.titleMedium.copy(fontFamily = Montserrat, fontWeight = FontWeight.SemiBold),
        headlineMedium = base.headlineMedium.copy(fontFamily = Oswald, fontWeight = FontWeight.SemiBold, letterSpacing = 1.5.sp),
        displaySmall = base.displaySmall.copy(fontFamily = Oswald, fontWeight = FontWeight.SemiBold, letterSpacing = 2.sp),
    )
    MaterialTheme(colorScheme = scheme, typography = typography, content = content)
}

/** A card: panel, hairline, radius 10. */
@Composable
fun LanesCard(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier.fillMaxWidth()
            .background(Lanes.panel, Lanes.cardShape)
            .border(1.dp, Lanes.line, Lanes.cardShape)
            .padding(16.dp),
        content = content,
    )
}

/** The small outlined button (CHECK style): radius 5, faint fill, thin border, caps. 48 dp touch height. */
@Composable
fun SmallButton(text: String, color: Color = Lanes.accent, onClick: () -> Unit) {
    OutlinedButton(
        onClick = onClick,
        shape = Lanes.smallShape,
        border = BorderStroke(1.dp, color.copy(alpha = 0.35f)),
        colors = ButtonDefaults.outlinedButtonColors(containerColor = color.copy(alpha = 0.06f), contentColor = color),
        modifier = Modifier.heightIn(min = 40.dp),
    ) { Text(text.uppercase(), style = CapsStyle) }
}
