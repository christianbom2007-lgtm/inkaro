package dev.linwood.butterfly;

import java.text.ParseException;
import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.Date;
import java.util.Locale;
import java.util.TimeZone;

/** Days as the tasks keep them: 2027-01-05, without a time. */
final class TaskDay {
    private TaskDay() {
    }

    private static SimpleDateFormat format(String pattern) {
        SimpleDateFormat format = new SimpleDateFormat(pattern, Locale.GERMAN);
        // Whole days are counted there, where the clocks never change.
        format.setTimeZone(TimeZone.getTimeZone("UTC"));
        return format;
    }

    private static Date parse(String day) {
        try {
            return format("yyyy-MM-dd").parse(day);
        } catch (ParseException error) {
            return new Date(0);
        }
    }

    static String of(int year, int month, int day) {
        return String.format(Locale.ROOT, "%04d-%02d-%02d", year, month + 1, day);
    }

    static String ahead(int days) {
        Calendar day = Calendar.getInstance();
        day.add(Calendar.DAY_OF_MONTH, days);
        return of(day.get(Calendar.YEAR), day.get(Calendar.MONTH), day.get(Calendar.DAY_OF_MONTH));
    }

    /** The next Monday, never today. */
    static String nextWeek() {
        int weekday = (Calendar.getInstance().get(Calendar.DAY_OF_WEEK) + 5) % 7;
        return ahead(7 - weekday);
    }

    static int until(String day) {
        return (int) ((parse(day).getTime() - parse(ahead(0)).getTime()) / 86_400_000L);
    }

    static String say(String day) {
        int days = until(day);
        if (days == -1) {
            return "gestern";
        }
        if (days == 0) {
            return "heute";
        }
        if (days == 1) {
            return "morgen";
        }
        return format(days > 1 && days < 7 ? "EEEE" : "d. MMM").format(parse(day));
    }
}
