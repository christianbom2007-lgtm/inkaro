package dev.linwood.butterfly;

import android.app.Activity;
import android.appwidget.AppWidgetManager;
import android.content.Intent;
import android.os.Bundle;
import android.widget.ImageView;
import android.widget.SeekBar;

import androidx.annotation.Nullable;

/** How much of the wallpaper shines through the widget. */
public class TaskLookActivity extends Activity {
    @Override
    protected void onCreate(@Nullable Bundle state) {
        super.onCreate(state);
        int id = getIntent().getIntExtra(
                AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID);
        // Android asks for this when it is opened from the widget itself.
        setResult(RESULT_OK, new Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id));
        setContentView(R.layout.aufgaben_aussehen);
        // Without a width the window would only be as wide as its shortest text.
        android.util.DisplayMetrics screen = getResources().getDisplayMetrics();
        int width = Math.min((int) (420 * screen.density), (int) (screen.widthPixels * .92f));
        getWindow().setLayout(width, android.view.WindowManager.LayoutParams.WRAP_CONTENT);
        ImageView ground = findViewById(R.id.grund);
        SeekBar bar = findViewById(R.id.regler);
        bar.setProgress(100 - TaskStore.ground(this));
        ground.setImageAlpha(TaskStore.ground(this) * 255 / 100);
        bar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override
            public void onProgressChanged(SeekBar view, int value, boolean byHand) {
                ground.setImageAlpha((100 - value) * 255 / 100);
            }

            @Override
            public void onStartTrackingTouch(SeekBar view) {
            }

            @Override
            public void onStopTrackingTouch(SeekBar view) {
                TaskStore.ground(getApplicationContext(), 100 - view.getProgress());
                TaskWidget.refresh(getApplicationContext());
                DayWidget.refresh(getApplicationContext());
                SmallWidgets.refresh(getApplicationContext());
            }
        });
        findViewById(R.id.schliessen).setOnClickListener(view -> finish());
    }

    @Override
    protected void onStop() {
        // Also when it was moved with keys instead of a finger.
        SeekBar bar = findViewById(R.id.regler);
        TaskStore.ground(getApplicationContext(), 100 - bar.getProgress());
        TaskWidget.refresh(getApplicationContext());
        DayWidget.refresh(getApplicationContext());
        SmallWidgets.refresh(getApplicationContext());
        super.onStop();
    }
}
