package app.atrium.widget

import android.content.Context
import android.graphics.Bitmap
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
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.ContentScale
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
import androidx.glance.text.TextAlign
import androidx.glance.text.TextStyle
import app.atrium.R
import es.antonborri.home_widget.HomeWidgetGlanceState
import es.antonborri.home_widget.HomeWidgetGlanceStateDefinition
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver
import java.util.Date

class UpcomingPostersWidgetReceiver : HomeWidgetGlanceWidgetReceiver<UpcomingPostersWidget>() {
  override val glanceAppWidget = UpcomingPostersWidget()
}

/**
 * The next 7 days as a strip of posters, each with its day underneath. Widgets cannot scroll
 * sideways, so when more releases exist than fit, the last slot becomes "+N" and opens the
 * Calendar. Same snapshot as [UpcomingWidget].
 */
class UpcomingPostersWidget : GlanceAppWidget() {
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
    val size = LocalSize.current
    Box(modifier = GlanceModifier.fillMaxSize().widgetPanel()) {
      if (message != null) {
        Box(modifier = GlanceModifier.fillMaxSize().padding(16.dp)) { Message(context, message) }
      } else {
        // Tiles share the width evenly: launchers may report a little less width than they
        // give, so sizes here are estimates and the row always fills the panel.
        val slots =
            ((size.width - PAD * 2 + GAP) / (MIN_TILE + GAP)).toInt().coerceAtLeast(1)
        val tileWidth = (size.width - PAD * 2 - GAP * (slots - 1)) / slots
        val posterHeight =
            // A little over 2:3: launchers tend to under-report width, so tiles come out wider
            // than [tileWidth] and true 2:3 posters would be trimmed.
            minOf(tileWidth * 7 / 4, size.height - PAD * 2 - LABELS).coerceAtLeast(40.dp)
        val shown = if (rows.size > slots) rows.take(slots - 1) else rows
        val bitmaps = Bitmaps(sample = 1)
        Row(
            modifier = GlanceModifier.fillMaxSize().padding(PAD),
            verticalAlignment = Alignment.CenterVertically,
        ) {
          for (i in 0 until slots) {
            if (i > 0) Spacer(GlanceModifier.width(GAP))
            val row = shown.getOrNull(i)
            val more = rows.size > slots && i == slots - 1
            Column(
                modifier = GlanceModifier.defaultWeight(),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
              when {
                row != null -> Tile(context, row, bitmaps.load(row.posterFile), posterHeight, now)
                more -> MoreTile(context, rows.size - shown.size, posterHeight)
                else -> Spacer(GlanceModifier.height(posterHeight))
              }
            }
          }
        }
      }
      Box(
          modifier = GlanceModifier.fillMaxSize().padding(4.dp),
          contentAlignment = Alignment.TopEnd,
      ) {
        Box(
            modifier = GlanceModifier.size(28.dp).widgetPanel(),
            contentAlignment = Alignment.Center,
        ) {
          RefreshButton(26.dp)
        }
      }
    }
  }

  @Composable
  private fun Tile(context: Context, row: UpcomingRow, poster: Bitmap?, height: Dp, now: Date) {
    Column(
        modifier = GlanceModifier.fillMaxWidth().clickable(openLink(context, row.link)),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
      Box(modifier = GlanceModifier.fillMaxWidth(), contentAlignment = Alignment.BottomEnd) {
        PosterFill(poster, height, posterLabel(row))
        if (row.downloaded) {
          Box(
              modifier =
                  GlanceModifier.padding(4.dp),
          ) {
            Box(
                modifier =
                    GlanceModifier.size(18.dp)
                        .cornerRadius(9.dp)
                        .background(GlanceTheme.colors.primary),
                contentAlignment = Alignment.Center,
            ) {
              Image(
                  provider = ImageProvider(R.drawable.ic_widget_check),
                  contentDescription = "Downloaded",
                  colorFilter = ColorFilter.tint(GlanceTheme.colors.onPrimary),
                  modifier = GlanceModifier.size(12.dp),
              )
            }
          }
        }
      }
      Spacer(GlanceModifier.height(4.dp))
      Text(
          UpcomingSnapshot.dayLabel(row.day, now),
          maxLines = 1,
          style =
              TextStyle(
                  fontSize = 11.sp,
                  fontWeight = FontWeight.Bold,
                  textAlign = TextAlign.Center,
                  color = GlanceTheme.colors.onSurface,
              ),
      )
      Text(
          row.airTime ?: row.tag,
          maxLines = 1,
          style =
              TextStyle(
                  fontSize = 10.sp,
                  textAlign = TextAlign.Center,
                  color = GlanceTheme.colors.onSurfaceVariant,
              ),
      )
    }
  }

  @Composable
  private fun MoreTile(context: Context, count: Int, height: Dp) {
    Column(
        modifier = GlanceModifier.fillMaxWidth().clickable(openLink(context, CALENDAR_LINK)),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
      Box(
          modifier =
              GlanceModifier.fillMaxWidth()
                  .height(height)
                  .cornerRadius(8.dp)
                  .background(GlanceTheme.colors.secondaryContainer),
          contentAlignment = Alignment.Center,
      ) {
        Text(
            "+$count",
            style =
                TextStyle(
                    fontSize = 16.sp,
                    fontWeight = FontWeight.Bold,
                    color = GlanceTheme.colors.onSecondaryContainer,
                ),
        )
      }
      Spacer(GlanceModifier.height(4.dp))
      Text(
          "More",
          maxLines = 1,
          style =
              TextStyle(
                  fontSize = 11.sp,
                  fontWeight = FontWeight.Bold,
                  color = GlanceTheme.colors.onSurface,
              ),
      )
      Text(" ", maxLines = 1, style = TextStyle(fontSize = 10.sp))
    }
  }

  private companion object {
    val PAD = 12.dp
    val GAP = 8.dp
    val LABELS = 36.dp
    val MIN_TILE = 56.dp
  }

  /**
   * What a screen reader says for a poster: the title, the tag (episode range, Movie or album
   * type) and the album or episode name, so a poster holding several episodes says so.
   */
  private fun posterLabel(row: UpcomingRow): String =
      listOf(row.title, row.tag, row.subtitle)
          .filter { it.isNotBlank() }
          .distinct()
          .joinToString(", ")

  /** A poster as wide as its tile, cropped to [height]. */
  @Composable
  private fun PosterFill(bitmap: Bitmap?, height: Dp, title: String) {
    if (bitmap != null) {
      Image(
          provider = ImageProvider(bitmap),
          contentDescription = title,
          contentScale = ContentScale.Crop,
          modifier = GlanceModifier.fillMaxWidth().height(height).cornerRadius(8.dp),
      )
    } else {
      Box(
          modifier =
              GlanceModifier.fillMaxWidth()
                  .height(height)
                  .cornerRadius(8.dp)
                  .background(GlanceTheme.colors.secondaryContainer),
          contentAlignment = Alignment.Center,
      ) {
        Image(
            provider = ImageProvider(R.drawable.ic_widget_movie),
            contentDescription = title,
            colorFilter = ColorFilter.tint(GlanceTheme.colors.onSecondaryContainer),
            modifier = GlanceModifier.size(22.dp),
        )
      }
    }
  }
}
