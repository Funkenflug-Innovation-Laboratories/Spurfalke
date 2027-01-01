package at.mlautner.morlidrive;

import android.os.SystemClock;
import android.view.View;
import android.widget.*;
import java.util.ArrayList;
import java.lang.reflect.Field;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33,qualifiers="w390dp-h844dp-port-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class DiagnosisUiTest {
    @Test public void borderUsesOnlyConfiguredCurrentSignals(){
        assertEquals(DriveBorder.RED,DriveBorder.color(3,ChassisMonitor.ESP|ChassisMonitor.ABS,50));
        assertEquals(DriveBorder.YELLOW,DriveBorder.color(3,ChassisMonitor.ESP,50));
        assertEquals(DriveBorder.GREEN,DriveBorder.color(3,-1,50));
        assertEquals(0,DriveBorder.color(3,-1,-1));
        assertEquals(0,DriveBorder.color(0,ChassisMonitor.ABS,50));
        assertEquals(0,DriveBorder.color(1,ChassisMonitor.TC,50));
        assertEquals(0,DriveBorder.color(2,ChassisMonitor.ABS,0));
    }
    private static View find(View view,String label){
        ArrayList<View> found=new ArrayList<>();
        view.findViewsWithText(found,label,View.FIND_VIEWS_WITH_TEXT);
        for(View v:found)if(v instanceof TextView && label.equals(((TextView)v).getText().toString()))return v;
        throw new AssertionError(label);
    }
    private static void set(String name,ChassisMonitor.Sample data)throws Exception{
        Field f=ChassisMonitor.class.getDeclaredField(name);
        f.setAccessible(true);
        f.set(null,data);
    }
    @Test public void actualCockpitAndDiagnosisActions()throws Exception{
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            db.set("offline_only","true");db.set("intro_seen","true");
            db.saveVehicleProfile("Golf VII Variant","");db.calibrate(126540);
            db.set(Cockpit97.key(db,"model"),"golf7-variant");
            FuelArchive.select(db,FuelArchive.DIESEL);
            assertTrue(VwCluster.golfTdi(db));
            assertEquals(0,ChassisMonitor.mode(db));
            db.set(Cockpit97.key(db,"espRead"),"1");
            db.set(Cockpit97.key(db,"haldexRead"),"1");
            try(org.robolectric.android.controller.ActivityController<MainActivity> controller=Robolectric.buildActivity(MainActivity.class).create().start()){
                MainActivity screen=controller.get();
                View root=screen.findViewById(android.R.id.content);
                screen.refresh();
                assertNotNull(find(root,"ABS ?"));
                long now=SystemClock.elapsedRealtime();
                set("brakes",new ChassisMonitor.Sample(db.activeVehicle(),now,35));
                set("clutch",new ChassisMonitor.Sample(db.activeVehicle(),now,45));
                screen.refresh();
                DesignTest.render(root,390,844,"assist-demo");
                for(String label:new String[]{"ESP","TC","ABS","4×4"}){
                    TextView icon=(TextView)find(root,label);
                    assertTrue(icon.getWidth()>12);
                    assertTrue(icon.getContentDescription().toString().contains("gemeldet"));
                    if(!"4×4".equals(label))assertEquals(DriveUi.AMBER,icon.getCurrentTextColor());
                }
                assertNotNull(find(root,"Dashcam"));
                for(int state:new int[]{ChassisMonitor.ABS,ChassisMonitor.ESP,0}){
                    now=SystemClock.elapsedRealtime();
                    set("brakes",new ChassisMonitor.Sample(db.activeVehicle(),now,state));
                    set("clutch",new ChassisMonitor.Sample(db.activeVehicle(),now,state==0?45:0));
                    screen.refresh();
                    String name=state==0?"allrad":state==ChassisMonitor.ESP?"esp":"abs";
                    DesignTest.render(root,390,844,"rahmen-"+name);
                }
                set("brakes",null);set("clutch",null);screen.refresh();
                assertNotNull(find(root,"ESP ?"));
                find(root,"Einstellungen").performClick();
                find(root,"Diagnose").performClick();
                assertNotNull(find(root,"4Motion · Diagnose und Ölwechsel"));
                assertNotNull(find(root,"Symbole im Cockpit"));
                find(root,"Karte und Navigation").performClick();
                assertNotNull(find(root,"Pausenempfehlung"));
            }finally{set("brakes",null);set("clutch",null);}
        }
    }
}
