package at.mlautner.morlidrive;

import android.app.AlertDialog;
import android.content.*;
import android.os.SystemClock;
import android.view.*;
import android.widget.*;
import static at.mlautner.morlidrive.Cockpit97.key;

final class Comfort {
    private final MainActivity owner;
    private final SharedPreferences options;
    private final View root;
    private final View shade;
    private final Idle idle=new Idle();
    private long touched;
    Comfort(MainActivity a,View content){
        owner=a;
        options=NavTools.prefs(a);
        root=content;
        shade=new View(a);
        shade.setBackgroundColor(0xff000000);
        shade.setVisibility(View.GONE);
        shade.setContentDescription("Standby beenden");
        shade.setOnClickListener(v->wake());
        a.addContentView(shade,new ViewGroup.LayoutParams(-1,-1));
    }

    static final class Idle {
        boolean running, powered, armed;
        long parked=-1;
        boolean update(long now,boolean plugged,double rpm,double obd,double gps,boolean trip,boolean available){
            boolean moving=gps>=3 || obd>0;
            if(rpm>0 || moving || plugged && !powered){
                armed=false;
                running=rpm>0;
            }else if(powered && !plugged || running && rpm==0){
                armed=true;
                running=false;
            }
            powered=plugged;
            if(!available || trip || moving || rpm>0 || !armed || !(gps>=0 && gps<3 || obd==0)){
                parked=-1;
                return false;
            }
            if(parked<0)parked=now;
            return now-parked>=90000;
        }
    }
    private boolean waking;
    boolean consume(MotionEvent e){
        if(e.getActionMasked()==MotionEvent.ACTION_DOWN){
            waking=shade.getVisibility()==View.VISIBLE;
            if(waking)wake();
        }
        return waking;
    }
    void wake(){
        idle.parked=-1;
        touched=SystemClock.elapsedRealtime();
        shade.setVisibility(View.GONE);
    }
    static int shift(long minute){
        return new int[]{0,1,2,1,0,-1,-2,-1}[(int)(minute%8)];
    }
    void tick(boolean cockpit,boolean plugged){
        long now=SystemClock.elapsedRealtime();
        boolean protect=cockpit && options.getBoolean("pixelShift",true);
        root.setTranslationX(protect?shift(now/60000):0);
        root.setTranslationY(protect?shift(now/60000+2):0);
        ObdClient.Snapshot data=ObdClient.latest;
        TripEngine.Fix f=DriveService.latest;
        double gps=f!=null && now-f.mono<5000?f.kmh:Double.NaN;
        double rpm=data==null?Double.NaN:data.get(12);
        double obd=data!=null && now-data.times.getOrDefault(13,-5000L)<3500?data.get(13):Double.NaN;
        boolean sleep=idle.update(now,plugged,rpm,obd,gps,DriveService.driving,
            cockpit && owner.hasWindowFocus() && now-touched>2000 && options.getBoolean("idleShade",true));
        shade.setVisibility(sleep?View.VISIBLE:View.GONE);
    }

    static String warmth(ObdClient.Snapshot data){
        if(data==null)return "";
        double water=data.get(5),oil=data.display(92);
        if(!Double.isFinite(water) && !Double.isFinite(oil))return "";
        String readings=(Double.isFinite(water)?Garage.fmt("Wasser %.0f°",water):"")
            +(Double.isFinite(oil)?Garage.fmt("  Öl %.0f°",oil):"  Öl –");
        double t=Double.isFinite(oil)?oil:water;
        return readings.trim()+(water>=110 || oil>=130?" · heiß":t<50?" · kalt":t<80?" · wärmt":"");
    }
    static CheckBox option(DriveUi ui,LinearLayout box,String title,boolean checked){
        CheckBox b=new CheckBox(box.getContext());
        b.setText(title);b.setTextColor(DriveUi.TEXT);b.setChecked(checked);ui.add(box,b);
        return b;
    }
    static double number(String text){
        try{return Double.parseDouble(text.trim().replace(',','.'));}catch(Exception e){return Double.NaN;}
    }
    static void show(MainActivity a,Store db){
        show(a,db,false,a::rebuildCockpit);
    }
    static String tankComparison(int raw,double capacity,double before){
        String s=Garage.fmt("Prüfwert 0x%04X · Einheit unbestätigt",raw);
        if(capacity>0 && raw>0 && raw/1000d<=capacity)
            s+=Garage.fmt("\nFalls in ml: %.1f l (%.1f %%).",raw/1000d,raw/(10*capacity));
        if(before>=0 && before<65535)
            s+=Garage.fmt("\nSeit dem Merken: %+d Rohwert-Einheiten, bei ml wären das %+.2f l.",raw-(int)before,(raw-before)/1000);
        return s+"\nMit nachgetankten Litern vergleichen. Dieser Test ändert weder Schätzung noch Reichweite.";
    }

    static void tank(MainActivity a,Store db,Runnable saved){
        show(a,db,true,saved);
    }
    private static void show(MainActivity a,Store db,boolean tankOnly,Runnable saved){
        DriveUi ui=new DriveUi(a);
        SharedPreferences p=NavTools.prefs(a);
        LinearLayout box=ui.column();
        AlertDialog dialog=new DriveDialog(a).setTitle((tankOnly?"Tankstand · ":"Fahrkomfort · ")+db.vehicle().optString("name"))
            .setView(ui.scroll(box)).setNegativeButton("Zurück",null).create();
        LinearLayout comfort=ui.column();
        if(!tankOnly)ui.add(box,comfort);
        CheckBox tunnel=option(ui,comfort,"Bei GPS-Ausfall Position auf der Route schätzen",p.getBoolean("tunnelAssist",true));
        CheckBox temp=option(ui,comfort,"Warmfahranzeige im Cockpit",p.getBoolean("showHeat",true));
        if(Edition.BIKE)temp.setVisibility(View.GONE);
        CheckBox pixels=option(ui,comfort,"AMOLED · Anzeige jede Minute leicht verschieben",p.getBoolean("pixelShift",true));
        CheckBox idle=option(ui,comfort,"Standby nach 90 Sekunden im Stand",p.getBoolean("idleShade",true));
        ui.add(comfort,ui.text("Nach Motorstopp oder Trennung vom Ladekabel wird das Cockpit schwarz. Antippen, Motorstart, Bewegung oder Ladestart blenden es wieder ein. Die Android-Sperre bleibt aktiv.",14,DriveUi.MUTED));
        ui.add(box,ui.title("Füllstand",18,DriveUi.GREEN));
        Cockpit97 gauge=new Cockpit97(db);
        boolean golf=Edition.OBD && VwCluster.golfTdi(db);
        TextView comparison=ui.text("",16,DriveUi.AMBER);
        if(golf)ui.add(box,comparison);
        TextView probe=ui.text("",14,DriveUi.MUTED);
        if(Edition.OBD){
            TextView info=ui.text("",15,DriveUi.MUTED),distance=ui.text("",15,DriveUi.TEXT);
            ui.add(box,info);
            ui.add(box,distance);
            String key=key(db,"vwProbeBefore");
            double before=number(db.get(key,""));
            LinearLayout mark=ui.column();
            if(golf){
                ui.add(mark,probe);
                ui.action(mark,"Prüfwert vor dem Tanken merken",DriveUi.BLUE,()->{
                    ObdClient.Snapshot latest=ObdClient.latest;
                    if(!a.settingsAllowed() || latest==null || !latest.adapter.equals(db.obdMac()) ||
                            !key.equals(key(db,"vwProbeBefore")) || latest.tankProbe()<0){
                        a.toast("Kein aktueller Prüfwert im Stand.");return;
                    }
                    db.set(key,Integer.toString(latest.tankProbe()));
                    a.toast("Gespeichert. Nach dem Tanken erneut vergleichen.");
                    dialog.dismiss();
                });
                ui.add(box,mark);
            }
            Runnable refresh=new Runnable(){
                public void run(){
                    if(!dialog.isShowing() || a.isFinishing())return;
                    if(!gauge.vehicle.equals(db.vehicleArg())){dialog.dismiss();return;}
                    ObdClient.Snapshot data=ObdClient.latest;
                    if(data!=null && !data.adapter.equals(db.obdMac()))data=null;
                    TankComparison second=gauge.compareTank(data);
                    comparison.setVisibility(second==null?View.GONE:View.VISIBLE);
                    if(second!=null)DriveUi.updateText(comparison,second.summary());
                    DriveUi.updateText(info,ObdClient.tankInfo(data));
                    info.setTextColor(data!=null && Double.isFinite(data.display(47))?DriveUi.GREEN:DriveUi.MUTED);
                    String range=gauge.range(data);
                    distance.setVisibility(range.isEmpty()?View.GONE:View.VISIBLE);
                    if(!range.isEmpty())DriveUi.updateText(distance,"Reichweite "+range+(range.startsWith("≈")?
                            Garage.fmt(" · Tankgröße %.1f l, Ø %.1f l/100 km",gauge.tank,gauge.consumption*100):""));
                    int raw=data==null?-1:data.tankProbe();
                    mark.setVisibility(raw<0?View.GONE:View.VISIBLE);
                    if(raw>=0)DriveUi.updateText(probe,tankComparison(raw,gauge.tank,before));
                    info.postDelayed(this,1000);
                }
            };
            info.post(refresh);
            dialog.setOnDismissListener(d->info.removeCallbacks(refresh));
        }
        EditText reference=golf?ui.field(box,"Feste Testmenge in l","Leer lassen für reinen VW-Test",
                db.get(key(db,"tankTestLitres"),""),8194):null;
        if(golf)ui.add(box,ui.text("Bei aktiver VW-Abfrage ersetzt ein frischer Prüfwert die feste Referenz. Beide dienen nur zum Vergleich. Die Reichweite bleibt unabhängig davon.",14,DriveUi.MUTED));
        CheckBox cluster="CAR".equals(BuildConfig.EDITION)?option(ui,box,
                "VW-Daten für Tank, Reichweite, Öl und Einspritzung lesen","1".equals(db.get(key(db,"vwCluster"),"0"))):null;
        if(cluster!=null)ui.add(box,ui.text("Fehlen Standardwerte, fragt die App VW-Messwerte ab. Die Einspritzmenge wird nur beim Golf VII mit Dieselprofil ausgewertet.",13,DriveUi.MUTED));
        ui.add(box,ui.text((Edition.OBD?"Ein OBD-Wert hat Vorrang. ":"")+"Ohne Tankgröße und Durchschnitt bleibt deine Angabe als „manuell“ sichtbar. Mit beiden Werten schätzt die App den Rest anhand der gefahrenen Strecke.",14,DriveUi.MUTED));
        EditText start=ui.field(box,"Aktueller Füllstand in %","Leer lässt Startwert unverändert","",8194);
        LinearLayout presets=ui.row();
        for(int percent:new int[]{25,50,75,100}){
            Button b=ui.button(percent+" %",DriveUi.BLUE,false,()->start.setText(String.valueOf(percent)));
            presets.addView(b,new LinearLayout.LayoutParams(0,ui.dp(48),1));
        }
        ui.add(box,presets);
        double km=gauge.distanceFromStart();
        if(Double.isFinite(gauge.manualPercent) && km>0 && gauge.tank>0 && !(gauge.consumption>0))
            ui.add(box,ui.text("Für den Resttank fehlt der Durchschnitt. Du kannst im Taxometer unter „Kosten bearbeiten“ einen Verbrauch hinterlegen.",14,DriveUi.AMBER));
        if(km>=0 && Double.isFinite(km))ui.add(box,ui.text(Garage.fmt("Seit dem Startwert · %.1f km",km),14,DriveUi.BLUE));
        EditText since=ui.field(box,"Tageszähler seit Volltanken in km","Optional · bei nachgetragenem Volltanken","",8194);
        ui.add(box,ui.text("Mit Tageszähler startet die Schätzung bei einem vollen Tank und zieht die schon gefahrene Strecke ab. Der GPS-Zähler bleibt unverändert.",13,DriveUi.MUTED));
        EditText tank=ui.field(box,"Tankvolumen in l","Optional",db.get(key(db,"tank"),""),8194);
        CheckBox clear=option(ui,box,"Manuellen Startwert löschen",false);
        String vehicle=db.vehicleArg();
        ui.action(box,"Speichern",DriveUi.GREEN,()->{
            if(!vehicle.equals(db.vehicleArg())){dialog.dismiss();return;}
            if(!tankOnly && !a.settingsAllowed())return;
            String t=tank.getText().toString().trim().replace(',','.');
            String s=start.getText().toString().trim().replace(',','.');
            String offset=since.getText().toString().trim().replace(',','.');
            if(!offset.isEmpty()){
                if(!(number(offset)>=0 && number(offset)<=20000)){since.setError("Tageszähler prüfen");return;}
                if(clear.isChecked() || !s.isEmpty() && number(s)!=100){since.setError("Nur mit vollem Tank als Startwert kombinieren");return;}
                s="100";
            }
            if(!t.isEmpty() && !(number(t)>0 && number(t)<=2000)){tank.setError("Tankgröße prüfen");return;}
            if(!s.isEmpty() && !(number(s)>=0 && number(s)<=100)){start.setError("0 bis 100 % angeben");return;}
            if(reference!=null){
                String value=reference.getText().toString().trim().replace(',','.');
                if(!value.isEmpty() && !(number(value)>0 && number(value)<=number(t))){
                    reference.setError("Testmenge und Tankgröße prüfen");return;
                }
                db.set(key(db,"tankTestLitres"),value);
            }
            if(cluster!=null)db.set(key(db,"vwCluster"),cluster.isChecked()?"1":"0");
            db.set(key(db,"tank"),t);
            if(clear.isChecked())db.set(key(db,"startPercent"),"");
            else if(!s.isEmpty()){
                db.set(key(db,"startPercent"),s);
                db.set(key(db,"startKm"),""+(db.totalKm()-(offset.isEmpty()?0:number(offset))));
                db.set(key(db,"startTime"),""+System.currentTimeMillis());
            }
            if(!tankOnly)p.edit().putBoolean("tunnelAssist",tunnel.isChecked()).putBoolean("showHeat",temp.isChecked())
                .putBoolean("pixelShift",pixels.isChecked()).putBoolean("idleShade",idle.isChecked()).apply();
            dialog.dismiss();saved.run();
        });
        dialog.show();
    }
}
