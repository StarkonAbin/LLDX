package app.cabledisplay;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;
import android.os.Build;
import android.view.MotionEvent;
import android.view.View;

import java.util.ArrayList;
import java.util.List;

/** Drag the corners to choose the picture area, or drag inside it to move it. */
final class CropView extends View {
    private final RectF box = new RectF(); // Fractions of the screen
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float dp;
    /** Called with the centre of the box in pixels, so other views can follow it. */
    interface Follower { void moved(float x, float y); }
    Follower follower;
    private int grabbed = -1; // 0-3: corners (bit 0 right, bit 1 bottom), 4: whole box
    private float lastX, lastY;

    CropView(Context c, float[] start) {
        super(c);
        dp = getResources().getDisplayMetrics().density;
        box.set(start[0], start[1], start[2], start[3]);
    }

    float[] value() { return new float[]{box.left, box.top, box.right, box.bottom}; }

    void reset() { box.set(0, 0, 1, 1); changed(); }

    private void changed() {
        invalidate();
        if (follower != null) follower.moved(box.centerX() * getWidth(), box.centerY() * getHeight());
    }

    /** Handles sit inside the corners, clear of the edge swipes that Android keeps for itself. */
    private float handleX(int i) { return (i & 1) == 0 ? box.left * getWidth() + 46 * dp : box.right * getWidth() - 46 * dp; }
    private float handleY(int i) {
        if ((i & 2) == 0) return box.top * getHeight() + 46 * dp;
        // Some phones (vivo, for one) also shrink the app on a swipe from a bottom corner, so stay well above those.
        return Math.min(box.bottom * getHeight() - 46 * dp, getHeight() - 100 * dp);
    }

    @Override protected void onDraw(Canvas c) {
        int w = getWidth(), h = getHeight();
        int[] a = Aspect.area(Aspect.CUSTOM, value(), w, h);
        float l = a[0], t = a[1], r = l + a[2], b = t + a[3];
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(0xFF000000);
        c.drawRect(0, 0, w, t, paint); c.drawRect(0, b, w, h, paint);
        c.drawRect(0, t, l, b, paint); c.drawRect(r, t, w, b, paint);
        paint.setColor(0xB0202428);
        c.drawRect(l, t, r, b, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setColor(0xFF5B9BFF);
        paint.setStrokeWidth(2 * dp);
        c.drawRect(l + dp, t + dp, r - dp, b - dp, paint);
        // Thick corner marks: if any part of one is hidden, the screen is cutting that corner off.
        paint.setColor(0xFFFF5A0A);
        paint.setStrokeWidth(5 * dp);
        float m = 2.5f * dp, len = 30 * dp;
        for (int i = 0; i < 4; i++) {
            float x = (i & 1) == 0 ? l + m : r - m, y = (i & 2) == 0 ? t + m : b - m;
            float dx = (i & 1) == 0 ? len : -len, dy = (i & 2) == 0 ? len : -len;
            c.drawLine(x - Math.signum(dx) * m, y, x + dx, y, paint);
            c.drawLine(x, y - Math.signum(dy) * m, x, y + dy, paint);
        }
        paint.setStyle(Paint.Style.FILL);
        for (int i = 0; i < 4; i++) c.drawCircle(handleX(i), handleY(i), 13 * dp, paint);
        paint.setTextAlign(Paint.Align.CENTER);
        paint.setColor(Color.WHITE);
        paint.setTextSize(34 * dp);
        paint.setFakeBoldText(true);
        c.drawText(Aspect.name(a[2], a[3]), (l + r) / 2, (t + b) / 2 - 22 * dp, paint);
        paint.setFakeBoldText(false);
        paint.setTextSize(20 * dp);
        c.drawText(a[2] + " × " + a[3], (l + r) / 2, (t + b) / 2 + 8 * dp, paint);
    }

    @Override protected void onLayout(boolean changed, int l, int t, int r, int b) {
        post(this::changed);
        if (Build.VERSION.SDK_INT < 29) return;
        // Keep the system's back gesture away from the corners (Android limits how tall this may be).
        int s = (int) (96 * dp), w = r - l, h = b - t;
        List<Rect> keep = new ArrayList<>();
        for (int x : new int[]{0, w - s}) for (int y : new int[]{0, h - s}) keep.add(new Rect(x, y, x + s, y + s));
        setSystemGestureExclusionRects(keep);
    }

    @Override public boolean onTouchEvent(MotionEvent e) {
        float x = e.getX() / getWidth(), y = e.getY() / getHeight();
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                grabbed = hit(e.getX(), e.getY());
                break;
            case MotionEvent.ACTION_MOVE:
                drag(x - lastX, y - lastY);
                changed();
                break;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL:
                grabbed = -1;
        }
        lastX = x; lastY = y;
        return true;
    }

    private int hit(float px, float py) {
        int best = -1;
        double bestD = 64 * dp;
        for (int i = 0; i < 4; i++) {
            double d = Math.hypot(px - handleX(i), py - handleY(i));
            if (d < bestD) { bestD = d; best = i; }
        }
        return best >= 0 ? best : box.contains(px / getWidth(), py / getHeight()) ? 4 : -1;
    }

    private void drag(float dx, float dy) {
        final float min = 0.45f; // Smallest share of the screen, so the box always stays usable
        if (grabbed == 4) {
            dx = Math.max(-box.left, Math.min(1 - box.right, dx));
            dy = Math.max(-box.top, Math.min(1 - box.bottom, dy));
            box.offset(dx, dy);
        } else if (grabbed >= 0) {
            if ((grabbed & 1) == 0) box.left = Math.max(0, Math.min(box.right - min, box.left + dx));
            else box.right = Math.min(1, Math.max(box.left + min, box.right + dx));
            if ((grabbed & 2) == 0) box.top = Math.max(0, Math.min(box.bottom - min, box.top + dy));
            else box.bottom = Math.min(1, Math.max(box.top + min, box.bottom + dy));
        }
    }
}
