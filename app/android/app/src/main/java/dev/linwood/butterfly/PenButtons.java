package dev.linwood.butterfly;

import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;

import androidx.annotation.NonNull;

import java.util.HashMap;
import java.util.Map;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;

/**
 * Pens report their buttons in different ways. Flutter only knows the one where
 * every movement carries the state of the button. Others send a key instead, or
 * the numbers that Android used before version 6. This passes those on.
 */
final class PenButtons {
    private static final String CHANNEL = "inkaro/stiftknopf";
    private static final int FIRST = 1;
    private static final int SECOND = 2;

    /** What a Lenovo Tab Pen Plus sends since 2024, a key only Lenovo has. */
    private static final int LENOVO_PEN_CLICK = 604;

    private final MethodChannel channel;
    private final Map<Integer, Integer> learned = new HashMap<>();
    private boolean learning;
    private boolean learnsUp;
    private int learnedCode = KeyEvent.KEYCODE_UNKNOWN;

    /** The pen reports its button with every movement, so its keys are extra. */
    private boolean movementsTell;
    private int oldButtons;

    PenButtons(@NonNull BinaryMessenger messenger) {
        channel = new MethodChannel(messenger, CHANNEL);
        channel.setMethodCallHandler((call, result) -> {
            switch (call.method) {
                case "keys":
                    learned.clear();
                    Map<Integer, Integer> keys = call.arguments();
                    if (keys != null) {
                        learned.putAll(keys);
                    }
                    result.success(null);
                    break;
                case "learn":
                    learning = Boolean.TRUE.equals(call.arguments());
                    result.success(null);
                    break;
                default:
                    result.notImplemented();
            }
        });
    }

    void stop() {
        channel.setMethodCallHandler(null);
    }

    /** True if the key belongs to the pen and nothing else may use it. */
    boolean key(@NonNull KeyEvent event) {
        int code = event.getKeyCode();
        boolean down = event.getAction() == KeyEvent.ACTION_DOWN;
        if (learnsUp && code == learnedCode && !down) {
            learnsUp = false;
            return true;
        }
        if (learning && down && canBeLearned(code)) {
            learning = false;
            learnsUp = true;
            learnedCode = code;
            Map<String, Object> found = new HashMap<>();
            found.put("code", code);
            found.put("name", KeyEvent.keyCodeToString(code));
            InputDevice device = event.getDevice();
            found.put("device", device == null ? "" : device.getName());
            channel.invokeMethod("learned", found);
            return true;
        }
        Integer own = learned.get(code);
        int button = own != null ? own : usual(code);
        if (button == 0) {
            return false;
        }
        if (event.getRepeatCount() == 0 && (own != null || !movementsTell)) {
            Map<String, Object> change = new HashMap<>();
            change.put("button", button);
            change.put("down", down);
            channel.invokeMethod("key", change);
        }
        return true;
    }

    /** Keys that belong to the tablet itself are never taken away from it. */
    private static boolean canBeLearned(int code) {
        switch (code) {
            case KeyEvent.KEYCODE_UNKNOWN:
            case KeyEvent.KEYCODE_BACK:
            case KeyEvent.KEYCODE_HOME:
            case KeyEvent.KEYCODE_APP_SWITCH:
            case KeyEvent.KEYCODE_POWER:
            case KeyEvent.KEYCODE_VOLUME_UP:
            case KeyEvent.KEYCODE_VOLUME_DOWN:
            case KeyEvent.KEYCODE_VOLUME_MUTE:
                return false;
            default:
                return true;
        }
    }

    private static int usual(int code) {
        switch (code) {
            case KeyEvent.KEYCODE_STYLUS_BUTTON_PRIMARY:
            case LENOVO_PEN_CLICK:
                return FIRST;
            case KeyEvent.KEYCODE_STYLUS_BUTTON_SECONDARY:
            case KeyEvent.KEYCODE_STYLUS_BUTTON_TERTIARY:
                return SECOND;
            default:
                return 0;
        }
    }

    void motion(@NonNull MotionEvent event) {
        int index = event.getActionIndex();
        if (event.getToolType(index) != MotionEvent.TOOL_TYPE_STYLUS) {
            return;
        }
        int state = event.getButtonState();
        int stylus = MotionEvent.BUTTON_STYLUS_PRIMARY | MotionEvent.BUTTON_STYLUS_SECONDARY;
        if ((state & stylus) != 0 && !movementsTell) {
            movementsTell = true;
            channel.invokeMethod("movementsTell", null);
        }
        int buttons = 0;
        if ((state & stylus) == 0) {
            if ((state & MotionEvent.BUTTON_SECONDARY) != 0) {
                buttons |= FIRST;
            }
            if ((state & MotionEvent.BUTTON_TERTIARY) != 0) {
                buttons |= SECOND;
            }
        }
        if (buttons != oldButtons) {
            oldButtons = buttons;
            channel.invokeMethod("held", buttons);
        }
    }
}
