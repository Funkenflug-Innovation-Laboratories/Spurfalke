package at.mlautner.morlidrive;

import android.os.SystemClock;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class ObdShareTest {
    private static InputStream bytes(String s){
        return new ByteArrayInputStream(s.getBytes(StandardCharsets.UTF_8));
    }

    @Test public void displaySlotsRequireExactBondAndUniqueServices(){
        assertEquals(6,ObdShare.SLOTS);
        assertTrue(ObdShare.allowed("AA:BB","aa:bb",true));
        assertFalse(ObdShare.allowed("AA:BB","aa:bb",false));
        assertFalse(ObdShare.allowed("AA:BB","AA:BC",true));
        assertFalse(ObdShare.allowed(null,null,true));
        Set<UUID> services=new HashSet<>();
        for(int i=0;i<ObdShare.SLOTS;i++)assertTrue(services.add(ObdShare.uuid(i)));
        assertThrows(IllegalArgumentException.class,()->ObdShare.uuid(ObdShare.SLOTS));
        assertFalse(ObdShare.sharing());
    }

    @Test public void streamCarriesFreshLiveValuesAndNoIdentifiers()throws Exception{
        long n=SystemClock.elapsedRealtime();
        ObdClient.Readings r=new ObdClient.Readings();
        r.accept(13,"410D32",n);
        r.accept(12,"410C0FA0",n);
        r.accept(94,"415E0032",n);
        r.accept(5,"41055A",n-4000);
        r.accept(0xA6,"41A6000186A0",n);
        ObdClient.Snapshot data=r.snapshot("PRIVATE-ADAPTER",null);
        String s=ObdShare.encode(data,n);
        assertFalse(s.contains("PRIVATE"));
        InputStream stream=bytes(s+"\n"+ObdShare.OFFLINE+"\n");
        JSONObject j=ObdShare.read(stream);
        assertEquals(8,j.length());
        assertTrue(j.getBoolean("online"));
        assertFalse(j.has("coolantC"));
        assertEquals(50,j.getInt("kmh"));
        assertEquals(1000,j.getInt("rpm"));
        assertEquals(2.5,j.getDouble("directLph"),0);
        assertFalse(j.getBoolean("estimated"));
        assertEquals("5,00",ObdShareActivity.value(j,"l100"));
        assertEquals("–",ObdShareActivity.value(j,"oilC"));
        assertFalse(ObdShare.read(stream).getBoolean("online"));
        assertEquals(ObdShare.OFFLINE,ObdShare.encode(data,data.time+3001));
        assertEquals(ObdShare.OFFLINE,ObdShare.encode(null,n));
    }

    @Test public void realAndEstimatedTankAndRangeHaveSeparateFields()throws Exception{
        try(Store db=new Store(org.robolectric.RuntimeEnvironment.getApplication())){
            db.set(Cockpit97.key(db,"tank"),"50");
            db.set(Cockpit97.key(db,"startPercent"),"50");
            db.set(Cockpit97.key(db,"startKm"),"0");
            db.set(Cockpit97.key(db,"consumption"),"5");
            Cockpit97 cockpit=new Cockpit97(db);
            long now=SystemClock.elapsedRealtime();
            VwCluster c=new VwCluster(1,50,true);
            c.tankProbe=new VwCluster.Reading(0x6400,now,"22B0");
            ObdClient.Snapshot data=new ObdClient.Snapshot(Map.of(13,0d),Map.of(13,now),"",Map.of(),c);
            JSONObject j=new JSONObject(ObdShare.encode(data,data.time,cockpit));
            assertFalse(j.has("tankPct"));
            assertFalse(j.has("rangeKm"));
            assertFalse(j.toString().contains("25600"));
            assertEquals("≈ 50",ObdShareActivity.value(j,"tankPct"));
            assertEquals("≈ 500",ObdShareActivity.value(j,"rangeKm"));
            assertEquals("≈ 500 km",cockpit.range(data));
            c.range=new VwCluster.Reading(222,now,"VW");
            data=new ObdClient.Snapshot(Map.of(13,0d,47,0d),Map.of(13,now,47,now),"",Map.of(),c);
            j=new JSONObject(ObdShare.encode(data,data.time,cockpit));
            assertFalse(j.has("tankEstimatePct"));
            assertFalse(j.has("rangeEstimateKm"));
            assertEquals("0",ObdShareActivity.value(j,"tankPct"));
            assertEquals("222",ObdShareActivity.value(j,"rangeKm"));
            assertEquals("222 km · VW",cockpit.range(data));
            assertEquals(0,cockpit.estimatedRange(0),0);
            cockpit.consumption=0;
            assertTrue(Double.isNaN(cockpit.estimatedRange(50)));
        }
    }

    @Test public void tankProbeIsSeparateAndExpiresBackToLocalReference()throws Exception{
        try(Store db=new Store(org.robolectric.RuntimeEnvironment.getApplication())){
            db.set(Cockpit97.key(db,"model"),"golf7-variant");
            FuelArchive.select(db,FuelArchive.DIESEL);
            db.set(Cockpit97.key(db,"tank"),"50");
            db.set(Cockpit97.key(db,"startPercent"),"49");
            db.set(Cockpit97.key(db,"startKm"),"0");
            db.set(Cockpit97.key(db,"consumption"),"5");
            db.set(Cockpit97.key(db,"tankTestLitres"),"25.6");
            db.set(Cockpit97.key(db,"vwCluster"),"1");
            Cockpit97 cockpit=new Cockpit97(db);
            assertEquals("Ref. 51,2 %",cockpit.compareTank(null).compact());
            assertTrue(cockpit.compareTank(null).summary().contains("+2,2 Prozentpunkte"));
            long now=SystemClock.elapsedRealtime();
            VwCluster c=new VwCluster(1,50,true);
            c.tankProbe=new VwCluster.Reading(0x6464,now,"22B0",45000);
            ObdClient.Snapshot data=new ObdClient.Snapshot(Map.of(13,0d),Map.of(13,now),db.obdMac(),Map.of(),c);
            assertEquals("Test 51,4 %",cockpit.compareTank(data).compact());
            assertEquals("≈ 490 km",cockpit.range(data));
            JSONObject j=new JSONObject(ObdShare.encode(data,data.time,cockpit));
            assertFalse(j.has("tankPct"));
            assertEquals(49,j.getDouble("tankEstimatePct"),0);
            assertEquals("≈ 49,0",ObdShareActivity.value(j,"tankPct"));
            assertEquals("VW-Test 51,4 %",ObdShareActivity.value(j,"tankTestPct"));
            assertEquals(490,j.getDouble("rangeEstimateKm"),0);
            c.tankProbe=new VwCluster.Reading(0x6464,now-45001,"22B0",45000);
            data=new ObdClient.Snapshot(Map.of(13,0d),Map.of(13,now),db.obdMac(),Map.of(),c);
            assertFalse(cockpit.compareTank(data).live);
            assertFalse(new JSONObject(ObdShare.encode(data,data.time,cockpit)).has("tankTestPct"));
            assertEquals("–",ObdShareActivity.value(j.put("tankTestPct",101),"tankTestPct"));
            db.set(Cockpit97.key(db,"vwCluster"),"0");
            cockpit.recalc();
            assertNull(cockpit.compareTank(data));
        }
    }

    @Test public void rejectsInvalidTestValuesAndNeverSuppliesMissingEstimates(){
        for(int raw:new int[]{-1,0,50001,65535})assertNull(TankComparison.of(raw,Double.NaN,50,45));
        assertNull(TankComparison.of(0x6400,25.6,0,45));
        assertNull(TankComparison.of(-1,51,50,45));
        TankComparison test=TankComparison.of(0x6400,Double.NaN,50,Double.NaN);
        assertEquals(51.2,test.percent,.0001);
        assertTrue(test.summary().contains("Schätzung fehlt"));
    }

    @Test public void idleAndEstimatedConsumptionRemainDistinct()throws Exception{
        long n=SystemClock.elapsedRealtime();
        ObdClient.Readings r=new ObdClient.Readings();
        r.golfTdi=true;
        r.accept(13,"410D00",n);
        r.accept(0x10,"411003E8",n);
        r.accept(0x24,"412480000000",n);
        ObdClient.Snapshot data=r.snapshot("",null);
        JSONObject j=new JSONObject(ObdShare.encode(data,data.time));
        assertEquals(0,j.getInt("kmh"));
        assertTrue(j.getBoolean("estimated"));
        assertEquals(j.getDouble("airLph"),j.getDouble("lph"),0);
        assertTrue(ObdShareActivity.value(j,"lph").startsWith("≈ "));
        assertFalse(j.has("l100"));
        assertFalse(j.has("directLph"));
        assertEquals("–",ObdShareActivity.value(j.put("online",false),"kmh"));
    }

    @Test public void packetsWithoutMapGrantStayPlainAndInvalidImagesAreIgnored()throws Exception{
        String plain="{\"v\":1,\"online\":true}";
        DisplayMap.Frame frame=new DisplayMap.Frame("a".repeat(5000),0);
        assertEquals(plain,ObdShare.withMap(plain,null,frame));
        assertEquals(ObdShare.OFFLINE,ObdShare.withMap(ObdShare.OFFLINE,null,frame));
        JSONObject j=ObdShare.read(bytes(ObdShare.withMap(plain,frame,null)+"\n"));
        assertTrue(j.getBoolean("mapLive"));
        assertEquals(frame.jpeg,j.getString("mapJpeg"));
        assertFalse(new JSONObject(ObdShare.withMap(plain,frame,frame)).has("mapJpeg"));
        assertNull(DisplayMap.decode("a".repeat(41000)));
        assertNull(DisplayMap.decode("not-a-jpeg"));
        ObdShare.Receiver r=new ObdShare.Receiver(null,0);
        r.receive(j,10);
        assertNull(r.map(10));
        assertFalse(r.data.has("mapJpeg"));
        assertThrows(IOException.class,()->ObdShare.read(bytes("x".repeat(ObdShare.MAP_BYTES+1)+"\n")));
    }

    private static DisplayMap.Frame mapFrame(){
        android.graphics.Bitmap image=android.graphics.Bitmap.createBitmap(DisplayMap.WIDTH,DisplayMap.HEIGHT,
                android.graphics.Bitmap.Config.ARGB_8888);
        image.eraseColor(0xff263544);
        ByteArrayOutputStream bytes=new ByteArrayOutputStream();
        assertTrue(image.compress(android.graphics.Bitmap.CompressFormat.JPEG,72,bytes));
        image.recycle();
        return new DisplayMap.Frame(android.util.Base64.encodeToString(bytes.toByteArray(),android.util.Base64.NO_WRAP),100);
    }

    @Test @org.robolectric.annotation.GraphicsMode(org.robolectric.annotation.GraphicsMode.Mode.NATIVE)
    public void mapWorksBeforeDuringAndAfterObdAndClearsOnRevocation()throws Exception{
        ObdShare.Receiver r=new ObdShare.Receiver(null,0);
        DisplayMap.Frame frame=mapFrame();
        String packet=ObdShare.withMap(ObdShare.OFFLINE,frame,null);
        JSONObject first=ObdShare.read(bytes(packet+"\n"));
        assertFalse(first.getBoolean("online"));
        assertTrue(first.getBoolean("mapLive"));
        assertEquals(4,first.length());
        r.receive(first,100);
        assertNull(r.current(100));
        android.graphics.Bitmap image=r.map(100);
        assertNotNull(image);
        String live="{\"v\":1,\"online\":true,\"kmh\":27}";
        r.receive(new JSONObject(ObdShare.withMap(live,frame,frame)),1100);
        assertEquals(27,r.current(1100).getInt("kmh"));
        assertSame(image,r.map(1100));
        r.receive(new JSONObject(ObdShare.withMap(ObdShare.OFFLINE,frame,frame)),2100);
        assertNull(r.current(2100));
        assertSame(image,r.map(2100));
        r.receive(new JSONObject(live),3100);
        assertNull(r.map(3100));
        assertEquals(27,r.current(3100).getInt("kmh"));
        r.receive(new JSONObject(packet),4100);
        assertNotNull(r.map(4100));
        r.receive(new JSONObject(ObdShare.OFFLINE),5100);
        assertNull(r.map(5100));
    }

    @Test @org.robolectric.annotation.GraphicsMode(org.robolectric.annotation.GraphicsMode.Mode.NATIVE)
    public void heartbeatsCannotReviveOrExtendAnOldMap()throws Exception{
        ObdShare.Receiver r=new ObdShare.Receiver(null,0);
        DisplayMap.Frame frame=mapFrame();
        String image=ObdShare.withMap(ObdShare.OFFLINE,frame,null);
        String heartbeat=ObdShare.withMap(ObdShare.OFFLINE,frame,frame);
        r.receive(new JSONObject(image),100);
        assertNotNull(r.map(3600));
        assertNull(r.map(3601));
        r.receive(new JSONObject(heartbeat),3800);
        assertNull(r.map(3800));
        r.receive(new JSONObject(image),4000);
        r.receive(new JSONObject(heartbeat),7000);
        r.receive(new JSONObject(heartbeat),10000);
        assertNotNull(r.map(10000));
        assertNull(r.map(10001));
        r.receive(new JSONObject(image),11000);
        r.receive(new JSONObject(image).put("mapJpeg","bad"),12000);
        assertNull(r.map(12000));
        r.receive(new JSONObject(image),13000);
        r.cancel();
        assertNull(r.map(13000));
    }

    @Test public void receiverClearsStaleDataAndRejectsBrokenFrames()throws Exception{
        for(String bad:new String[]{"broken\n","{}\n","{\"v\":2,\"online\":true}\n",
                "{\"v\":1,\"online\":\"false\"}\n",ObdShare.OFFLINE,"x".repeat(4097)+"\n"})
            assertThrows(IOException.class,()->ObdShare.read(bytes(bad)));
        ObdShare.Receiver r=new ObdShare.Receiver(null,0);
        r.last=1000;
        r.data=new JSONObject("{\"v\":1,\"online\":true,\"kmh\":20}");
        assertNotNull(r.current(1200));
        assertNull(r.current(4501));
        r.cancel();
        assertNull(r.current(1400));
    }
}
