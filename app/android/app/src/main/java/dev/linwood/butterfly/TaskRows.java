package dev.linwood.butterfly;

import android.content.Context;
import android.content.Intent;
import android.view.View;
import android.widget.RemoteViews;
import android.widget.RemoteViewsService;

import java.util.ArrayList;
import java.util.List;

/** Fills the list of the widget. */
public class TaskRows extends RemoteViewsService {
    @Override
    public RemoteViewsFactory onGetViewFactory(Intent intent) {
        return new Factory(getApplicationContext());
    }

    private static final class Factory implements RemoteViewsFactory {
        private final Context context;
        private List<TaskStore.Row> rows = new ArrayList<>();

        Factory(Context context) {
            this.context = context;
        }

        @Override
        public void onCreate() {
        }

        @Override
        public void onDataSetChanged() {
            rows = TaskStore.rows(context);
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
            RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.aufgaben_zeile);
            if (position >= rows.size()) {
                return views;
            }
            TaskStore.Row row = rows.get(position);
            views.setTextViewText(R.id.titel, row.title);
            boolean dated = !row.due.isEmpty();
            boolean late = dated && TaskDay.until(row.due) < 0;
            views.setTextViewText(R.id.tag, dated ? TaskDay.say(row.due) : "");
            views.setTextColor(R.id.tag, late ? 0xFFFFB4AB : 0xFF9DBAFF);
            views.setViewVisibility(R.id.tag, dated ? View.VISIBLE : View.GONE);
            String info = row.notes.isEmpty() ? row.list : row.notes.replaceAll("\\s+", " ");
            views.setTextViewText(R.id.info, info);
            views.setViewVisibility(R.id.info, info.isEmpty() ? View.GONE : View.VISIBLE);
            views.setContentDescription(R.id.haken, "„" + row.title + "“ abhaken");
            views.setOnClickFillInIntent(R.id.haken, new Intent()
                    .putExtra(TaskWidget.ID, row.id).putExtra(TaskWidget.DONE, true));
            views.setOnClickFillInIntent(R.id.text, new Intent().putExtra(TaskWidget.ID, row.id));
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
            return position < rows.size() ? rows.get(position).id.hashCode() : position;
        }

        @Override
        public boolean hasStableIds() {
            return false;
        }
    }
}
