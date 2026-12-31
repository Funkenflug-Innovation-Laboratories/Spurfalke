package at.mlautner.morlidrive;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import java.io.FileOutputStream;
import java.util.ArrayList;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.android.controller.ActivityController;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33, qualifiers="w390dp-h844dp-port-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class DesignTest {
    private static Button button(View root,String label){
        ArrayList<View> matches=new ArrayList<>();
        root.findViewsWithText(matches,label,View.FIND_VIEWS_WITH_TEXT);
        for(View match:matches)if(match instanceof Button && ((Button)match).getText().toString().equals(label))
            return (Button)match;
        throw new AssertionError(label);
    }

    static void render(View root,int width,int height,String name)throws Exception{
        root.measure(View.MeasureSpec.makeMeasureSpec(width,View.MeasureSpec.EXACTLY),
                     View.MeasureSpec.makeMeasureSpec(height,View.MeasureSpec.EXACTLY));
        root.layout(0,0,width,height);
        Bitmap image=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888);
        root.draw(new Canvas(image));
        try(FileOutputStream file=new FileOutputStream("build/preview-"+name+".png")){
            assertTrue(image.compress(Bitmap.CompressFormat.PNG,100,file));
        }
    }

    @Test public void setupAndTabs()throws Exception{
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            db.set("offline_only","true");
            try(ActivityController<MainActivity> controller=Robolectric.buildActivity(MainActivity.class).create().start()){
                MainActivity screen=controller.get();
                View root=screen.findViewById(android.R.id.content);
                render(root,390,844,"intro");
                assertTrue(button(root,"Profil speichern und starten").getHeight()>=48);
                db.saveVehicleProfile("Golf VII","TEST");
                db.calibrate(126540);
                db.set(Cockpit97.key(db,"tank"),"50");
                button(root,"Später einrichten").performClick();
                button(root,"Einstellungen").performClick();
                render(root,390,844,"settings");
                assertTrue(button(root,"Einstellungen").isSelected());
                Button cockpit=button(root,"Cockpit und Bedienung");
                assertTrue(cockpit.getHeight()>=48);
                cockpit.performClick();
                assertTrue(cockpit.isSelected());
                render(root,390,844,"options");
                button(root,"Tanken").performClick();
                render(root,390,844,"fuel-empty");
                assertTrue(button(root,"Tanken").isSelected());
                assertTrue(button(root,"Tankvorgang erfassen").getHeight()>=48);
                button(root,"Fahren").performClick();
                long day=86400000L,now=System.currentTimeMillis();
                db.fuel(now-40*day,125500,41.2,1.559,64.23,"Graz",true,"");
                db.fuel(now-4*day,126300,43.6,1.499,65.36,"Graz",true,"");
                button(root,"Tanken").performClick();
                render(root,390,844,"fuel");
                assertNotNull(button(root,"Paperless sortieren"));
                button(root,"Fahren").performClick();
                assertTrue(button(root,"Fahren").isSelected());
            }
        }
    }

    @Test public void filteringKeepsGroupsAndClearsEmptyState(){
        try(Store db=new Store(RuntimeEnvironment.getApplication());
            ActivityController<MainActivity> controller=Robolectric.buildActivity(MainActivity.class).create().start()){
            SettingsPanel panel=new SettingsPanel(controller.get(),db);
            panel.group("Fahren",R.drawable.ic_car,DriveUi.ACCENT);
            panel.action("Farben","tempo",()->{});
            panel.filter();
            EditText search=panel.search;
            search.setText("tempo");
            assertEquals(View.GONE,panel.summary.getVisibility());
            assertTrue(button(panel.root,"Fahren").isSelected());
            search.setText("zzz");
            assertEquals(View.GONE,panel.groups.getChildAt(0).getVisibility());
            search.setText("");
            assertEquals(View.VISIBLE,panel.summary.getVisibility());
            assertEquals(View.VISIBLE,panel.groups.getChildAt(0).getVisibility());
            assertFalse(button(panel.root,"Fahren").isSelected());
        }
    }

    @Test public void detailPreferenceOnlyChangesDaylightMaps(){
        android.content.Context context=RuntimeEnvironment.getApplication();
        assertEquals(OfflineBasemap.Style.DAY,OfflineBasemap.Style.forMode(context,false));
        MapScene.settings(context).edit().putBoolean("detailedDay",true).apply();
        assertEquals(OfflineBasemap.Style.DETAIL,OfflineBasemap.Style.forMode(context,false));
        assertEquals(OfflineBasemap.Style.NIGHT,OfflineBasemap.Style.forMode(context,true));
    }

    @Test public void existingThemeIndicesKeepTheirColors(){
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            assertEquals(DriveUi.ACCENT,new Cockpit97(db).accent);
            db.set(Cockpit97.key(db,"theme"),"0");
            assertEquals(0xff62dcff,new Cockpit97(db).accent);
            db.set(Cockpit97.key(db,"theme"),"5");
            assertEquals(0xff82e0d9,new Cockpit97(db).accent);
        }
    }

    @Test public void previewIsLocalUntilAppliedAndIndividualColorsSurvive()throws Exception{
        android.content.Context context=RuntimeEnvironment.getApplication();
        Palette.prefs(context).edit().putInt("route",3).putInt("gps",4).apply();
        try(Store db=new Store(context)){
            db.set("intro_seen","true");
            db.set("offline_only","true");
            try(ActivityController<MainActivity> controller=Robolectric.buildActivity(MainActivity.class).create().start()){
                MainActivity screen=controller.get();
                View root=screen.findViewById(android.R.id.content);
                screen.setup();
                button(root,"Theme-Manager").performClick();
                render(root,390,844,"themes");
                assertTrue(button(root,"Minze").isSelected());
                button(root,"Flieder").performClick();
                button(root,"Kurz").performClick();
                render(root,390,844,"lilac");
                assertTrue(button(root,"Flieder").isSelected());
                assertEquals(Appearance.Theme.MINT,Appearance.load(context).theme);
                button(root,"‹ Zurück").performClick();
                button(root,"Theme-Manager").performClick();
                assertTrue(button(root,"Minze").isSelected());
                button(root,"Aprikose").performClick();
                button(root,"Matt").performClick();
                button(root,"Aus").performClick();
                render(root,320,660,"compact-themes");
                button(root,"Übernehmen").performClick();
                Appearance applied=Appearance.load(context);
                assertEquals(Appearance.Theme.APRICOT,applied.theme);
                assertFalse(applied.glass);
                assertEquals(0,applied.duration());
                assertEquals(4,Palette.prefs(context).getInt("gps",0));
                assertEquals(3,Palette.prefs(context).getInt("route",0));
            }
        }
    }

    @Test public void interruptedTabChangesLeaveOnlyTheLatestPageVisible(){
        android.app.Activity activity=Robolectric.buildActivity(android.app.Activity.class).setup().get();
        PageStack pages=new PageStack(activity);
        activity.setContentView(pages);
        View drive=new View(activity),fuel=new View(activity),settings=new View(activity);
        pages.show(drive,drive,0,0);
        pages.layout(0,0,390,700);
        for(int i=0;i<5;i++){
            pages.show(fuel,drive,1,340);
            pages.show(settings,drive,1,340);
            pages.show(drive,drive,-1,340);
            pages.finishTransition();
            assertEquals(1,pages.getChildCount());
            assertEquals(View.VISIBLE,drive.getVisibility());
            assertEquals(1,drive.getAlpha(),0);
            assertEquals(0,drive.getTranslationX(),0);
            assertEquals(1,drive.getScaleX(),0);
            assertNull(fuel.getParent());
            assertNull(settings.getParent());
        }
        pages.show(settings,drive,1,0);
        assertEquals(View.GONE,drive.getVisibility());
        assertEquals(View.VISIBLE,settings.getVisibility());
        assertEquals(1,settings.getAlpha(),0);
    }
}
