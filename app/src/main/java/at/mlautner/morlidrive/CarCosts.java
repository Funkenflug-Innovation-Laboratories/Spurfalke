package at.mlautner.morlidrive;

import org.json.JSONArray;
import org.json.JSONObject;
import java.util.Locale;

/** Unrounded EUR per km. An absent component must never look like a free one. */
final class CarCosts {
    final double distance,litres100,litrePrice,fuel,oil,service,repairs,fixed,loss,running,total;
    final boolean bookConsumption,bookPrice,partial;

    static JSONObject load(Store db){
        try{return new JSONObject(db.get("taxometer_"+db.vehicleArg(),"{}"));}
        catch(org.json.JSONException e){return new JSONObject();}
    }

    static CarCosts read(Store db){
        JSONObject input=load(db);
        JSONArray rows=db.query("SELECT odo,full,liters,total,price FROM fuel WHERE vehicle_id=? ORDER BY time,id",db.vehicleArg());
        double fallback=Comfort.number(db.get(Cockpit97.key(db,"consumption"),""));
        return new CarCosts(input,db.calibrated()?db.odo():Double.NaN,rows,fallback);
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
        double start=field(input,"start");
        distance=odo>start?odo-start:Double.NaN;
        double price=field(input,"price"),value=field(input,"value");
        loss=perKm(Math.max(0,price-value),distance);
        repairs=perKm(field(input,"repairs"),distance);
        oil=perKm(field(input,"oil"),field(input,"oilKm"));
        service=perKm(field(input,"service"),field(input,"serviceKm"));
        fixed=perKm(field(input,"annual"),field(input,"annualKm"));
        // Distance and litres are measured over closed full-tank intervals.
        // A single valid receipt is enough for the average price per litre.
        Logbook.Rate rate=new Logbook.Rate(receipts);
        double paid=0,litres=0;
        for(int i=0;i<receipts.length();i++){
            JSONObject row=receipts.optJSONObject(i);
            double l=field(row,"liters"),eur=field(row,"total");
            if(!(eur>0))eur=l*field(row,"price");
            if(l>0 && eur>0){litres+=l;paid+=eur;}
        }
        bookConsumption=rate.km>0 && rate.litres>0;
        bookPrice=litres>0;
        litres100=bookConsumption?rate.litres*100/rate.km:
                tankConsumption>0?tankConsumption:field(input,"consumption");
        litrePrice=bookPrice?paid/litres:field(input,"litrePrice");
        fuel=litres100>0 && litrePrice>0?litres100*litrePrice/100:Double.NaN;
        running=sum(fuel,oil,service,repairs,fixed);
        total=sum(running,loss);
        partial=!Double.isFinite(fuel+oil+service+repairs+fixed+loss);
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
