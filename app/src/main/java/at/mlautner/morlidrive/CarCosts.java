package at.mlautner.morlidrive;

import org.json.JSONArray;
import org.json.JSONObject;
import java.util.Locale;

/** Unrounded EUR per km. An absent component must never look like a free one. */
final class CarCosts {
    final double distance,litres100,litrePrice,fuel,oil,service,repairs,fixed,loss,running,total;
    final boolean bookConsumption,bookPrice,partial,useObd;
    final ObdFuel obd;
    final double baseConsumption;
    final boolean mixed;
    final double annualKm;
    final boolean estimatedKm;
    final FuelPrices prices;

    static JSONObject load(Store db){
        try{return new JSONObject(db.get("taxometer_"+db.vehicleArg(),"{}"));}
        catch(org.json.JSONException e){return new JSONObject();}
    }

    static CarCosts read(Store db){
        JSONObject input=load(db);
        JSONArray rows=db.query("SELECT time,odo,full,liters,total,price,paperless,"+
                "(SELECT v FROM config WHERE k='grade_'||fuel.id||'_'||fuel.time) AS grade FROM fuel WHERE vehicle_id=? ORDER BY time,id",db.vehicleArg());
        double fallback=Comfort.number(db.get(Cockpit97.key(db,"consumption"),""));
        return new CarCosts(input,db.calibrated()?db.odo():Double.NaN,fallback,
                annualEstimate(db,System.currentTimeMillis()),FuelPrices.read(db,rows),ObdFuel.current(db,FuelArchive.selection(db)));
    }

    static double annualEstimate(Store db,long now){
        long year=365L*86400000;
        JSONObject data=db.query("SELECT MIN(started) AS first,SUM(CASE WHEN started>=? THEN meters ELSE 0 END) AS distance "+
                "FROM trips WHERE vehicle_id=? AND ended IS NOT NULL AND ended<=? AND meters>0",
                ""+(now-year),db.vehicleArg(),""+now).optJSONObject(0);
        if(data==null || data.isNull("first"))return Double.NaN;
        long duration=Math.min(year,now-data.optLong("first"));
        double km=data.optDouble("distance")/1000;
        return duration>=30L*86400000 && km>0 ? km*year/duration : Double.NaN;
    }

    private static double field(JSONObject input,String key){
        double n=input.optDouble(key,Double.NaN);
        return Double.isFinite(n) && n>=0?n:Double.NaN;
    }
    private static double perKm(double amount,double km){
        return km>0?amount/km:Double.NaN;
    }
    private static double sum(double... values){
        double result=0;
        boolean found=false;
        for(double value:values)if(Double.isFinite(value)){result+=value;found=true;}
        return found?result:Double.NaN;
    }

    CarCosts(JSONObject input,double odo,JSONArray receipts,double tankConsumption){
        this(input,odo,tankConsumption,Double.NaN,new FuelPrices(receipts,null,0),new ObdFuel());
    }
    CarCosts(JSONObject input,double odo,double tankConsumption,double estimate,FuelPrices prices,ObdFuel obd){
        this.prices=prices;
        this.obd=obd;
        double start=field(input,"start");
        distance=odo>start?odo-start:Double.NaN;
        double price=field(input,"price"),value=field(input,"value");
        loss=perKm(Math.max(0,price-value),distance);
        repairs=perKm(field(input,"repairs"),distance);
        oil=perKm(field(input,"oil"),field(input,"oilKm"));
        service=perKm(field(input,"service"),field(input,"serviceKm"));
        double manual=field(input,"annualKm");
        estimatedKm=!(manual>0) && estimate>0;
        annualKm=manual>0?manual:estimate;
        fixed=perKm(field(input,"annual"),annualKm);
        // Distance and litres are measured over closed full-tank intervals.
        // A single valid receipt is enough for the average price per litre.
        Logbook.Rate rate=new Logbook.Rate(prices.book);
        bookConsumption=rate.km>0 && rate.litres>0;
        bookPrice=prices.all.litres>0;
        baseConsumption=bookConsumption?rate.litres*100/rate.km:
                tankConsumption>0?tankConsumption:field(input,"consumption");
        useObd=!bookConsumption && obd.average()>0;
        mixed=useObd && baseConsumption>0 && obd.acceptedMeters+.01<obd.totalMeters;
        litres100=useObd?blend(obd.average(),obd.acceptedMeters,obd.totalMeters):baseConsumption;
        litrePrice=bookPrice?prices.all.price():field(input,"litrePrice");
        fuel=litres100>0 && litrePrice>0?litres100*litrePrice/100:Double.NaN;
        running=sum(fuel,oil,service,repairs,fixed);
        total=sum(running,loss);
        partial=!Double.isFinite(fuel+oil+service+repairs+fixed+loss);
    }

    String trip(double km){
        return trip(0,km);
    }
    private double blend(double measured,double covered,double distance){
        if(!(baseConsumption>0) || !(distance>0))return measured;
        return measured+(baseConsumption-measured)*Math.max(0,1-covered/distance);
    }
    String source(){return bookConsumption?"Tankbuch":mixed?"OBD + Eingabe":useObd?(obd.estimated?"OBD-Schätzung":"OBD"):"Eingabe";}
    String fallbackSource(){return bookConsumption?"Tankbuch":baseConsumption>0?"Eingabe":source();}
    double tripRate(long id){
        ObdFuel.Trip one=obd.trips.get(id);
        if(one!=null && one.usable())return blend(one.rate(),one.matched,one.meters);
        return baseConsumption>0?baseConsumption:litres100;
    }
    double amount(long id,double km){
        if(!Double.isFinite(fuel))return km*total;
        return km*(total-fuel+tripRate(id)*litrePrice/100);
    }
    String trip(long id,double km){return display(amount(id,km));}
    String display(double amount){
        if(!Double.isFinite(amount))return "Kosten noch offen";
        return (partial?"Teilbetrag  ·  ":"ca. ")+euros(amount,2);
    }

    static double parse(String text,boolean fuel){
        String s=text.trim().replace(" ","");
        if(s.isEmpty())return Double.NaN;
        // A litre price like 1.649 is decimal, an oil interval like 15.000 is grouped.
        if(!fuel && s.matches("[1-9][0-9]{0,2}(\\.[0-9]{3})+(,[0-9]+)?"))s=s.replace(".","");
        if(!s.matches("[0-9]+([.,][0-9]+)?"))throw new NumberFormatException();
        double value=Double.parseDouble(s.replace(',','.'));
        if(!Double.isFinite(value) || value>100000000)throw new NumberFormatException();
        return value;
    }
    static String euros(double amount,int decimals){
        return Double.isFinite(amount)?String.format(Locale.GERMANY,"%,."+decimals+"f €",amount):"–";
    }
}
