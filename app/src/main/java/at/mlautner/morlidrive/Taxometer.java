package at.mlautner.morlidrive;

import android.app.AlertDialog;
import android.view.Gravity;
import android.view.View;
import android.widget.*;
import java.util.*;
import org.json.JSONObject;
import static at.mlautner.morlidrive.CarCosts.euros;
import static at.mlautner.morlidrive.DriveUi.*;

final class Taxometer {
    private final MainActivity a;
    private final Store db;
    private final DriveUi ui;
    private final String vehicle,name;
    private final Map<String,EditText> fields=new LinkedHashMap<>();

    Taxometer(MainActivity activity,Store store){
        a=activity;
        db=store;
        ui=new DriveUi(activity);
        vehicle=db.vehicleArg();
        name=db.vehicle().optString("name","");
    }

    private static String fmt(String pattern,Object... values){
        return String.format(Locale.GERMANY,pattern,values);
    }
    static String rate(double value){return Double.isFinite(value)?fmt("%.2f l/100 km",value):"–";}
    static String liveRate(int source,double flow,double speed){
        if(!Double.isFinite(flow) || flow<0)return "–";
        String prefix=source==0?"":"≈ ";
        return prefix+fmt("%.2f l/h",flow)+(speed>=5 && Double.isFinite(speed)?"\n"+prefix+rate(100*flow/speed):"");
    }

    private void liveComparison(LinearLayout details){
        LinearLayout card=ui.card(details,"Live-Verbrauch",GREEN);
        TextView hint=ui.text("",14,MUTED);
        ui.add(card,hint);
        LinearLayout rows=ui.column();
        ui.add(card,rows);
        TextView[] values=new TextView[ObdFuel.COUNT];
        for(int i=0;i<values.length;i++){
            LinearLayout row=ui.row();
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.addView(ui.text(ObdFuel.SOURCES[i],15,TEXT),new LinearLayout.LayoutParams(0,-2,1));
            values[i]=ui.title("–",15,GREEN);
            values[i].setGravity(Gravity.END);
            row.addView(values[i],new LinearLayout.LayoutParams(0,-2,1));
            ui.add(rows,row);
        }
        Runnable refresh=new Runnable(){
            @Override public void run(){
                if(!card.isAttachedToWindow())return;
                ObdClient.Snapshot data=ObdClient.latest;
                boolean connected=data!=null && vehicle.equals(db.vehicleArg()) && data.adapter.equals(db.obdMac());
                rows.setVisibility(connected?View.VISIBLE:View.GONE);
                if(connected){
                    ObdFuel.Reading r=data.fuelReading();
                    double speed=SpeedDial.liveObd(data,android.os.SystemClock.elapsedRealtime());
                    for(int i=0;i<values.length;i++){
                        DriveUi.updateText(values[i],liveRate(i,r.flow[i],speed));
                        values[i].setTextColor(Double.isFinite(r.flow[i])?GREEN:MUTED);
                    }
                    DriveUi.updateText(hint,"≈ berechnet   ·   – kein aktueller Wert"+
                            (speed>=5?"":"\nAb 5 km/h auch in l/100 km."));
                }else DriveUi.updateText(hint,"Warte auf OBD-Daten für dieses Fahrzeug.");
                card.postDelayed(this,1000);
            }
        };
        card.addOnAttachStateChangeListener(new View.OnAttachStateChangeListener(){
            @Override public void onViewAttachedToWindow(View v){v.post(refresh);}
            @Override public void onViewDetachedFromWindow(View v){v.removeCallbacks(refresh);}
        });
    }

    static void comparison(DriveUi ui,LinearLayout box,ObdFuel.Comparison c){
        ui.add(box,ui.text("Je Quelle zählen nur Abschnitte mit Messwerten. Unterschiedliche Strecken können den Schnitt verändern.",14,MUTED));
        for(int i=0;i<ObdFuel.COUNT;i++){
            LinearLayout card=ui.card(box,ObdFuel.SOURCES[i],BLUE);
            if(c.points[i]==0){ui.add(card,ui.text("Keine Messwerte",15,MUTED));continue;}
            ui.add(card,ui.title(Double.isFinite(c.rate(i))?(i==0?"":"≈ ")+rate(c.rate(i)):"Noch zu wenig Strecke",20,TEXT));
            ui.add(card,ui.text(fmt("%,.2f l  ·  %,.2f km  ·  %,d Messpunkte",c.litres[i],c.km[i],c.points[i]),14,MUTED));
        }
        boolean pair=false;
        for(int i=0;i<ObdFuel.COUNT;i++)for(int j=i+1;j<ObdFuel.COUNT;j++){
            int k=ObdFuel.pair(i,j);
            if(c.sharedKm[k]<.25)continue;
            if(!pair)ui.add(box,ui.title("Auf derselben Strecke",17,GREEN));
            pair=true;
            ui.add(box,ui.text(fmt("%s gegenüber %s\n%+.2f l/100 km auf %.2f km",ObdFuel.SOURCES[j],ObdFuel.SOURCES[i],
                    100*c.delta[k]/c.sharedKm[k],c.sharedKm[k]),15,TEXT));
        }
        if(!pair)ui.add(box,ui.text("Für eine Differenz müssen zwei Quellen gleichzeitig mindestens 250 m abdecken.",14,MUTED));
        if(c.points[3]>0)ui.add(box,ui.text("Golf VII TDI · Die Schätzung nutzt die mittlere Einspritzmenge in mg pro Hub und Zylinder sowie die Drehzahl des Vierzylinders.",14,MUTED));
    }
    private void row(LinearLayout card,String title,String value,int color){
        LinearLayout row=ui.row();
        row.addView(ui.text(title,15,MUTED),new LinearLayout.LayoutParams(0,-2,1));
        row.addView(ui.title(value,16,color));
        ui.add(card,row);
    }
    private void item(LinearLayout card,String title,double value,int color){
        row(card,title,Double.isFinite(value)?euros(value,4):"–",Double.isFinite(value)?color:MUTED);
    }

    LinearLayout dashboard(){
        CarCosts c=CarCosts.read(db);
        LinearLayout box=ui.column();
        ObdFuel.prepare(a,db,box,a::openTaxometer);
        LinearLayout summary=ui.card(box,name+"  ·  Kosten pro km",GREEN);
        boolean priced=Double.isFinite(c.total);
        TextView amount=ui.title(priced?euros(c.total,3):"Kosten einrichten",priced?38:26,TEXT);
        amount.setGravity(Gravity.CENTER_HORIZONTAL);
        ui.add(summary,amount);
        TextView info=ui.text(priced?(c.partial?"Teilbetrag":"Schätzung inkl. Wertverlust")+
                "  ·  "+euros(100*c.total,2)+" / 100 km":"Gib deine Fahrzeugkosten ein. Die App übernimmt verfügbare Tankdaten.",14,
                c.partial?AMBER:GREEN);
        info.setGravity(Gravity.CENTER_HORIZONTAL);
        ui.add(summary,info);
        if(priced && c.total>0){
            LinearLayout strip=ui.row();
            double[] values={c.fuel,c.oil,c.service,c.repairs,c.fixed,c.loss};
            int[] colors={BLUE,AMBER,AMBER,AMBER,VIOLET,GREEN};
            for(int i=0;i<values.length;i++)if(values[i]>0){
                View part=new View(a);
                part.setBackground(ui.panel(colors[i],3,0));
                LinearLayout.LayoutParams size=new LinearLayout.LayoutParams(0,ui.dp(6),(float)(values[i]/c.total));
                size.setMarginEnd(ui.dp(2));
                strip.addView(part,size);
            }
            ui.add(summary,strip);
        }
        ui.action(summary,"Kosten bearbeiten",GREEN,this::settings);
        if(Edition.OBD){
            ObdFuel o=c.obd;
            LinearLayout usage=ui.card(box,"Verbrauch  ·  "+c.source(),BLUE);
            ui.add(usage,ui.title(c.litres100>0?fmt("Ø %.2f l/100 km",c.litres100):"Noch kein Verbrauch",23,TEXT));
            if(Double.isFinite(o.average())){
                ui.add(usage,ui.text(fmt("%.1f von %.1f km ausgewertet  ·  %d von %d Fahrten",
                        o.acceptedMeters/1000,o.totalMeters/1000,o.accepted,o.trips.size()),15,GREEN));
                if(o.acceptedMeters<50000)ui.add(usage,ui.text("Vorläufiger Schnitt. Wenige Kurzstrecken können den Wert stark erhöhen.",14,AMBER));
                if(o.idle>0)ui.add(usage,ui.text(fmt("Im OBD-Wert enthalten  ·  ca. %.2f l im Stand",o.idle),14,MUTED));
            }else if(o.matched>=250 && o.litres>0){
                ui.add(usage,ui.text(fmt("OBD-Teilstrecken  ·  ≈ %.2f l/100 km. Noch zu wenig Abdeckung für die Gesamtkosten.",100000*o.litres/o.matched),14,AMBER));
            }else ui.add(usage,ui.text("Noch kein belastbarer OBD-Schnitt.",14,AMBER));
            ui.add(usage,ui.text("Alle abgeschlossenen Fahrten. Für den OBD-Schnitt zählen Fahrten ab 250 m Messstrecke mit mindestens 80 % Abdeckung.",13,MUTED));
            if(o.totalMeters>0)ui.action(usage,"Welche Strecken zählen?",BLUE,()->coverage(o));
            ui.action(usage,"Verbrauch vergleichen",BLUE,()->{
                LinearLayout details=ui.column();
                liveComparison(details);
                ui.add(details,ui.title("Abgeschlossene Fahrten",18,BLUE));
                comparison(ui,details,o.comparison);
                row(details,"Volltankungen",rate(c.bookRate),TEXT);
                row(details,"Deine Angabe",rate(c.manualRate),MUTED);
                ui.add(details,ui.text("Für die Kosten gilt zuerst der direkte Durchfluss, dann die Kraftstoffmasse, danach die Einspritzmenge und zuletzt Luftmasse mit Lambda. Ohne brauchbaren OBD-Schnitt zählen Volltankungen oder deine Eingabe.",14,MUTED));
                new DriveDialog(a).setTitle("Verbrauch vergleichen").setView(ui.scroll(details)).setNegativeButton("Zurück",null).show();
            });
        }
        LinearLayout journey=ui.card(box,"Fahrtkosten",BLUE);
        TextView trip=ui.title("",21,TEXT);
        ui.add(journey,trip);
        TextView liveFlow=ui.text("",14,BLUE);
        if(Edition.OBD)ui.add(journey,liveFlow);
        Runnable refresh=new Runnable(){
            boolean lastLive=true,initial=true;
            double previous;
            long previousId;
            @Override public void run(){
                if(!vehicle.equals(db.vehicleArg())){a.openTaxometer();return;}
                boolean live=DriveService.driving;
                if(!live && lastLive){
                    JSONObject row=db.query("SELECT id,meters FROM trips WHERE vehicle_id=? AND ended IS NOT NULL AND meters>0 ORDER BY ended DESC LIMIT 1",vehicle).optJSONObject(0);
                    previous=row!=null?row.optDouble("meters"):0;
                    previousId=row!=null?row.optLong("id"):0;
                    if(!initial)ObdFuel.prepare(a,db,box,a::openTaxometer);
                }
                initial=false;
                double km=(live?DriveService.tripMeters:previous)/1000;
                String label=live?"Aktuell":"Letzte Fahrt";
                double measured=live?DriveService.fuel.rate(vehicle):c.obd.rate(previousId);
                double value=measured>0?measured:c.litres100;
                String source=measured>0?"OBD dieser Fahrt":"Ø "+c.source();
                DriveUi.updateText(trip,km>0 || live?label+fmt("  ·  %,.1f km\n",km)+c.display(c.amountAtRate(km,value)):"Noch keine Fahrt");
                if(Edition.OBD){
                    StringBuilder text=new StringBuilder();
                    if(value>0 && (live || km>0))text.append(source).append("  ·  ").append(rate(value));
                    ObdClient.Snapshot data=ObdClient.latest;
                    if(data!=null && data.adapter.equals(db.obdMac())){
                        ObdFuel.Reading r=data.fuelReading();
                        for(int i=0;i<ObdFuel.COUNT;i++)if(r.flow[i]>=0){
                            if(text.length()>0)text.append("\n");
                            text.append(fmt("Live · %s  %.2f l/h",ObdFuel.SOURCES[i],r.flow[i]));
                        }
                    }
                    DriveUi.updateText(liveFlow,text.toString());
                }
                lastLive=live;
                if(trip.isAttachedToWindow())trip.postDelayed(this,1000);
            }
        };
        trip.addOnAttachStateChangeListener(new View.OnAttachStateChangeListener(){
            @Override public void onViewAttachedToWindow(View v){v.post(refresh);}
            @Override public void onViewDetachedFromWindow(View v){v.removeCallbacks(refresh);}
        });
        LinearLayout detail=ui.card(box,"Aufteilung pro Kilometer",TEXT);
        item(detail,"Kraftstoff",c.fuel,BLUE);
        item(detail,"Ölwechsel",c.oil,AMBER);
        item(detail,"Sonstiger Service",c.service,AMBER);
        item(detail,"Weitere Wartung",c.repairs,AMBER);
        item(detail,"Fixkosten",c.fixed,VIOLET);
        if(Double.isFinite(c.fixed))ui.add(detail,ui.text(fmt("%,.0f km/Jahr",c.annualKm)+
                (c.estimatedKm?" · aus Fahrten hochgerechnet":" · eigene Angabe"),13,MUTED));
        item(detail,"Laufende Kosten",c.running,TEXT);
        item(detail,"Wertverlust",c.loss,GREEN);
        if(c.partial)ui.add(detail,ui.text("Positionen mit – fehlen in der Summe.",14,MUTED));
        LinearLayout basis=ui.card(box,"Berechnungsgrundlage",BLUE);
        row(basis,"Seit dem Kauf",Double.isFinite(c.distance)?fmt("%,.0f km",c.distance):"–",TEXT);
        if(!db.calibrated())ui.add(basis,ui.text("Für die Strecke seit Kauf den Kilometerstand im Fahrzeugprofil kalibrieren.",14,AMBER));
        row(basis,"Ø "+c.source(),c.litres100>0?fmt("%.2f l/100 km",c.litres100):"–",TEXT);
        row(basis,c.bookPrice?"Ø "+c.prices.label():"Ersatzpreis",c.litrePrice>0?euros(c.litrePrice,3)+" / l":"–",TEXT);
        if(!(c.litres100>0))ui.add(basis,ui.text("Für die Spritkosten fehlt der Verbrauch. Trage den Wert vom Bordcomputer ein oder erfasse zwei Volltankungen mit Kilometerstand.",14,AMBER));
        ui.add(basis,ui.text("Fahrten mit guter OBD-Abdeckung nutzen ihren eigenen Verbrauch. Der Preis pro Liter und die weiteren Kosten stammen aus der aktuellen Auswertung.",14,MUTED));
        ui.action(basis,"Tankbuch öffnen",BLUE,a::openTankBook);
        return box;
    }

    private void coverage(ObdFuel data){
        LinearLayout box=ui.column();
        ui.add(box,ui.title(fmt("%.2f von %.2f km im Schnitt",data.acceptedMeters/1000,data.totalMeters/1000),20,GREEN));
        ui.add(box,ui.text(fmt("%d von %d Fahrten mit mindestens 250 m Messstrecke und 80 %% Abdeckung nach Fahrzeit und Strecke.",
                data.accepted,data.trips.size()),15,TEXT));
        if(data.recoveredTrips>0)ui.add(box,ui.text(fmt("Davon %.2f km aus ",data.recoveredMeters/1000)
                +(data.recoveredTrips==1?"einer älteren Fahrt":data.recoveredTrips+" älteren Fahrten")
                +". Lambda wurde mit dem Messbereich bis 32 nachgerechnet. Die Originaldaten bleiben erhalten.",14,BLUE));
        double missing=data.totalMeters-data.acceptedMeters;
        for(Map.Entry<String,double[]> line:data.excluded.entrySet()){
            double[] group=line.getValue();
            missing-=group[1];
            LinearLayout card=ui.card(box,line.getKey(),AMBER);
            ui.add(card,ui.text((group[0]==1?"1 Fahrt":(int)group[0]+" Fahrten")+fmt("  ·  %.2f km",group[1]/1000),15,TEXT));
        }
        if(missing>5)ui.add(box,ui.text(fmt("Weitere %.2f km ohne Messwerte innerhalb der gewerteten Fahrten.",missing/1000),14,AMBER));
        ui.add(box,ui.text("Jede neue Fahrt mit guten Messdaten fließt nach ihrer Strecke ein. Lücken bleiben offen. Für die Kosten einer Fahrt ohne eigenen Wert gilt der aktuelle Durchschnitt.",14,MUTED));
        new DriveDialog(a).setTitle("OBD-Abdeckung").setView(ui.scroll(box)).setNegativeButton("Zurück",null).show();
    }

    private void field(LinearLayout parent,JSONObject saved,String key,String label,String hint){
        String value=saved.optString(key,"").replace('.',',');
        EditText edit=ui.field(parent,label,hint,value,8194);
        edit.setKeyListener(android.text.method.DigitsKeyListener.getInstance("0123456789.,"));
        edit.setRawInputType(android.text.InputType.TYPE_CLASS_NUMBER | android.text.InputType.TYPE_NUMBER_FLAG_DECIMAL);
        fields.put(key,edit);
    }
    private void pair(LinearLayout parent,JSONObject saved,String cost,String label,String interval,String distance){
        LinearLayout group=ui.row(),left=ui.column(),right=ui.column();
        group.addView(left,new LinearLayout.LayoutParams(0,-2,1));
        group.addView(new Space(a),ui.dp(10),1);
        group.addView(right,new LinearLayout.LayoutParams(0,-2,1));
        field(left,saved,cost,label,"€");
        field(right,saved,interval,distance,"km");
        ui.add(parent,group);
    }
    void settings(){
        if(!a.settingsAllowed() || !vehicle.equals(db.vehicleArg()))return;
        fields.clear();
        JSONObject saved=CarCosts.load(db);
        double legacy=Comfort.number(db.get(Cockpit97.key(db,"consumption"),""));
        if(legacy>0 && Double.isFinite(legacy))try{saved.put("consumption",legacy);}
            catch(org.json.JSONException impossible){throw new IllegalStateException(impossible);}
        LinearLayout box=ui.column();
        LinearLayout car=ui.card(box,"Kauf und heutiger Wert",GREEN);
        ui.add(car,ui.text(db.calibrated()?fmt("Aktueller Kilometerstand  ·  %,.1f km",db.odo()):
                "Bitte den aktuellen Kilometerstand im Profil kalibrieren.",14,BLUE));
        field(car,saved,"price","Kaufpreis in €","z. B. 15.000");
        field(car,saved,"start","Kilometerstand beim Kauf","km");
        field(car,saved,"value","Heutiger Fahrzeugwert in €","Optional");
        ui.add(car,ui.text("Der Wertverlust verteilt sich auf die Kilometer seit Kauf. Ohne heutigen Wert bleibt dieser Anteil offen.",14,MUTED));
        LinearLayout service=ui.card(box,"Ölwechsel und Wartung",AMBER);
        pair(service,saved,"oil","Ölwechsel in €","oilKm","Intervall in km");
        pair(service,saved,"service","Service in €","serviceKm","Intervall in km");
        field(service,saved,"repairs","Weitere Wartung seit Kauf in €","Reparaturen, Reifen …");
        ui.add(service,ui.text("Öl und Service getrennt angeben. Bereits eingerechnete Arbeiten bei der weiteren Wartung weglassen. Garage-Ausgaben werden nicht automatisch addiert.",14,MUTED));
        LinearLayout fixed=ui.card(box,"Fixkosten pro Jahr",VIOLET);
        ui.add(fixed,ui.text("Versicherung, Steuer und Vignette zusammen. Die App teilt den Jahresbetrag durch deine Jahreskilometer.",14,MUTED));
        pair(fixed,saved,"annual","Betrag in €","annualKm","km pro Jahr");
        double estimate=CarCosts.annualEstimate(db,System.currentTimeMillis());
        fields.get("annualKm").setHint("Automatisch");
        ui.add(fixed,ui.text(estimate>0?fmt("Leer lassen für die Hochrechnung aus den aufgezeichneten Fahrten der letzten 365 Tage · derzeit %,.0f km/Jahr.",estimate):
                "Jahreskilometer sind optional. Nach 30 Tagen kann die App deine Fahrten hochrechnen. Bis dahin bleibt der Anteil bei leerem Feld offen.",14,MUTED));
        TextView split=ui.title("",16,VIOLET);
        ui.add(fixed,split);
        android.text.TextWatcher preview=new android.text.TextWatcher(){
            public void beforeTextChanged(CharSequence s,int start,int count,int after){}
            public void onTextChanged(CharSequence s,int start,int before,int count){}
            public void afterTextChanged(android.text.Editable s){
                split.setText("");
                try{
                    double amount=CarCosts.parse(fields.get("annual").getText().toString(),false);
                    double km=CarCosts.parse(fields.get("annualKm").getText().toString(),false);
                    if(Double.isNaN(km))km=estimate;
                    if(amount>=0 && km>0)split.setText(fmt("%,.2f € ÷ %,.0f km = %.2f Cent/km",amount,km,100*amount/km));
                }catch(NumberFormatException ignored){}
            }
        };
        fields.get("annual").addTextChangedListener(preview);
        fields.get("annualKm").addTextChangedListener(preview);
        preview.afterTextChanged(null);
        LinearLayout fuel=ui.card(box,"Kraftstoff",BLUE);
        ui.add(fuel,ui.text("Die App bevorzugt den OBD-Schnitt, danach Volltankungen mit Kilometerstand. Deine Angabe dient nur als Ersatz. Der Literpreis ist nach Litern gewichtet.",14,MUTED));
        field(fuel,saved,"consumption","Ersatzverbrauch in l/100 km","Nur bei fehlendem Verbrauch");
        field(fuel,saved,"litrePrice","Ersatzpreis in €/l","Nur bei fehlendem Tankpreis");
        AlertDialog dialog=new DriveDialog(a).setTitle("Taxometer · "+name).setView(ui.scroll(box))
                .setNegativeButton("Abbrechen",null).setPositiveButton("Speichern",null).create();
        dialog.show();
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
            if(!vehicle.equals(db.vehicleArg())){dialog.dismiss();return;}
            if(!a.settingsAllowed())return;
            JSONObject result=validated();
            if(result==null)return;
            db.set("taxometer_"+vehicle,result.toString());
            db.set(Cockpit97.key(db,"consumption"),"");
            dialog.dismiss();
            a.openTaxometer();
        });
    }

    private JSONObject invalid(String key,String message){
        EditText edit=fields.get(key);
        edit.requestFocus();
        edit.setError(message);
        return null;
    }
    private JSONObject validated(){
        JSONObject data=new JSONObject();
        for(Map.Entry<String,EditText> entry:fields.entrySet()){
            String key=entry.getKey();
            try{
                boolean fuel=key.equals("consumption") || key.equals("litrePrice");
                double n=CarCosts.parse(entry.getValue().getText().toString(),fuel);
                if(Double.isNaN(n))continue;
                if(n==0 && (key.endsWith("Km") || fuel))
                    return invalid(key,"Wert größer als 0 eingeben");
                if(key.equals("consumption") && n>200)return invalid(key,"Verbrauch prüfen");
                data.put(key,n);
            }catch(NumberFormatException | org.json.JSONException ex){
                return invalid(key,"Bitte Betrag oder Kilometer ohne Tausenderpunkte eingeben");
            }
        }
        for(String key:new String[]{"oil","service","annual"}){
            if(!key.equals("annual") && data.has(key) && !data.has(key+"Km"))return invalid(key+"Km","Zugehörige Kilometer eingeben");
            if(!data.has(key) && data.has(key+"Km"))return invalid(key,"Zugehörigen Betrag eingeben");
        }
        if(db.calibrated() && data.optDouble("start")>db.odo())return invalid("start","Höher als der aktuelle Kilometerstand");
        return data;
    }
}
