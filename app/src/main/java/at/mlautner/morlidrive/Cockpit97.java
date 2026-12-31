package at.mlautner.morlidrive;
import android.widget.*;
import android.app.AlertDialog;
import java.util.*;

final class Cockpit97 {
    // Keep saved vehicle indices stable. Only profiles without a selection use the new default.
    static final int[] colors={0xff62dcff,0xff87dfb6,0xffffcc83,0xffc7b5ff,0xfffc8cbb,0xff82e0d9,DriveUi.ACCENT};
    static final String[] styles={"Ozean","Wald","Bernstein","Violett","Rosa","Türkis","Wie im Theme-Manager"};
    static int theme(Store db){
        int index=idx(db,"theme",colors.length-1);
        return index>=0 && index<colors.length?index:colors.length-1;
    }
    static final String[] labels={"Fahrtstrecke","Fahrzeit","Kilometerstand","Restreichweite","Kühlmittel","Bordspannung","Drehzahl","Tankfüllstand","Momentanverbrauch","Ø Verbrauch","Warmlauf · Kühlmittel","Motoröltemperatur","Turbo · Ladedruck"};
    private static final int[] fields=Edition.BIKE?new int[]{0,1,2,3,7,9}:new int[]{0,1,2,3,4,5,6,7,8,9,10,11,12};
    private static int position(int value,int fallback){
        for(int i=0;i<fields.length;i++)if(fields[i]==value)return i;
        return fallback;
    }
    static String key(Store db,String field){return "cockpit_"+field+"_"+db.vehicleArg();}
    static int idx(Store db,String field,int fallback){
        try{return Integer.parseInt(db.get(key(db,field),""+fallback));}catch(Exception e){return fallback;}
    }
    static void options(MainActivity a,Store db){
        DriveUi ui=new DriveUi(a);
        LinearLayout box=ui.column();
        AlertDialog dialog=new DriveDialog(a).setTitle("Cockpit · "+db.vehicle().optString("name")).setView(ui.scroll(box)).setNegativeButton("Zurück",null).create();
        Spinner theme=spinner(a,box,"Akzentfarbe",styles,theme(db));
        String[] available=new String[fields.length];
        for(int i=0;i<fields.length;i++)available[i]=labels[fields[i]];
        Spinner first=spinner(a,box,"Anzeige oben",available,position(idx(db,"top",0),0));
        Spinner second=spinner(a,box,"Anzeige unten",available,position(idx(db,"bottom",1),1));
        EditText tank=ui.field(box,"Tankvolumen in Litern","Optional",db.get(key(db,"tank"),""),8194);
        CheckBox reverse=new CheckBox(a);reverse.setText("Tacho rechts");reverse.setChecked(idx(db,"reverse",0)==1);ui.add(box,reverse);
        ui.action(box,"Speichern",DriveUi.GREEN,()->{
            String s=tank.getText().toString().trim().replace(',','.');
            try{if(!s.isEmpty() && !(Double.parseDouble(s)>0 && Double.parseDouble(s)<=2000))throw new NumberFormatException();}
            catch(Exception e){tank.setError("Tankvolumen prüfen");return;}
            db.set(key(db,"tank"),s);db.set(key(db,"theme"),""+theme.getSelectedItemPosition());
            db.set(key(db,"top"),""+fields[first.getSelectedItemPosition()]);db.set(key(db,"bottom"),""+fields[second.getSelectedItemPosition()]);
            db.set(key(db,"reverse"),reverse.isChecked()?"1":"0");
            dialog.dismiss();a.rebuildCockpit();
        });
        if(Edition.OBD)ui.action(box,"Start bei Bluetooth-Verbindung",DriveUi.BLUE,()->CarConnect.choose(a,db));
        dialog.show();
    }
    static Spinner spinner(MainActivity a,LinearLayout parent,String name,String[] values,int index){
        DriveUi ui=new DriveUi(a);ui.add(parent,ui.text(name,14,DriveUi.MUTED));
        Spinner s=new Spinner(a);ArrayAdapter<String> adapter=new ArrayAdapter<>(a,android.R.layout.simple_spinner_item,values);
        adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        s.setAdapter(adapter);s.setSelection(index);s.setMinimumHeight(ui.dp(46));ui.add(parent,s);return s;
    }
    final int top,bottom,accent;
    final boolean reverse;
    final Store db;
    double tank;
    double startKm,startLitres,consumption;
    String vehicle;
    boolean calibratedStart;
    double manualPercent;
    private double testLitres;
    private boolean tankTest;
    private String adapter;
    TankComparison compareTank(ObdClient.Snapshot data){
        if(!tankTest)return null;
        int raw=data!=null && data.golfTdi && adapter.equals(data.adapter)?data.tankProbe():-1;
        if(raw<0 && !Double.isFinite(testLitres))return null;
        return TankComparison.of(raw,testLitres,tank,estimate());
    }
    double fallbackPercent(){
        double n=estimate();
        return Double.isFinite(n)?n:manualPercent;
    }
    double distanceFromStart(){
        return (calibratedStart?db.odo():db.totalKm())-startKm;
    }
    double estimate(){
        if(!(tank>0 && consumption>0 && startLitres>=0))return Double.NaN;
        double distance=distanceFromStart();
        if(!(distance>=0))return Double.NaN;
        return Math.max(0,Math.min(100,(startLitres-distance*consumption)*100/tank));
    }
    double estimatedRange(double percent){
        if(!(tank>0 && consumption>0 && percent>=0 && percent<=100))return Double.NaN;
        double km=tank*percent/100/consumption;
        return Double.isFinite(km)?km:Double.NaN;
    }
    String range(ObdClient.Snapshot data){
        double reported=data==null?Double.NaN:data.rangeKm();
        if(Double.isFinite(reported))return Garage.fmt("%.0f km · VW",reported);
        double percent=data==null?Double.NaN:data.display(47);
        double km=estimatedRange(Double.isFinite(percent)?percent:estimate());
        return Double.isFinite(km)?Garage.fmt("≈ %.0f km",km):"";
    }
    String fuel(ObdClient.Snapshot data){
        if(data!=null && Double.isFinite(data.display(47)))return ObdClient.tankLabel(data);
        double n=estimate();
        if(Double.isFinite(n))return Garage.fmt("≈ %.0f %%",n);
        if(Double.isFinite(manualPercent)){
            if(distanceFromStart()>0 && !(consumption>0) && tank>0)return Garage.fmt("Start %.0f %% · Ø fehlt",manualPercent);
            return Garage.fmt("%.0f %% manuell",manualPercent);
        }
        return Edition.BIKE?"Einstellen":ObdClient.tankLabel(data);
    }
    Cockpit97(Store db){
        this.db=db;top=fields[position(idx(db,"top",0),0)];bottom=fields[position(idx(db,"bottom",1),1)];
        accent=colors[theme(db)];reverse=idx(db,"reverse",0)==1;
        recalc();
    }
    void recalc(){
        tank=Comfort.number(db.get(key(db,"tank"),"0"));
        if(!Double.isFinite(tank))tank=0;
        vehicle=db.vehicleArg();
        adapter=db.obdMac();
        tankTest="1".equals(db.get(key(db,"vwCluster"),"0")) && VwCluster.golfTdi(db);
        testLitres=Comfort.number(db.get(key(db,"tankTestLitres"),""));
        double obd=ObdFuel.current(db,FuelArchive.selection(db)).average();
        Logbook.Rate r=new Logbook.Rate(db.query("SELECT odo,full,liters,total FROM fuel WHERE vehicle_id=? ORDER BY time,id",vehicle));
        double manual=Comfort.number(db.get(key(db,"consumption"),""));
        if(!(manual>0))manual=CarCosts.load(db).optDouble("consumption");
        consumption=obd>0?obd/100:r.km>0 && r.litres>0?r.litres/r.km:manual>0?manual/100:0;
        double percent=Comfort.number(db.get(key(db,"startPercent"),""));
        manualPercent=percent;
        long time=(long)Comfort.number(db.get(key(db,"startTime"),"0"));
        startKm=Comfort.number(db.get(key(db,"startKm"),""));
        startLitres=percent*tank/100;
        calibratedStart=false;
        org.json.JSONArray rows=db.query("SELECT time,odo,full,liters FROM fuel WHERE vehicle_id=? ORDER BY time,id",db.vehicleArg());
        for(int i=0;i<rows.length();i++){
            org.json.JSONObject row=rows.optJSONObject(i);
            if(Double.isFinite(percent) && row.optLong("time")<=time)continue;
            manualPercent=row.optInt("full")==1?100:Double.NaN;
            if(row.optInt("full")==1){
                startLitres=tank;
                calibratedStart=db.calibrated() && row.optDouble("odo")>0;
                if(calibratedStart)startKm=row.optDouble("odo");
                else{
                    // A dated receipt without an odometer is an anchor only between trips.
                    String stamp=Long.toString(row.optLong("time"));
                    boolean during=db.sum("SELECT COUNT(*) FROM trips WHERE vehicle_id=? AND started<? AND (ended IS NULL OR ended>?)",db.vehicleArg(),stamp,stamp)>0;
                    startKm=during?Double.NaN:db.sum("SELECT COALESCE(SUM(meters),0)/1000 FROM trips WHERE vehicle_id=? AND ended<=?",db.vehicleArg(),stamp);
                }
            }else startLitres+=row.optDouble("liters",0);
        }
    }
    static String time(){
        long s=DriveService.driving?Math.max(0,System.currentTimeMillis()-DriveService.tripStarted)/1000:0;
        return String.format(Locale.ROOT,"%02d:%02d:%02d",s/3600,s/60%60,s%60);
    }
    String value(int index,ObdClient.Snapshot data){
        if(index==0)return DriveService.driving?Garage.fmt("%.1f km",DriveService.tripMeters/1000):"Bereit";
        if(index==1)return time();
        if(index==2)return db.calibrated()?Garage.fmt("%,.1f km",db.odo()):"Nicht kalibriert";
        if(index==7)return fuel(data);
        if(index==12){
            double pressure=data==null?Double.NaN:data.boostBar();
            return Double.isFinite(pressure)?Garage.fmt("%.2f bar",pressure):"–";
        }
        if(index==11){
            double oil=data==null?Double.NaN:data.display(92);
            return Double.isFinite(oil)?Garage.fmt("%.0f °C",oil)+(data.alternative(92)==null?"":" · VW"):"–";
        }
        if(index==8){
            if(data==null)return "–";
            double flow=data.litresPerHour();
            if(!Double.isFinite(flow))return "–";
            return (data.estimatedFlow()?"≈ ":"")+Telemetry.instant(flow,data.get(13));
        }
        if(index==9){
            double live=DriveService.fuel.rate(vehicle);
            return live>0?Garage.fmt("≈ %.1f l/100 km",live):
                    consumption>0?Garage.fmt("%.1f l/100 km",consumption*100):"Tankdaten fehlen";
        }
        if(index==10){
            double t=data==null?Double.NaN:data.get(5);
            return Double.isFinite(t)?Garage.fmt("%.0f °C · %s",t,t<50?"kalt":t<80?"wärmt":"warm"):"–";
        }
        int pid=index==4?5:index==5?66:index==6?12:47;
        double n=data==null?Double.NaN:data.display(pid);
        if(index==3){
            String range=range(data);
            return range.isEmpty()?"Tankdaten fehlen":range;
        }
        if(!Double.isFinite(n))return "–";
        return Garage.fmt(index==4?"%.0f °C":index==5?"%.1f V":index==6?"%.0f U/min":"%.0f %%",n);
    }
}
