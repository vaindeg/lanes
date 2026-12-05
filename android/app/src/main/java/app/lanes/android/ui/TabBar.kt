package app.lanes.android.ui

import android.graphics.BlurMaskFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Shader
import androidx.compose.ui.draw.BlurredEdgeTreatment
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

class TabSpec(val label: String, val icon: LineIcon)

/**
 * The macOS tab bar, for phones: panel strip with a hairline on top; the active tab is accent with a glowing icon,
 * and the lit edge (see [drawLitEdge]) slides over it.
 */
@Composable
fun LanesTabBar(tabs: List<TabSpec>, selected: Int, onSelect: (Int) -> Unit) {
    val pos by animateFloatAsState(selected.toFloat(), spring(dampingRatio = 0.86f, stiffness = Spring.StiffnessMediumLow), label = "tab")
    val paints = remember { EdgePaints() }
    Column(Modifier.fillMaxWidth().background(Lanes.panel).navigationBarsPadding()) {
        Box(Modifier.fillMaxWidth().height(1.dp).background(Lanes.line))
        Box(Modifier.fillMaxWidth().height(58.dp)) {
            Row(Modifier.fillMaxSize()) {
                tabs.forEachIndexed { i, t -> TabItem(t, i == selected, Modifier.weight(1f)) { onSelect(i) } }
            }
            // Drawn over the tabs, as on macOS (the indicator is an overlay on the active item).
            Canvas(Modifier.fillMaxSize()) {
                val w = size.width / tabs.size
                val inset = 6.dp.toPx()
                drawIntoCanvas { drawLitEdge(it.nativeCanvas, paints, w * pos + inset, w - inset * 2, horizontal = true) }
            }
        }
    }
}

/** Reused paints for the lit edge, all dithered so the faint gradients don't band. */
private class EdgePaints {
    val glow = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG)
    val mask = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG).apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN) }
    val shadow = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG)
    val line = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG)
    val path = Path()
    var blurPx = -1f
}

private fun accent(alpha: Float): Int {
    val c = Lanes.accent.toArgb()
    return (Math.round(alpha * 255) shl 24) or (c and 0xFFFFFF)
}

/**
 * The macOS TabIndicator, drawn the same way:
 * - a 30 dp glow under the edge, accent 14 % fading to nothing downwards, and masked so it also fades to both sides;
 * - a 2 dp line, brightest in the middle and fading out to the ends, here also tapering to a point;
 * - the line's shadow: accent 70 %, blur radius 4 dp.
 * [start] and [length] run along the edge; [horizontal] = top edge of a bottom bar, else the right edge of a rail.
 */
private fun DrawScope.drawLitEdge(c: android.graphics.Canvas, p: EdgePaints, start: Float, length: Float, horizontal: Boolean) {
    if (length <= 0f) return
    val glowDepth = 30.dp.toPx()
    val thick = 2.dp.toPx()
    val blur = 4.dp.toPx()
    val end = start + length
    val fadeColors = intArrayOf(accent(0f), accent(1f), accent(0f))
    val stops = floatArrayOf(0f, 0.5f, 1f)

    c.save()
    if (!horizontal) {
        // Draw the vertical edge as the horizontal one, turned: along = y, depth runs leftwards from the right edge.
        c.translate(size.width, 0f)
        c.rotate(90f)
    }
    // Glow: vertical fade, then multiplied by a horizontal clear–opaque–clear mask.
    val layer = c.saveLayer(start, 0f, end, glowDepth, null)
    p.glow.shader = LinearGradient(0f, 0f, 0f, glowDepth, accent(0.14f), accent(0f), Shader.TileMode.CLAMP)
    c.drawRect(start, 0f, end, glowDepth, p.glow)
    p.mask.shader = LinearGradient(start, 0f, end, 0f, intArrayOf(0, -0x1000000, 0), stops, Shader.TileMode.CLAMP)
    c.drawRect(start, 0f, end, glowDepth, p.mask)
    c.restoreToCount(layer)

    // The line: a thin lens, full 2 dp in the middle and sharp at the ends.
    p.path.reset()
    p.path.moveTo(start, thick / 2)
    p.path.quadTo((start + end) / 2, -thick / 2, end, thick / 2)
    p.path.quadTo((start + end) / 2, thick * 1.5f, start, thick / 2)
    p.path.close()

    if (p.blurPx != blur) { p.shadow.maskFilter = BlurMaskFilter(blur, BlurMaskFilter.Blur.NORMAL); p.blurPx = blur }
    p.shadow.shader = LinearGradient(start, 0f, end, 0f, intArrayOf(accent(0f), accent(0.7f), accent(0f)), stops, Shader.TileMode.CLAMP)
    c.drawPath(p.path, p.shadow)
    p.line.shader = LinearGradient(start, 0f, end, 0f, fadeColors, stops, Shader.TileMode.CLAMP)
    c.drawPath(p.path, p.line)
    c.restore()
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

/** The icon with the accent glow behind it when active, like the macOS tab icons (shadow 55 %, radius 6). */
@Composable
private fun GlowIcon(icon: LineIcon, tint: Color, glow: Boolean) {
    val v = icon.vector(bold = glow)
    Box(contentAlignment = Alignment.Center) {
        if (glow) Icon(v, null, tint = Lanes.accent.copy(alpha = 0.55f), modifier = Modifier.size(21.dp).blur(6.dp, BlurredEdgeTreatment.Unbounded))
        Icon(v, null, tint = tint, modifier = Modifier.size(21.dp))
    }
}

/** Foldables and tablets: the same look as a rail on the left, the lit edge on the rail's inner side. */
@Composable
fun LanesRail(tabs: List<TabSpec>, selected: Int, onSelect: (Int) -> Unit) {
    val pos by animateFloatAsState(selected.toFloat(), spring(dampingRatio = 0.86f, stiffness = Spring.StiffnessMediumLow), label = "rail")
    val paints = remember { EdgePaints() }
    Row(Modifier.fillMaxHeight().background(Lanes.panel)) {
        Box(Modifier.width(92.dp).fillMaxHeight().statusBarsPadding().navigationBarsPadding()) {
            val itemH = 76.dp
            Column(Modifier.fillMaxWidth().padding(top = 72.dp)) {
                tabs.forEachIndexed { i, t ->
                    TabItem(t, i == selected, Modifier.fillMaxWidth().height(itemH).widthIn(max = 92.dp)) { onSelect(i) }
                }
            }
            Canvas(Modifier.fillMaxSize().padding(top = 72.dp)) {
                val h = itemH.toPx()
                val inset = 8.dp.toPx()
                drawIntoCanvas { drawLitEdge(it.nativeCanvas, paints, h * pos + inset, h - inset * 2, horizontal = false) }
            }
        }
        Box(Modifier.width(1.dp).fillMaxHeight().background(Lanes.line))
    }
}
