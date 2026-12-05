package app.lanes.android.ui

import android.content.Intent
import android.provider.Settings
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Dns
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.PowerSettingsNew
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.lanes.android.R

/**
 * Home: the power button, the status and two cards. Phones get one column with the button in thumb reach;
 * wide windows (tablets, unfolded foldables, landscape) put the button left and the cards right.
 */
@Composable
fun HomeScreen() {
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val w = maxWidth
        val h = maxHeight
        if (w >= 720.dp) {
            Row(Modifier.fillMaxSize().padding(24.dp), horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                Box(Modifier.weight(1f).fillMaxSize(), contentAlignment = Alignment.Center) { PowerBlock(200.dp) }
                Column(
                    Modifier.weight(1f).widthIn(max = 520.dp).verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) { Cards() }
            }
        } else {
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Spacer(Modifier.height(if (h > 700.dp) 48.dp else 16.dp))
                PowerBlock(if (w < 360.dp) 140.dp else 168.dp)
                Spacer(Modifier.height(16.dp))
                Cards()
                Spacer(Modifier.height(16.dp))
            }
        }
    }
}

@Composable
private fun PowerBlock(size: Dp) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        PowerButton(size)
        Spacer(Modifier.height(20.dp))
        Text(stringResource(R.string.status_off).uppercase(), style = MaterialTheme.typography.displaySmall, color = Lanes.text2)
        Spacer(Modifier.height(6.dp))
        Text(
            stringResource(R.string.no_servers), style = MaterialTheme.typography.bodyMedium,
            color = Lanes.warning, textAlign = TextAlign.Center,
        )
    }
}

/** The ring button from the macOS menu bar. Off until a server exists: the engine arrives in the next step. */
@Composable
private fun PowerButton(size: Dp) {
    val label = stringResource(R.string.power)
    Box(
        Modifier.size(size).semantics { contentDescription = label; role = Role.Button },
        contentAlignment = Alignment.Center,
    ) {
        Canvas(Modifier.fillMaxSize()) {
            val r = this.size.minDimension / 2
            drawCircle(Lanes.panel, r)
            drawCircle(Lanes.lineStrong, r - 1.dp.toPx(), style = Stroke(10.dp.toPx()))
            drawCircle(Lanes.line, r * 0.78f, center = Offset(r, r), style = Stroke(1.dp.toPx()))
        }
        Icon(Icons.Outlined.PowerSettingsNew, null, tint = Lanes.text2, modifier = Modifier.size(size * 0.24f))
    }
}

@Composable
private fun Cards() {
    val context = LocalContext.current
    LanesCard {
        CardTitle(Icons.Outlined.Dns, stringResource(R.string.tab_servers))
        Spacer(Modifier.height(10.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.Home, null, tint = Lanes.text2, modifier = Modifier.size(18.dp))
            Text(
                "  " + stringResource(R.string.route_main) + ": " + stringResource(R.string.route_direct),
                style = MaterialTheme.typography.bodyMedium, color = Lanes.text,
            )
        }
        Spacer(Modifier.height(12.dp))
        SmallButton(stringResource(R.string.add_subscription)) {}
    }
    LanesCard {
        CardTitle(Icons.Outlined.Shield, stringResource(R.string.kill_switch))
        Spacer(Modifier.height(8.dp))
        Text(stringResource(R.string.kill_switch_note), style = MaterialTheme.typography.bodySmall, color = Lanes.text2)
        Spacer(Modifier.height(12.dp))
        SmallButton(stringResource(R.string.open_vpn_settings)) {
            context.startActivity(Intent(Settings.ACTION_VPN_SETTINGS))
        }
    }
}

@Composable
private fun CardTitle(icon: androidx.compose.ui.graphics.vector.ImageVector, text: String) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = Lanes.text2, modifier = Modifier.size(16.dp))
        Text("  " + text.uppercase(), style = CapsStyle, color = Lanes.text2)
    }
}
