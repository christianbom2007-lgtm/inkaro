package dev.linwood.butterfly;

import android.app.Activity;
import android.app.Presentation;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Point;
import android.graphics.RectF;
import android.hardware.display.DisplayManager;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Display;
import android.view.View;
import android.view.WindowManager;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.nio.ByteBuffer;
import java.util.HashMap;
import java.util.Map;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** Shows pages on a second screen while the tablet shows something else. */
final class Projector implements MethodChannel.MethodCallHandler, DisplayManager.DisplayListener {
    private final Activity activity;
    private final MethodChannel channel;
    private final DisplayManager displays;
    @Nullable
    private Screen screen;

    Projector(Activity activity, BinaryMessenger messenger) {
        this.activity = activity;
        displays = (DisplayManager) activity.getSystemService(Context.DISPLAY_SERVICE);
        channel = new MethodChannel(messenger, "inkaro/beamer");
        channel.setMethodCallHandler(this);
        displays.registerDisplayListener(this, new Handler(Looper.getMainLooper()));
    }

    void close() {
        displays.unregisterDisplayListener(this);
        channel.setMethodCallHandler(null);
        hide();
    }

    private void hide() {
        if (screen != null) {
            screen.dismiss();
            screen = null;
        }
    }

    @Nullable
    private Display second() {
        Display[] found = displays.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION);
        return found.length == 0 ? null : found[0];
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "screen":
                result.success(size(second()));
                return;
            case "show":
                try {
                    result.success(show(call));
                } catch (RuntimeException | OutOfMemoryError error) {
                    // The screen may be gone a moment before Android says so.
                    hide();
                    result.success(false);
                }
                return;
            case "point":
                if (screen != null) {
                    Double x = call.argument("x");
                    Double y = call.argument("y");
                    screen.point(x, y);
                }
                result.success(null);
                return;
            case "close":
                hide();
                result.success(null);
                return;
            default:
                result.notImplemented();
        }
    }

    @SuppressWarnings("deprecation")
    @Nullable
    private static Map<String, Object> size(@Nullable Display display) {
        if (display == null) {
            return null;
        }
        Point size = new Point();
        display.getRealSize(size);
        Map<String, Object> result = new HashMap<>();
        result.put("width", size.x);
        result.put("height", size.y);
        result.put("name", display.getName());
        return result;
    }

    private boolean show(MethodCall call) {
        byte[] pixels = call.argument("pixels");
        Integer width = call.argument("width");
        Integer height = call.argument("height");
        Display display = second();
        if (display == null || pixels == null || width == null || height == null
                || width <= 0 || height <= 0 || (long) width * height * 4 != pixels.length) {
            return false;
        }
        Bitmap picture = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
        picture.copyPixelsFromBuffer(ByteBuffer.wrap(pixels));
        if (screen == null || screen.getDisplay().getDisplayId() != display.getDisplayId()) {
            hide();
            screen = new Screen(activity, display);
            screen.show();
        }
        screen.show(picture);
        return true;
    }

    private void changed() {
        channel.invokeMethod("changed", size(second()));
    }

    @Override
    public void onDisplayAdded(int id) {
        changed();
    }

    @Override
    public void onDisplayRemoved(int id) {
        if (screen != null && screen.getDisplay().getDisplayId() == id) {
            hide();
        }
        changed();
    }

    @Override
    public void onDisplayChanged(int id) {
        // Also comes with every change of brightness.
    }

    private static final class Screen extends Presentation {
        private final Page page;

        Screen(Activity activity, Display display) {
            super(activity, display);
            page = new Page(activity);
        }

        @Override
        protected void onCreate(Bundle state) {
            super.onCreate(state);
            setContentView(page);
            if (getWindow() != null) {
                getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            }
        }

        void show(Bitmap picture) {
            page.picture = picture;
            page.invalidate();
        }

        void point(@Nullable Double x, @Nullable Double y) {
            page.x = x == null ? -1 : x.floatValue();
            page.y = y == null ? -1 : y.floatValue();
            page.invalidate();
        }
    }

    private static final class Page extends View {
        private final Paint smooth = new Paint(Paint.FILTER_BITMAP_FLAG);
        private final Paint dot = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF place = new RectF();
        @Nullable
        private Bitmap picture;
        private float x = -1, y = -1;

        Page(Context context) {
            super(context);
            setBackgroundColor(Color.BLACK);
        }

        @Override
        protected void onDraw(@NonNull Canvas canvas) {
            super.onDraw(canvas);
            Bitmap picture = this.picture;
            if (picture == null) {
                return;
            }
            float scale = Math.min(getWidth() / (float) picture.getWidth(),
                    getHeight() / (float) picture.getHeight());
            float width = picture.getWidth() * scale;
            float height = picture.getHeight() * scale;
            place.set(0, 0, width, height);
            place.offset((getWidth() - width) / 2, (getHeight() - height) / 2);
            canvas.drawBitmap(picture, null, place, smooth);
            if (x < 0 || y < 0) {
                return;
            }
            float size = getHeight() / 90f;
            float left = place.left + x * width;
            float top = place.top + y * height;
            dot.setColor(0x55FF3B30);
            canvas.drawCircle(left, top, size * 2, dot);
            dot.setColor(0xFFFF3B30);
            canvas.drawCircle(left, top, size, dot);
        }
    }
}
