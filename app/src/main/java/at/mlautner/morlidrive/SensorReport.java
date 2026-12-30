package at.mlautner.morlidrive;

import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.widget.LinearLayout;
import java.io.*;
import java.util.*;

final class SensorReport {
    static final int SAVE=1010;
    private static final String[] EXTRA={"vw_injection","injection_lph"};
    private static final ObdCodec.Signal[] EXTRA_SIGNALS={
        new ObdCodec.Signal(-1,"VW · Einspritzmenge","mg/Hub",2,2,0,150),
        new ObdCodec.Signal(-2,"Verbrauch aus Einspritzmenge","l/h",0,2,0,60)
    };
    private static ObdCodec.Signal signal(int i){
        return i<Telemetry.PIDS.length?ObdCodec.find(Telemetry.PIDS[i]):EXTRA_SIGNALS[i-Telemetry.PIDS.length];
    }
    static final class Stat {
        int n;
        double min=Double.POSITIVE_INFINITY,max=Double.NEGATIVE_INFINITY,sum;
        void add(double v){
            if(!Double.isFinite(v))return;
            n++; sum+=v;min=Math.min(v,min);max=Math.max(v,max);
        }
    }

    static final class Summary {
        int points,withData,moving,movingWithData;
        boolean ongoing,recovered;
        final Stat[] stats=new Stat[Telemetry.KEYS.length+EXTRA.length];
    }

    static Stat[] read(Store db,String vehicle,String trip,Writer out)throws IOException{
        return summarize(db,vehicle,trip,out).stats;
    }

    // The local preview can include the current trip. Export only a completed trip.
    static Summary summarize(Store db,String vehicle,String trip,Writer out)throws IOException{
        Summary summary=new Summary();
        summary.recovered=LegacyLambda.recover(db,vehicle,trip);
        Stat[] stats=summary.stats;
        StringBuilder cols=new StringBuilder("p.time");
        for(int i=0;i<stats.length;i++){
            stats[i]=new Stat();
            cols.append(",s.").append(i<Telemetry.KEYS.length?Telemetry.KEYS[i]:EXTRA[i-Telemetry.KEYS.length]);
        }
        try(Cursor c=db.getReadableDatabase().rawQuery("SELECT "+cols+",t.ended,p.kmh"+
                " FROM trips t JOIN points p ON t.id=p.trip LEFT JOIN samples s ON s.point=p.id"+
                " WHERE t.vehicle_id=? AND t.id=?"+(out==null?"":" AND t.ended IS NOT NULL")+" ORDER BY p.time,p.id",
                new String[]{vehicle,trip})){
            if(out!=null){
                if(c.getCount()==0)throw new IOException();
                out.write("\ufeffZeit UTC");
                for(int i=0;i<stats.length;i++){
                    ObdCodec.Signal sig=signal(i);
                    out.write(";"+sig.name+" ["+sig.unit+"]");
                }
                if(summary.recovered)out.write(";Lambdasonde 1 [λ] (Messbereich 32 nachgerechnet)");
                out.write("\r\n");
            }
            java.text.SimpleDateFormat fmt=new java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",Locale.ROOT);
            fmt.setTimeZone(TimeZone.getTimeZone("UTC"));
            while(c.moveToNext()){
                summary.points++;
                summary.ongoing=c.isNull(stats.length+1);
                boolean valid=false;
                double corrected=Double.NaN;
                if(out!=null)out.write(fmt.format(new Date(c.getLong(0))));
                for(int i=0;i<stats.length;i++){
                    if(out!=null)out.write(';');
                    if(c.isNull(i+1))continue;
                    double v=c.getDouble(i+1);
                    if(out!=null && Double.isFinite(v))out.write(Double.toString(v).replace('.',','));
                    if(summary.recovered && i<Telemetry.PIDS.length && Telemetry.PIDS[i]==36){
                        corrected=LegacyLambda.convert(v);
                        v=corrected;
                    }
                    stats[i].add(v);
                    if(Double.isFinite(v))valid=true;
                }
                if(valid)summary.withData++;
                if(c.getDouble(stats.length+2)>=3){
                    summary.moving++;
                    if(valid)summary.movingWithData++;
                }
                if(out!=null){
                    if(summary.recovered)out.write(";"+(Double.isFinite(corrected)?Double.toString(corrected).replace('.',','):""));
                    out.write("\r\n");
                }
            }
        }
        return summary;
    }

    static void show(MainActivity a,String vehicle,String trip,String title){
        new Thread(()->{
            try(Store db=new Store(a.getApplicationContext())){
                Summary summary=summarize(db,vehicle,trip,null);
                Stat[] stats=summary.stats;
                int family=FuelArchive.family(Cockpit97.idx(db,"fuelClass",0));
                ObdFuel.Comparison flows=ObdFuel.readTrip(db,Long.parseLong(trip),0,ObdFuel.type(family),summary.recovered).comparison;
                a.runOnUiThread(()->{
                    if(a.isFinishing() || a.isDestroyed() || !a.settingsAllowed())return;
                    DriveUi ui=new DriveUi(a);
                    LinearLayout box=ui.column();
                    int channels=0;
                    for(Stat s:stats)if(s.n>0)channels++;
                    ui.add(box,ui.text(title+"\n"+channels+" Messgrößen · "+summary.withData+" von "+summary.points+" GPS-Punkten mit OBD-Daten.",14,DriveUi.MUTED));
                    if(summary.moving>0)ui.add(box,ui.text("Ab 3 km/h laut GPS · "+summary.movingWithData+" von "+summary.moving+" Punkten mit OBD-Daten",15,DriveUi.GREEN));
                    ui.add(box,ui.text("Mittelwerte je GPS-Punkt. Lücken zählen nicht als null.",14,DriveUi.MUTED));
                    if(summary.recovered)ui.add(box,ui.text("Lambdasonde 1 wurde mit dem Messbereich bis 32 nachgerechnet. Die CSV enthält beide Werte.",14,DriveUi.BLUE));
                    if(summary.ongoing)ui.add(box,ui.text("Fahrt läuft · Zwischenstand beim Öffnen. CSV nach Fahrtende verfügbar.",14,DriveUi.BLUE));
                    if(java.util.Arrays.stream(flows.points).sum()>0){
                        ui.action(box,"Verbrauch dieser Fahrt vergleichen",DriveUi.BLUE,()->{
                            LinearLayout details=ui.column();
                            Taxometer.comparison(ui,details,flows);
                            new DriveDialog(a).setTitle("Verbrauch dieser Fahrt").setView(ui.scroll(details)).setNegativeButton("Zurück",null).show();
                        });
                    }
                    for(int i=0;i<stats.length;i++){
                        Stat r=stats[i];
                        if(r.n==0)continue;
                        ObdCodec.Signal sig=signal(i);
                        LinearLayout card=ui.card(box,sig.name,DriveUi.TEXT);
                        String f="%."+Math.max(1,sig.decimals)+"f";
                        ui.add(card,ui.title(Logbook.fmt("Ø "+f+" "+sig.unit.replace("%","%%"),r.sum/r.n),20,DriveUi.BLUE));
                        ui.add(card,ui.text(Logbook.fmt("Min "+f+"   ·   Max "+f+"\n%d Punkte",r.min,r.max,r.n),14,DriveUi.MUTED));
                    }
                    if(channels==0)ui.add(box,ui.text("Keine OBD-Werte für diese Fahrt. Aufzeichnung unter Sensoren und Fahrzeug prüfen.",16,DriveUi.TEXT));
                    else if(!summary.ongoing)ui.action(box,"CSV speichern · ohne Positionen",DriveUi.GREEN,()->{
                        a.sensorExport=new String[]{vehicle,trip};
                        a.startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                                .setType("text/csv").putExtra(Intent.EXTRA_TITLE,"Spurfalke-OBD-"+trip+".csv"),SAVE);
                    });
                    new DriveDialog(a).setTitle("OBD-Auswertung").setView(ui.scroll(box)).setNegativeButton("Zurück",null).show();
                });
            }catch(Exception e){a.runOnUiThread(()->a.toast("Auswertung nicht verfügbar"));}
        }).start();
    }

    static void save(MainActivity a,Uri uri){
        String[] ids=a.sensorExport;
        a.sensorExport=null;
        if(ids==null){a.toast("Bitte Export erneut starten");return;}
        new Thread(()->{
            try(Store db=new Store(a.getApplicationContext());
                Writer out=new BufferedWriter(new OutputStreamWriter(a.getContentResolver().openOutputStream(uri,"wt"),"UTF-8"))){
                read(db,ids[0],ids[1],out);
            }catch(Exception e){a.runOnUiThread(()->a.toast("CSV konnte nicht gespeichert werden"));return;}
            a.runOnUiThread(()->a.toast("OBD-Daten gespeichert"));
        }).start();
    }
}
