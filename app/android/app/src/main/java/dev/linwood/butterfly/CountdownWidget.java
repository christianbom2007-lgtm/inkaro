package dev.linwood.butterfly;

import android.content.Context;
import android.widget.RemoteViews;

/** The days until the next exam or deadline, readable from across the desk. */
public class CountdownWidget extends SmallWidgets {
    @Override
    RemoteViews build(Context context, int id) {
        RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.frist_widget);
        String number = "–", unit = "Keine Klausur oder Frist", title = "";
        for (DayRows.Row row : DayRows.read(context)) {
            if (row.deadline) {
                int days = Math.max(0, TaskDay.until(row.day));
                number = days == 0 ? "heute" : String.valueOf(days);
                unit = days == 0 ? row.from : days == 1 ? "Tag" : "Tage";
                title = row.title;
                break;
            }
        }
        views.setTextViewText(R.id.zahl, number);
        views.setTextViewText(R.id.einheit, unit);
        views.setTextViewText(R.id.titel, title);
        views.setOnClickPendingIntent(android.R.id.background, open(context, "kalender"));
        return views;
    }
}
