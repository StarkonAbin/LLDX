package app.cabledisplay;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.transition.AutoTransition;
import android.transition.TransitionManager;
import android.view.Choreographer;
import android.view.Display;
import android.view.Gravity;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.view.RoundedCorner;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Full-screen video surface. All streaming work happens in {@link Receiver}. */
public class MainActivity extends Activity implements SurfaceHolder.Callback, Receiver.Listener {
    private FrameLayout root;
    private SurfaceView video;
    private TextView status;
    private Receiver receiver;
    private LinearLayout bar;  // Buttons at the top right; the first expands into the aspect ratio choices
    private ImageView performance;
    private TextView fps;      // Counter at the top left
    private boolean streaming;
    private int lastShown, seen; // Receiver.shown at the last refresh; refreshes with a new picture since countedAt
    private long countedAt;
    private final Choreographer.FrameCallback count = this::count;
    private View choices;
    private LinearLayout chips;
    private FrameLayout editor; // Custom area editor, while open
    private final Runnable hideBar = () -> bar.animate().alpha(0).setDuration(250).withEndAction(() -> {
        bar.setVisibility(View.GONE);
        choices.setVisibility(View.GONE);
    });
    private int videoW, videoH, videoFps;
    private float askedRate = Float.MAX_VALUE;

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        if (Build.VERSION.SDK_INT >= 28) {
            WindowManager.LayoutParams a = getWindow().getAttributes();
            a.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
            getWindow().setAttributes(a);
        }
        root = new FrameLayout(this);
        root.setBackgroundColor(Color.BLACK);
        video = new SurfaceView(this);
        root.addView(video, new FrameLayout.LayoutParams(-1, -1, Gravity.CENTER));
        status = new TextView(this);
        status.setTextColor(Color.WHITE);
        status.setTextSize(20);
        status.setGravity(Gravity.CENTER);
        root.addView(status, new FrameLayout.LayoutParams(-1, -1));
        root.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> {
            if (r - l != or - ol || b - t != ob - ot) root.post(this::fitVideo);
        });
        root.addView(bar = buildBar(), new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.RIGHT));
        fps = new TextView(this);
        fps.setTextColor(0xFF34E05A);
        fps.setTextSize(14);
        fps.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        fps.setShadowLayer(px(2), 0, 0, Color.BLACK); // Readable on bright pictures too
        fps.setVisibility(View.GONE);
        root.addView(fps, new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.LEFT));
        root.setOnClickListener(v -> { expand(false); showBar(); });
        setContentView(root);
        saveToken(getIntent());
        video.getHolder().addCallback(this);
        onStatus(getString(R.string.waiting));
    }

    @Override protected void onNewIntent(Intent i) {
        super.onNewIntent(i);
        saveToken(i);
        // The Mac may have restarted with a new token, so reconnect with it.
        if (receiver != null) { stopReceiver(); startReceiver(); }
    }

    /** The Mac passes a pairing token when it launches us; it is required to receive the screen. */
    private void saveToken(Intent i) {
        String t = i == null ? null : i.getStringExtra("token");
        if (t != null) getPreferences(MODE_PRIVATE).edit().putString("token", t).apply();
    }

    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (focused) root.setSystemUiVisibility(View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                | View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                | View.SYSTEM_UI_FLAG_LAYOUT_STABLE | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
    }

    @Override public void surfaceCreated(SurfaceHolder h) { startReceiver(); }
    @Override public void surfaceChanged(SurfaceHolder h, int f, int w, int hh) { }
    @Override public void surfaceDestroyed(SurfaceHolder h) {
        stopReceiver();
        streaming = false;
        updateFps(); // No counting in the background
    }

    private void startReceiver() {
        String token = getPreferences(MODE_PRIVATE).getString("token", "");
        receiver = new Receiver(video.getHolder().getSurface(), getWindowManager().getDefaultDisplay(), token, aspect(), custom(), this);
        receiver.start();
    }

    private void stopReceiver() {
        if (receiver != null) receiver.shutdown();
        receiver = null;
    }

    @Override public void onStatus(String text) {
        runOnUiThread(() -> {
            status.setText(text == null ? "" : text);
            status.setBackgroundColor(text == null ? Color.TRANSPARENT : Color.BLACK);
            streaming = text == null;
            showBar();
            updateFps();
        });
    }

    @Override public void onAspect(String c) {
        if (Aspect.CUSTOM.equals(c) || !java.util.Arrays.asList(Aspect.CHOICES).contains(c)) return;
        runOnUiThread(() -> {
            if (editor != null) closeEditor();
            choose(c);
        });
    }

    @Override public void onVideoFormat(int w, int h, int fps) {
        runOnUiThread(() -> {
            videoW = w; videoH = h;
            fitVideo();
            videoFps = fps;
            pickRefreshRate(fps, Float.MAX_VALUE);
        });
    }

    /** Refused: asking for too much can leave some devices at 60 Hz, so ask for the next rate down. */
    @Override public void onPanelTooSlow(int panelRate) {
        runOnUiThread(() -> {
            if (askedRate > panelRate + 1) pickRefreshRate(videoFps, askedRate - 1);
        });
    }

    /** Largest rectangle with the video's aspect ratio, centred in the chosen part of the screen. */
    private void fitVideo() {
        int rw = root.getWidth(), rh = root.getHeight();
        if (videoW == 0 || rw == 0 || rh == 0) return;
        int[] a = Aspect.area(aspect(), custom(), rw, rh);
        double s = Math.min(a[2] / (double) videoW, a[3] / (double) videoH);
        int w = (int) Math.round(videoW * s), h = (int) Math.round(videoH * s);
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(w, h, Gravity.TOP | Gravity.LEFT);
        p.leftMargin = a[0] + (a[2] - w) / 2;
        p.topMargin = a[1] + (a[3] - h) / 2;
        FrameLayout.LayoutParams old = (FrameLayout.LayoutParams) video.getLayoutParams();
        if (old.width == w && old.height == h && old.leftMargin == p.leftMargin && old.topMargin == p.topMargin
                && old.gravity == p.gravity) return;
        video.setLayoutParams(p);
    }

    // Aspect ratio

    private SharedPreferences prefs() { return getPreferences(MODE_PRIVATE); }
    private String aspect() { return prefs().getString("aspect", Aspect.NATIVE); }

    private float[] custom() {
        String v = prefs().getString("custom", null);
        if (v == null) return clearOfCorners();
        String[] f = v.split(",");
        float[] out = new float[4];
        for (int i = 0; i < 4; i++) out[i] = Float.parseFloat(f[i]);
        return out;
    }

    /** Starting point for Custom: just small enough that the rounded corners cut nothing off. */
    private float[] clearOfCorners() {
        float radius = 0;
        WindowInsets in = root.getRootWindowInsets();
        if (Build.VERSION.SDK_INT >= 31 && in != null)
            for (int i = 0; i < 4; i++) {
                RoundedCorner c = in.getRoundedCorner(i);
                if (c != null) radius = Math.max(radius, c.getRadius());
            }
        // A square corner touches a quarter circle when inset by r * (1 - 1/sqrt 2) on both sides.
        float inset = radius * 0.293f, x = inset / Math.max(1, root.getWidth()), y = inset / Math.max(1, root.getHeight());
        return new float[]{x, y, 1 - x, 1 - y};
    }

    private LinearLayout buildBar() {
        chips = new LinearLayout(this);
        for (String c : Aspect.CHOICES) chips.addView(button(c, v -> { if (c.equals(Aspect.CUSTOM)) edit(); else choose(c); }));
        HorizontalScrollView scroll = new HorizontalScrollView(this);
        scroll.setHorizontalScrollBarEnabled(false);
        scroll.addView(chips);
        scroll.setOnScrollChangeListener((v, x, y, ox, oy) -> showBar()); // Still in use
        scroll.setVisibility(View.GONE);
        choices = scroll;

        ImageView settings = iconButton(R.drawable.ic_display, R.string.display_preferences,
                v -> { expand(choices.getVisibility() != View.VISIBLE); showBar(); });
        performance = iconButton(R.drawable.ic_performance, R.string.performance, v -> {
            prefs().edit().putBoolean("fps", !showsFps()).apply();
            updateFps();
            showBar();
        });

        LinearLayout l = new LinearLayout(this);
        l.setGravity(Gravity.CENTER_VERTICAL);
        l.setVisibility(View.GONE);
        // Weight lets the choices shrink and scroll on narrow screens instead of pushing the buttons out.
        l.addView(scroll, new LinearLayout.LayoutParams(-2, -2, 1));
        l.addView(settings);
        l.addView(performance);
        return l;
    }

    private ImageView iconButton(int icon, int name, View.OnClickListener l) {
        ImageView i = new ImageView(this);
        i.setImageResource(icon);
        i.setScaleType(ImageView.ScaleType.CENTER);
        i.setContentDescription(getString(name));
        i.setBackground(pill(0xE62A2D33));
        i.setOnClickListener(l);
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(px(48), px(48));
        p.setMargins(px(4), px(4), px(4), px(4));
        i.setLayoutParams(p);
        return i;
    }

    // Performance

    private boolean showsFps() { return prefs().getBoolean("fps", false); }

    private void updateFps() {
        boolean on = showsFps() && streaming && editor == null;
        Choreographer.getInstance().removeFrameCallback(count);
        fps.setVisibility(on ? View.VISIBLE : View.GONE);
        if (!on) return;
        fps.setText("– fps");
        countedAt = 0;
        Choreographer.getInstance().postFrameCallback(count);
    }

    /**
     * Runs at every screen refresh while the counter is on. Pictures arriving within one refresh count once, because
     * only the last of them is seen. A still picture is not sent again, so it counts as 0.
     */
    private void count(long now) {
        int shown = receiver == null ? 0 : receiver.shown;
        if (shown != lastShown) seen++;
        lastShown = shown;
        if (countedAt == 0) {
            countedAt = now;
            seen = 0;
        } else if (now - countedAt >= 1_000_000_000L) {
            fps.setText(Math.round(seen * 1e9 / (now - countedAt)) + " fps");
            countedAt = now;
            seen = 0;
        }
        Choreographer.getInstance().postFrameCallback(count);
    }

    private void expand(boolean open) {
        if ((choices.getVisibility() == View.VISIBLE) == open) return;
        TransitionManager.beginDelayedTransition(bar, new AutoTransition().setDuration(180));
        choices.setVisibility(open ? View.VISIBLE : View.GONE);
    }

    /** Shows the buttons (and the choices, if open) until the screen has been left alone for a while. */
    private void showBar() {
        if (editor != null) return;
        for (int i = 0; i < chips.getChildCount(); i++) paint((TextView) chips.getChildAt(i), Aspect.CHOICES[i].equals(aspect()));
        performance.setBackground(pill(showsFps() ? 0xFF2660F5 : 0xE62A2D33));
        // Keep the buttons and the counter clear of rounded corners.
        float[] safe = clearOfCorners();
        FrameLayout.LayoutParams p = (FrameLayout.LayoutParams) bar.getLayoutParams();
        int inset = Math.round(safe[0] * root.getWidth());
        if (p.topMargin != inset + px(8)) {
            p.setMargins(inset + px(12), inset + px(8), inset + px(12), 0);
            bar.setLayoutParams(p);
            FrameLayout.LayoutParams f = (FrameLayout.LayoutParams) fps.getLayoutParams();
            f.setMargins(inset + px(12), inset + px(8), 0, 0);
            fps.setLayoutParams(f);
        }
        bar.animate().cancel();
        bar.setAlpha(1);
        bar.setVisibility(View.VISIBLE);
        bar.removeCallbacks(hideBar);
        bar.postDelayed(hideBar, choices.getVisibility() == View.VISIBLE ? 5000 : 3000);
    }

    private void choose(String c) {
        boolean same = c.equals(aspect()) && !c.equals(Aspect.CUSTOM);
        prefs().edit().putString("aspect", c).apply();
        showBar();
        if (same) return;
        fitVideo();
        // Reconnect to tell the Mac the new shape; it carries on in the same mode.
        if (receiver != null) { stopReceiver(); startReceiver(); }
    }

    private void edit() {
        bar.removeCallbacks(hideBar);
        bar.setVisibility(View.GONE);
        choices.setVisibility(View.GONE);
        CropView crop = new CropView(this, custom());
        editor = new FrameLayout(this);
        editor.addView(crop, new FrameLayout.LayoutParams(-1, -1));
        LinearLayout row = new LinearLayout(this);
        row.addView(button("Cancel", v -> closeEditor()));
        row.addView(button("Full screen", v -> crop.reset()));
        TextView done = button("Done", v -> {
            float[] c = crop.value();
            prefs().edit().putString("custom", c[0] + "," + c[1] + "," + c[2] + "," + c[3]).apply();
            closeEditor();
            choose(Aspect.CUSTOM);
        });
        paint(done, true);
        row.addView(done);
        editor.addView(row, new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.LEFT));
        crop.follower = (x, y) -> { row.setX(x - row.getWidth() / 2f); row.setY(y + px(20)); };
        status.setVisibility(View.INVISIBLE); // Its text would show through behind the numbers
        root.addView(editor, new FrameLayout.LayoutParams(-1, -1));
        updateFps(); // Out of the way of the corner handle
    }

    private void closeEditor() {
        root.removeView(editor);
        status.setVisibility(View.VISIBLE);
        editor = null;
        showBar();
        updateFps();
    }

    @Override public void onBackPressed() { if (editor != null) closeEditor(); else super.onBackPressed(); }

    private int px(float dp) { return Math.round(dp * getResources().getDisplayMetrics().density); }

    private TextView button(String text, View.OnClickListener l) {
        TextView t = new TextView(this);
        t.setText(text);
        t.setTextSize(15);
        t.setGravity(Gravity.CENTER);
        t.setMinWidth(px(60));
        t.setMinHeight(px(48));
        t.setPadding(px(14), 0, px(14), 0);
        t.setOnClickListener(l);
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2);
        p.setMargins(px(4), px(4), px(4), px(4));
        t.setLayoutParams(p);
        paint(t, false);
        return t;
    }

    private GradientDrawable pill(int color) {
        GradientDrawable g = new GradientDrawable();
        g.setCornerRadius(px(24));
        g.setColor(color);
        return g;
    }

    private void paint(TextView t, boolean selected) {
        t.setBackground(pill(selected ? 0xFF2660F5 : 0xE62A2D33));
        t.setTextColor(Color.WHITE);
        t.setSelected(selected);
    }

    /** Prefer the fastest panel mode that is a whole multiple of the stream rate, else the fastest. */
    private void pickRefreshRate(int fps, float below) {
        Display d = getWindowManager().getDefaultDisplay();
        Display.Mode cur = d.getMode(), best = null;
        double bestScore = -1;
        for (Display.Mode m : d.getSupportedModes()) {
            if (m.getPhysicalWidth() != cur.getPhysicalWidth() || m.getRefreshRate() >= below) continue;
            double ratio = m.getRefreshRate() / fps;
            boolean multiple = ratio > 0.98 && Math.abs(ratio - Math.round(ratio)) < 0.02;
            double score = m.getRefreshRate() + (multiple ? 1000 : 0);
            if (score > bestScore) { bestScore = score; best = m; }
        }
        if (best == null) return;
        askedRate = best.getRefreshRate();
        WindowManager.LayoutParams a = getWindow().getAttributes();
        a.preferredDisplayModeId = best.getModeId();
        getWindow().setAttributes(a);
    }
}
