package dev.linwood.butterfly;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;

import androidx.annotation.Nullable;

import org.json.JSONException;
import org.json.JSONObject;

/**
 * Receives a tap on a row of the widget. Has no window itself. All rows have to
 * share one kind of receiver, and only this kind may open the small window.
 */
public class TaskTapActivity extends Activity {
    @Override
    protected void onCreate(@Nullable Bundle state) {
        super.onCreate(state);
        String id = getIntent().getStringExtra(TaskWidget.ID);
        TaskStore.Row row = id == null ? null : TaskStore.row(this, id);
        if (row == null) {
            // Is gone already, so the widget should show that.
            TaskWidget.refresh(getApplicationContext());
        } else if (getIntent().getBooleanExtra(TaskWidget.DONE, false)) {
            try {
                TaskWidget.act(getApplicationContext(),
                        new JSONObject().put("do", "done").put("id", id).put("title", row.title));
            } catch (JSONException error) {
                android.util.Log.w("Inkaro", "Aufgaben-Widget", error);
            }
        } else {
            startActivity(new Intent(this, TaskActivity.class).putExtra(TaskWidget.ID, id)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK));
        }
        finish();
    }
}
