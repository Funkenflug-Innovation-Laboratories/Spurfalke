package at.mlautner.morlidrive;

import android.os.SystemClock;
import java.util.*;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class ObdRangesTest {
    @Test public void multiSensorMasksLengthsAndPadding(){
        assertEquals("Kühlmittel S1 · 83 °C",ObdDetails.detail(0x67,"017B00"));
        assertEquals("Ladeluftkühler B1 S1 · 66 °C\nLadeluftkühler B1 S2 · 47 °C",
                ObdDetails.detail(0x77,"036A570000"));
        assertEquals("Abgas B1 S1 · 425,7 °C\nAbgas B1 S2 · 370,2 °C\nAbgas B1 S3 · 440,2 °C",
                ObdDetails.detail(0x78,"071231100612C20000AAAA"));
        assertEquals("Abgas B2 S2 · 60,0 °C",ObdDetails.detail(0x79,"02000003E800000000"));
        assertEquals("",ObdDetails.detail(0x78,"070010"));
        assertEquals("",ObdDetails.detail(0x78,"071231100612C20000AA11"));
        assertEquals("",ObdDetails.detail(0x77,"0102030405 / 0203040506"));
        assertEquals("",ObdDetails.detail(0x67,"01FF00"));
        assertEquals("",ObdDetails.detail(0x8B,"00030000000000"));
        assertEquals("Partikelfilter · Regeneration aktiv",ObdDetails.detail(0x8B,"01030000000000AAAAAAAA"));
        assertEquals("Partikelfilter · Regeneration inaktiv",ObdDetails.detail(0x8B,"01000000000000"));
        assertEquals("Lambda-Messbereich · 0 bis 32",ObdDetails.detail(0x4F,"20000000"));
        assertEquals("Lambdasonden · 2 gemeldet",ObdDetails.detail(0x13,"03"));
        assertEquals("OBD-Prüfungen · 8 aktiviert",ObdDetails.detail(0x41,"000EEBEB"));
    }

    @Test public void alternateTankOnlyOnUnsupportedIdentifier()throws Exception{
        VwCluster c=new VwCluster(1,50);
        List<String> sent=new ArrayList<>();
        VwCluster.Link link=cmd->{
            sent.add(cmd);
            if(cmd.equals("ATDPN"))return "A6";
            if(cmd.equals("222206"))return "77E 03 7F 22 31 AA AA AA AA";
            if(cmd.equals("22229A"))return "77E 05 62 22 9A 00 C8 AA AA";
            return "OK";
        };
        c.poll(link,10,true,false);
        assertEquals(50,c.tank.value,0);
        assertEquals("25,0 l · VW",c.tank.label);
        assertEquals(List.of("ATDPN","ATSH714","ATCRA77E","222206","22229A","ATSH7DF","ATCRA"),sent);
        sent.clear();
        c.poll(link,8100,true,false);
        assertFalse(sent.contains("222206"));
        c.reconnect();
        sent.clear();
        c.poll(cmd->cmd.equals("222206")?"7F2233":link.send(cmd),10000,true,false);
        assertFalse(sent.contains("22229A"));
        assertNull(c.tank);
        for(String invalid:List.of("62229AFF","62229A01FF","7E8 05 62 22 9A 00 C8","7F2231")){
            c.reconnect();
            c.poll(cmd->cmd.equals("22229A")?invalid:link.send(cmd),20000,true,false);
            assertNull(c.tank);
        }
        sent.clear();
        c.poll(link,85000,true,false);
        assertTrue(sent.isEmpty());
    }
    @Test public void delayedGpsUsesOnlyTheEarlierValidReading(){
        ObdClient.Readings r=new ObdClient.Readings();
        r.accept(13,"410D16",1000);
        r.accept(13,"410D22",2500);
        ObdClient.Snapshot first=r.snapshot("",null);
        assertEquals(22,Telemetry.sample(first,2400)[5],0);
        assertEquals(34,Telemetry.sample(first,2500)[5],0);
        assertTrue(Double.isNaN(first.sampleAt(13,999)));
        r.accept(13,"410D33",8000);
        assertTrue(Double.isNaN(r.snapshot("",null).sampleAt(13,7501)));
        assertEquals(22,first.sampleAt(13,2400),0);
        r.accept(13,"NO DATA",8500);
        r.accept(13,"410D1A",9000);
        assertTrue(Double.isNaN(r.snapshot("",null).sampleAt(13,8700)));
        assertTrue(Double.isNaN(new ObdClient.Readings().snapshot("",null).sampleAt(13,9000)));
    }
    @Test public void scaleConfigurationIsScopedToOneConnection(){
        ObdClient.Readings r=new ObdClient.Readings(Set.of(0x4F,0x50));
        r.accept(0x24,"41247D008000",50);
        assertFalse(r.values.containsKey(0x24));
        assertFalse(r.accept(0x4F,"414F0400004D\r414F0200004D",70));
        assertFalse(r.accept(0x50,"415064",70));
        assertTrue(r.accept(0x4F,"414F0400004D",80));
        assertTrue(r.accept(0x50,"415064000000",80));
        r.accept(0x24,"41247D008000",90);
        r.accept(0x44,"41447D00",90);
        r.accept(0x10,"4110E290",90);
        r.accept(0x0B,"410BFF",90);
        assertEquals(1.953,r.values.get(0x24),.001);
        assertEquals(r.values.get(0x24),r.values.get(0x44));
        assertEquals(885.02,r.values.get(0x10),.01);
        assertEquals(770,r.values.get(0x0B),0);
        assertEquals(1,ObdCodec.decode("412480000000",0x24),0);
        r=new ObdClient.Readings(Set.of(0x4F,0x50));
        r.accept(0x4F,"414F00000000",100);
        r.accept(0x50,"415000000000",100);
        r.accept(0x34,"413480000000",120);
        r.accept(0x10,"411003E8",120);
        assertEquals(1,r.values.get(0x34),0);
        assertEquals(10,r.values.get(0x10),0);
    }

    @Test public void onlyUseUnambiguousIgnitionAndMeasuredLambda(){
        long n=SystemClock.elapsedRealtime();
        ObdClient.Readings r=new ObdClient.Readings(Set.of(1,0x10,0x24,0x4F));
        r.accept(0x4F,"414F20000000",n);
        r.accept(0x10,"411003E8",n);
        r.accept(0x24,"412420008000",n);
        assertTrue(Double.isNaN(r.snapshot("",null).litresPerHour()));
        r.accept(1,"410100080000\r410100000000",n);
        assertTrue(Double.isNaN(r.snapshot("",null).litresPerHour()));
        r.accept(1,"410100080000",n);
        ObdClient.Snapshot data=r.snapshot("",null);
        assertTrue(data.estimatedFlow());
        assertEquals(36000/(14.5*4*832),data.litresPerHour(),.001);
        assertTrue(Double.isNaN(data.get(0x51)));
        assertTrue(Double.isNaN(Telemetry.sample(data,n)[3]));
        r.accept(0x24,"4124FFFF8000",n);
        assertTrue(Double.isNaN(r.snapshot("",null).litresPerHour()));
        r.accept(0x24,"412405008000",n);
        assertTrue(Double.isNaN(r.snapshot("",null).litresPerHour()));
        r.accept(0x5E,"415E0000",n);
        assertEquals(0,r.snapshot("",null).litresPerHour(),0);
    }

    @Test public void rotateSlowChannelsWithoutDelayingSpeed(){
        ObdClient.Readings r=new ObdClient.Readings();
        r.accept(13,"410D00",1000);
        r.accept(5,"41055A",1000);
        r.accept(0x5E,"NO DATA",1000);
        assertTrue(r.due(13,1001));
        assertFalse(r.due(5,1001));
        assertTrue(r.due(5,3100));
        assertFalse(r.due(0x5E,3000));
        assertTrue(r.due(0x5E,3500));
    }
}
