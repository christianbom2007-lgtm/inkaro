package dev.linwood.butterfly;

import android.app.Activity;
import android.app.DatePickerDialog;
import android.os.Bundle;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.View;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.TextView;

import androidx.annotation.Nullable;

import org.json.JSONException;
import org.json.JSONObject;

import java.util.Calendar;

/**
 * The small window of the widget: adds tasks one after the other, or changes
 * the one that was touched. Opens without starting the whole app.
 */
public class TaskActivity extends Activity {
    private TaskStore.Row row;
    private EditText title, notes;
    private String due = "";
    private int added;

    @Override
    protected void onCreate(@Nullable Bundle state) {
        super.onCreate(state);
        setContentView(R.layout.aufgabe_fenster);
        float density = getResources().getDisplayMetrics().density;
        int width = Math.min((int) (520 * density),
                getResources().getDisplayMetrics().widthPixels - (int) (32 * density));
        getWindow().setLayout(width, WindowManager.LayoutParams.WRAP_CONTENT);
        // High up, so that the keyboard never covers it.
        getWindow().setGravity(Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        WindowManager.LayoutParams place = getWindow().getAttributes();
        place.y = getResources().getDisplayMetrics().heightPixels / 12;
        getWindow().setAttributes(place);

        String id = getIntent().getStringExtra(TaskWidget.ID);
        row = id == null ? null : TaskStore.row(this, id);
        title = findViewById(R.id.titel);
        notes = findViewById(R.id.notiz);
        if (state != null) {
            due = state.getString("due", "");
            added = state.getInt("added");
        } else if (row != null) {
            title.setText(row.title);
            title.setSelection(row.title.length());
            notes.setText(row.notes);
            due = row.due;
        }
        ((TextView) findViewById(R.id.kopf)).setText(row == null ? "Neue Aufgabe" : "Aufgabe bearbeiten");
        ((TextView) findViewById(R.id.speichern)).setText(row == null ? "Hinzufügen" : "Speichern");
        findViewById(R.id.loeschen).setVisibility(row == null ? View.GONE : View.VISIBLE);
        if (row == null) {
            title.requestFocus();
            getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_VISIBLE);
        }
        title.setOnEditorActionListener((view, action, event) -> {
            if (action != EditorInfo.IME_ACTION_DONE && event == null) {
                return false;
            }
            if (event == null || event.getAction() == android.view.KeyEvent.ACTION_DOWN) {
                save();
            }
            return true;
        });
        findViewById(R.id.speichern).setOnClickListener(view -> save());
        findViewById(R.id.schliessen).setOnClickListener(view -> finish());
        findViewById(R.id.loeschen).setOnClickListener(view -> act("delete"));
        choice(R.id.heute, TaskDay.ahead(0));
        choice(R.id.morgen, TaskDay.ahead(1));
        choice(R.id.woche, TaskDay.nextWeek());
        findViewById(R.id.datum).setOnClickListener(view -> pick());
        showDay();
        showAdded(null);
    }

    @Override
    protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putString("due", due);
        state.putInt("added", added);
    }

    private void choice(int id, String day) {
        View view = findViewById(id);
        view.setTag(day);
        view.setOnClickListener(ignored -> {
            due = day.equals(due) ? "" : day;
            showDay();
        });
    }

    private void showDay() {
        boolean known = due.isEmpty();
        for (int id : new int[]{R.id.heute, R.id.morgen, R.id.woche}) {
            View view = findViewById(id);
            view.setSelected(!known && due.equals(view.getTag()));
            known |= view.isSelected();
        }
        TextView other = findViewById(R.id.datum);
        other.setSelected(!known);
        other.setText(known ? "Datum" : TaskDay.say(due));
    }

    private void pick() {
        Calendar day = Calendar.getInstance();
        if (!due.isEmpty()) {
            String[] parts = due.split("-");
            day.set(Integer.parseInt(parts[0]), Integer.parseInt(parts[1]) - 1, Integer.parseInt(parts[2]));
        }
        DatePickerDialog dialog = new DatePickerDialog(this, (view, year, month, date) -> {
            due = TaskDay.of(year, month, date);
            showDay();
        }, day.get(Calendar.YEAR), day.get(Calendar.MONTH), day.get(Calendar.DAY_OF_MONTH));
        dialog.setButton(android.content.DialogInterface.BUTTON_NEUTRAL, "Kein Datum", (ignored, button) -> {
            due = "";
            showDay();
        });
        dialog.show();
    }

    private void save() {
        String text = title.getText().toString().trim();
        if (text.isEmpty()) {
            // Says without words what is missing.
            title.animate().cancel();
            title.setTranslationX(14);
            title.animate().translationX(0).setDuration(380)
                    .setInterpolator(new android.view.animation.BounceInterpolator()).start();
            title.requestFocus();
            return;
        }
        if (row != null) {
            act("edit");
            return;
        }
        act("add");
        title.setText("");
        notes.setText("");
        due = "";
        showDay();
        title.requestFocus();
        added++;
        showAdded(text);
    }

    private void act(String what) {
        try {
            JSONObject action = new JSONObject().put("do", what)
                    .put("title", title.getText().toString().trim())
                    .put("notes", notes.getText().toString().trim());
            if (row != null) {
                action.put("id", row.id);
            }
            if (!due.isEmpty()) {
                action.put("due", due);
            }
            TaskWidget.act(getApplicationContext(), action);
            title.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
        } catch (JSONException error) {
            android.util.Log.w("Inkaro", "Aufgabe", error);
        }
        if (row != null) {
            finish();
        }
    }

    private void showAdded(@Nullable String text) {
        TextView view = findViewById(R.id.zuletzt);
        ((TextView) findViewById(R.id.schliessen)).setText(added > 0 ? "Fertig" : "Abbrechen");
        view.setVisibility(added > 0 ? View.VISIBLE : View.GONE);
        if (text == null) {
            view.setText(added == 1 ? "Eine Aufgabe hinzugefügt" : added + " Aufgaben hinzugefügt");
            return;
        }
        view.setText("„" + text + "“ hinzugefügt");
        view.setAlpha(0);
        view.setTranslationY(-12);
        view.animate().alpha(1).translationY(0).setDuration(220).start();
    }
}
