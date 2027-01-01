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
    static final int STANDARD=0, PORTRAIT='P', LANDSCAPE='L', MAX_HD=96*1024;
    static final long EXPIRY_MS=6000;
    private static final Executor encoder=Executors.newSingleThreadExecutor();
    private static volatile boolean encoding;
    private static long next;

    static final class Frame {
        final String jpeg;
        final long time;
        final int format;
        Frame(String jpeg,long time){this(jpeg,time,STANDARD);}
        Frame(String jpeg,long time,int format){this.jpeg=jpeg;this.time=time;this.format=format;}
    }
    volatile int requested=STANDARD;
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
        // Render at most once per requested shape, even with multiple displays.
        int[] formats=new int[recipients.length];
        java.util.Map<Integer,Bitmap> images=new java.util.HashMap<>();
        try{
            for(int i=0;i<recipients.length;i++){
                if(recipients[i]==null)continue;
                int format=formats[i]=recipients[i].requested;
                if(images.containsKey(format))continue;
                int width=format==STANDARD?WIDTH:format==PORTRAIT?720:1600;
                int height=format==STANDARD?HEIGHT:format==PORTRAIT?1600:720;
                Bitmap image=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888);
                images.put(format,image);
                Canvas canvas=new Canvas(image);
                float scale=Math.max(width/(float)map.getWidth(),height/(float)map.getHeight());
                float center=format==STANDARD?map.getHeight()/2f:map.displayCenterY();
                float y=Math.min(0,Math.max(height-map.getHeight()*scale,height*.5f-center*scale));
                canvas.translate((width-map.getWidth()*scale)/2f,y);
                canvas.scale(scale,scale);
                if(format==STANDARD)map.draw(canvas);
                else map.drawForDisplay(canvas);
            }
        }catch(RuntimeException unavailable){
            for(Bitmap image:images.values())image.recycle();
            return;
        }
        encoding=true;
        encoder.execute(()->{
            try{
                for(java.util.Map.Entry<Integer,Bitmap> entry:images.entrySet()){
                    int format=entry.getKey();
                    Frame frame=encode(entry.getValue(),format,now);
                    if(frame==null)continue;
                    for(int i=0;i<recipients.length;i++)
                        if(recipients[i]!=null && formats[i]==format)recipients[i].latest=frame;
                }
            }finally{
                for(Bitmap image:images.values())image.recycle();
                encoding=false;
            }
        });
    }

    // Try the native crop first. Back off for dense city maps on a slow RFCOMM link.
    static Frame encode(Bitmap image,int format,long now){
        boolean hd=format!=STANDARD;
        int limit=hd?MAX_HD:MAX_JPEG;
        ByteArrayOutputStream bytes=new ByteArrayOutputStream();
        for(int size=4;size>=(hd?2:4);size--){
            Bitmap scaled=size==4?image:Bitmap.createScaledBitmap(image,image.getWidth()*size/4,image.getHeight()*size/4,true);
            try{
                for(int quality:hd?new int[]{88,72,54}:new int[]{72,48}){
                    bytes.reset();
                    if(scaled.compress(Bitmap.CompressFormat.JPEG,quality,bytes) && bytes.size()<=limit)
                        return new Frame(Base64.encodeToString(bytes.toByteArray(),Base64.NO_WRAP),now,format);
                }
            }finally{if(scaled!=image)scaled.recycle();}
        }
        return null;
    }
    static Bitmap decode(String encoded){
        return decode(encoded,STANDARD);
    }
    static Bitmap decode(String encoded,int format){
        int limit=format==STANDARD?MAX_JPEG:MAX_HD;
        if(encoded.isEmpty() || encoded.length()>limit*4/3)return null;
        try{
            byte[] b=Base64.decode(encoded,Base64.NO_WRAP);
            if(b.length<4 || b.length>limit || b[0]!=(byte)0xFF || b[1]!=(byte)0xD8)return null;
            BitmapFactory.Options size=new BitmapFactory.Options();
            size.inJustDecodeBounds=true;
            BitmapFactory.decodeByteArray(b,0,b.length,size);
            if(!"image/jpeg".equals(size.outMimeType))return null;
            boolean valid=size.outWidth==WIDTH && size.outHeight==HEIGHT && b.length<=MAX_JPEG;
            if(format==PORTRAIT || format==LANDSCAPE){
                for(int n=2;n<=4;n++){
                    int width=(format==PORTRAIT?180:400)*n,height=(format==PORTRAIT?400:180)*n;
                    if(size.outWidth==width && size.outHeight==height)valid=true;
                }
            }
            if(!valid)return null;
            return BitmapFactory.decodeByteArray(b,0,b.length);
        }catch(IllegalArgumentException malformed){return null;}
    }
}
