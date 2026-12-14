package app.atrium.widget

import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/** One row the Dart side saved: a series' episodes on one day, or a movie or album. */
data class UpcomingRow(
    val key: String,
    val day: String,
    val title: String,
    val subtitle: String,
    val more: Int,
    val airTime: String?,
    val downloaded: Boolean,
    val link: String,
    val tag: String,
    val posterFile: String?,
)

/** The Upcoming widget's snapshot, as `upcoming_snapshot.dart` writes it. */
data class UpcomingSnapshot(
    val state: String,
    val updatedAt: Long,
    val lastAttemptFailed: Boolean,
    val rows: List<UpcomingRow>,
) {
  /** Rows from today on. A list saved before midnight drops yesterday's. */
  fun visibleRows(today: String): List<UpcomingRow> = rows.filter { it.day >= today }

  /** "Updated 2 h ago" when the list may be out of date, else null. */
  fun staleText(now: Long): String? {
    val minutes = ((now - updatedAt) / 60_000).coerceAtLeast(0)
    if (!lastAttemptFailed && minutes < 60) return null
    return if (minutes < 60) "Updated $minutes min ago" else "Updated ${minutes / 60} h ago"
  }

  companion object {
    fun parse(json: String?): UpcomingSnapshot? =
        runCatching {
              val o = JSONObject(json ?: return null)
              val rows = o.getJSONArray("rows")
              UpcomingSnapshot(
                  state = o.getString("state"),
                  updatedAt = o.getLong("updatedAt"),
                  lastAttemptFailed = o.getBoolean("lastAttemptFailed"),
                  rows =
                      (0 until rows.length()).map { i ->
                        val r = rows.getJSONObject(i)
                        UpcomingRow(
                            key = r.getString("key"),
                            day = r.getString("day"),
                            title = r.getString("title"),
                            subtitle = r.getString("subtitle"),
                            more = r.getInt("more"),
                            airTime = r.optStringOrNull("airTime"),
                            downloaded = r.getBoolean("downloaded"),
                            link = r.getString("link"),
                            tag = r.optString("tag", ""),
                            posterFile = r.optStringOrNull("posterFile"),
                        )
                      },
              )
            }
            .getOrNull()

    private fun JSONObject.optStringOrNull(name: String): String? =
        if (isNull(name)) null else optString(name)

    /** A fresh formatter each time, so it uses the current time zone after a change. */
    private fun dayFormat() = SimpleDateFormat("yyyy-MM-dd", Locale.US)

    fun dayKey(date: Date): String = dayFormat().format(date)

    /** "Today", "Tomorrow", or the weekday ("Tue") for [day], relative to [now]. */
    fun dayLabel(day: String, now: Date): String {
      val today = dayKey(now)
      val tomorrow =
          dayKey(Calendar.getInstance().apply {
            time = now
            add(Calendar.DAY_OF_YEAR, 1)
          }.time)
      return when (day) {
        today -> "Today"
        tomorrow -> "Tomorrow"
        else ->
            runCatching {
                  val d = dayFormat().parse(day)!!
                  SimpleDateFormat("EEE", Locale.getDefault()).format(d)
                }
                .getOrDefault(day)
      }
    }

    /** "Today 9:00 PM", or just the day for movies and albums. */
    fun whenLabel(row: UpcomingRow, now: Date): String {
      val day = dayLabel(row.day, now)
      return if (row.airTime != null) "$day ${row.airTime}" else day
    }
  }
}
