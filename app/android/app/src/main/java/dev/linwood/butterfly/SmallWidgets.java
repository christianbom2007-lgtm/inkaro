package dev.linwood.butterfly;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.widget.RemoteViews;

/** What the small widgets have in common: the same ground and the way into the app. */
abstract class SmallWidgets extends AppWidgetProvider {
    private static final SmallWidgets[] ALL = {
            new CountdownWidget(), new StartWidget(), new MonthWidget(), new RecentWidget()};

    abstract RemoteViews build(Context context, int id);

    @Override
    public final void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        for (int id : ids) {
            RemoteViews views = build(context, id);
            views.setInt(R.id.grund, "setImageAlpha", TaskStore.ground(context) * 255 / 100);
            manager.updateAppWidget(id, views);
        }
    }

    /** Draws all that lie on the home screen again. */
    static void refresh(Context context) {
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        for (SmallWidgets widget : ALL) {
            int[] ids = manager.getAppWidgetIds(new ComponentName(context, widget.getClass()));
            if (ids.length > 0) {
                widget.onUpdate(context, manager, ids);
            }
        }
    }

    /** Opens the app at a place such as "kalender", or a notebook with "heft/path". */
    static PendingIntent open(Context context, String place) {
        Intent intent = new Intent(context, MainActivity.class)
                // The address makes every place an intent of its own.
                .setData(new Uri.Builder().scheme("inkaro").authority("start").appendPath(place).build())
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        return PendingIntent.getActivity(context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }
}
