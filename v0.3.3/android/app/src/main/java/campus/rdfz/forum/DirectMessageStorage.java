package campus.rdfz.forum;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.util.AtomicFile;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Map;
import java.util.concurrent.ExecutorService;

import org.json.JSONObject;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;

/**
 * Local-only private message records. No network, external storage, Android
 * backup, or logging of private content. This is NOT server authorization
 * or end-to-end encryption. Access from Flutter is scoped to the current
 * verified/demo session; a future backend must authorize every operation.
 */
public final class DirectMessageStorage {
    private static final int MAX_BYTES = 256 * 1024;
    // Keep AtomicFile single-writer even across a native Activity recreation.
    private static final Object LOCAL_IO_LOCK = new Object();
    private DirectMessageStorage() {}

    public static void register(Context context, BinaryMessenger messenger, ExecutorService io) {
        final Context app = context.getApplicationContext();
        final Handler ui = new Handler(Looper.getMainLooper());
        new MethodChannel(messenger, "campus.direct_messages").setMethodCallHandler((call, result) -> {
            if (!"read".equals(call.method) && !"write".equals(call.method)) {
                result.notImplemented();
                return;
            }
            if (!(call.arguments instanceof Map)) {
                result.error("private-storage", "本机私聊记录格式错误", null);
                return;
            }
            final Map<?, ?> args = (Map<?, ?>) call.arguments;
            final Object account = args.get("account");
            final Object raw = args.get("json");
            if (!(account instanceof String) || !isOpaqueAccount((String) account) ||
                    ("write".equals(call.method) && !(raw instanceof String))) {
                result.error("private-storage", "本机私聊账户或记录无效", null);
                return;
            }
            final boolean writing = "write".equals(call.method);
            try {
                io.execute(() -> {
                    try {
                        synchronized (LOCAL_IO_LOCK) {
                            AtomicFile file = accountFile(app, (String) account);
                            if (writing) {
                                write(file, (String) account, (String) raw);
                                ui.post(() -> result.success(null));
                            } else {
                                String content = read(file, (String) account);
                                ui.post(() -> result.success(content));
                            }
                        }
                    } catch (Exception ignored) {
                        // Never include peer names, body, file paths or exceptions
                        // containing a user's private record in logs or UI.
                        ui.post(() -> result.error(
                                "private-storage",
                                writing ? "本机私聊记录保存失败" : "本机私聊记录读取失败",
                                null));
                    }
                });
            } catch (RuntimeException ignored) {
                result.error("private-storage", "本机私聊记录服务不可用", null);
            }
        });
    }

    private static boolean isOpaqueAccount(String value) {
        return value.matches("[a-zA-Z0-9][a-zA-Z0-9_.:-]{0,79}") &&
                !value.matches("[0-9]+");
    }

    private static AtomicFile accountFile(Context app, String account) throws Exception {
        // Excluded from Android Auto Backup; additionally protected by the
        // app's normal internal storage sandbox. File names cannot be user paths.
        File dir = new File(app.getNoBackupFilesDir(), "direct_messages_v1");
        if ((!dir.exists() && !dir.mkdirs()) || !dir.isDirectory()) {
            throw new IOException("private storage unavailable");
        }
        byte[] digest = MessageDigest.getInstance("SHA-256")
                .digest(account.getBytes(StandardCharsets.UTF_8));
        StringBuilder key = new StringBuilder(64);
        for (byte b : digest) key.append(String.format(java.util.Locale.ROOT, "%02x", b & 0xff));
        return new AtomicFile(new File(dir, key.toString() + ".json"));
    }

    private static void verify(String raw, String account) throws Exception {
        JSONObject root = new JSONObject(raw);
        if (root.optInt("schema", -1) != 1 ||
                !account.equals(root.optString("account", "")) ||
                root.optJSONArray("threads") == null) {
            throw new IOException("invalid record");
        }
    }

    private static String read(AtomicFile file, String account) throws Exception {
        try (FileInputStream input = file.openRead()) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buffer = new byte[8192];
            int n;
            while ((n = input.read(buffer)) != -1) {
                if (out.size() + n > MAX_BYTES) throw new IOException("record too large");
                out.write(buffer, 0, n);
            }
            String raw = new String(out.toByteArray(), StandardCharsets.UTF_8);
            verify(raw, account);
            return raw;
        } catch (FileNotFoundException absent) {
            if (file.getBaseFile().exists() ||
                    new File(file.getBaseFile().getPath() + ".bak").exists()) {
                throw absent; // Corruption or unreadable data is not an empty inbox.
            }
            return null;
        }
    }

    private static void write(AtomicFile file, String account, String raw) throws Exception {
        byte[] bytes = raw.getBytes(StandardCharsets.UTF_8);
        if (bytes.length > MAX_BYTES) throw new IOException("record too large");
        verify(raw, account);
        FileOutputStream out = null;
        try {
            out = file.startWrite();
            out.write(bytes);
            out.getFD().sync();
            file.finishWrite(out);
            out = null;
            // AtomicFile's finish method has no boolean return. A read-after-
            // commit comparison prevents advertising a failed rename as saved.
            if (!raw.equals(read(file, account))) throw new IOException("commit verification failed");
        } catch (Exception failure) {
            if (out != null) file.failWrite(out);
            throw failure;
        }
    }
}
