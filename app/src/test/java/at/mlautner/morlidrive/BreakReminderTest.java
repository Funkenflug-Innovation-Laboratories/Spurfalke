package at.mlautner.morlidrive;

import org.junit.Test;
import static org.junit.Assert.*;

public class BreakReminderTest {
    private static double queue(int seconds){return seconds%45<14?0:12;}
    @Test public void twoHoursRetryIfVoiceBusyAndDoNotRepeat(){
        BreakReminder test=new BreakReminder();
        assertEquals("erst mal eene roochen",BreakReminder.PHRASE);
        for(int i=0;i<7200;i++)assertFalse(test.due(i*1000L,82,true,true));
        assertTrue(test.due(7200000,80,true,true));
        assertTrue(test.due(7201000,80,true,true));
        test.spoken(7201000);
        for(int i=7202;i<9901;i++)assertFalse(test.due(i*1000L,queue(i),true,true));
        assertFalse(test.due(9901000+15000,12,true,true)); // time gap breaks the queue window
    }
    @Test public void stopAndGoRequiresRepeatedStopsAndMovement(){
        BreakReminder test=new BreakReminder();
        for(int i=0;i<599;i++)assertFalse(test.due(i*1000L,queue(i),false,true));
        assertTrue(test.due(599000,12,false,true));
        assertFalse(test.due(600000,0,false,true));
        assertFalse(test.due(601000,12,false,false));
        test.spoken(601000);
        for(int i=602;i<3301;i++)assertFalse(test.due(i*1000L,queue(i),false,true));
        assertTrue(test.due(3301000,12,false,true));
    }
    @Test public void parkedSlowAndMissingPositionsNeverMimicCongestion(){
        for(double kmh:new double[]{0,6,12,Double.NaN}){
            BreakReminder test=new BreakReminder();
            for(int i=0;i<1250;i++)assertFalse(test.due(i*1000L,kmh,true,true));
        }
        BreakReminder test=new BreakReminder();
        for(int i=0;i<7000;i++)assertFalse(test.due(i*1000L,68,true,true));
        for(int i=7000;i<7400;i++)assertFalse(test.due(i*1000L,0,true,true));
        for(int i=7400;i<8000;i++)assertFalse(test.due(i*1000L,68,true,true));
    }
}
