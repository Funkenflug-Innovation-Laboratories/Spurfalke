package at.mlautner.morlidrive;

import android.app.Activity;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.View;
import android.widget.ImageView;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class PassengerMapTest {
    private static Bitmap streets(int width,int height){
        Bitmap image=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888);
        image.eraseColor(0xff141e24);
        Canvas canvas=new Canvas(image);
        Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
        paint.setColor(0xffefcf89);
        paint.setStrokeWidth(4);
        for(int i=0;i<height;i+=43)canvas.drawLine(0,i,width,i+80,paint);
        return image;
    }

    @Test public void negotiatedShapeAndBoundsAreChecked()throws Exception{
        assertEquals(DisplayMap.STANDARD,ObdShare.displayFormat(-1));
        assertEquals(DisplayMap.STANDARD,ObdShare.displayFormat(1));
        for(int format:new int[]{DisplayMap.PORTRAIT,DisplayMap.LANDSCAPE}){
            assertEquals(format,ObdShare.displayFormat(format));
            boolean portrait=format==DisplayMap.PORTRAIT;
            Bitmap src=streets(portrait?720:1600,portrait?1600:720);
            DisplayMap.Frame frame=DisplayMap.encode(src,format,100);
            src.recycle();
            assertNotNull(frame);
            assertTrue(frame.jpeg.length()<=DisplayMap.MAX_HD*4/3);
            assertNull(DisplayMap.decode(frame.jpeg));
            assertNull(DisplayMap.decode(frame.jpeg,portrait?DisplayMap.LANDSCAPE:DisplayMap.PORTRAIT));
            ObdShare.Receiver display=new ObdShare.Receiver(null,0,format);
            String json=ObdShare.withMap(ObdShare.OFFLINE,frame,null)+"\n";
            display.receive(ObdShare.read(new ByteArrayInputStream(json.getBytes(StandardCharsets.UTF_8)),true),100);
            assertNull(display.current(100));
            Bitmap decoded=display.map(100);
            assertNotNull(decoded);
            assertEquals(portrait?9:20,decoded.getWidth()*(portrait?20:9)/decoded.getHeight());
            display.receive(new JSONObject(ObdShare.OFFLINE),200);
            assertNull(display.map(200));
        }
    }

    @Test public void legacyClientsKeepTheirLimitAndModernClientsReadLegacyFrames()throws Exception{
        Bitmap image=streets(320,240);
        DisplayMap.Frame standard=DisplayMap.encode(image,DisplayMap.STANDARD,5);
        image.recycle();
        assertNotNull(DisplayMap.decode(standard.jpeg,DisplayMap.PORTRAIT));
        String packet=ObdShare.withMap(ObdShare.OFFLINE,new DisplayMap.Frame("a".repeat(ObdShare.MAP_BYTES),5),null)+"\n";
        byte[] bytes=packet.getBytes(StandardCharsets.UTF_8);
        assertThrows(IOException.class,()->ObdShare.read(new ByteArrayInputStream(bytes)));
        assertTrue(ObdShare.read(new ByteArrayInputStream(bytes),true).getBoolean("mapLive"));
        byte[] excess=("a".repeat(ObdShare.HD_BYTES+1)+"\n").getBytes(StandardCharsets.UTF_8);
        assertThrows(IOException.class,()->ObdShare.read(new ByteArrayInputStream(excess),true));
    }

    @Test public void mapFillsViewportControlsReturnAndOldPictureIsReleased(){
        try(org.robolectric.android.controller.ActivityController<Activity> activity=Robolectric.buildActivity(Activity.class).setup()){
            Activity owner=activity.get();
            PassengerMap view=new PassengerMap(owner,new DriveUi(owner),0,()->{});
            owner.setContentView(view);
            Bitmap bitmap=streets(720,1600);
            view.show(bitmap);
            view.measure(View.MeasureSpec.makeMeasureSpec(1080,View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(2400,View.MeasureSpec.EXACTLY));
            view.layout(0,0,1080,2400);
            ImageView image=(ImageView)view.getChildAt(0);
            assertEquals(1080,image.getWidth());
            assertEquals(2400,image.getHeight());
            assertEquals(ImageView.ScaleType.CENTER_CROP,image.getScaleType());
            Shadows.shadowOf(owner.getMainLooper()).idleFor(Duration.ofSeconds(5));
            assertEquals(View.GONE,view.getChildAt(1).getVisibility());
            image.performClick();
            assertEquals(View.VISIBLE,view.getChildAt(1).getVisibility());
            view.clear();
            assertNull(image.getDrawable());
            assertEquals(View.GONE,view.getVisibility());
            bitmap.recycle();
        }
    }
}
