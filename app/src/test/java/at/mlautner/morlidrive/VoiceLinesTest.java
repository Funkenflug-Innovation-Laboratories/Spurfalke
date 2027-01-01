package at.mlautner.morlidrive;

import android.content.Context;
import android.view.View;
import android.view.ViewGroup;
import android.widget.*;
import java.util.ArrayList;
import java.io.File;
import org.json.JSONObject;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33,qualifiers="w390dp-h844dp-port-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class VoiceLinesTest {
    private Context app;
    @Before public void setup(){
        app=RuntimeEnvironment.getApplication();
        NavTools.prefs(app).edit().clear().commit();
        DriveVoices.clear();
    }
    @Test public void existingRemindersDoNotAcquireUnrelatedTriggers()throws Exception{
        VoiceLine legacy=new VoiceLine(new JSONObject().put("distance",false).put("congestion",true));
        assertEquals(java.util.EnumSet.of(VoiceEvent.TRAFFIC),legacy.events);
        assertEquals("Nur manuell",new VoiceLine(new JSONObject().put("distance",false)
                .put("congestion",false)).triggers());
        assertNull(VoiceLine.next(app,VoiceEvent.MISSED));
    }
    @Test public void customIntervalUsesBothBoundsAndRestartsWhenEdited(){
        assertTrue(RideTimer.valid(1,180));
        assertFalse(RideTimer.valid(0,12));
        assertFalse(RideTimer.valid(2,181));
        assertFalse(RideTimer.valid(12,10));
        RideTimer timer=new RideTimer();
        RideTimer.Frequency custom=RideTimer.Frequency.CUSTOM;
        long now=0;
        for(int i=0;i<120;i++)assertFalse(timer.due(now+=1000,30,custom,2,2));
        assertTrue(timer.due(now+=1000,30,custom,2,2));
        timer.restart();
        for(int i=1;i<120;i++)assertFalse(timer.due(now+=1000,30,custom,2,2));
        assertFalse(timer.due(now+=1000,30,custom,1,2));
        for(int i=1;i<60;i++)assertFalse(timer.due(now+=1000,30,custom,1,2));
        assertFalse(timer.due(now+=1000,0,custom,1,2));
        assertFalse(timer.due(now+=60000,50,custom,1,2));
        int elapsed=60;
        while(elapsed<=120 && !timer.due(now+=1000,50,custom,1,2))elapsed++;
        assertTrue(elapsed<=120);
        assertFalse(timer.due(now+=1000,50,RideTimer.Frequency.OFF,1,2));
        assertFalse(timer.due(now+=1000,50,custom,1,2));
    }
    @Test public void individualPausePreservesEveryMappingAndWorksWithOlderEntries()throws Exception{
        VoiceLine item=new VoiceLine(new JSONObject().put("text","Test").put("ride",true).put("fuel",true));
        assertTrue(item.automatic);
        VoiceLine.save(app,item,false);
        assertEquals(item.id,VoiceLine.next(app,VoiceEvent.RIDE).id);
        item.automatic=false;VoiceLine.save(app,item,false);
        assertNull(VoiceLine.next(app,VoiceEvent.RIDE));
        assertNull(VoiceLine.next(app,VoiceEvent.FUEL));
        VoiceLine paused=VoiceLine.read(app).get(1);
        assertFalse(paused.automatic);assertEquals(item.events,paused.events);
        paused.automatic=true;VoiceLine.save(app,paused,false);
        assertEquals(item.id,VoiceLine.next(app,VoiceEvent.FUEL).id);
    }
    @Test public void masterSwitchKeepsNavigationAndSelectedEvents(){
        android.content.SharedPreferences prefs=NavTools.prefs(app);
        assertFalse(VoiceEvent.RIDE.enabled(prefs));
        prefs.edit().putBoolean("voice",true).putBoolean("breakTraffic",false)
                .putBoolean(VoiceEvent.FUEL.setting(),false).putString(RideTimer.KEY,"RELAXED").apply();
        try(org.robolectric.android.controller.ActivityController<VoiceLinesActivity> ctl=Robolectric.buildActivity(VoiceLinesActivity.class).setup()){
            View root=ctl.get().findViewById(android.R.id.content);
            find(root,"Automatische Sprüche").performClick();
            for(VoiceEvent event:VoiceEvent.values())assertFalse(event.enabled(prefs));
            assertTrue(prefs.getBoolean("voice",false));
            assertEquals("RELAXED",prefs.getString(RideTimer.KEY,""));
            find(root,"Automatische Sprüche").performClick();
            for(VoiceEvent event:VoiceEvent.values())
                assertEquals(event!=VoiceEvent.FUEL && event!=VoiceEvent.TRAFFIC,event.enabled(prefs));
            prefs.edit().putBoolean("voice",false).apply();
            for(VoiceEvent event:VoiceEvent.values())assertFalse(event.enabled(prefs));
        }
    }
    @Test public void rotateEveryEventIndependentlyAndKeepManualSilent(){
        VoiceLine.save(app,VoiceLine.read(app).get(0),true);
        VoiceLine a=new VoiceLine(),b=new VoiceLine();
        a.events.addAll(java.util.EnumSet.allOf(VoiceEvent.class));
        b.events.addAll(a.events);
        a.text="A";b.text="B";VoiceLine.save(app,a,false);VoiceLine.save(app,b,false);
        for(VoiceEvent e:VoiceEvent.values()){
            if(e==VoiceEvent.RIDE)continue;
            assertEquals(a.id,VoiceLine.next(app,e).id);
            VoiceLine.advance(app,a,e);
            assertEquals(b.id,VoiceLine.next(app,e).id);
        }
        b.events.clear();VoiceLine.save(app,b,false);
        for(VoiceEvent e:VoiceEvent.values())assertEquals(a.id,VoiceLine.next(app,e).id);
        a.volume=0;VoiceLine.save(app,a,false);
        for(VoiceEvent e:VoiceEvent.values())assertNull(VoiceLine.next(app,e));
    }
    @Test public void shuffleWithoutReplacementPersistsAcrossReads(){
        for(int i=0;i<26;i++){
            VoiceLine item=new VoiceLine();item.text="Spruch "+i;
            item.events.clear();item.events.add(VoiceEvent.RIDE);VoiceLine.save(app,item,false);
        }
        String previous="";
        for(int round=0;round<3;round++){
            java.util.Set<String> ids=new java.util.HashSet<>();
            for(int i=0;i<26;i++){
                VoiceLine next=VoiceLine.next(app,VoiceEvent.RIDE);
                assertTrue(ids.add(next.id));assertNotEquals(previous,next.id);
                VoiceLine.advance(app,next,VoiceEvent.RIDE);previous=next.id;
            }
        }
    }
    @Test public void rideIntervalsCountOnlyMovementAndRestart(){
        RideTimer timer=new RideTimer();
        RideTimer.Frequency mode=RideTimer.Frequency.NORMAL;
        for(int i=0;i<90;i++)assertFalse(timer.due(1000L*i,45,mode));
        assertFalse(timer.due(90000,0,mode));
        assertFalse(timer.due(110000,Double.NaN,mode));
        assertFalse(timer.due(180000,65,mode));
        assertTrue(timer.due(181000,65,mode));
        timer.restart();
        int elapsed=1;
        while(elapsed<=301&&!timer.due(181000+elapsed*1000L,65,mode))elapsed++;
        assertTrue(elapsed>=180 && elapsed<=300);
        timer.reset();assertFalse(timer.due(600000,45,mode));
        assertFalse(timer.due(605000,45,mode));
        for(int i=0;i<400;i++)assertFalse(timer.due(610000+i*1000L,70,RideTimer.Frequency.OFF));
        assertEquals(RideTimer.Frequency.OFF,RideTimer.Frequency.of("unknown"));
    }
    @Test public void relaxedModeCountsTenToFifteenMovingMinutesFromTheFirstLine(){
        RideTimer timer=new RideTimer();
        RideTimer.Frequency mode=RideTimer.Frequency.of("RELAXED");
        long now=0;
        assertFalse(timer.due(now,50,RideTimer.Frequency.NORMAL));
        now+=89000;
        assertFalse(timer.due(now,50,mode));
        for(int round=0;round<12;round++){
            for(int seconds=1;seconds<600;seconds++){
                now+=1000;
                assertFalse(timer.due(now,50,mode));
            }
            assertFalse(timer.due(now+=1000,0,mode));
            assertFalse(timer.due(now+=120000,Double.NaN,mode));
            assertFalse(timer.due(now+=1000,50,mode));
            int seconds=600;
            while(seconds<=900 && !timer.due(now+=1000,50,mode))seconds++;
            assertTrue(seconds<=900);
            timer.restart();
        }
        timer.reset();
        for(int i=0;i<600;i++)assertFalse(timer.due(now+=1000,65,mode));
    }
    private static TripEngine.Fix sample(long t,double accuracy){
        return new TripEngine.Fix(t,t,47,15,80,accuracy);
    }
    @Test public void missedTurnNeedsAnApproachAndTwoIndependentGoodPositions(){
        DriveVoices.Turn turn=new DriveVoices.Turn();
        turn.observe(sample(1000,5),true,false);
        turn.observe(sample(2000,5),true,false);
        assertFalse(turn.missed(2000));
        turn.observe(sample(3000,5),false,true);
        turn.observe(sample(4000,5),true,false);
        turn.observe(sample(4000,5),true,false);
        assertFalse(turn.missed(4000));
        turn.observe(sample(5000,5),true,false);
        assertTrue(turn.missed(5100));
        assertFalse(turn.missed(8100));
        turn.observe(sample(6000,5),false,false);
        assertFalse(turn.missed(6100));
    }
    @Test public void gpsDropoutOrBadAccuracyCancelsApproach(){
        DriveVoices.Turn turn=new DriveVoices.Turn();
        turn.observe(sample(1000,6),false,true);
        turn.observe(sample(2000,26),true,false);
        turn.observe(sample(3000,6),true,false);
        turn.observe(sample(4000,6),true,false);
        assertFalse(turn.missed(4000));
        turn.observe(sample(5000,6),false,true);
        turn.observe(sample(12000,6),true,false);
        turn.observe(sample(13000,6),true,false);
        assertFalse(turn.missed(13000));
    }
    @Test public void initialPhraseAndIndependentRotationPerEvent(){
        VoiceLine original=VoiceLine.next(app,VoiceEvent.TRAFFIC);
        assertEquals(BreakReminder.PHRASE,original.text);
        VoiceLine item=new VoiceLine();item.text="Nächster Rastplatz";
        item.events.remove(VoiceEvent.TRAFFIC);
        VoiceLine.save(app,item,false);
        VoiceLine.advance(app,original,VoiceEvent.LONG);
        assertEquals(item.id,VoiceLine.next(app,VoiceEvent.LONG).id);
        assertEquals(original.id,VoiceLine.next(app,VoiceEvent.TRAFFIC).id);
        VoiceLine.advance(app,item,VoiceEvent.LONG);
        assertEquals(original.id,VoiceLine.next(app,VoiceEvent.LONG).id);
        VoiceLine.save(app,original,true);
        assertNull(VoiceLine.next(app,VoiceEvent.TRAFFIC));
        assertEquals(item.id,VoiceLine.next(app,VoiceEvent.LONG).id);
        VoiceLine.save(app,item,true);assertNull(VoiceLine.next(app,VoiceEvent.LONG));
        assertTrue(VoiceLine.read(app).isEmpty());
    }
    @Test public void localAudioPersistsAndRemovalOnlyAffectsImportedCopy()throws Exception{
        VoiceLine item=new VoiceLine();
        item.audio=item.id+".clip";item.name="Audio";
        item.engine="tts.sample";item.voice="de-at-example";item.rate=125;item.pitch=83;item.volume=36;
        VoiceLine.folder(app).mkdirs();
        File clip=item.file(app);assertTrue(clip.createNewFile());
        VoiceLine.save(app,item,false);
        VoiceLine read=VoiceLine.read(app).get(1);
        assertEquals(item.json().toString(),read.json().toString());
        VoiceLine.discard(app,item.audio);assertTrue(clip.exists());
        assertEquals(100,VoiceLine.read(app).get(0).rate);
        assertEquals(item.engine,VoicePlayer.engine(app,read));
        read.audio="";read.text="Neu";
        VoiceLine.save(app,read,false);assertFalse(clip.exists());
        assertEquals(2,VoiceLine.read(app).size());
        VoiceLine bad=new VoiceLine(new JSONObject().put("audio","../other").put("rate",1000).put("volume",-5));
        assertFalse(bad.clip());assertEquals(200,bad.rate);assertEquals(0,bad.volume);
    }
    @Test public void missingFilesManualAndMutedEntriesAreSkipped(){
        VoiceLine first=VoiceLine.read(app).get(0);
        first.volume=0;VoiceLine.save(app,first,false);
        VoiceLine missing=new VoiceLine();missing.audio=missing.id+".clip";VoiceLine.save(app,missing,false);
        VoiceLine manual=new VoiceLine();manual.events.clear();manual.text="Manuell";
        VoiceLine.save(app,manual,false);
        assertNull(VoiceLine.next(app,VoiceEvent.LONG));assertNull(VoiceLine.next(app,VoiceEvent.TRAFFIC));
    }
    private static View find(View view,String label){
        ArrayList<View> found=new ArrayList<>();
        view.findViewsWithText(found,label,View.FIND_VIEWS_WITH_TEXT);
        for(View v:found)if(v instanceof TextView && label.equals(((TextView)v).getText().toString()))return v;
        throw new AssertionError(label);
    }
    private static <T> void collect(View view,Class<T> cls,ArrayList<T> out){
        if(cls.isInstance(view))out.add(cls.cast(view));
        if(view instanceof ViewGroup){
            ViewGroup group=(ViewGroup)view;
            for(int i=0;i<group.getChildCount();i++)collect(group.getChildAt(i),cls,out);
        }
    }
    @Test public void saveVolumePitchAndRateThenReopenEditor()throws Exception{
        try(org.robolectric.android.controller.ActivityController<VoiceLinesActivity> ctl=Robolectric.buildActivity(VoiceLinesActivity.class).setup()){
            View root=ctl.get().findViewById(android.R.id.content);
            DesignTest.render(root,390,844,"voices");
            find(root,"+  Neue Voice Line").performClick();
            ArrayList<SeekBar> settings=new ArrayList<>();collect(root,SeekBar.class,settings);
            assertEquals(3,settings.size());
            settings.get(0).setProgress(73);settings.get(1).setProgress(113);settings.get(2).setProgress(91);
            ArrayList<EditText> text=new ArrayList<>();collect(root,EditText.class,text);
            text.get(0).setText("Zeit für eine Pause");
            find(root,"Stop-and-go").performClick();
            find(root,VoiceEvent.MISSED.label).performClick();
            find(root,VoiceEvent.ARRIVAL.label).performClick();
            DesignTest.render(root,390,844,"voice-editor");
            find(root,"Speichern").performClick();
        }
        try(org.robolectric.android.controller.ActivityController<VoiceLinesActivity> ctl=Robolectric.buildActivity(VoiceLinesActivity.class).setup()){
            View root=ctl.get().findViewById(android.R.id.content);
            assertNotNull(find(root,"Zeit für eine Pause"));
            VoiceLine item=VoiceLine.read(app).get(1);
            assertFalse(item.events.contains(VoiceEvent.TRAFFIC));assertTrue(item.events.contains(VoiceEvent.LONG));
            assertTrue(item.events.contains(VoiceEvent.MISSED));assertTrue(item.events.contains(VoiceEvent.ARRIVAL));
            assertEquals(73,item.volume);assertEquals(113,item.rate);assertEquals(91,item.pitch);
            find(root,"+  Neue Voice Line").performClick();
            ctl.get().onBackPressed();
            assertEquals(2,VoiceLine.read(app).size());
        }
    }
}
