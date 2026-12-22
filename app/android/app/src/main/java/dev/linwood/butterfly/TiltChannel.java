package dev.linwood.butterfly;

import android.content.Context;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.view.Surface;
import android.view.WindowManager;

import androidx.annotation.NonNull;

import java.util.Arrays;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.EventChannel;

/**
 * Reports how the tablet is held, for the depth of the covers. The sensor only
 * runs while the app listens, which it does on its start page alone.
 */
final class TiltChannel implements EventChannel.StreamHandler, SensorEventListener {
    private static final String CHANNEL = "inkaro/neigung";
    private static final double STEP = 0.004;

    private final Context context;
    private EventChannel.EventSink sink;
    private double lastX = 9, lastY = 9;

    TiltChannel(@NonNull Context context, @NonNull BinaryMessenger messenger) {
        this.context = context;
        new EventChannel(messenger, CHANNEL).setStreamHandler(this);
    }

    private SensorManager manager() {
        return (SensorManager) context.getSystemService(Context.SENSOR_SERVICE);
    }

    @Override
    public void onListen(Object arguments, EventChannel.EventSink events) {
        SensorManager manager = manager();
        manager.unregisterListener(this);
        Sensor sensor = manager.getDefaultSensor(Sensor.TYPE_GRAVITY);
        if (sensor == null) {
            sensor = manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
        }
        if (sensor == null) {
            events.endOfStream();
            return;
        }
        sink = events;
        lastX = lastY = 9;
        manager.registerListener(this, sensor, SensorManager.SENSOR_DELAY_GAME);
    }

    @Override
    public void onCancel(Object arguments) {
        stop();
    }

    void stop() {
        sink = null;
        manager().unregisterListener(this);
    }

    @SuppressWarnings("deprecation")
    private int rotation() {
        return ((WindowManager) context.getSystemService(Context.WINDOW_SERVICE))
                .getDefaultDisplay().getRotation();
    }

    @Override
    public void onSensorChanged(SensorEvent event) {
        if (sink == null) {
            return;
        }
        double x = event.values[0] / SensorManager.GRAVITY_EARTH;
        double y = event.values[1] / SensorManager.GRAVITY_EARTH;
        // The sensor counts from the natural side of the device, not from the
        // way the picture is turned.
        switch (rotation()) {
            case Surface.ROTATION_90: {
                double old = x;
                x = -y;
                y = old;
                break;
            }
            case Surface.ROTATION_180:
                x = -x;
                y = -y;
                break;
            case Surface.ROTATION_270: {
                double old = x;
                x = y;
                y = -old;
                break;
            }
            default:
                break;
        }
        if (Math.abs(x - lastX) < STEP && Math.abs(y - lastY) < STEP) {
            return;
        }
        lastX = x;
        lastY = y;
        sink.success(Arrays.asList(x, y));
    }

    @Override
    public void onAccuracyChanged(Sensor sensor, int accuracy) {
    }
}
