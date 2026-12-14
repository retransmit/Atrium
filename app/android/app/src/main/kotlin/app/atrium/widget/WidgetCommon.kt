package app.atrium.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.action.Action
import androidx.glance.action.ActionParameters
import androidx.glance.action.clickable
import androidx.glance.appwidget.action.ActionCallback
import androidx.glance.appwidget.action.actionRunCallback
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.ContentScale
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import app.atrium.MainActivity
import app.atrium.R
import androidx.glance.appwidget.updateAll
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import java.util.Calendar
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/** The key both widgets read the snapshot from, as the Dart side saves it. */
const val SNAPSHOT_KEY = "upcoming_snapshot"

const val CALENDAR_LINK = "atrium://calendar"

/** Opens [link] in Atrium. */
fun openLink(context: Context, link: String): Action =
    actionStartActivity(
        Intent(context, MainActivity::class.java)
            .setAction(Intent.ACTION_VIEW)
            .setData(Uri.parse(link))
    )

/** The rounded translucent panel both widgets sit on. */
fun GlanceModifier.widgetPanel(): GlanceModifier =
    background(ImageProvider(R.drawable.widget_panel)).cornerRadius(28.dp)

/** The one-line message for a snapshot with nothing to show, else null. */
fun emptyMessage(snapshot: UpcomingSnapshot?, rows: List<UpcomingRow>): String? =
    when {
      snapshot == null -> "Loading…"
      snapshot.state == "noServices" -> "Add Sonarr, Radarr or Lidarr in Atrium"
      snapshot.state == "unreachable" -> "Can't reach your servers"
      rows.isEmpty() -> "Nothing in the next 7 days"
      else -> null
    }

/**
 * Saved posters, decoded small. Android caps the bitmap memory one widget may hand the
 * launcher; past this budget posters fall back to the placeholder.
 */
class Bitmaps(private val sample: Int) {
  private var used = 0

  fun load(path: String?): Bitmap? {
    if (path == null || used >= BUDGET) return null
    val bitmap =
        runCatching {
              BitmapFactory.decodeFile(
                  path,
                  BitmapFactory.Options().apply {
                    inSampleSize = sample
                    inPreferredConfig = Bitmap.Config.RGB_565
                  },
              )
            }
            .getOrNull() ?: return null
    used += bitmap.allocationByteCount
    return bitmap
  }

  private companion object {
    // Per drawn size: SizeMode.Exact draws once per launcher size, and every pass sends its
    // bitmaps to the launcher.
    const val BUDGET = 2 * 1024 * 1024
  }
}

/** A poster, or a plain tile with a film icon when there is none. */
@Composable
fun Poster(bitmap: Bitmap?, width: Dp, height: Dp, radius: Dp) {
  if (bitmap != null) {
    Image(
        provider = ImageProvider(bitmap),
        contentDescription = null,
        contentScale = ContentScale.Crop,
        modifier = GlanceModifier.size(width, height).cornerRadius(radius),
    )
  } else {
    Box(
        modifier =
            GlanceModifier.size(width, height)
                .cornerRadius(radius)
                .background(GlanceTheme.colors.secondaryContainer),
        contentAlignment = Alignment.Center,
    ) {
      Image(
          provider = ImageProvider(R.drawable.ic_widget_movie),
          contentDescription = null,
          colorFilter = ColorFilter.tint(GlanceTheme.colors.onSecondaryContainer),
          modifier = GlanceModifier.size(width / 2.5f),
      )
    }
  }
}

/** A centred one-line message that opens the Calendar. */
@Composable
fun Message(context: Context, text: String) {
  Box(
      modifier = GlanceModifier.fillMaxSize().clickable(openLink(context, CALENDAR_LINK)),
      contentAlignment = Alignment.Center,
  ) {
    Text(
        text,
        maxLines = 2,
        style = TextStyle(fontSize = 13.sp, color = GlanceTheme.colors.onSurfaceVariant),
    )
  }
}

@Composable
fun RefreshButton(size: Dp) {
  Image(
      provider = ImageProvider(R.drawable.ic_widget_refresh),
      contentDescription = "Refresh",
      colorFilter = ColorFilter.tint(GlanceTheme.colors.onSurfaceVariant),
      modifier =
          GlanceModifier.size(size).padding(size / 6).clickable(actionRunCallback<RefreshAction>()),
  )
}

/** The refresh button: runs the Dart refresh in the background. */
class RefreshAction : ActionCallback {
  override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
    HomeWidgetBackgroundIntent.getBroadcast(context, Uri.parse("homewidget://refresh")).send()
  }
}

/**
 * Asks for a redraw just after the next midnight, so "Today" moves on and yesterday's rows
 * drop off even when no refresh runs overnight. Inexact and not waking the phone: it fires
 * when the phone is next awake. Every draw re-arms it.
 */
fun scheduleMidnightRedraw(context: Context) {
  val alarms = context.getSystemService(AlarmManager::class.java) ?: return
  val at =
      Calendar.getInstance().apply {
        add(Calendar.DAY_OF_YEAR, 1)
        set(Calendar.HOUR_OF_DAY, 0)
        set(Calendar.MINUTE, 1)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
      }
  val intent =
      PendingIntent.getBroadcast(
          context,
          0,
          Intent(context, MidnightRedrawReceiver::class.java),
          PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
      )
  alarms.set(AlarmManager.RTC, at.timeInMillis, intent)
}

/** Redraws both widgets at midnight and when the clock or time zone changes. */
class MidnightRedrawReceiver : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent) {
    val pending = goAsync()
    CoroutineScope(Dispatchers.Default).launch {
      try {
        UpcomingWidget().updateAll(context)
        UpcomingPostersWidget().updateAll(context)
      } finally {
        pending.finish()
      }
    }
  }
}
