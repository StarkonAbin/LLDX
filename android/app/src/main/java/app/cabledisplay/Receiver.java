package app.cabledisplay;

import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaCodecList;
import android.media.MediaFormat;
import android.os.Build;
import android.os.Process;
import android.util.Log;
import android.util.Range;
import android.view.Display;
import android.view.Surface;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedInputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.TreeSet;

/**
 * Connects to the Mac through "adb reverse", decodes video straight to the surface and
 * acknowledges each decoded frame so the Mac can measure delay and avoid building a queue.
 *
 * Wire format after our one-line JSON hello: [u8 type][u32 length][payload], big endian.
 */
final class Receiver extends Thread {
    interface Listener {
        void onStatus(String textOrNull);
        /** An aspect ratio was picked in the Mac's menu. */
        void onAspect(String choice);
        void onVideoFormat(int w, int h, int fps);
        /** The panel is refreshing slower than the stream although we asked for more. */
        void onPanelTooSlow(int panelRate);
    }

    static final int PORT = 28183;
    private static final int CONFIG = 1, CSD = 2, VIDEO = 3, STATUS = 4, ASPECT = 5, ACK = 10, PANEL = 11;
    private static final int MAX_MESSAGE = 32 * 1024 * 1024;
    private static final String TAG = "LLDX";

    private final Surface surface;
    private final Display display;
    private final String token;
    private final String aspect;
    private final float[] custom;
    private final Listener listener;
    private volatile boolean running = true;
    private volatile Socket socket;
    private Decoder decoder;
    /** Pictures handed to the screen so far. Only the decoder's output thread writes it. */
    volatile int shown;

    Receiver(Surface surface, Display display, String token, String aspect, float[] custom, Listener listener) {
        super("receiver");
        this.surface = surface;
        this.display = display;
        this.token = token;
        this.aspect = aspect;
        this.custom = custom;
        this.listener = listener;
    }

    /** Blocks until the decoder has let go of the surface, as surfaceDestroyed() requires. */
    void shutdown() {
        running = false;
        interrupt();
        closeSocket();
        try { join(2000); } catch (InterruptedException ignored) { }
    }

    private void closeSocket() {
        Socket s = socket;
        if (s != null) try { s.close(); } catch (IOException ignored) { }
    }

    @Override public void run() {
        Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_DISPLAY);
        while (running) {
            boolean greeted = false;
            try (Socket s = new Socket()) {
                socket = s;
                s.setTcpNoDelay(true);
                s.connect(new InetSocketAddress("127.0.0.1", PORT), 2000);
                greeted = true;
                session(s);
            } catch (Exception e) {
                if (running) Log.i(TAG, "session ended: " + e);
            } finally {
                stopDecoder();
            }
            if (!running) break;
            listener.onStatus("Waiting for your Mac…\n\nConnect the USB cable and open LLDX on the Mac.");
            try { Thread.sleep(greeted ? 500 : 1000); } catch (InterruptedException e) { /* re-check running */ }
        }
    }

    private void session(Socket s) throws Exception {
        DataOutputStream out = new DataOutputStream(s.getOutputStream());
        out.write((hello() + "\n").getBytes(StandardCharsets.UTF_8));
        out.flush();
        DataInputStream in = new DataInputStream(new BufferedInputStream(s.getInputStream(), 1 << 18));
        JSONObject config = null;
        byte[] buf = new byte[1 << 20];
        while (running) {
            int type = in.readUnsignedByte();
            int len = in.readInt();
            if (len < 0 || len > MAX_MESSAGE) throw new IOException("bad length " + len);
            if (buf.length < len) buf = new byte[len];
            in.readFully(buf, 0, len);
            switch (type) {
                case STATUS:
                    stopDecoder();
                    listener.onStatus(new String(buf, 0, len, StandardCharsets.UTF_8));
                    break;
                case ASPECT:
                    listener.onAspect(new String(buf, 0, len, StandardCharsets.UTF_8));
                    break;
                case CONFIG:
                    config = new JSONObject(new String(buf, 0, len, StandardCharsets.UTF_8));
                    stopDecoder();
                    listener.onVideoFormat(config.getInt("w"), config.getInt("h"), config.getInt("fps"));
                    break;
                case CSD:
                    if (config == null) throw new IOException("codec data before config");
                    stopDecoder();
                    decoder = new Decoder(config, buf, len, out);
                    listener.onStatus(null);
                    break;
                case VIDEO:
                    if (decoder != null) decoder.feed(ByteBuffer.wrap(buf, 0, 8).getLong(), buf, 8, len - 8);
                    break;
                default: // Newer Mac app: ignore what we do not know.
            }
        }
    }

    private String hello() throws Exception {
        Display.Mode mode = display.getMode();
        TreeSet<Integer> rates = new TreeSet<>();
        for (Display.Mode m : display.getSupportedModes())
            if (m.getPhysicalWidth() == mode.getPhysicalWidth()) rates.add(Math.round(m.getRefreshRate()));
        int a = mode.getPhysicalWidth(), b = mode.getPhysicalHeight();
        int w = Math.max(a, b), h = Math.min(a, b);
        MediaCodecInfo.VideoCapabilities hevc = decoder("video/hevc"), video = hevc != null ? hevc : decoder("video/avc");
        int maxW = w, maxH = h, speed = 60;
        if (video != null) {
            // Some tablets have a screen larger than their video chip can handle.
            maxW = Math.min(w, video.getSupportedWidths().getUpper()) & ~1;
            maxH = Math.min(h, video.getSupportedHeightsFor(maxW).getUpper()) & ~1;
            speed = decodeFps(video, maxW, maxH);
        }
        // The Mac makes its display this shape, so it only ever sees the part of the screen we use.
        int[] area = Aspect.area(aspect, custom, w, h);
        long fps = (long) speed * maxW * maxH / ((long) area[2] * area[3]);
        return new JSONObject().put("token", token).put("model", Build.MANUFACTURER + " " + Build.MODEL)
                .put("w", area[2]).put("h", area[3]).put("rates", new JSONArray(rates))
                .put("hevc", hevc != null).put("decodeFps", fps).put("aspect", aspect)
                .put("panelW", w).put("panelH", h).put("maxW", maxW).put("maxH", maxH)
                .toString();
    }

    /** What the device's video chip can do with this format, or null if it has no decoder for it. */
    private static MediaCodecInfo.VideoCapabilities decoder(String mime) {
        for (MediaCodecInfo i : new MediaCodecList(MediaCodecList.REGULAR_CODECS).getCodecInfos()) {
            String n = i.getName();
            boolean software = Build.VERSION.SDK_INT >= 29 ? i.isSoftwareOnly()
                    : n.startsWith("OMX.google.") || n.startsWith("c2.android.");
            if (i.isEncoder() || software || n.endsWith(".secure")) continue;
            for (String t : i.getSupportedTypes())
                if (t.equalsIgnoreCase(mime)) return i.getCapabilitiesForType(t).getVideoCapabilities();
        }
        return null;
    }

    /**
     * Fastest rate the decoder manages at this size; 60 when unknown. Some chips promise far less than the maker
     * measured (60 against 210 on a Samsung SM-X216B), so the low end of the measured range counts too.
     */
    private static int decodeFps(MediaCodecInfo.VideoCapabilities video, int w, int h) {
        try {
            double promised = video.getSupportedFrameRatesFor(w, h).getUpper();
            Range<Double> measured = video.getAchievableFrameRatesFor(w, h);
            return (int) (measured == null ? promised : Math.max(promised, measured.getLower()));
        } catch (RuntimeException e) { Log.w(TAG, "decoder rate unknown", e); }
        return 60;
    }

    private void stopDecoder() {
        if (decoder != null) decoder.stop();
        decoder = null;
    }

    private final class Decoder {
        private final int fps;
        private final MediaCodec codec;
        private final Thread output;
        private volatile boolean alive = true;

        Decoder(JSONObject config, byte[] csd, int len, DataOutputStream out) throws Exception {
            String mime = config.getString("codec");
            int w = config.getInt("w"), h = config.getInt("h");
            fps = config.getInt("fps");
            MediaCodec c = null;
            Exception failure = null;
            // Vendor hints first; some decoders reject them, so fall back to a plain format.
            for (int attempt = 0; attempt < 2 && c == null; attempt++) {
                MediaFormat f = MediaFormat.createVideoFormat(mime, w, h);
                f.setByteBuffer("csd-0", ByteBuffer.wrap(csd.clone(), 0, len));
                f.setInteger(MediaFormat.KEY_PRIORITY, 0);
                f.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, Math.max(1 << 20, w * h));
                MediaCodec t = MediaCodec.createDecoderByType(mime);
                try {
                    if (attempt == 0) {
                        f.setInteger(MediaFormat.KEY_OPERATING_RATE, fps);
                        MediaCodecInfo.CodecCapabilities caps = t.getCodecInfo().getCapabilitiesForType(mime);
                        if (Build.VERSION.SDK_INT >= 30
                                && caps.isFeatureSupported(MediaCodecInfo.CodecCapabilities.FEATURE_LowLatency))
                            f.setInteger(MediaFormat.KEY_LOW_LATENCY, 1);
                        if (t.getName().contains("qti") || t.getName().contains("qcom")) {
                            f.setInteger("vendor.qti-ext-dec-low-latency.enable", 1);
                            f.setInteger("vendor.qti-ext-dec-picture-order.enable", 1);
                        }
                    }
                    t.configure(f, surface, null, 0);
                    t.start();
                    c = t;
                } catch (Exception e) {
                    t.release();
                    failure = e;
                }
            }
            if (c == null) throw failure;
            codec = c;
            Log.i(TAG, "decoder " + codec.getName() + " " + w + "x" + h + "@" + fps);
            // Ask for this rate even if the panel needs a visible mode switch to reach it.
            if (Build.VERSION.SDK_INT >= 31)
                surface.setFrameRate(fps, Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE, Surface.CHANGE_FRAME_RATE_ALWAYS);
            else if (Build.VERSION.SDK_INT >= 30)
                surface.setFrameRate(fps, Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE);
            output = new Thread(() -> drain(out), "decoder-output");
            output.start();
        }

        void feed(long ptsUs, byte[] data, int off, int len) throws IOException {
            int i = codec.dequeueInputBuffer(1_000_000);
            // Losing a frame would corrupt every later one, so restart the session instead.
            if (i < 0) throw new IOException("decoder stalled");
            ByteBuffer b = codec.getInputBuffer(i);
            if (b == null || b.capacity() < len) throw new IOException("frame too large: " + len);
            b.clear();
            b.put(data, off, len);
            codec.queueInputBuffer(i, 0, len, ptsUs, 0);
        }

        private void drain(DataOutputStream out) {
            Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_DISPLAY);
            MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
            byte[] ack = new byte[13];
            int frames = 0, reported = 0;
            // Give the Mac time to raise the device's limit before settling for a lower rate.
            long settleAt = System.nanoTime() + 4_000_000_000L;
            long since = System.nanoTime();
            try {
                while (alive) {
                    int i = codec.dequeueOutputBuffer(info, 50_000);
                    if (i < 0) continue;
                    long pts = info.presentationTimeUs;
                    // If several frames are ready, show only the newest.
                    for (int n; (n = codec.dequeueOutputBuffer(info, 0)) != MediaCodec.INFO_TRY_AGAIN_LATER; ) {
                        if (n < 0) continue;
                        codec.releaseOutputBuffer(i, false);
                        i = n;
                        pts = info.presentationTimeUs;
                    }
                    codec.releaseOutputBuffer(i, true);
                    shown++;
                    ByteBuffer.wrap(ack).put((byte) ACK).putInt(8).putLong(pts);
                    out.write(ack);
                    // While pictures are flowing, tell the Mac the panel's real rate: phones may refuse the one we asked for.
                    if (++frames == 60) {
                        long now = System.nanoTime();
                        int rate = Math.round(display.getRefreshRate());
                        if (now - since < 2_000_000_000L && rate != reported) {
                            reported = rate;
                            ByteBuffer.wrap(ack).put((byte) PANEL).putInt(8).putLong(rate);
                            out.write(ack);
                        }
                        if (rate < fps - 1 && now > settleAt) {
                            settleAt = now + 2_000_000_000L;
                            listener.onPanelTooSlow(rate);
                        }
                        frames = 0;
                        since = now;
                    }
                    out.flush();
                }
            } catch (Exception e) {
                if (alive) { Log.w(TAG, "decoder output ended", e); closeSocket(); }
            }
        }

        void stop() {
            alive = false;
            boolean interrupted = false;
            while (output.isAlive()) {
                try { output.join(); } catch (InterruptedException e) { interrupted = true; }
            }
            try { codec.stop(); } catch (Exception ignored) { }
            codec.release();
            if (interrupted) Thread.currentThread().interrupt();
        }
    }
}
