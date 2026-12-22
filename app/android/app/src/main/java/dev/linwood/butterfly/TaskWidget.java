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

import org.json.JSONException;
import org.json.JSONObject;

import java.util.List;

/** The open tasks on the home screen, to tick off and to add. */
public class TaskWidget extends AppWidgetProvider {
    static final String ID = "id", DONE = "erledigt";

    /** Below this height there is only room for the head. */
    private static final int LOW = 100;

    @Override
    public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        for (int id : ids) {
            manager.updateAppWidget(id, build(context, id));
        }
        manager.notifyAppWidgetViewDataChanged(ids, R.id.aufgaben);
        // Android asks once an hour. A good moment to look at Google.
        if (TaskStore.usesGoogle(context) || TaskStore.hasActions(context)) {
            TaskJob.schedule(context);
        }
    }

    @Override
    public void onAppWidgetOptionsChanged(Context context, AppWidgetManager manager, int id, Bundle options) {
        manager.updateAppWidget(id, build(context, id));
        manager.notifyAppWidgetViewDataChanged(id, R.id.aufgaben);
    }

    static void act(Context context, JSONObject action) throws JSONException {
        TaskStore.act(context, action);
        refresh(context);
        TaskJob.schedule(context);
    }

    static int[] ids(Context context) {
        return AppWidgetManager.getInstance(context)
                .getAppWidgetIds(new ComponentName(context, TaskWidget.class));
    }

    static void refresh(Context context) {
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        int[] ids = ids(context);
        if (ids.length == 0) {
            return;
        }
        for (int id : ids) {
            manager.updateAppWidget(id, build(context, id));
        }
        manager.notifyAppWidgetViewDataChanged(ids, R.id.aufgaben);
    }

    private static RemoteViews build(Context context, int id) {
        RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.aufgaben_widget);
        Intent rows = new Intent(context, TaskRows.class)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id);
        // Android compares only the address, not what else is in it.
        rows.setData(Uri.parse(rows.toUri(Intent.URI_INTENT_SCHEME)));
        views.setRemoteAdapter(R.id.aufgaben, rows);
        views.setEmptyView(R.id.aufgaben, R.id.leer);

        // The row that was touched is filled in, so this one has to be mutable.
        int mutable = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ? PendingIntent.FLAG_MUTABLE : 0;
        views.setPendingIntentTemplate(R.id.aufgaben, PendingIntent.getActivity(
                context, 0, new Intent(context, TaskTapActivity.class)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_NO_ANIMATION),
                PendingIntent.FLAG_UPDATE_CURRENT | mutable));
        views.setInt(R.id.grund, "setImageAlpha", TaskStore.ground(context) * 255 / 100);

        int due = 0;
        List<TaskStore.Row> open = TaskStore.rows(context);
        for (TaskStore.Row row : open) {
            if (!row.due.isEmpty() && TaskDay.until(row.due) <= 0) {
                due++;
            }
        }
        views.setTextViewText(R.id.stand, due > 0 ? due + " für heute"
                : open.isEmpty() ? "alles erledigt" : open.size() + " offen");
        int height = AppWidgetManager.getInstance(context).getAppWidgetOptions(id)
                .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, LOW);
        views.setViewVisibility(R.id.liste, height < LOW ? View.GONE : View.VISIBLE);

        int fixed = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE;
        views.setOnClickPendingIntent(R.id.neu, PendingIntent.getActivity(
                context, 1, new Intent(context, TaskActivity.class)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK), fixed));
        views.setOnClickPendingIntent(R.id.kopf, PendingIntent.getActivity(
                context, 2, new Intent(context, MainActivity.class)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), fixed));
        return views;
    }
}
