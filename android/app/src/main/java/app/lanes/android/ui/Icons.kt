package app.lanes.android.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

/**
 * Line icons drawn for Lanes in the spirit of the macOS tab icons (thin round strokes, soft corners), on a 24-unit
 * grid. SF Symbols can't ship on Android, so these are our own. Each comes in a regular and a semibold weight, like
 * the macOS tab bar (regular when idle, semibold when active).
 */
class LineIcon(private val name: String, private val paths: List<String>) {
    private val cache = HashMap<Boolean, ImageVector>()

    fun vector(bold: Boolean): ImageVector = cache.getOrPut(bold) {
        val b = ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f)
        for (p in paths) {
            b.addPath(
                addPathNodes(p), fill = null, stroke = SolidColor(Color.White),
                strokeLineWidth = if (bold) 1.9f else 1.5f,
                strokeLineCap = StrokeCap.Round, strokeLineJoin = StrokeJoin.Round,
            )
        }
        b.build()
    }
}

private fun f(v: Float) = if (v == v.toInt().toFloat()) v.toInt().toString() else v.toString()

/** A rounded rectangle as path data. */
private fun rr(x: Float, y: Float, w: Float, h: Float, r: Float) =
    "M${f(x + r)} ${f(y)}H${f(x + w - r)}A${f(r)} ${f(r)} 0 0 1 ${f(x + w)} ${f(y + r)}" +
        "V${f(y + h - r)}A${f(r)} ${f(r)} 0 0 1 ${f(x + w - r)} ${f(y + h)}" +
        "H${f(x + r)}A${f(r)} ${f(r)} 0 0 1 ${f(x)} ${f(y + h - r)}" +
        "V${f(y + r)}A${f(r)} ${f(r)} 0 0 1 ${f(x + r)} ${f(y)}Z"

private fun circle(cx: Float, cy: Float, r: Float) =
    "M${f(cx - r)} ${f(cy)}A${f(r)} ${f(r)} 0 1 0 ${f(cx + r)} ${f(cy)}A${f(r)} ${f(r)} 0 1 0 ${f(cx - r)} ${f(cy)}Z"

object LanesIcons {
    /** Dashboard: a 2×2 grid of soft squares (macOS square.grid.2x2). */
    val Grid = LineIcon("grid", listOf(
        rr(3.5f, 3.5f, 6.6f, 6.6f, 1.6f), rr(13.9f, 3.5f, 6.6f, 6.6f, 1.6f),
        rr(3.5f, 13.9f, 6.6f, 6.6f, 1.6f), rr(13.9f, 13.9f, 6.6f, 6.6f, 1.6f),
    ))

    /** Apps: three stacked layers (macOS square.stack.3d.up). */
    val Stack = LineIcon("stack", listOf(
        "M12 3.2L21 7.6L12 12L3 7.6Z",
        "M3.2 12.2L12 16.5L20.8 12.2",
        "M3.2 16.6L12 20.9L20.8 16.6",
    ))

    /** Web: a globe with meridian and latitudes (macOS globe). */
    val Globe = LineIcon("globe", listOf(
        circle(12f, 12f, 9f),
        "M12 3C9.4 5.4 8.2 8.6 8.2 12S9.4 18.6 12 21",
        "M12 3C14.6 5.4 15.8 8.6 15.8 12S14.6 18.6 12 21",
        "M3 12H21",
        "M4.6 7.4C6.8 8.3 9.3 8.7 12 8.7S17.2 8.3 19.4 7.4",
        "M4.6 16.6C6.8 15.7 9.3 15.3 12 15.3S17.2 15.7 19.4 16.6",
    ))

    /** VPN: a server rack, three units with status lights (macOS server.rack). */
    val ServerRack = LineIcon("rack", listOf(
        rr(3.5f, 3.5f, 17f, 4.6f, 1.4f), rr(3.5f, 9.7f, 17f, 4.6f, 1.4f), rr(3.5f, 15.9f, 17f, 4.6f, 1.4f),
        "M7 5.8H7.01", "M7 12H7.01", "M7 18.2H7.01",
        "M10 5.8H10.01", "M10 12H10.01", "M10 18.2H10.01",
    ))

    /** Settings: a gear with eight rounded teeth (macOS gearshape). */
    val Gear = LineIcon("gear", listOf(gearPath(), circle(12f, 12f, 3.1f)))

    private fun gearPath(): String {
        // Eight teeth around a ring: outer radius 9.3, root radius 7.2, each tooth with softened shoulders.
        val teeth = 8
        val ro = 9.3
        val ri = 7.2
        val sb = StringBuilder()
        for (i in 0 until teeth) {
            val a = 2 * Math.PI * i / teeth
            val half = Math.PI / teeth
            val pts = listOf(
                ri to a - half * 0.95,
                ro to a - half * 0.42,
                ro to a + half * 0.42,
                ri to a + half * 0.95,
            )
            pts.forEachIndexed { k, (r, ang) ->
                val x = 12 + r * Math.sin(ang)
                val y = 12 - r * Math.cos(ang)
                val cmd = if (i == 0 && k == 0) "M" else "L"
                sb.append("$cmd${"%.2f".format(java.util.Locale.US, x)} ${"%.2f".format(java.util.Locale.US, y)}")
            }
        }
        sb.append("Z")
        return sb.toString()
    }
}
