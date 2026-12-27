package campus.rdfz.forum;

/** Admission bounds, independent of provider MIME and orientation. The
 * actual device decoder may still reject a particular codec/profile. */
final class AttachmentLimits {
    static final long MAX_VIDEO_MS = 180_000L;
    static final long MAX_VIDEO_PIXELS = 3840L * 2160L;
    static final long MAX_VIDEO_EDGE = 4096L;
    static String photoSuffix(byte[] h) {
        if (matches(h,0xff,0xd8,0xff)) return ".jpg";
        if (matches(h,0x89,0x50,0x4e,0x47)) return ".png";
        if (matches(h,'G','I','F','8')) return ".gif";
        if (h.length>=12 && matches(h,'R','I','F','F') &&
                h[8]=='W' && h[9]=='E' && h[10]=='B' && h[11]=='P') return ".webp";
        return null;
    }
    private static boolean matches(byte[] h,int...prefix){
        if(h.length<prefix.length)return false;
        for(int i=0;i<prefix.length;i++)if((h[i]&255)!=prefix[i])return false;
        return true;
    }
    static boolean videoDimensions(long width, long height) {
        return width > 0 && height > 0 && width <= MAX_VIDEO_EDGE &&
            height <= MAX_VIDEO_EDGE && width <= MAX_VIDEO_PIXELS / height;
    }
}
