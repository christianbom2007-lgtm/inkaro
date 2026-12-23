package dev.linwood.butterfly;

import android.content.ComponentName;
import android.content.ContentResolver;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;


public class MainActivity extends FlutterActivity {
    private static final String CHANNEL = "linwood.dev/butterfly";
    private static final String[] SYMBOLS = {
            "blau", "tuerkis", "gruen", "orange", "rot", "pink", "violett", "graphit"
    };
    private Map<String, Object> importIntent;
    private String wantedSymbol;
    private TiltChannel tilt;
    private Projector projector;
    private PenButtons penButtons;

    @Override
    protected void onStop() {
        super.onStop();
        // Some launchers close the app when its symbol changes, so this waits
        // until the person has left it.
        setSymbol(wantedSymbol);
    }

    private void setSymbol(@Nullable String wanted) {
        if (wanted == null || !Arrays.asList(SYMBOLS).contains(wanted)) {
            return;
        }
        // Enable the new entry first: the app is never without one.
        enableSymbol(wanted, true);
        for (String symbol : SYMBOLS) {
            if (!symbol.equals(wanted)) {
                enableSymbol(symbol, false);
            }
        }
    }

    private void enableSymbol(String symbol, boolean enabled) {
        ComponentName name = new ComponentName(
                getPackageName(), MainActivity.class.getPackage().getName() + ".Symbol_" + symbol);
        PackageManager manager = getPackageManager();
        int current = manager.getComponentEnabledSetting(name);
        boolean isEnabled = current == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
                ? symbol.equals(SYMBOLS[0])
                : current == PackageManager.COMPONENT_ENABLED_STATE_ENABLED;
        if (isEnabled == enabled) {
            return;
        }
        manager.setComponentEnabledSetting(
                name,
                enabled
                        ? PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                        : PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP);
    }

    @Override
    public boolean dispatchTouchEvent(MotionEvent event) {
        if (penButtons != null) {
            penButtons.motion(event);
        }
        return super.dispatchTouchEvent(event);
    }

    @Override
    public boolean dispatchGenericMotionEvent(MotionEvent event) {
        if (penButtons != null) {
            penButtons.motion(event);
        }
        return super.dispatchGenericMotionEvent(event);
    }

    @Override
    public boolean dispatchKeyEvent(@NonNull KeyEvent event) {
        if (penButtons != null && penButtons.key(event)) {
            return true;
        }
        // Function keys can arrive in touch mode with no focused Android view.
        if (getCurrentFocus() == null) {
            View flutterView = findViewById(FLUTTER_VIEW_ID);
            if (flutterView != null) {
                flutterView.requestFocus();
            }
        }
        return super.dispatchKeyEvent(event);
    }

    @Override
    @Nullable
    public String getInitialRoute() {
        String sheet = sheetRoute(getIntent());
        if (sheet != null) {
            return sheet;
        }
        if (handleIntent(getIntent())) {
            return "/intent";
        }
        return super.getInitialRoute();
    }

    @Override
    protected void onNewIntent(@NonNull Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        String sheet = sheetRoute(intent);
        if (sheet != null && getFlutterEngine() != null) {
            getFlutterEngine().getNavigationChannel().pushRoute(sheet);
            return;
        }
        if (handleIntent(intent) && getFlutterEngine() != null) {
            getFlutterEngine().getNavigationChannel().pushRoute("/intent");
        }
    }

    /** The page a printed sheet belongs to, read from its QR code by the camera app. */
    @Nullable
    private static String sheetRoute(@Nullable Intent intent) {
        Uri uri = intent == null ? null : intent.getData();
        if (uri == null || !"inkaro".equals(uri.getScheme())) {
            return null;
        }
        // From a widget.
        if ("start".equals(uri.getHost()) && uri.getEncodedPath() != null) {
            return "/start" + uri.getEncodedPath();
        }
        if (!"blatt".equals(uri.getHost())) {
            return null;
        }
        String query = uri.getEncodedQuery();
        return query == null ? null : "/blatt?" + query;
    }

    private boolean handleIntent(Intent intent) {
        String action = intent.getAction();
        String type = intent.getType();

        if (!Intent.ACTION_VIEW.equals(action)
                && !Intent.ACTION_EDIT.equals(action)
                && !Intent.ACTION_SEND.equals(action)) {
            return false;
        }
        Uri uri = intent.getData();
        if (uri == null) {
            uri = getParcelableExtraStream(intent);
        }
        if (uri == null && intent.getClipData() != null && intent.getClipData().getItemCount() > 0) {
            uri = intent.getClipData().getItemAt(0).getUri();
        }
        if (uri != null) {
            String scheme = uri.getScheme();
            if (!ContentResolver.SCHEME_CONTENT.equals(scheme)
                    && !ContentResolver.SCHEME_FILE.equals(scheme)
                    && !ContentResolver.SCHEME_ANDROID_RESOURCE.equals(scheme)) {
                return false;
            }
            if (type == null) {
                type = getContentResolver().getType(uri);
            }
            setImportIntent(type != null ? type : "application/octet-stream", uri.toString());
            return true;
        }
        if (Intent.ACTION_SEND.equals(action)) {
            String text = intent.getStringExtra(Intent.EXTRA_TEXT);
            if (text != null) {
                setImportIntent(type != null ? type : "text/plain", text.getBytes(StandardCharsets.UTF_8));
                return true;
            }
        }
        return false;
    }

    private void setImportIntent(String type, Object source) {
        Map<String, Object> payload = new HashMap<>();
        payload.put("type", type);
        payload.put("source", source);
        importIntent = payload;
    }

    @Nullable
    @SuppressWarnings("deprecation")
    private Uri getParcelableExtraStream(Intent intent) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            return intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri.class);
        }
        return intent.getParcelableExtra(Intent.EXTRA_STREAM);
    }

    @Override
    public void cleanUpFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        TaskChannel.detach();
        if (tilt != null) {
            tilt.stop();
            tilt = null;
        }
        if (projector != null) {
            projector.close();
            projector = null;
        }
        if (penButtons != null) {
            penButtons.stop();
            penButtons = null;
        }
        super.cleanUpFlutterEngine(flutterEngine);
    }

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        TaskChannel.attach(flutterEngine, getApplicationContext());
        penButtons = new PenButtons(flutterEngine.getDartExecutor().getBinaryMessenger());
        tilt = new TiltChannel(this, flutterEngine.getDartExecutor().getBinaryMessenger());
        projector = new Projector(this, flutterEngine.getDartExecutor().getBinaryMessenger());
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL)
                .setMethodCallHandler((call, result) -> {
                    if (call.method.equals("getImportIntent")) {
                        result.success(importIntent);
                    } else if (call.method.equals("setSymbol")) {
                        wantedSymbol = call.arguments();
                        result.success(null);
                    } else if (call.method.equals("stayAwake")) {
                        try {
                            if (Boolean.TRUE.equals(call.arguments())) {
                                SignInService.start(this);
                            } else {
                                SignInService.stop(this);
                            }
                            result.success(null);
                        } catch (RuntimeException error) {
                            // The sign-in also works without, if it is quick.
                            result.error("stayAwake", error.toString(), null);
                        }
                    } else {
                        result.notImplemented();
                    }
                });
    }
}
