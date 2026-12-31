package at.mlautner.morlidrive;

import android.app.AlertDialog;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class TaxometerTest {
    @Test public void liveComparisonDistinguishesZeroMissingAndCalculatedRates(){
        assertEquals("–",Taxometer.liveRate(0,Double.NaN,60));
        assertEquals("0,00 l/h",Taxometer.liveRate(0,0,0));
        assertEquals("≈ 2,50 l/h",Taxometer.liveRate(1,2.5,Double.NaN));
        assertEquals("≈ 2,50 l/h",Taxometer.liveRate(2,2.5,4));
        assertEquals("2,50 l/h\n5,00 l/100 km",Taxometer.liveRate(0,2.5,50));
        assertEquals("≈ 2,50 l/h\n≈ 5,00 l/100 km",Taxometer.liveRate(3,2.5,50));
    }

    @Test public void actualFuelAndIntervalCosts()throws Exception{
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            db.calibrate(140000);
            JSONObject settings=new JSONObject().put("price",18000).put("value",12000).put("start",100000)
                    .put("oil",150).put("oilKm",15000).put("service",600).put("serviceKm",30000)
                    .put("annual",1200).put("annualKm",20000).put("repairs",800)
                    .put("consumption",99).put("litrePrice",9);
            db.set("taxometer_"+db.vehicleArg(),settings.toString());
            db.set(Cockpit97.key(db,"consumption"),"12");
            db.fuel(100,110000,40,1.5,60,"",true,"");
            db.fuel(200,110500,20,2,40,"",false,"");
            db.fuel(300,111000,40,1.5,60,"",true,"");
            CarCosts c=CarCosts.read(db);
            assertEquals(6,c.litres100,.001);
            assertEquals(1.6,c.litrePrice,.001);
            assertEquals(.096,c.fuel,.00001);
            assertEquals(.15,c.loss,.00001);
            assertEquals(.206,c.running,.00001);
            assertEquals(.356,c.total,.00001);
            assertEquals("35,60 €",CarCosts.euros(c.total*100,2));
            assertFalse(c.partial);
            db.selectVehicle(db.addVehicle("Test","CC"));
            assertTrue(Double.isNaN(CarCosts.read(db).total));
        }
    }

    @Test public void partialDataAndFallbackPriority()throws Exception{
        JSONObject input=new JSONObject().put("price",20000).put("start",10000).put("oil",120)
                .put("oilKm",0).put("consumption",6.5).put("litrePrice",1.5);
        CarCosts c=new CarCosts(input,10000,new JSONArray(),Double.NaN);
        assertTrue(c.partial);
        assertTrue(Double.isNaN(c.loss));
        assertTrue(Double.isNaN(c.oil));
        assertEquals(.0975,c.total,.00001);
        input.put("value",22000);
        c=new CarCosts(input,11000,new JSONArray(),5);
        assertEquals(0,c.loss,0);
        assertEquals(.075,c.total,.00001);
        assertEquals(1.649,CarCosts.parse("1,649",true),.00001);
        assertEquals(1.649,CarCosts.parse("1.649",true),.00001);
        assertEquals(25670.99,CarCosts.parse("25.670,99",false),.001);
        assertEquals(180909,CarCosts.parse("180.909",false),0);
        assertTrue(Double.isNaN(CarCosts.parse(" ",false)));
        for(String bad:new String[]{"-1","NaN","Infinity","4,,3","1e8"})
            assertThrows(NumberFormatException.class,()->CarCosts.parse(bad,false));
    }

    @Test public void customShortcutsCanHideOrReorderTaxometer(){
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            db.set("cockpit_actions","Navi,Fahrzeug,Radar");
            CockpitActions actions=new CockpitActions(db);
            assertEquals(List.of("Navi","Fahrzeug","Taxometer","Radar"),actions.visible());
            actions.save(List.of("Radar","Taxometer","Navi"));
            assertEquals(List.of("Radar","Taxometer","Navi"),actions.visible());
            actions.save(List.of("Fahrzeug","Radar"));
            assertFalse(actions.visible().contains("Taxometer"));
        }
    }
    private static void collect(View view,List<EditText> fields){
        if(view instanceof EditText)fields.add((EditText)view);
        if(view instanceof ViewGroup){
            ViewGroup group=(ViewGroup)view;
            for(int i=0;i<group.getChildCount();i++)collect(group.getChildAt(i),fields);
        }
    }
    @Test public void settingsValidateBeforeSavingAndReturnToMeter(){
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            db.set("intro_seen","true");
            db.set("offline_only","true");
            db.calibrate(160000);
            try(org.robolectric.android.controller.ActivityController<MainActivity> controller=Robolectric.buildActivity(MainActivity.class).create().start()){
                MainActivity a=controller.get();
                a.openTaxometer();
                new Taxometer(a,db).settings();
                AlertDialog dialog=org.robolectric.shadows.ShadowAlertDialog.getLatestAlertDialog();
                List<EditText> fields=new ArrayList<>();
                collect(dialog.getWindow().getDecorView(),fields);
                assertEquals(12,fields.size());
                fields.get(0).setText("15.000");
                fields.get(1).setText("100.000");
                fields.get(2).setText("9000");
                fields.get(3).setText("120,50");
                dialog.getButton(AlertDialog.BUTTON_POSITIVE).performClick();
                assertTrue(dialog.isShowing());
                assertEquals(0,CarCosts.load(db).length());
                fields.get(4).setText("15.000");
                dialog.getButton(AlertDialog.BUTTON_POSITIVE).performClick();
                assertFalse(dialog.isShowing());
                assertEquals(.1+120.5/15000,CarCosts.read(db).total,.00001);
                assertEquals(160000,db.odo(),0);
            }
        }
    }
    @Test public void manualConsumptionMovesToTaxometerOnly(){
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            db.set("intro_seen","true");
            db.set("offline_only","true");
            String key=Cockpit97.key(db,"consumption");
            db.set(key,"7.5");
            try(org.robolectric.android.controller.ActivityController<MainActivity> controller=Robolectric.buildActivity(MainActivity.class).create().start()){
                MainActivity a=controller.get();
                Comfort.tank(a,db,()->{});
                AlertDialog tank=org.robolectric.shadows.ShadowAlertDialog.getLatestAlertDialog();
                List<EditText> fields=new ArrayList<>();
                collect(tank.getWindow().getDecorView(),fields);
                assertEquals(3,fields.size());
                tank.dismiss();
                assertEquals(7.5,CarCosts.read(db).manualRate,0);
                fields.clear();
                new Taxometer(a,db).settings();
                AlertDialog editor=org.robolectric.shadows.ShadowAlertDialog.getLatestAlertDialog();
                collect(editor.getWindow().getDecorView(),fields);
                assertEquals("7,5",fields.get(10).getText().toString());
                fields.get(10).setText("6,8");
                editor.getButton(AlertDialog.BUTTON_POSITIVE).performClick();
                assertEquals("",db.get(key,""));
                assertEquals(6.8,CarCosts.read(db).manualRate,.0001);
                assertEquals(.068,new Cockpit97(db).consumption,.0001);
            }
        }
    }
}
