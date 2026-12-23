package dev.linwood.butterfly;

import android.content.Context;
import android.widget.RemoteViews;

import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;

/** The month at a glance. A dot stands below the days on which something is on. */
public class MonthWidget extends SmallWidgets {
    @Override
    RemoteViews build(Context context, int id) {
        String app = context.getPackageName();
        RemoteViews views = new RemoteViews(app, R.layout.monat_widget);
        Calendar day = Calendar.getInstance(Locale.GERMANY);
        int today = day.get(Calendar.DAY_OF_MONTH), last = day.getActualMaximum(Calendar.DAY_OF_MONTH);
        views.setTextViewText(R.id.monat, new SimpleDateFormat("LLLL yyyy", Locale.GERMANY).format(day.getTime()));
        Set<String> busy = new HashSet<>();
        for (DayRows.Row row : DayRows.read(context)) {
            busy.add(row.day);
        }
        day.set(Calendar.DAY_OF_MONTH, 1);
        // Monday is the first day of the week here, whatever the device is set to.
        int before = (day.get(Calendar.DAY_OF_WEEK) + 5) % 7;
        views.removeAllViews(R.id.wochen);
        for (int cell = 0; cell < before + last; cell += 7) {
            RemoteViews week = new RemoteViews(app, R.layout.monat_woche);
            week.removeAllViews(R.id.woche);
            for (int i = 0; i < 7; i++) {
                int number = cell + i - before + 1;
                boolean isToday = number == today;
                RemoteViews field = new RemoteViews(app,
                        isToday ? R.layout.monat_heute : R.layout.monat_tag);
                boolean real = number >= 1 && number <= last;
                boolean on = real && busy.contains(
                        TaskDay.of(day.get(Calendar.YEAR), day.get(Calendar.MONTH), number));
                field.setTextViewText(R.id.tag, real ? String.valueOf(number) : "");
                field.setTextViewText(R.id.punkt, on ? "•" : "");
                week.addView(R.id.woche, field);
            }
            views.addView(R.id.wochen, week);
        }
        views.setOnClickPendingIntent(android.R.id.background, open(context, "kalender"));
        return views;
    }
}
