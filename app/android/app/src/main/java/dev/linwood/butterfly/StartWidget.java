package dev.linwood.butterfly;

import android.content.Context;
import android.widget.RemoteViews;

/** One touch to a new notebook, the day page or the scanner. */
public class StartWidget extends SmallWidgets {
    @Override
    RemoteViews build(Context context, int id) {
        RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.start_widget);
        views.setOnClickPendingIntent(R.id.neu, open(context, "neu"));
        views.setOnClickPendingIntent(R.id.tag, open(context, "tag"));
        views.setOnClickPendingIntent(R.id.suchen, open(context, "suchen"));
        return views;
    }
}
