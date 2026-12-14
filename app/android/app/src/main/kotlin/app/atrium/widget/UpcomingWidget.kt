package app.atrium.widget

import android.content.Context
import android.graphics.Bitmap
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.lazy.LazyColumn
import androidx.glance.appwidget.provideContent
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import app.atrium.R
import es.antonborri.home_widget.HomeWidgetGlanceState
import es.antonborri.home_widget.HomeWidgetGlanceStateDefinition
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver
import java.util.Date

class UpcomingWidgetReceiver : HomeWidgetGlanceWidgetReceiver<UpcomingWidget>() {
  override val glanceAppWidget = UpcomingWidget()
}

/**
 * The next 7 days from Sonarr, Radarr and Lidarr as a compact list, drawn from the snapshot
 * the Dart side saves. One row tall, it becomes a single "Next" line. This only draws: all
 * fetching happens in Dart.
 */
class UpcomingWidget : GlanceAppWidget() {
  override val stateDefinition = HomeWidgetGlanceStateDefinition()
  override val sizeMode = SizeMode.Exact

  override suspend fun provideGlance(context: Context, id: GlanceId) {
    scheduleMidnightRedraw(context)
    provideContent {
      GlanceTheme {
        val prefs = currentState<HomeWidgetGlanceState>().preferences
        Content(context, UpcomingSnapshot.parse(prefs.getString(SNAPSHOT_KEY, null)))
      }
    }
  }

  @Composable
  private fun Content(context: Context, snapshot: UpcomingSnapshot?) {
    val now = Date()
    val rows = snapshot?.visibleRows(UpcomingSnapshot.dayKey(now)).orEmpty()
    val message = emptyMessage(snapshot, rows)
    if (LocalSize.current.height < 100.dp) {
      NextLine(context, rows, message, snapshot?.staleText(now.time), now)
      return
    }
    Column(
        modifier =
            GlanceModifier.fillMaxSize()
                .widgetPanel()
                .padding(start = 16.dp, end = 10.dp, top = 8.dp, bottom = 8.dp)
    ) {
      Header(context, snapshot?.staleText(now.time))
      if (message != null) {
        Message(context, message)
        return@Column
      }
      val bitmaps = Bitmaps(sample = 2)
      LazyColumn(modifier = GlanceModifier.fillMaxSize()) {
        rows.forEach { row ->
          val poster = bitmaps.load(row.posterFile)
          item { ListRow(context, row, poster, now) }
        }
      }
    }
  }

  @Composable
  private fun Header(context: Context, stale: String?) {
    Row(
        modifier = GlanceModifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
    ) {
      Text(
          "Upcoming",
          modifier = GlanceModifier.defaultWeight().clickable(openLink(context, CALENDAR_LINK)),
          style =
              TextStyle(
                  fontSize = 14.sp,
                  fontWeight = FontWeight.Medium,
                  color = GlanceTheme.colors.onSurface,
              ),
      )
      if (stale != null) {
        Text(
            stale,
            style = TextStyle(fontSize = 11.sp, color = GlanceTheme.colors.onSurfaceVariant),
        )
        Spacer(GlanceModifier.width(4.dp))
      }
      RefreshButton(28.dp)
    }
  }

  @Composable
  private fun ListRow(context: Context, row: UpcomingRow, poster: Bitmap?, now: Date) {
    Row(
        modifier =
            GlanceModifier.fillMaxWidth()
                .height(56.dp)
                .padding(end = 6.dp)
                .clickable(openLink(context, row.link)),
        verticalAlignment = Alignment.CenterVertically,
    ) {
      Poster(poster, 32.dp, 48.dp, 6.dp)
      Spacer(GlanceModifier.width(12.dp))
      Column(modifier = GlanceModifier.defaultWeight()) {
        Text(
            row.title,
            maxLines = 1,
            style =
                TextStyle(
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Bold,
                    color = GlanceTheme.colors.onSurface,
                ),
        )
        Spacer(GlanceModifier.height(2.dp))
        Text(
            "${row.tag} · ${UpcomingSnapshot.whenLabel(row, now)}",
            maxLines = 1,
            style = TextStyle(fontSize = 12.sp, color = GlanceTheme.colors.onSurfaceVariant),
        )
      }
      if (row.downloaded) {
        Spacer(GlanceModifier.width(8.dp))
        Image(
            provider = ImageProvider(R.drawable.ic_widget_check),
            contentDescription = "Downloaded",
            colorFilter = ColorFilter.tint(GlanceTheme.colors.primary),
            modifier = GlanceModifier.size(18.dp),
        )
      }
    }
  }

  /**
   * One row tall: the next release on a single line, and how many follow. The release opens
   * its title, "+N" the Calendar.
   */
  @Composable
  private fun NextLine(
      context: Context,
      rows: List<UpcomingRow>,
      message: String?,
      stale: String?,
      now: Date,
  ) {
    Row(
        modifier =
            GlanceModifier.fillMaxSize()
                .widgetPanel()
                .padding(horizontal = 14.dp, vertical = 6.dp)
                .clickable(openLink(context, CALENDAR_LINK)),
        verticalAlignment = Alignment.CenterVertically,
    ) {
      val next = rows.firstOrNull()
      if (message != null || next == null) {
        Text(
            message ?: "",
            maxLines = 1,
            style = TextStyle(fontSize = 13.sp, color = GlanceTheme.colors.onSurfaceVariant),
        )
        return@Row
      }
      Row(
          modifier = GlanceModifier.defaultWeight().clickable(openLink(context, next.link)),
          verticalAlignment = Alignment.CenterVertically,
      ) {
        Poster(Bitmaps(sample = 2).load(next.posterFile), 24.dp, 36.dp, 5.dp)
        Spacer(GlanceModifier.width(10.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          Text(
              next.title,
              maxLines = 1,
              style =
                  TextStyle(
                      fontSize = 13.sp,
                      fontWeight = FontWeight.Bold,
                      color = GlanceTheme.colors.onSurface,
                  ),
          )
          Text(
              // Out of date: say so instead of "Next".
              "${stale ?: "Next"} · ${next.tag} · ${UpcomingSnapshot.whenLabel(next, now)}",
              maxLines = 1,
              style = TextStyle(fontSize = 11.sp, color = GlanceTheme.colors.onSurfaceVariant),
          )
        }
      }
      if (rows.size > 1) {
        Spacer(GlanceModifier.width(8.dp))
        Text(
            "+${rows.size - 1}",
            style =
                TextStyle(
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold,
                    color = GlanceTheme.colors.primary,
                ),
        )
      }
    }
  }
}
