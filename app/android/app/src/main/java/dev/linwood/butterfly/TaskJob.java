package dev.linwood.butterfly;

import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;

import io.flutter.FlutterInjector;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.dart.DartExecutor;
import io.flutter.embedding.engine.loader.FlutterLoader;

/**
 * Carries out what was done in the widget, even while the app is closed. Runs as
 * a job, because Android gives it the network and enough time that way.
 */
public class TaskJob extends JobService {
    private static final int ID = 71;
    private static boolean running, again;

    private FlutterEngine engine;
    private JobParameters parameters;

    static void schedule(Context context) {
        if (running) {
            // Scheduling now would stop the one that is at work.
            again = true;
            return;
        }
        JobInfo.Builder job = new JobInfo.Builder(ID, new ComponentName(context, TaskJob.class))
                .setBackoffCriteria(30_000, JobInfo.BACKOFF_POLICY_EXPONENTIAL);
        if (TaskStore.usesGoogle(context)) {
            job.setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY);
        } else {
            job.setOverrideDeadline(1_000);
        }
        context.getSystemService(JobScheduler.class).schedule(job.build());
    }

    @Override
    public boolean onStartJob(JobParameters parameters) {
        running = true;
        again = false;
        this.parameters = parameters;
        if (TaskChannel.askApp(this::finish)) {
            return true;
        }
        FlutterLoader loader = FlutterInjector.instance().flutterLoader();
        loader.startInitialization(getApplicationContext());
        loader.ensureInitializationComplete(getApplicationContext(), null);
        engine = new FlutterEngine(getApplicationContext());
        TaskChannel.register(engine, getApplicationContext(), this::finish);
        engine.getDartExecutor().executeDartEntrypoint(new DartExecutor.DartEntrypoint(
                loader.findAppBundlePath(), "package:butterfly/services/task_widget.dart", "widgetMain"));
        return true;
    }

    private void finish() {
        if (parameters == null) {
            return;
        }
        JobParameters done = parameters;
        close();
        // Without a network the actions are still there. Then Android tries again.
        jobFinished(done, !again && TaskStore.hasActions(this));
        if (again) {
            schedule(this);
        }
    }

    private void close() {
        parameters = null;
        running = false;
        if (engine != null) {
            FlutterEngine old = engine;
            engine = null;
            // Not in the middle of its own message.
            new android.os.Handler(getMainLooper()).post(old::destroy);
        }
    }

    @Override
    public boolean onStopJob(JobParameters parameters) {
        close();
        return TaskStore.hasActions(this);
    }
}
