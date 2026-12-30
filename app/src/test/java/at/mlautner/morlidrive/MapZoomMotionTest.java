package at.mlautner.morlidrive;

import android.app.Activity;
import android.os.Looper;
import android.widget.FrameLayout;
import java.time.Duration;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.mapsforge.core.model.LatLong;
import org.mapsforge.map.android.view.MapView;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class MapZoomMotionTest {
    @Test public void twoWayZoomKeepsThePivotAndCanBeInterrupted(){
        try(org.robolectric.android.controller.ActivityController<Activity> control=Robolectric.buildActivity(Activity.class).setup()){
            Activity a=control.get();
            FrameLayout root=new FrameLayout(a);
            a.setContentView(root);
            MapView map=OfflineBasemap.create(a);
            try{
                root.addView(map);
                LatLong p=new LatLong(47,15);
                map.setCenter(p);
                map.getModel().mapViewPosition.setZoomLevel((byte)14,false);
                MapZoom zoom=new MapZoom(map,null);
                zoom.setBase(1.3f);
                zoom.update(p,16,16);
                Shadows.shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(2400));
                assertFalse(zoom.busy());
                assertEquals(16,map.getModel().mapViewPosition.getZoomLevel());
                assertEquals(1.3,map.getScaleX(),.001);
                assertEquals(p,map.getModel().mapViewPosition.getCenter());
                zoom.update(p,14,14);
                Shadows.shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(2800));
                assertEquals(14,map.getModel().mapViewPosition.getZoomLevel());
                assertEquals(1.3,map.getScaleY(),.001);
                zoom.update(p,17,17);
                Shadows.shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(320));
                zoom.cancel();
                map.getModel().mapViewPosition.setZoomLevel((byte)12,false);
                Shadows.shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(1200));
                assertEquals(12,map.getModel().mapViewPosition.getZoomLevel());
                assertFalse(zoom.busy());
                assertEquals(1.3,map.getScaleX(),.001);
            }finally{root.removeAllViews();map.destroyAll();}
        }
    }
}
