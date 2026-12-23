package dev.linwood.butterfly;

import android.content.Context;
import android.view.View;
import android.widget.RemoteViews;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** The notebooks that were used last. */
public class RecentWidget extends SmallWidgets {
    @Override
    RemoteViews build(Context context, int id) {
        String app = context.getPackageName();
        RemoteViews views = new RemoteViews(app, R.layout.zuletzt_widget);
        views.removeAllViews(R.id.hefte);
        int count = 0;
        try {
            JSONArray notes = new JSONArray(TaskStore.recent(context));
            for (count = 0; count < notes.length(); count++) {
                JSONObject note = notes.getJSONObject(count);
                RemoteViews row = new RemoteViews(app, R.layout.zuletzt_zeile);
                row.setTextViewText(R.id.titel, note.getString("name"));
                row.setOnClickPendingIntent(R.id.zeile, open(context, "heft:" + note.getString("path")));
                views.addView(R.id.hefte, row);
            }
        } catch (JSONException error) {
            android.util.Log.w("Inkaro", "Zuletzt-Widget", error);
        }
        views.setViewVisibility(R.id.leer, count == 0 ? View.VISIBLE : View.GONE);
        views.setOnClickPendingIntent(R.id.kopf, open(context, "zuletzt"));
        return views;
    }
}
