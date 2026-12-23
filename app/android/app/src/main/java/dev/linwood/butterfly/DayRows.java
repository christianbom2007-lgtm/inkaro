package dev.linwood.butterfly;

import android.content.Context;
import android.content.Intent;
import android.view.View;
import android.widget.RemoteViews;
import android.widget.RemoteViewsService;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/** Fills the list of the day widget. */
public class DayRows extends RemoteViewsService {
    /** What the app handed over, less what is over by now. */
    static final class Row {
        final String title, place, day, from, to;
        final int color;
        final long start;
        final boolean deadline;

        Row(JSONObject event) {
            title = event.optString("title");
            place = event.optString("place");
            day = event.optString("day");
            from = event.optString("from");
            to = event.optString("to");
            color = event.optInt("color", 0xFF9DBAFF);
            start = event.optLong("start");
            deadline = event.optBoolean("deadline");
        }
    }

    static List<Row> read(Context context) {
        List<Row> rows = new ArrayList<>();
        long now = System.currentTimeMillis();
        try {
            JSONArray events = new JSONArray(TaskStore.day(context));
            for (int i = 0; i < events.length(); i++) {
                JSONObject event = events.getJSONObject(i);
                if (event.optLong("end") > now) {
                    rows.add(new Row(event));
                }
            }
        } catch (JSONException error) {
            android.util.Log.w("Inkaro", "Kalender-Widget", error);
        }
        return rows;
    }

    @Override
    public RemoteViewsFactory onGetViewFactory(Intent intent) {
        return new Factory(getApplicationContext());
    }

    private static final class Factory implements RemoteViewsFactory {
        private final Context context;
        private List<Row> rows = new ArrayList<>();

        Factory(Context context) {
            this.context = context;
        }

        @Override
        public void onCreate() {
        }

        @Override
        public void onDataSetChanged() {
            rows = read(context);
        }

        @Override
        public void onDestroy() {
        }

        @Override
        public int getCount() {
            return rows.size();
        }

        @Override
        public RemoteViews getViewAt(int position) {
            RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.tages_zeile);
            if (position >= rows.size()) {
                return views;
            }
            Row row = rows.get(position);
            boolean timed = !row.from.isEmpty();
            views.setTextViewText(R.id.zeit, timed ? row.from : "");
            views.setInt(R.id.balken, "setBackgroundColor", row.color);
            views.setTextViewText(R.id.titel, row.title);
            String info = (row.to.isEmpty() ? "" : "bis " + row.to)
                    + (row.to.isEmpty() || row.place.isEmpty() ? "" : ", ") + row.place;
            views.setTextViewText(R.id.info, info);
            views.setViewVisibility(R.id.info, info.isEmpty() ? View.GONE : View.VISIBLE);
            boolean runs = timed && row.start <= System.currentTimeMillis();
            boolean later = TaskDay.until(row.day) > 0;
            views.setTextViewText(R.id.tag, runs ? "läuft" : later ? TaskDay.say(row.day) : "heute");
            views.setOnClickFillInIntent(R.id.zeile, new Intent());
            return views;
        }

        @Override
        public RemoteViews getLoadingView() {
            return null;
        }

        @Override
        public int getViewTypeCount() {
            return 1;
        }

        @Override
        public long getItemId(int position) {
            return position;
        }

        @Override
        public boolean hasStableIds() {
            return false;
        }
    }
}
