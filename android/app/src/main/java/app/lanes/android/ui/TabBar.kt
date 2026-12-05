package app.lanes.android.ui

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

class TabSpec(val label: String, val icon: ImageVector)

/**
 * The macOS tab bar, for phones: panel strip with a hairline on top; the active tab is accent with a glowing icon,
 * and a lit edge slides over it — a 2 dp line brightest in the middle, fading to the ends, with a soft glow spilling
 * down onto the tab.
 */
@Composable
fun LanesTabBar(tabs: List<TabSpec>, selected: Int, onSelect: (Int) -> Unit) {
    val pos by animateFloatAsState(selected.toFloat(), spring(dampingRatio = 0.86f, stiffness = Spring.StiffnessMediumLow), label = "tab")
    Column(Modifier.fillMaxWidth().background(Lanes.panel).navigationBarsPadding()) {
        Box(Modifier.fillMaxWidth().height(1.dp).background(Lanes.line))
        Box(Modifier.fillMaxWidth().height(64.dp)) {
            // The lit edge, drawn once and slid between tabs.
            Canvas(Modifier.fillMaxSize()) {
                val w = size.width / tabs.size
                val x = w * pos + 6.dp.toPx()
                val iw = w - 12.dp.toPx()
                val fade = Brush.horizontalGradient(
                    0f to Lanes.accent.copy(alpha = 0f), 0.5f to Lanes.accent, 1f to Lanes.accent.copy(alpha = 0f),
                    startX = x, endX = x + iw,
                )
                // Glow spilling down from the line: soft, round, fading to the sides and downwards.
                drawRect(
                    Brush.radialGradient(listOf(Lanes.accent.copy(alpha = 0.20f), Color.Transparent), Offset(x + iw / 2, 0f), iw * 0.55f),
                    Offset(x, 0f), Size(iw, 40.dp.toPx()),
                )
                // A halo around the line itself, then the line.
                drawRect(fade, Offset(x, 0f), Size(iw, 5.dp.toPx()), alpha = 0.3f)
                drawRect(fade, Offset(x, 0f), Size(iw, 2.dp.toPx()))
            }
            Row(Modifier.fillMaxSize()) {
                tabs.forEachIndexed { i, t -> TabItem(t, i == selected, Modifier.weight(1f)) { onSelect(i) } }
            }
        }
    }
}

@Composable
private fun TabItem(tab: TabSpec, active: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val tint = if (active) Lanes.accent else Lanes.text2
    Column(
        modifier.fillMaxHeight()
            .semantics { selected = active }
            .clickable(remember { MutableInteractionSource() }, indication = null, role = Role.Tab, onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        GlowIcon(tab.icon, tint, active)
        Spacer(Modifier.height(5.dp))
        Text(
            tab.label.uppercase(), color = tint, maxLines = 1, softWrap = false,
            style = CapsStyle.copy(fontSize = 9.5.sp, letterSpacing = 0.9.sp, fontWeight = FontWeight.SemiBold),
        )
    }
}

/** The icon with the accent glow behind it when active, like the macOS tab icons. */
@Composable
private fun GlowIcon(icon: ImageVector, tint: Color, glow: Boolean) {
    Box(contentAlignment = Alignment.Center) {
        if (glow) Icon(icon, null, tint = Lanes.accent.copy(alpha = 0.55f), modifier = Modifier.size(22.dp).blur(6.dp))
        Icon(icon, null, tint = tint, modifier = Modifier.size(22.dp))
    }
}

/** Foldables and tablets: the same look as a rail on the left, the lit edge on the rail's inner side. */
@Composable
fun LanesRail(tabs: List<TabSpec>, selected: Int, onSelect: (Int) -> Unit) {
    val pos by animateFloatAsState(selected.toFloat(), spring(dampingRatio = 0.86f, stiffness = Spring.StiffnessMediumLow), label = "rail")
    Row(Modifier.fillMaxHeight().background(Lanes.panel)) {
        Box(Modifier.width(92.dp).fillMaxHeight().statusBarsPadding().navigationBarsPadding()) {
            val itemH = 76.dp
            Canvas(Modifier.fillMaxSize().padding(top = 72.dp)) {
                val h = itemH.toPx()
                val y = h * pos + 8.dp.toPx()
                val ih = h - 16.dp.toPx()
                drawRect(
                    Brush.horizontalGradient(listOf(Color.Transparent, Lanes.accent.copy(alpha = 0.14f)), size.width - 34.dp.toPx(), size.width),
                    Offset(size.width - 34.dp.toPx(), y), Size(34.dp.toPx(), ih),
                )
                drawRect(
                    Brush.verticalGradient(listOf(Lanes.panel, Color.Transparent, Lanes.panel), y, y + ih),
                    Offset(size.width - 34.dp.toPx(), y), Size(34.dp.toPx(), ih),
                )
                drawRect(
                    Brush.verticalGradient(0f to Lanes.accent.copy(alpha = 0f), 0.5f to Lanes.accent, 1f to Lanes.accent.copy(alpha = 0f), startY = y, endY = y + ih),
                    Offset(size.width - 2.dp.toPx(), y), Size(2.dp.toPx(), ih),
                )
            }
            Column(Modifier.fillMaxWidth().padding(top = 72.dp)) {
                tabs.forEachIndexed { i, t ->
                    TabItem(t, i == selected, Modifier.fillMaxWidth().height(itemH).widthIn(max = 92.dp)) { onSelect(i) }
                }
            }
        }
        Box(Modifier.width(1.dp).fillMaxHeight().background(Lanes.line))
    }
}
