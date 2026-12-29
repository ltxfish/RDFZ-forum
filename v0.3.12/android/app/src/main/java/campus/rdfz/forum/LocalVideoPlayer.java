package campus.rdfz.forum;

import android.media.MediaPlayer;
import android.os.Build;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;
import android.view.Surface;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.view.TextureRegistry;
import java.io.File;
import java.io.FileInputStream;
import java.util.HashMap;
import java.util.Map;

/** Android-only decoder for imported device videos. No URI, streaming or network API. */
final class LocalVideoPlayer {
    private final MethodChannel channel;
    private final TextureRegistry textures;
    private final ForumMediaPlayback media;
    // All MediaPlayer work and its callbacks share a single Looper.
    // Surface registration and unregistration stay on Flutter's platform thread.
    private final HandlerThread thread = new HandlerThread("forum-video");
    private final Handler worker;
    private final Handler platform = new Handler(Looper.getMainLooper());
    private final ForumAttachmentImporter attachments;
    private final Map<Long, Session> sessions = new HashMap<>();

    LocalVideoPlayer(BinaryMessenger messenger, TextureRegistry textures, ForumMediaPlayback media,
                     ForumAttachmentImporter attachments) {
        this.attachments = attachments;
        thread.start();
        worker = new Handler(thread.getLooper());
        this.textures = textures;
        this.media = media;
        channel = new MethodChannel(messenger, "campus.video.local");
        channel.setMethodCallHandler((call, result) -> {
            TextureRegistry.SurfaceTextureEntry entry;
            try {
                entry = "open".equals(call.method) ? textures.createSurfaceTexture() : null;
            } catch (RuntimeException failed) {
                result.error("video", "Cannot create video surface", null);
                return;
            }
            if (!worker.post(() -> handle(call, result, entry))) {
                if (entry != null) entry.release();
                result.error("video", "Player closed", null);
            }
        });
    }

    private void handle(MethodCall call, MethodChannel.Result reply, TextureRegistry.SurfaceTextureEntry entry) {
        Number token = call.argument("id");
        if (token == null) {
            if (entry != null) platform.post(entry::release);
            reply.error("video", "Missing session", null);
            return;
        }
        long id = token.longValue();
        Session current = sessions.get(id);
        if ("dispose".equals(call.method)) {
            sessions.remove(id);
            if (current != null) current.close();
            reply.success(null);
            return;
        }
        if ("open".equals(call.method)) {
            if (current != null) {
                platform.post(entry::release);
                reply.error("video", "Duplicate session", null);
                return;
            }
            Session next = new Session();
            next.texture = entry;
            sessions.put(id, next);
            next.pending = reply;
            try {
                String account = call.argument("account");
                String path = call.argument("path");
                File local = account == null ? media.ownedVideo(path) : attachments.privateVideo(account, path);
                if (local == null) throw new IllegalArgumentException();
                next.prepare(local);
            } catch (Exception failure) {
                sessions.remove(id);
                next.close();
            }
            return;
        }
        if (current == null || current.pending != null || current.error) {
            reply.error("video", "Video unavailable", null);
            return;
        }
        try {
            MediaPlayer player = current.player;
            Number value = call.argument("value");
            switch (call.method) {
                case "play":
                    current.completed = false;
                    player.start();
                    // Re-apply even a return to 1x when the rate was changed
                    // during a pause. Avoid resetting the clock on every play.
                    current.applySpeed(current.speed);
                    break;
                case "pause":
                    if (player.isPlaying()) player.pause();
                    break;
                case "gain":
                    player.setVolume(value.floatValue(), value.floatValue());
                    break;
                case "repeat":
                    player.setLooping(value.intValue() == 1);
                    break;
                case "speed":
                    boolean resume = player.isPlaying();
                    // setPlaybackParams can implicitly start a paused player.
                    if (resume) current.applySpeed(value.floatValue());
                    current.speed = value.floatValue();
                    break;
                case "seek":
                    current.completed = false;
                    if (Build.VERSION.SDK_INT >= 26)
                        player.seekTo(value.longValue(), MediaPlayer.SEEK_CLOSEST);
                    else player.seekTo(value.intValue());
                    break;
                case "status":
                    break;
                default:
                    reply.notImplemented();
                    return;
            }
            reply.success(current.status());
        } catch (RuntimeException error) {
            reply.error("video", "Playback failed", null);
        }
    }

    private final class Session {
        MediaPlayer player;
        TextureRegistry.SurfaceTextureEntry texture;
        Surface surface;
        MethodChannel.Result pending;
        boolean closed, error, completed;
        int duration;
        float speed = 1f, appliedSpeed = 1f;

        void applySpeed(float rate) {
            if (appliedSpeed == rate) return;
            player.setPlaybackParams(player.getPlaybackParams().setSpeed(rate));
            appliedSpeed = rate;
        }

        void prepare(File file) throws Exception {
            surface = new Surface(texture.surfaceTexture());
            player = new MediaPlayer();
            player.setSurface(surface);
            player.setVolume(0f, 0f);
            player.setOnErrorListener((mp, what, extra) -> {
                error = true;
                if (pending != null) close();
                return true;
            });
            player.setOnCompletionListener(mp -> completed = true);
            player.setOnPreparedListener(mp -> {
                if (closed || pending == null) return;
                try {
                    int w = mp.getVideoWidth(), h = mp.getVideoHeight();
                    if (w <= 0 || h <= 0) throw new IllegalStateException();
                    texture.surfaceTexture().setDefaultBufferSize(w, h);
                    mp.setLooping(true);
                    duration = Math.max(0, mp.getDuration());
                    Map<String,Object> answer = status();
                    answer.put("texture", texture.id());
                    answer.put("ratio", (double) w / h);
                    MethodChannel.Result result = pending;
                    pending = null;
                    result.success(answer);
                } catch (RuntimeException failed) {
                    close();
                }
            });
            try (FileInputStream stream = new FileInputStream(file)) {
                player.setDataSource(stream.getFD());
            }
            player.prepareAsync();
        }

        Map<String,Object> status() {
            Map<String,Object> state = new HashMap<>();
            state.put("duration", duration);
            state.put("position", Math.max(0, player.getCurrentPosition()));
            state.put("playing", player.isPlaying());
            state.put("completed", completed);
            return state;
        }

        void close() {
            if (closed) return;
            closed = true;
            if (player != null) player.release();
            if (surface != null) surface.release();
            if (texture != null) platform.post(texture::release);
            if (pending != null) {
                pending.error("video", "Cannot open local video", null);
                pending = null;
            }
        }
    }

    void close() {
        channel.setMethodCallHandler(null);
        worker.post(() -> {
            for (Session session : sessions.values()) session.close();
            sessions.clear();
            thread.quitSafely();
        });
    }
}
