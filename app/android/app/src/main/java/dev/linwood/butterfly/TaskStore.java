package dev.linwood.butterfly;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

/**
 * What the widget shows, and what was done in it. Actions stay in the list
 * until the app says that they are carried out.
 */
final class TaskStore {
    static final class Row {
        final String id, title, notes, list, due;

        Row(String id, JSONObject task) {
            this.id = id;
            title = task.optString("title");
            notes = task.optString("notes");
            list = task.optString("list");
            due = task.optString("due");
        }
    }

    /** In front of the key of an action that adds a task. */
    private static final String NEW = "neu:";

    /** Handed out actions are not handed out again for this long. */
    private static final long HANDED_OUT = 90_000;

    private TaskStore() {
    }

    private static SharedPreferences store(Context context) {
        return context.getSharedPreferences("aufgaben_widget", Context.MODE_PRIVATE);
    }

    private static JSONArray list(Context context, String key) {
        try {
            return new JSONArray(store(context).getString(key, "[]"));
        } catch (JSONException error) {
            return new JSONArray();
        }
    }

    static synchronized void show(Context context, String tasks, boolean google) {
        store(context).edit().putString("tasks", tasks).putBoolean("google", google).commit();
    }

    /** The events of the next days, for the other widget. */
    static void day(Context context, String events) {
        store(context).edit().putString("day", events).apply();
    }

    static String day(Context context) {
        return store(context).getString("day", "[]");
    }

    /** The notebooks used last. */
    static void recent(Context context, String notes) {
        store(context).edit().putString("recent", notes).apply();
    }

    static String recent(Context context) {
        return store(context).getString("recent", "[]");
    }

    static boolean usesGoogle(Context context) {
        return store(context).getBoolean("google", false);
    }

    static synchronized boolean hasActions(Context context) {
        return list(context, "actions").length() > 0;
    }

    static synchronized void act(Context context, JSONObject action) throws JSONException {
        JSONArray actions = list(context, "actions");
        String id = action.optString("id");
        if (id.startsWith(NEW)) {
            // Not carried out yet, so only the plan has to change.
            JSONArray left = new JSONArray();
            for (int i = 0; i < actions.length(); i++) {
                JSONObject old = actions.getJSONObject(i);
                if (!id.equals(NEW + old.getString("key")) || old.has("taken")) {
                    left.put(old);
                } else if (action.getString("do").equals("edit")) {
                    left.put(action.put("do", "add").put("key", old.getString("key")));
                    action.remove("id");
                }
            }
            actions = left;
        } else {
            actions.put(action.put("key", UUID.randomUUID().toString()));
        }
        store(context).edit().putString("actions", actions.toString()).commit();
    }

    static synchronized String take(Context context) throws JSONException {
        JSONArray actions = list(context, "actions"), result = new JSONArray();
        long now = System.currentTimeMillis();
        for (int i = 0; i < actions.length(); i++) {
            JSONObject action = actions.getJSONObject(i);
            if (Math.abs(now - action.optLong("taken", 0)) < HANDED_OUT) {
                continue;
            }
            action.put("taken", now);
            result.put(action);
        }
        store(context).edit().putString("actions", actions.toString()).commit();
        return result.toString();
    }

    /** Done for good, or to be handed out again later. */
    static synchronized void settle(Context context, String key, boolean done) throws JSONException {
        JSONArray actions = list(context, "actions"), left = new JSONArray();
        for (int i = 0; i < actions.length(); i++) {
            JSONObject action = actions.getJSONObject(i);
            if (action.optString("key").equals(key)) {
                if (done) {
                    continue;
                }
                action.remove("taken");
            }
            left.put(action);
        }
        store(context).edit().putString("actions", left.toString()).commit();
    }

    /** The open tasks as they are once all actions are carried out. */
    static synchronized List<Row> rows(Context context) {
        List<Row> rows = new ArrayList<>();
        try {
            Map<String, JSONObject> changed = new HashMap<>();
            JSONArray actions = list(context, "actions");
            for (int i = 0; i < actions.length(); i++) {
                JSONObject action = actions.getJSONObject(i);
                if (action.getString("do").equals("add")) {
                    rows.add(new Row(NEW + action.getString("key"), action));
                } else {
                    changed.put(action.optString("id"), action);
                }
            }
            JSONArray tasks = list(context, "tasks");
            for (int i = 0; i < tasks.length(); i++) {
                JSONObject task = tasks.getJSONObject(i);
                String id = task.getString("id");
                JSONObject action = changed.get(id);
                if (action == null) {
                    rows.add(new Row(id, task));
                } else if (action.getString("do").equals("edit")) {
                    rows.add(new Row(id, action.put("list", task.optString("list"))));
                }
            }
            // The due ones first. The order of equal ones stays.
            Collections.sort(rows, (a, b) -> (a.due.isEmpty() ? "9" : a.due).compareTo(b.due.isEmpty() ? "9" : b.due));
        } catch (JSONException error) {
            android.util.Log.w("Inkaro", "Aufgaben-Widget", error);
        }
        return rows;
    }

    static Row row(Context context, String id) {
        for (Row row : rows(context)) {
            if (row.id.equals(id)) {
                return row;
            }
        }
        return null;
    }

    /** How solid the ground of the widget is, from 0 to 100. */
    static int ground(Context context) {
        return store(context).getInt("ground", 55);
    }

    static void ground(Context context, int percent) {
        store(context).edit().putInt("ground", percent).apply();
    }
}
