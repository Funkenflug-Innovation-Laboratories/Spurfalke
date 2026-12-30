package at.mlautner.morlidrive;

import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import org.json.*;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=33)
public class FuelArchiveTest {
    private JSONObject doc(int id,String text)throws Exception{
        return new JSONObject().put("created","2023-02-01").put("id",id).put("tags",new JSONArray()).put("content",text);
    }
    private JSONObject page(boolean more,JSONObject... docs)throws Exception{
        JSONArray rows=new JSONArray();
        for(JSONObject doc:docs)rows.put(doc);
        return new JSONObject().put("results",rows).put("next",more?"next":"");
    }
    @Test public void classifyProductAndCheckArithmetic()throws Exception{
        JSONObject d=FuelArchive.parse(doc(10,"Diesel B7\n30,00 L x 1,599\nGesamt 47,97"));
        assertEquals(FuelArchive.REGULAR,d.getInt("type"));
        assertEquals(47.97,d.getDouble("total"),.001);
        assertEquals(0,FuelArchive.kind("Diesel + Super 95"));
        assertEquals(2,FuelArchive.kind("Super E10"));
        assertEquals(2,FuelArchive.kind("Benzin bleifrei"));
        assertEquals(FuelArchive.REGULAR,FuelArchive.kind("Super Diesel"));
        assertEquals(0,FuelArchive.kind("Tankbeleg"));
        assertFalse(FuelArchive.parse(doc(4,"Diesel 44,00 l\nSumme 72,40")).has("price"));
        assertFalse(FuelArchive.parse(doc(5,"Diesel 44,00 l\n1,50 EUR/L\nSumme 80,00")).has("price"));
        assertFalse(FuelArchive.parse(doc(6,"Diesel 44,00 l\n1,50 EUR/L\n2,10 EUR/L")).has("price"));
    }
    @Test public void gradesStaySeparateAndHeatingOilNeverEntersVehicleCosts()throws Exception{
        assertEquals(FuelArchive.S95,FuelArchive.kind("Säule 1 SUPER 95"));
        assertEquals(FuelArchive.S98,FuelArchive.kind("SUPERplus 98"));
        assertEquals(FuelArchive.S100,FuelArchive.kind("Super 100"));
        assertEquals(FuelArchive.REGULAR,FuelArchive.kind("Säule 2 DIESEL"));
        assertEquals(FuelArchive.PLUS,FuelArchive.kind("Säule 2 DIESEL PLUS"));
        assertEquals(FuelArchive.PLUS,FuelArchive.kind("Diesel+"));
        assertEquals(FuelArchive.HEATING,FuelArchive.kind("Heizöl extra leicht"));
        assertEquals(0,FuelArchive.kind("Super 95\nDiesel Plus"));
        assertEquals(0,FuelArchive.kind("Super 95\nSuper Plus 98"));
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            FuelArchive.select(db,FuelArchive.PLUS);
            FuelArchive.collect(db,(q,p)->page(false,doc(1,"Diesel 10,00 l x 1,000"),
                    doc(2,"Diesel Plus 20,00 l x 2,000"),doc(3,"Super 95 50,00 l x 1,300"),
                    doc(4,"Heizöl 50,00 l x 1,100"),doc(5,"Tankstelle")),()->true);
            FuelArchive.heating(db,System.currentTimeMillis(),2000,2400);
            assertEquals(2,CarCosts.read(db).litrePrice,.001);
            assertEquals(2,CarCosts.read(db).prices.byType(FuelArchive.HEATING).count);
            assertEquals(0,db.sum("SELECT COUNT(*) FROM fuel"),0);
            FuelArchive.confirm(db,5,FuelArchive.DIESEL,10,19);
            FuelArchive.refine(db,FuelArchive.PLUS);
            assertEquals(59.0/30,CarCosts.read(db).litrePrice,.00001);
            FuelArchive.select(db,FuelArchive.DIESEL);
            assertEquals(69.0/40,CarCosts.read(db).litrePrice,.00001);
            FuelArchive.select(db,FuelArchive.S95);
            assertEquals(1.3,CarCosts.read(db).litrePrice,.0001);
            FuelArchive.confirm(db,3,FuelArchive.OTHER,0,0);
            assertTrue(Double.isNaN(CarCosts.read(db).litrePrice));
            assertThrows(IllegalArgumentException.class,()->FuelArchive.select(db,FuelArchive.HEATING));
            db.fuel(100,14000,10,2,20,"",true,"",FuelArchive.S98);
            assertTrue(Double.isNaN(CarCosts.read(db).litrePrice));
            FuelArchive.select(db,FuelArchive.S98);
            assertEquals(2,CarCosts.read(db).litrePrice,.0001);
        }
    }
    @Test public void untaggedHistoryOnceWithoutChangingTankOrBooking()throws Exception{
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            db.set("paperless_url","https://example.test");
            assertTrue(new FuelTags(db).select(11,"Car"));
            long first=db.activeVehicle();
            db.selectVehicle(db.addVehicle("Bike","AB123"));
            assertTrue(new FuelTags(db).select(12,"Bike"));
            db.selectVehicle(first);
            FuelArchive.select(db,1);
            db.fuel(100,12000,10,2,20,"",true,"10");
            db.set(Cockpit97.key(db,"consumption"),"5");
            JSONObject a=doc(10,"Diesel 10,00 l x 2,000");
            JSONObject b=doc(11,"Diesel 30,00 l x 1,600");
            JSONObject c=doc(12,"Super 95 5,00 l x 2,000");
            JSONObject bike=doc(13,"Diesel 90,00 l x 3,500").put("tags",new JSONArray("[12]"));
            FuelArchive.collect(db,(query,n)->n==1?page(true,a,c):page(false,b,bike,doc(22,"Diesel 30,00 l x 1,600")),()->true);
            CarCosts cc=CarCosts.read(db);
            assertEquals(1.7,cc.litrePrice,.0001);
            assertEquals(2,cc.prices.all.count);
            assertEquals(4,cc.prices.archive.size());
            assertEquals(0,cc.prices.month.count);
            assertEquals(.085,cc.fuel,.0001);
            assertEquals(1,db.sum("SELECT COUNT(*) FROM fuel"),0);
            assertFalse(db.hasReceipt("11"));
            assertEquals(1,cc.prices.book.length());
            assertFalse(FuelArchive.load(db).toString().contains("content"));
            FuelArchive.select(db,2);
            assertEquals(1,CarCosts.read(db).prices.all.count);
            assertEquals(2,CarCosts.read(db).litrePrice,.001);
            db.selectVehicle(2);
            assertTrue(Double.isNaN(CarCosts.read(db).litrePrice));
            db.selectVehicle(first);
            db.set("paperless_url","https://other.example.test");
            assertEquals(0,FuelArchive.load(db).length());
        }
    }
    @Test public void interruptedRefreshPreservesLastResult()throws Exception{
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            db.set(FuelArchive.key(db),"{\"stamp\":123}");
            assertThrows(java.io.IOException.class,()->FuelArchive.collect(db,(q,p)->{
                if(p==2)throw new java.io.IOException("HTTP 403");
                return page(true,doc(1,"Diesel"));
            },()->true));
            assertEquals(123,FuelArchive.load(db).getInt("stamp"));
            FuelArchive.collect(db,(q,p)->page(false),()->false);
            assertEquals(123,FuelArchive.load(db).getInt("stamp"));
        }
    }
    @Test public void readErrorsShowTheStageWithoutPrivateData(){
        FuelArchive.ReadFailure f=assertThrows(FuelArchive.ReadFailure.class,()->
                FuelArchive.requestPage((q,n)->{throw new java.io.IOException("HTTP 401");},"private",4,1,()->true));
        assertTrue(f.hint().contains("Kraftstoffsuche"));
        assertTrue(f.hint().contains("HTTP 401"));
        assertFalse(f.hint().contains("private"));
        assertFalse(new FuelArchive.ReadFailure(0,1,new java.net.UnknownHostException("private")).hint().contains("private"));
    }
    @Test public void receiptWithOnlyHeaderCanUseConfirmedBooking()throws Exception{
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            FuelArchive.select(db,1);
            db.fuel(System.currentTimeMillis(),-1,40,1.5,60,"",false,"21");
            FuelArchive.Pages pages=(query,n)->query.contains("tankstelle")?
                    page(false,doc(21,"Tankstelle\nKUNDENBELEG"),doc(22,"Tankstelle\nKUNDENBELEG")):page(false);
            FuelArchive.collect(db,pages,()->true);
            FuelPrices before=CarCosts.read(db).prices;
            assertEquals(2,before.archive.size());
            assertEquals(0,before.all.count);
            assertEquals(40,before.archive.get(0).getDouble("liters"),.001);
            assertThrows(IllegalArgumentException.class,()->FuelArchive.confirm(db,21,0,40,60));
            FuelArchive.confirm(db,21,1,40,60);
            FuelArchive.confirm(db,22,2,12,24);
            FuelArchive.collect(db,pages,()->true);
            FuelPrices after=CarCosts.read(db).prices;
            assertEquals(1,after.month.count);
            assertEquals(1.5,after.all.price(),.0001);
            assertTrue(after.all.summary().startsWith("1 Beleg "));
            assertEquals(1,db.sum("SELECT COUNT(*) FROM fuel"),0);
            FuelArchive.select(db,2);
            assertEquals(2,CarCosts.read(db).litrePrice,.001);
        }
    }
    @Test public void annualCostsUseVehicleHistoryWhenAvailable(){
        try(Store db=new Store(RuntimeEnvironment.getApplication())){
            long day=86400000L,now=System.currentTimeMillis();
            db.set("taxometer_1","{\"annual\":1200}");
            long trip=db.start(now-10*day);
            db.end(trip,now-9*day);
            db.getWritableDatabase().execSQL("UPDATE trips SET meters=500000");
            assertTrue(Double.isNaN(CarCosts.read(db).fixed));
            db.getWritableDatabase().execSQL("UPDATE trips SET started=?",new Object[]{now-50*day});
            assertEquals(3650,CarCosts.annualEstimate(db,now),.001);
            assertTrue(CarCosts.read(db).estimatedKm);
            db.set("taxometer_1","{\"annual\":1200,\"annualKm\":20000}");
            CarCosts c=CarCosts.read(db);
            assertEquals(.06,c.fixed,.00001);
            assertTrue(c.trip(10).contains("0,60 €"));
            assertTrue(c.trip(10).contains("Teilbetrag"));
            assertFalse(c.estimatedKm);
        }
    }
}
