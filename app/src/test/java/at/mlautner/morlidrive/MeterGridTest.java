package at.mlautner.morlidrive;

import android.view.*;
import android.widget.ScrollView;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import org.robolectric.util.ReflectionHelpers;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class MeterGridTest {
    @After public void cleanup(){
        ObdClient.supported=null;
        ObdClient.latest=null;
        ObdClient.requested=Collections.emptySet();
        ObdClient.exploreUntil=0;
        DriveService.history.clear();
    }

    @Test public void disconnectedSensorKeepsItsPlace(){
        String old="47,92,-6,36,37";
        String moved=VehicleDashboard.mergeOrder(old,List.of(37,47,92,36,11));
        assertEquals("37,47,-6,92,36,11",moved);
        assertEquals(List.of(37,47,-6,92,36,11,13),VehicleDashboard.ordered(moved,
                new LinkedHashSet<>(List.of(47,92,36,37,11,13,-6))));
        assertEquals(List.of(36,37),VehicleDashboard.ordered("bad,36,36,8",Set.of(36,37)));
    }

    @Test public void savedPerVehicleAndTabWithExistingAppearance()throws Exception{
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            db.set("intro_seen","true");
            db.set("offline_only","true");
            long first=db.activeVehicle(),second=db.addVehicle("Test 2","BB");
            db.set("vehicle_tiles","[{\"id\":12,\"wide\":true,\"gauge\":true},{\"id\":92},{\"id\":47}]");
            try(org.robolectric.android.controller.ActivityController<MainActivity> control=Robolectric.buildActivity(MainActivity.class).create().start()){
                MainActivity a=control.get();
                ObdClient.supported=Set.of(12,11,51,36,37);
                VehicleDashboard dash=new VehicleDashboard(a,db,()->{});
                dash.create(false);
                dash.move(0,2);
                org.json.JSONArray saved=new org.json.JSONArray(db.get("vehicle_tiles_"+first,"[]"));
                assertEquals(92,saved.getJSONObject(0).getInt("id"));
                assertEquals(12,saved.getJSONObject(2).getInt("id"));
                assertTrue(saved.getJSONObject(2).getBoolean("wide"));
                assertTrue(saved.getJSONObject(2).getBoolean("gauge"));
                dash.create(true);
                dash.move(4,0);
                assertTrue(db.get("live_order_"+first,"").startsWith("-6,47,92,"));
                assertEquals(saved.toString(),db.get("vehicle_tiles_"+first,""));
                db.selectVehicle(second);
                dash.update();
                assertEquals("",db.get("live_order_"+second,""));
                dash.create(false);
                dash.move(1,0);
                assertEquals(12,new org.json.JSONArray(db.get("vehicle_tiles_"+second,"[]")).getJSONObject(1).getInt("id"));
                assertEquals(saved.toString(),db.get("vehicle_tiles_"+first,""));
            }
        }
    }

    private static DragEvent event(MeterGrid grid,int action,float x,float y){
        DragEvent e=ReflectionHelpers.callConstructor(DragEvent.class);
        ReflectionHelpers.setField(e,"mAction",action);
        ReflectionHelpers.setField(e,"mLocalState",grid);
        ReflectionHelpers.setField(e,"mX",x);
        ReflectionHelpers.setField(e,"mY",y);
        return e;
    }
    private static void layout(ScrollView scroll){
        scroll.measure(View.MeasureSpec.makeMeasureSpec(800,View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(1000,View.MeasureSpec.EXACTLY));
        scroll.layout(0,0,800,1000);
    }

    @Test public void previewAndCancelBeforeDrop(){
        ScrollView scroll=new ScrollView(RuntimeEnvironment.getApplication());
        List<Integer> changed=new ArrayList<>();
        MeterGrid grid=new MeterGrid(scroll,2,()->true,(i,j)->{changed.add(i);changed.add(j);});
        scroll.addView(grid);
        View a=new View(scroll.getContext()),b=new View(scroll.getContext()),wide=new View(scroll.getContext());
        grid.addMeter(a,false);
        grid.addMeter(b,false);
        grid.addMeter(wide,true);
        layout(scroll);
        assertTrue(wide.getWidth()>a.getWidth());
        assertTrue(wide.getTop()>a.getBottom());
        for(boolean commit:new boolean[]{false,true}){
            ReflectionHelpers.setField(grid,"held",a);
            ReflectionHelpers.setField(grid,"origin",0);
            assertTrue(grid.onDrag(scroll,event(grid,DragEvent.ACTION_DRAG_LOCATION,600,80)));
            layout(scroll);
            assertTrue(b.getLeft()<a.getLeft());
            assertTrue(changed.isEmpty());
            grid.onDrag(scroll,event(grid,commit?DragEvent.ACTION_DROP:DragEvent.ACTION_DRAG_ENDED,600,80));
            layout(scroll);
            assertTrue(a.getLeft()<b.getLeft());
            assertFalse(grid.dragging());
        }
        assertEquals(List.of(0,1),changed);
    }
}
