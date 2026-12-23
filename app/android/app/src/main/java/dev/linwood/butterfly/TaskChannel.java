package dev.linwood.butterfly;

import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Build;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

/** The way between the widget and the Dart side in task_widget.dart. */
final class TaskChannel {
    /** The channel of the app with a window, if there is one. */
    private static MethodChannel app;

    private TaskChannel() {
    }

    static MethodChannel register(FlutterEngine engine, Context context, @Nullable Runnable finished) {
        MethodChannel channel = new MethodChannel(
                engine.getDartExecutor().getBinaryMessenger(), "inkaro/aufgaben");
        channel.setMethodCallHandler((call, result) -> {
            try {
                switch (call.method) {
                    case "show":
                        if (!Boolean.FALSE.equals(call.argument("known"))) {
                            TaskStore.show(context, call.argument("tasks"),
                                    Boolean.TRUE.equals(call.argument("google")));
                        }
                        TaskWidget.refresh(context);
                        result.success(null);
                        break;
                    case "day":
                        TaskStore.day(context, call.arguments());
                        DayWidget.refresh(context);
                        SmallWidgets.refresh(context);
                        result.success(null);
                        break;
                    case "recent":
                        TaskStore.recent(context, call.arguments());
                        SmallWidgets.refresh(context);
                        result.success(null);
                        break;
                    case "take":
                        result.success(TaskStore.take(context));
                        break;
                    case "settle":
                    case "later":
                        TaskStore.settle(context, call.arguments(), call.method.equals("settle"));
                        result.success(null);
                        break;
                    case "pin":
                        result.success(pin(context, widget(call.arguments())));
                        break;
                    case "settings":
                        context.startActivity(new Intent(context, TaskLookActivity.class)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
                        result.success(null);
                        break;
                    case "finished":
                        result.success(null);
                        if (finished != null) {
                            finished.run();
                        }
                        // The app was opened in the meantime and does not know yet.
                        if (app != null) {
                            app.invokeMethod("changed", null);
                        }
                        break;
                    default:
                        result.notImplemented();
                }
            } catch (Exception error) {
                result.error("aufgaben", error.toString(), null);
            }
        });
        return channel;
    }

    static void attach(FlutterEngine engine, Context context) {
        app = register(engine, context, null);
    }

    static void detach() {
        app = null;
    }

    /** Lets the running app do the work. False if there is none. */
    static boolean askApp(Runnable finished) {
        if (app == null) {
            return false;
        }
        app.invokeMethod("changed", null, new MethodChannel.Result() {
            @Override
            public void success(@Nullable Object result) {
                finished.run();
            }

            @Override
            public void error(@NonNull String code, @Nullable String message, @Nullable Object details) {
                finished.run();
            }

            @Override
            public void notImplemented() {
                finished.run();
            }
        });
        return true;
    }

    private static Class<?> widget(@Nullable String name) {
        switch (name == null ? "" : name) {
            case "day":
                return DayWidget.class;
            case "countdown":
                return CountdownWidget.class;
            case "start":
                return StartWidget.class;
            case "month":
                return MonthWidget.class;
            case "recent":
                return RecentWidget.class;
            default:
                return TaskWidget.class;
        }
    }

    private static boolean pin(Context context, Class<?> widget) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return false;
        }
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        return manager.isRequestPinAppWidgetSupported()
                && manager.requestPinAppWidget(new ComponentName(context, widget), null, null);
    }
}
