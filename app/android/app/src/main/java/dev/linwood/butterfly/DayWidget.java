package dev.linwood.butterfly;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.widget.RemoteViews;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/** What is on today and in the next days, on the home screen. */
public class DayWidget extends AppWidgetProvider {
    /** Below this height there is only room for the head. */
    private static final int LOW = 100;

    @Override
    public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        for (int id : ids) {
            manager.updateAppWidget(id, build(context, id));
        }
        manager.notifyAppWidgetViewDataChanged(ids, R.id.termine);
    }

    @Override
    public void onAppWidgetOptionsChanged(Context context, AppWidgetManager manager, int id, Bundle options) {
        onUpdate(context, manager, new int[]{id});
    }

    static void refresh(Context context) {
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        int[] ids = manager.getAppWidgetIds(new ComponentName(context, DayWidget.class));
        if (ids.length > 0) {
            new DayWidget().onUpdate(context, manager, ids);
        }
    }

    private static RemoteViews build(Context context, int id) {
        RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.tages_widget);
        views.setInt(R.id.grund, "setImageAlpha", TaskStore.ground(context) * 255 / 100);
        views.setTextViewText(R.id.datum,
                new SimpleDateFormat("EEEE, d. MMMM", Locale.GERMAN).format(new Date()));
        List<DayRows.Row> coming = DayRows.read(context);
        String next = "";
        for (DayRows.Row row : coming) {
            if (row.deadline) {
                int days = TaskDay.until(row.day);
                next = row.title + (days <= 0 ? " heute" : days == 1 ? " morgen" : " in " + days + " Tagen");
                break;
            }
        }
        views.setTextViewText(R.id.frist, next);
        views.setViewVisibility(R.id.frist, next.isEmpty() ? View.GONE : View.VISIBLE);

        Intent rows = new Intent(context, DayRows.class);
        rows.setData(Uri.parse("inkaro://termine/" + id));
        views.setRemoteAdapter(R.id.termine, rows);
        views.setEmptyView(R.id.termine, R.id.leer);
        int height = AppWidgetManager.getInstance(context).getAppWidgetOptions(id)
                .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, LOW);
        views.setViewVisibility(R.id.liste, height < LOW ? View.GONE : View.VISIBLE);

        Intent app = new Intent(context, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        views.setOnClickPendingIntent(R.id.kopf, PendingIntent.getActivity(
                context, 3, app, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        // Android fills in the row that was touched, so this one has to be mutable.
        int mutable = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ? PendingIntent.FLAG_MUTABLE : 0;
        views.setPendingIntentTemplate(R.id.termine, PendingIntent.getActivity(
                context, 4, app, PendingIntent.FLAG_UPDATE_CURRENT | mutable));
        return views;
    }
}
