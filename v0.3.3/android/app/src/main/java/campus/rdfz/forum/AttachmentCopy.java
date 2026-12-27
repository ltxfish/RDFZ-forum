package campus.rdfz.forum;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;

/** One bounded streaming copy, with byte counts from the actual input. No UI/network dependency. */
final class AttachmentCopy {
    interface Cancelled { boolean get(); }
    interface Progress { void bytes(long count); }
    static final class CancelledException extends IOException {
        CancelledException() { super("cancelled"); }
    }
    static final class SizeException extends IOException {
        SizeException() { super("size exceeded"); }
    }
    static long run(InputStream in, OutputStream out, long limit,
                    Cancelled cancelled, Progress progress) throws IOException {
        final byte[] buffer = new byte[64 * 1024];
        long count = 0;
        for (;;) {
            if (cancelled.get()) throw new CancelledException();
            int n = in.read(buffer);
            if (cancelled.get()) throw new CancelledException();
            if (n < 0) break;
            // A badly behaved provider must not busy-loop on zero-length reads.
            if (n == 0) {
                int b = in.read();
                if (b < 0) break;
                if (cancelled.get()) throw new CancelledException();
                if (count >= limit) throw new SizeException();
                out.write(b);
                progress.bytes(++count);
                continue;
            }
            if (n > limit - count) throw new SizeException();
            out.write(buffer, 0, n);
            count += n;
            progress.bytes(count);
        }
        if (cancelled.get()) throw new CancelledException();
        if (count == 0) throw new IOException("empty attachment");
        return count;
    }
}
