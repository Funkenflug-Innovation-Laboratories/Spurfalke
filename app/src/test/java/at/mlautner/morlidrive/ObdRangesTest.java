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
    @Test public void gaugePressureUsesBothRecentAbsolutePressures(){
        long n=SystemClock.elapsedRealtime();
        ObdClient.Readings r=new ObdClient.Readings();
        r.accept(11,"410BB4",n);
        assertTrue(Double.isNaN(r.snapshot("",null).boostBar()));
        r.accept(51,"41335F",n);
        assertEquals(.85,r.snapshot("",null).boostBar(),.00001);
        r.accept(11,"410B50",n);
        assertEquals(-.15,r.snapshot("",null).boostBar(),.00001);
        SensorHistory h=new SensorHistory();
        h.collect(1,n,r.snapshot("",null),null,0);
        assertEquals(-.15,h.series(1,VehicleDashboard.BOOST).at(0),.00001);
        for(long stale:new long[]{n-6100,n+100}){
            assertTrue(Double.isNaN(new ObdClient.Snapshot(Map.of(11,180d,51,95d),
                    Map.of(11,n,51,stale)).boostBar()));
        }
        r.accept(51,"413300",n);
        assertTrue(Double.isNaN(r.snapshot("",null).boostBar()));
    }
    @Test public void blockFlowIsScopedToOneReadEvenOnFailure()throws Exception{
        VwCluster c=new VwCluster(1,50);
        List<String> sent=new ArrayList<>();
        VwCluster.Link link=cmd->{
            sent.add(cmd);
            if(cmd.equals("ATDPN"))return "6";
            if(cmd.startsWith("AT"))return "OK";
            if(cmd.equals("2222B0"))throw new java.io.IOException();
            return "7F2231";
        };
        for(int i=0;i<5;i++)c.poll(link,1500*i,true,false);
        sent.clear();
        assertThrows(java.io.IOException.class,()->c.poll(link,7600,true,true));
        assertEquals(List.of("ATSH714","ATCRA77E","ATFCSH714","ATFCSD300000","ATFCSM1",
                "2222B0","ATFCSM0","ATSH7DF","ATCRA"),sent);
    }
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
        assertEquals(Regeneration.UNSUPPORTED,Regeneration.state("00030000000000",1));
        assertEquals(Regeneration.ACTIVE,Regeneration.state("01030000000000AAAAAAAA",1));
        assertEquals(Regeneration.INACTIVE,Regeneration.state("01000000000000",1));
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
        c.poll(cmd->{
            if(!cmd.equals("22F42F"))return link.send(cmd);
            sent.add(cmd);
            return "7E8 04 62 F4 2F 80 AA AA AA";
        },85000,true,true);
        assertEquals(List.of("ATSH7E0","ATCRA7E8","22F42F","ATSH7DF","ATCRA"),sent);
        assertEquals(100*128/255d,c.tank.value,.0001);
        sent.clear();
        c.poll(link,86000,true,true);
        assertEquals(List.of("ATSH714","ATCRA77E","22202F","ATSH7DF","ATCRA"),sent);
    }

    @Test public void engineVolumeAndExtendedDashboard()throws Exception{
        String packet="02F\r0:6222B0000000\r1:00000000000000\r2:00000000000000\r"+
                "3:00000000000000\r4:00000000000000\r5:00000000000000\r6:0000000000FA";
        assertEquals(250,VwCluster.dashVolume(packet));
        assertEquals(-1,VwCluster.dashVolume(packet.replace("3:","4:")));
        assertEquals(-1,VwCluster.dashVolume(packet.substring(0,packet.length()-2)));
        assertEquals(-1,VwCluster.dashVolume(packet.replace("6222B0","6222B1")));
        for(String target:List.of("2214B4","2224FC","22100C","2222B0")){
            VwCluster c=new VwCluster(1,50);
            VwCluster.Link link=cmd->{
                if(cmd.equals("ATDPN"))return "6";
                if(cmd.startsWith("AT"))return "OK";
                if(!cmd.equals(target))return "7F2231";
                return cmd.equals("2214B4")?"6214B409C4":cmd.equals("2224FC")?"6224FC00FA":
                        cmd.equals("22100C")?"62100C09C4":packet;
            };
            for(int i=0;i<6;i++)c.poll(link,1500*i,true,false);
            assertEquals(50,c.tank.value,0);
        }
    }
    @Test public void engineRejectsWrongAddressBadLengthAndDeniedAccess()throws Exception{
        for(String invalid:List.of("77E 04 62 F4 2F 80","62F42F80FF","7F2233","NO DATA")){
            VwCluster c=new VwCluster(1,50);
            List<String> sent=new ArrayList<>();
            VwCluster.Link link=cmd->{
                sent.add(cmd);
                if(cmd.equals("ATDPN"))return "6";
                if(cmd.startsWith("AT"))return "OK";
                return cmd.equals("22F42F")?invalid:"7F2231";
            };
            c.poll(link,0,true,false);
            c.poll(link,1600,true,false);
            c.poll(link,3600,true,false);
            assertNull(c.tank);
            assertFalse(sent.contains("2214B4"));
            assertEquals(List.of("ATSH7DF","ATCRA"),sent.subList(sent.size()-2,sent.size()));
        }
    }
    @Test public void lambdaUsesRatioBytesIndependentlyOfVoltage(){
        for(int p:new int[]{0x24,0x25}){
            ObdCodec.Signal s=ObdCodec.find(p);
            assertEquals("λ",s.unit);
            assertFalse(s.name.contains("(V)"));
            String header="41"+Integer.toHexString(p);
            assertEquals(1,ObdCodec.decode(header+"80000000",p),0);
            assertEquals(1,ObdCodec.decode(header+"8000ABCD",p),0);
        }
        assertEquals("V",ObdCodec.find(0x14).unit);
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
