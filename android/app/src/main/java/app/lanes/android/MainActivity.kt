package app.lanes.android

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Apps
import androidx.compose.material.icons.outlined.Dns
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import app.lanes.android.ui.HomeScreen
import app.lanes.android.ui.Lanes
import app.lanes.android.ui.LanesTheme
import app.lanes.android.ui.Oswald
import app.lanes.android.ui.LanesRail
import app.lanes.android.ui.LanesTabBar
import app.lanes.android.ui.TabSpec

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Light status and navigation icons: Lanes is always dark.
        enableEdgeToEdge(SystemBarStyle.dark(android.graphics.Color.TRANSPARENT), SystemBarStyle.dark(android.graphics.Color.TRANSPARENT))
        setContent { LanesTheme { LanesApp() } }
    }
}

private enum class Tab(val label: Int, val icon: androidx.compose.ui.graphics.vector.ImageVector) {
    Home(R.string.tab_home, Icons.Outlined.Shield),
    Apps(R.string.tab_apps, Icons.Outlined.Apps),
    Sites(R.string.tab_sites, Icons.Outlined.Language),
    Servers(R.string.tab_servers, Icons.Outlined.Dns),
    Settings(R.string.tab_settings, Icons.Outlined.Settings),
}

/** The macOS tab bar on phones; the same look as a rail on foldables and tablets. */
@Composable
private fun LanesApp() {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    val tabs = Tab.entries.map { TabSpec(stringResource(it.label), it.icon) }
    BoxWithConstraints(Modifier.fillMaxSize().background(Lanes.bg)) {
        val wide = maxWidth >= 600.dp
        val content = @Composable { m: Modifier ->
            Column(m) {
                Row(Modifier.statusBarsPadding().padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("LANES", style = MaterialTheme.typography.headlineMedium.copy(fontFamily = Oswald), color = Lanes.text)
                }
                Box(Modifier.weight(1f)) {
                    when (Tab.entries[tab]) {
                        Tab.Home -> HomeScreen()
                        else -> Soon()
                    }
                }
            }
        }
        if (wide) {
            Row(Modifier.fillMaxSize()) {
                LanesRail(tabs, tab) { tab = it }
                content(Modifier.weight(1f).fillMaxHeight().navigationBarsPadding())
            }
        } else {
            Column(Modifier.fillMaxSize()) {
                content(Modifier.weight(1f).fillMaxWidth())
                LanesTabBar(tabs, tab) { tab = it }
            }
        }
    }
}

@Composable
private fun Soon() {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Text(stringResource(R.string.soon), color = Lanes.text2, style = MaterialTheme.typography.bodyMedium)
    }
}
