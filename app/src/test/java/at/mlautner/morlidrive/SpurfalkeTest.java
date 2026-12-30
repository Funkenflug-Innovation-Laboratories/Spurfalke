package at.mlautner.morlidrive;

import android.content.Context;
import android.widget.*;
import android.view.*;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class SpurfalkeTest {
    final Context app=RuntimeEnvironment.getApplication();
    @Test public void actualTrackIsVisibleAcrossMapsAndBreaksAtGaps(){
        try(org.robolectric.android.controller.ActivityController<android.app.Activity> controller=
                    Robolectric.buildActivity(android.app.Activity.class).setup()){
            android.app.Activity a=controller.get();
            NavTools.prefs(a).edit().remove("trail").commit();
            assertTrue(NavTools.showTrail(a));
            org.mapsforge.map.android.view.MapView map=OfflineBasemap.create(a);
            try{
                DriveService.trail.clear();
                DriveService.trail.add(new TripEngine.Fix(1000,1000,47,15,30,4));
                DriveService.trail.add(new TripEngine.Fix(2000,2000,47.0001,15,30,4));
                TrailLayer trace=new RouteOverlay(map).traveled;
                assertTrue(trace.paths.isVisible());
                assertEquals(2,trace.paths.layers.size());
                DriveService.trail.add(new TripEngine.Fix(11000,11000,47.0003,15,30,4));
                trace.update();trace.update();
                assertEquals(4,trace.paths.layers.size());
                NavTools.prefs(a).edit().putBoolean("trail",false).commit();
                trace.update();assertFalse(trace.paths.isVisible());
                DriveService.trail.clear();
                NavTools.prefs(a).edit().putBoolean("trail",true).commit();
                trace.update();assertTrue(trace.paths.isVisible());assertTrue(trace.paths.layers.isEmpty());
            }finally{DriveService.trail.clear();map.destroyAll();}
        }
    }
    final String vin="WVWZZZAUZEA500001";
    @Test public void toolbarFadesKeepTheSameMapSurface(){
        for(boolean tilted:new boolean[]{false,true}){
            int y=MapScene.centerY(1451,0,0,tilted);
            assertEquals(MapScene.surfaceHeight(1451,y,0,369,tilted),
                    MapScene.surfaceHeight(1820,y,0,0,tilted));
            assertEquals(MapScene.surfaceHeight(1451,y,142,0,tilted),
                    MapScene.surfaceHeight(1593,y+142,0,0,tilted));
        }
    }

    @Test public void fullscreenGetsFirstPositionAndZoomBeforeAttachment(){
        try(org.robolectric.android.controller.ActivityController<android.app.Activity> controller=
                    Robolectric.buildActivity(android.app.Activity.class).setup()){
            android.app.Activity a=controller.get();
            org.mapsforge.map.android.view.MapView map=OfflineBasemap.create(a);
            try{
                map.setCenter(new org.mapsforge.core.model.LatLong(48,14));
                map.getModel().mapViewPosition.setZoomLevel((byte)13,false);
                MapScene scene=new MapScene(map);
                org.mapsforge.core.model.LatLong point=new org.mapsforge.core.model.LatLong(47,15);
                scene.move(new TripEngine.Fix(1000,1,47,15,0,15),true,point);
                assertEquals(point,map.getModel().mapViewPosition.getCenter());
                assertEquals(16,map.getModel().mapViewPosition.getZoomLevel());
                FrameLayout frame=new FrameLayout(a);
                frame.addView(scene);
                a.setContentView(frame);
                scene.move(new TripEngine.Fix(2000,2,47,15,0,15),true,point);
                assertEquals(point,map.getModel().mapViewPosition.getCenter());
                frame.removeAllViews();
            }finally{map.destroyAll();}
        }
    }

    @Test public void compassButtonFollowsAcceptedPositionAfterSpikeAndTouch(){
        try(org.robolectric.android.controller.ActivityController<android.app.Activity> controller=
                    Robolectric.buildActivity(android.app.Activity.class).setup()){
            android.app.Activity a=controller.get();
            FrameLayout root=new FrameLayout(a);
            a.setContentView(root);
            MotionOptions.prefs(a).edit().putInt("pan",0).putInt("turn",0).apply();
            MapScene.settings(a).edit().putBoolean("northUp",true).apply();
            org.mapsforge.map.android.view.MapView map=OfflineBasemap.create(a);
            try{
                MapScene scene=new MapScene(map);
                root.addView(scene);
                CenterButton center=CenterButton.attach(root,()->{scene.orient(true);scene.recenter();},scene);
                root.measure(View.MeasureSpec.makeMeasureSpec(520,View.MeasureSpec.EXACTLY),
                        View.MeasureSpec.makeMeasureSpec(700,View.MeasureSpec.EXACTLY));
                root.layout(0,0,520,700);
                DriveService.heading=90;
                scene.move(new TripEngine.Fix(1000,1,47,15,36,4),true,new org.mapsforge.core.model.LatLong(47,15));
                scene.move(new TripEngine.Fix(2000,2,47,16,36,4),true,new org.mapsforge.core.model.LatLong(47,16));
                scene.orient(false);
                map.setCenter(new org.mapsforge.core.model.LatLong(48,16));
                assertTrue(root.findViewWithTag("compass-center").performClick());
                assertFalse(MapScene.settings(a).getBoolean("northUp",true));
                assertEquals(15,map.getModel().mapViewPosition.getCenter().longitude,.000001);
                assertEquals(0,MapScene.arc(-90,map.getMapRotation().degrees),.01);
                MotionEvent e=MotionEvent.obtain(0,0,MotionEvent.ACTION_DOWN,10,10,0);
                scene.gesture(e,true,()->{});
                scene.move(new TripEngine.Fix(3000,3,47,15.00026,36,4),true,new org.mapsforge.core.model.LatLong(47,15.00026));
                assertEquals(15,map.getModel().mapViewPosition.getCenter().longitude,.000001);
                e.setAction(MotionEvent.ACTION_UP);
                scene.gesture(e,true,()->{});
                e.recycle();
                assertEquals(15.00026,map.getModel().mapViewPosition.getCenter().longitude,.000001);
                int zoom=map.getModel().mapViewPosition.getZoomLevel();
                for(int time:new int[]{100,240}){
                    MotionEvent tap=MotionEvent.obtain(time,time,MotionEvent.ACTION_DOWN,300,300,0);
                    scene.dispatchTouchEvent(tap);
                    tap.recycle();
                    tap=MotionEvent.obtain(time,time+40,MotionEvent.ACTION_UP,300,300,0);
                    scene.dispatchTouchEvent(tap);
                    tap.recycle();
                }
                assertEquals(zoom+1,map.getModel().mapViewPosition.getZoomLevel());
                assertEquals(15.00026,map.getModel().mapViewPosition.getCenter().longitude,.000001);
                center.hidePair();
                assertEquals(View.GONE,center.compass.getVisibility());
            }finally{
                DriveService.heading=Double.NaN;
                root.removeAllViews();
                map.destroyAll();
            }
        }
    }

    @Test public void acceptsOnlyCompleteConsistentFrames(){
        StringBuilder b=new StringBuilder();
        for(char c:vin.toCharArray())b.append(Integer.toHexString(c));
        String hex=b.toString();
        String answer="014\r0: 490201"+hex.substring(0,6)+"\r1:"+hex.substring(6,20)+"\r2:"+hex.substring(20);
        assertEquals(vin,Telemetry.vin(answer));
        String legacy="490201000000"+hex.substring(0,2);
        for(int i=2;i<=5;i++)legacy+="\r49020"+i+hex.substring(i*8-14,i*8-6);
        assertEquals(vin,Telemetry.vin(legacy));
        assertEquals("",Telemetry.vin(legacy.replace("490204","490205")));
        assertEquals("",Telemetry.vin(answer+answer));
        assertFalse(Telemetry.validVin("00000000000000000"));
        assertFalse(Telemetry.validVin("WVWZZZIUZEA500001"));
    }
    @Test public void onlyOnePairedProfileCanClaimAnUnknownVin(){
        try(Store db=new Store(app)){
            db.setObdMac("A");
            assertTrue(VehicleIdentity.enabled(app));
            VehicleIdentity found=new VehicleIdentity(vin,"A");
            assertTrue(found.linkable(db,false));
            assertFalse(new VehicleIdentity(vin,"B").linkable(db,true));
            long other=db.addVehicle("Zwei","Test");
            db.selectVehicle(other);db.setObdMac("A");db.selectVehicle(1);
            assertFalse(found.linkable(db,false));assertTrue(found.linkable(db,true));
            db.set("vin_"+Telemetry.fingerprint(vin),"1");
            assertTrue(found.linkable(db,false));
            assertFalse(new VehicleIdentity("WVWZZZAUZEA500002","A").linkable(db,true));
            db.selectVehicle(other);assertFalse(found.linkable(db,true));
            db.selectVehicle(1);VehicleIdentity.forget(app,db);
            assertFalse(VehicleIdentity.enabled(app));assertTrue(found.linkable(db,true));
        }
    }
    @Test public void catalogPreservesManualVolume(){
        assertEquals("golf7-variant",VehicleCatalog.suggest(vin));
        assertEquals("golf7",VehicleCatalog.suggest("WVWZZZAUZEA100000"));
        assertEquals("",VehicleCatalog.suggest("ABCDEF12345678901"));
        try(Store db=new Store(app)){
            String key=Cockpit97.key(db,"tank");db.set(key,"47");
            List<VehicleCatalog> choices=VehicleCatalog.load(app);assertTrue(choices.size()>=4);
            VehicleCatalog entry=choices.get(0);
            entry.apply(db,false);assertEquals("47",db.get(key,""));
            entry.apply(db,true);assertEquals("50",db.get(key,""));
        }
    }
    @Test public void bottomAndTopBarsDoNotMoveTheGpsPivot(){
        for(boolean ahead:new boolean[]{false,true}){
            int center=MapScene.centerY(1376,0,0,ahead);
            assertEquals(center,MapScene.centerY(1746,0,370,ahead));
            assertEquals(center,MapScene.centerY(1556,0,180,ahead));
            assertEquals(center+142,MapScene.centerY(1518,142,0,ahead));
        }
    }
    @Test public void followPinchUsesSpanOnly(){
        assertEquals(17,MapScene.scaleZoom(16,200,100),0.00001);
        assertEquals(15,MapScene.scaleZoom(16,60,120),0.00001);
        assertEquals(20,MapScene.scaleZoom(19,500,100),0.00001);
        assertEquals(16,MapScene.scaleZoom(16,1,0),0.00001);
    }
    @Test public void revealIsReadOnlyAndHidesOnServerChange(){
        android.app.Activity a=Robolectric.buildActivity(android.app.Activity.class).setup().get();
        DriveUi ui=new DriveUi(a);LinearLayout root=ui.column();
        EditText url=ui.field(root,"Adresse","","https://test.invalid",17);
        EditText key=ui.field(root,"Token","","",129);
        SecretField.attach(ui,key,a.getWindow(),()->"synthetic-value",url);
        a.setContentView(root);
        LinearLayout row=(LinearLayout)key.getParent();
        ImageButton eye=(ImageButton)row.getChildAt(2);
        eye.performClick();
        TextView display=(TextView)row.getChildAt(1);
        assertEquals("synthetic-value",display.getText().toString());
        assertEquals(0,key.length());
        assertTrue((a.getWindow().getAttributes().flags&WindowManager.LayoutParams.FLAG_SECURE)!=0);
        url.setText("https://different.invalid");
        assertEquals(0,display.length());assertEquals(View.GONE,display.getVisibility());
        key.setText("replacement");eye.performClick();assertEquals("replacement",display.getText().toString());
        eye.performClick();assertEquals("replacement",key.getText().toString());assertEquals(0,display.length());
    }
}
