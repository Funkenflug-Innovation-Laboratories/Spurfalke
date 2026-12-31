package at.mlautner.morlidrive;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.util.Base64;
import java.io.ByteArrayOutputStream;
import java.util.concurrent.Executor;
import java.util.concurrent.Executors;

/** One opt-in per sender slot. Images live in memory only. */
final class DisplayMap {
    static final int WIDTH=320,HEIGHT=240,MAX_JPEG=30*1024;
    static final long EXPIRY_MS=6000;
    private static final Executor encoder=Executors.newSingleThreadExecutor();
    private static volatile boolean encoding;
    private static long next;

    static final class Frame {
        final String jpeg;
        final long time;
        Frame(String jpeg,long time){this.jpeg=jpeg;this.time=time;}
    }
    private volatile Frame latest;
    Frame current(long now){
        Frame f=latest;
        return f!=null && now>=f.time && now-f.time<=EXPIRY_MS?f:null;
    }
    static boolean due(long now){return !encoding && now>=next;}
    // Only the map widget is drawn. No screen capture, overlays from other
    // activities, location coordinates, or references to a future grant.
    static void capture(DriveMap map,DisplayMap[] recipients,long now){
        if(!due(now) || !map.isShown() || !map.hasWindowFocus() || map.getWidth()<1 || map.getHeight()<1)return;
        next=now+3000;
        Bitmap image=Bitmap.createBitmap(WIDTH,HEIGHT,Bitmap.Config.ARGB_8888);
        try{
            Canvas canvas=new Canvas(image);
            float scale=Math.max(WIDTH/(float)map.getWidth(),HEIGHT/(float)map.getHeight());
            canvas.translate((WIDTH-map.getWidth()*scale)/2f,(HEIGHT-map.getHeight()*scale)/2f);
            canvas.scale(scale,scale);
            map.draw(canvas);
        }catch(RuntimeException unavailable){
            image.recycle();
            return;
        }
        encoding=true;
        encoder.execute(()->{
            try{
                ByteArrayOutputStream bytes=new ByteArrayOutputStream();
                if(!image.compress(Bitmap.CompressFormat.JPEG,72,bytes))return;
                if(bytes.size()>MAX_JPEG){
                    bytes.reset();
                    if(!image.compress(Bitmap.CompressFormat.JPEG,48,bytes) || bytes.size()>MAX_JPEG)return;
                }
                Frame frame=new Frame(Base64.encodeToString(bytes.toByteArray(),Base64.NO_WRAP),now);
                for(DisplayMap recipient:recipients)if(recipient!=null)recipient.latest=frame;
            }finally{
                image.recycle();
                encoding=false;
            }
        });
    }
    static Bitmap decode(String encoded){
        if(encoded.isEmpty() || encoded.length()>MAX_JPEG*4/3)return null;
        try{
            byte[] b=Base64.decode(encoded,Base64.NO_WRAP);
            if(b.length<4 || b.length>MAX_JPEG || b[0]!=(byte)0xFF || b[1]!=(byte)0xD8)return null;
            BitmapFactory.Options size=new BitmapFactory.Options();
            size.inJustDecodeBounds=true;
            BitmapFactory.decodeByteArray(b,0,b.length,size);
            if(size.outWidth!=WIDTH || size.outHeight!=HEIGHT || !"image/jpeg".equals(size.outMimeType))return null;
            return BitmapFactory.decodeByteArray(b,0,b.length);
        }catch(IllegalArgumentException malformed){return null;}
    }
}
