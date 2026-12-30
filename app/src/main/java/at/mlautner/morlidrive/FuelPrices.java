package at.mlautner.morlidrive;

import java.time.*;
import java.util.*;
import org.json.*;

/** One observation per purchase. Unbooked receipts affect only the price, never tank level or mileage. */
final class FuelPrices {
    static final class Average {
        int count;
        double litres,paid;
        void add(double amount,double euros){litres+=amount;paid+=euros;count++;}
        double price(){return litres>0?paid/litres:Double.NaN;}
        String display(){return count>0?CarCosts.euros(price(),3)+" / l":"–";}
        String summary(){
            return (count==1?"1 Beleg":count+" Belege")+Logbook.fmt("  ·  %,.2f l  ·  %,.2f €",litres,paid);
        }
    }
    final Average all=new Average(),month=new Average(),year=new Average();
    final List<JSONObject> archive=new ArrayList<>();
    final JSONArray book=new JSONArray();
    final Set<Long> booked=new HashSet<>(),included=new HashSet<>();
    final long stamp;
    final int type;
    private final long monthStart,yearStart;
    String label(){return type==0?"Tankbuch":FuelArchive.NAMES[type];}
    static FuelPrices read(Store db,JSONArray rows){
        JSONObject data=FuelArchive.load(db);
        // A receipt already attached to another vehicle or to maintenance is never a fuel price for this vehicle.
        Set<Long> foreign=new HashSet<>();
        JSONArray exclusions=db.query("SELECT paperless AS doc FROM fuel WHERE vehicle_id<>? AND paperless<>'' UNION SELECT document FROM service_receipt",db.vehicleArg());
        for(int i=0;i<exclusions.length();i++)foreign.add(exclusions.optJSONObject(i).optLong("doc"));
        FuelPrices prices=new FuelPrices(rows,data,FuelArchive.selection(db),foreign,FuelArchive.edits(db));
        JSONArray oil=FuelArchive.oil(db);
        for(int i=0;i<oil.length();i++)prices.archive.add(oil.optJSONObject(i));
        prices.archive.sort((a,b)->Long.compare(b.optLong("time"),a.optLong("time")));
        return prices;
    }
    FuelPrices(JSONArray rows,JSONObject data,int type){
        this(rows,data,type,Collections.emptySet(),new JSONObject());
    }
    private FuelPrices(JSONArray rows,JSONObject data,int selected,Set<Long> foreign,JSONObject edits){
        type=selected>0 && selected<=FuelArchive.PLUS?selected:0;
        LocalDate today=LocalDate.now();
        ZoneId zone=ZoneId.systemDefault();
        monthStart=today.minusDays(29).atStartOfDay(zone).toInstant().toEpochMilli();
        yearStart=today.minusDays(364).atStartOfDay(zone).toInstant().toEpochMilli();
        stamp=data==null?0:data.optLong("stamp");
        JSONArray cached=data==null?null:data.optJSONArray("rows");
        Map<Long,JSONObject> byId=new HashMap<>();
        if(cached!=null)for(int i=0;i<cached.length();i++){
            JSONObject row=cached.optJSONObject(i);
            long id=row.optLong("id");
            if(id<=0 || foreign.contains(id) || byId.containsKey(id))continue;
            JSONObject edit=edits.optJSONObject(""+id);
            if(edit!=null)try{
                int chosen=edit.getInt("type"),detected=row.optInt("type");
                if(chosen<=2 && detected>2 && chosen==FuelArchive.family(detected))chosen=detected;
                row.put("type",chosen).put("reviewed",true);
                if(edit.has("time"))row.put("time",edit.getLong("time")).put("dateConfirmed",true);
                if(chosen!=FuelArchive.OTHER)row.put("liters",edit.getDouble("liters"))
                        .put("total",edit.getDouble("total")).put("price",edit.getDouble("total")/edit.getDouble("liters"));
            }catch(JSONException malformed){continue;}
            byId.put(id,row);
            archive.add(row);
        }
        archive.sort((a,b)->Long.compare(b.optLong("time"),a.optLong("time")));
        Set<String> purchases=new HashSet<>();
        for(int i=0;i<rows.length();i++){
            JSONObject row=rows.optJSONObject(i);
            long id=row.optLong("paperless",0);
            if(id>0 && !booked.add(id))continue;
            JSONObject src=byId.get(id);
            // Confirmed bookings carry the actual paid amount even when OCR lost the product lines.
            if(src!=null)try{
                if(!src.optBoolean("dateConfirmed"))src.put("time",row.optLong("time"));
                src.put("liters",row.getDouble("liters")).put("total",row.getDouble("total"))
                        .put("price",row.getDouble("total")/row.getDouble("liters"));
            }catch(JSONException invalid){continue;}
            int kind=src!=null?src.optInt("type"):row.optInt("grade");
            if(kind>=FuelArchive.HEATING || !FuelArchive.compatible(type,kind))continue;
            book.put(row);
            if(type!=0 && (src!=null || kind!=0) && !FuelArchive.matches(type,kind))continue;
            JSONObject priced=src!=null && src.optBoolean("dateConfirmed")?src:row;
            if(add(priced)){
                purchases.add(fingerprint(row));
                purchases.add(fingerprint(priced));
                if(id>0)included.add(id);
            }
        }
        if(type!=0)for(JSONObject row:archive){
            long id=row.optLong("id");
            if(booked.contains(id) || !FuelArchive.matches(type,row.optInt("type")) || !(row.optDouble("liters")>0))continue;
            if(purchases.add(fingerprint(row)) && add(row))included.add(id);
        }
    }
    Average byType(int grade){
        Average result=new Average();
        Set<String> seen=new HashSet<>();
        for(JSONObject row:archive)if(FuelArchive.matches(grade,row.optInt("type")) &&
                row.optDouble("liters")>0 && row.optDouble("total")>0 && seen.add(fingerprint(row)))
            result.add(row.optDouble("liters"),row.optDouble("total"));
        return result;
    }
    private static String fingerprint(JSONObject row){
        return Instant.ofEpochMilli(row.optLong("time")).atZone(ZoneId.systemDefault()).toLocalDate()
                +"/"+Math.round(row.optDouble("liters")*100)+"/"+Math.round(row.optDouble("total")*100);
    }
    private boolean add(JSONObject row){
        double litres=row.optDouble("liters"),eur=row.optDouble("total");
        if(!(eur>0))eur=litres*row.optDouble("price");
        if(!(litres>0 && eur>0 && Double.isFinite(litres+eur)))return false;
        long time=row.optLong("time");
        all.add(litres,eur);
        if(time>=monthStart)month.add(litres,eur);
        if(time>=yearStart)year.add(litres,eur);
        return true;
    }
}
