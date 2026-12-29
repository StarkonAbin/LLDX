package app.cabledisplay;

import java.util.Locale;

/** Which part of the screen to use. Plain Java, so it can be tested without a device. */
final class Aspect {
    static final String NATIVE = "Native", CUSTOM = "Custom";
    static final String[] CHOICES = {NATIVE, "21:9", "18:9", "16:9", "16:10", "5:4", "4:3", CUSTOM};
    /** Sizes are multiples of this, which every video codec accepts. */
    static final int STEP = 8;

    /**
     * The picture area as {left, top, width, height} in pixels of a w x h screen.
     * @param custom left, top, right, bottom as fractions of the screen; used only for CUSTOM
     */
    static int[] area(String choice, float[] custom, int w, int h) {
        if (CUSTOM.equals(choice) && custom != null) {
            int cw = Math.max(STEP, down((custom[2] - custom[0]) * w)), ch = Math.max(STEP, down((custom[3] - custom[1]) * h));
            int l = Math.round(custom[0] * w), t = Math.round(custom[1] * h);
            return new int[]{Math.max(0, Math.min(l, w - cw)), Math.max(0, Math.min(t, h - ch)), cw, ch};
        }
        double r = ratio(choice);
        if (r == 0) return new int[]{0, 0, w & ~1, h & ~1};
        int cw = down(Math.min(w, h * r)), ch = down(Math.min(h, w / r));
        return new int[]{(w - cw) / 2, (h - ch) / 2, cw, ch};
    }

    /** Width / height for "16:9" style names, 0 for anything else. */
    static double ratio(String choice) {
        int i = choice.indexOf(':');
        return i < 0 ? 0 : Double.parseDouble(choice.substring(0, i)) / Double.parseDouble(choice.substring(i + 1));
    }

    /** "16:9" when it is close to a listed ratio, otherwise like "17.5:9". */
    static String name(int w, int h) {
        double r = w / (double) h;
        for (String c : CHOICES) if (ratio(c) > 0 && Math.abs(r / ratio(c) - 1) < 0.006) return c;
        return String.format(Locale.US, "%.1f:9", r * 9);
    }

    private static int down(double v) { return (int) (v + 0.01) / STEP * STEP; }
}
