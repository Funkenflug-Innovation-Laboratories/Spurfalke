package at.mlautner.morlidrive;

import android.widget.*;
import java.util.*;
import org.json.*;
import static at.mlautner.morlidrive.DriveUi.*;

final class FuelSummary {
    private final MainActivity a;
    private final Store db;
    private final FuelModule module;
    private final DriveUi ui;
    private final String vehicle,cache;
    private final CarCosts costs;
    private final FuelPrices prices;
    FuelSummary(MainActivity activity,Store store,FuelModule module){
        a=activity;db=store;this.module=module;
        ui=new DriveUi(a);
        vehicle=db.vehicleArg();
        cache=FuelArchive.key(db);
        costs=CarCosts.read(db);
        prices=costs.prices;
    }
    private boolean current(){
        return !a.isFinishing() && !a.isDestroyed() && vehicle.equals(db.vehicleArg()) && cache.equals(FuelArchive.key(db));
    }
    void header(LinearLayout box){
        ObdFuel.prepare(a,db,box,module::open);
        String vehicleName=db.vehicle().optString("name");
        LinearLayout card=ui.card(box,vehicleName+(prices.type==0?"":"  ·  "+prices.label()),TEXT);
        if(prices.all.count>0){
            ui.add(card,ui.title("Ø  "+prices.all.display(),30,ACCENT));
            ui.add(card,ui.text(prices.all.summary(),15,MUTED));
            LinearLayout periods=ui.row();
            periods.setDividerDrawable(ui.divider());
            periods.setShowDividers(LinearLayout.SHOW_DIVIDER_MIDDLE);
            period(periods,"30 Tage",prices.month.display());
            period(periods,"365 Tage",prices.year.display());
            ui.add(card,periods);
        }
        if(costs.litres100>0){
            String price=Double.isFinite(costs.fuel)?"  ·  "+CarCosts.euros(costs.fuel*100,2)+" / 100 km":"";
            ui.add(card,ui.title(Logbook.fmt("Ø %.2f l/100 km",costs.litres100)+price,17,TEXT));
            ui.add(card,ui.text("Verbrauch · "+costs.source(),14,MUTED));
        }else{
            ui.add(card,ui.text("Nach zwei Volltankungen mit Kilometerstand siehst du hier deinen Durchschnittsverbrauch.",15,MUTED));
            ui.rowAction(card,"Verbrauch im Taxometer eintragen",R.drawable.ic_taxometer,()->new Taxometer(a,db).settings());
        }
        if(prices.type!=0 && prices.stamp>0 && System.currentTimeMillis()-prices.stamp>6*3600000L){
            TextView status=ui.text("Aktualisiere Spritpreise …",14,MUTED);
            ui.add(card,status);
            status.post(()->{if(status.isAttachedToWindow())refresh(null,status);});
        }
    }
    private void period(LinearLayout parent,String name,String value){
        LinearLayout column=ui.column();
        if(parent.getChildCount()>0)column.setPadding(ui.dp(14),0,0,0);
        column.addView(ui.text(name,14,MUTED),-1,-2);
        column.addView(ui.title(value,17,TEXT),-1,-2);
        parent.addView(column,new LinearLayout.LayoutParams(0,-2,1));
    }
    void show(int group,int offset){
        if(!current())return;
        LinearLayout box=ui.column();
        LinearLayout top=ui.card(box,"Spritpreise  ·  "+db.vehicle().optString("name"),GREEN);
        ui.add(top,ui.text("Auch passende Belege ohne Fahrzeug-Tag liefern Preise. Nur gebuchte Tankvorgänge verändern den Tankstand. Heizöl wird separat ausgewertet.",14,TEXT));
        ui.action(top,"Fahrzeugsorte  ·  "+(prices.type==0?"Auswählen":prices.label())+"  ›",GREEN,this::selectType);
        if(prices.type>0){
            ui.add(top,ui.title("Ø "+prices.label()+"  ·  "+prices.all.display(),21,TEXT));
            ui.add(top,ui.text(prices.all.summary(),14,MUTED));
        }
        Button update=ui.button("Alte und neue Belege laden",BLUE,false,()->{});
        ui.add(top,update);
        TextView status=ui.text(PaperJob.stamp(prices.stamp)+"  ·  Beim Öffnen nach 6 h automatisch aktualisieren",14,MUTED);
        ui.add(top,status);
        update.setOnClickListener(v->refresh(update,status));
        if(prices.stamp>0 || !prices.archive.isEmpty()){
            int[] n=new int[FuelArchive.NAMES.length];
            for(JSONObject row:prices.archive)n[group(row)]++;
            if(n[0]>0 && prices.archive.stream().anyMatch(row->group(row)==0 && !prices.booked.contains(row.optLong("id"))))
                ui.action(top,"Bonfotos prüfen",GREEN,()->new ReceiptView(a,db,prices,()->new FuelSummary(a,db,module).show(0,0)).show());
            LinearLayout counts=ui.card(box,"Belege nach Kraftstoff",BLUE);
            ui.add(counts,ui.text("Je Beleg zählt nur der Kraftstoff. Unklare Belege und mögliche Duplikate bleiben aus dem Preis heraus.",14,MUTED));
            for(int i:new int[]{3,4,5,6,7,8,1,2,0,9}){
                if((i==1 || i==2 || i==9) && n[i]==0)continue;
                int tab=i;
                String label=i==0?"Prüfen":i==1?"Diesel ohne Sorte":i==2?"Benzin ohne Sorte":FuelArchive.NAMES[i];
                String price=i>=3 && i<=8 && n[i]>0?"  ·  "+prices.byType(i).display():"";
                ui.add(counts,ui.button(label+"  ·  "+n[i]+price,i==0?AMBER:BLUE,group==i,()->show(tab,0)));
            }
            int seen=0;
            for(JSONObject row:prices.archive){
                if(group(row)!=group || seen++<offset)continue;
                if(seen>offset+25)break;
                long id=row.optLong("id");
                int kind=row.optInt("type");
                String date=row.optLong("time")>0?PaperJob.stamp(row.optLong("time")).substring(0,10):"Datum fehlt";
                LinearLayout entry=ui.card(box,date+"  ·  "+FuelArchive.NAMES[kind],TEXT);
                if(row.has("liters"))ui.add(entry,ui.title(Logbook.fmt("%.2f l  ·  %.3f €/l  ·  %.2f €",
                        row.optDouble("liters"),row.optDouble("price"),row.optDouble("total")),16,TEXT));
                if(id<0)continue;
                String reason=kind==FuelArchive.OTHER?"Ausgeschlossen":prices.included.contains(id)?(prices.booked.contains(id)?"Im Tankbuch":"Im Preis enthalten"):
                        group==0?"Beleg prüfen":prices.type!=kind?"Andere Sorte":"Mögliches Duplikat";
                ui.add(entry,ui.text(reason+"  ·  #"+id,14,prices.included.contains(id)?GREEN:MUTED));
                ui.action(entry,"Beleg ansehen",BLUE,()->module.archiveReceipt(id));
                ui.action(entry,prices.booked.contains(id)?"Sorte zuordnen":"Preisdaten prüfen",GREEN,()->reviewPrice(row));
                ui.action(entry,"Bonfoto öffnen",BLUE,()->new ReceiptView(a,db,prices,()->new FuelSummary(a,db,module).show(group,offset)).single(row));
            }
            if(offset>0)ui.action(box,"Neuere Belege",BLUE,()->show(group,offset-25));
            if(n[group]>offset+25)ui.action(box,"Ältere Belege",BLUE,()->show(group,offset+25));
        }
        if(prices.type>0)ui.action(box,"Nur gebuchte Tankvorgänge",MUTED,()->{
            if(!current() || !a.settingsAllowed())return;
            FuelArchive.select(db,0);module.open();
        });
        a.showFuel("Paperless",box,module::open);
    }
    static int group(JSONObject row){return row.has("liters") || row.optInt("type")==FuelArchive.OTHER?row.optInt("type"):0;}
    private void selectType(){
        if(!a.settingsAllowed() || !current())return;
        int[] codes={3,4,5,6,7,1,2};
        String[] names=new String[codes.length];
        for(int i=0;i<codes.length;i++)names[i]=FuelArchive.NAMES[codes[i]];
        new DriveDialog(a).setTitle("Kraftstoff für die Fahrtkosten").setItems(names,(dialog,k)->{
            if(!current() || !a.settingsAllowed())return;
            int exact=codes[k];
            Runnable apply=()->{
                if(!current() || !a.settingsAllowed())return;
                FuelArchive.select(db,exact);
                new FuelSummary(a,db,module).show(exact,0);
            };
            JSONObject edits=FuelArchive.edits(db);
            int count=0;
            for(Iterator<String> it=edits.keys();it.hasNext();)
                if(edits.optJSONObject(it.next()).optInt("type")==FuelArchive.family(exact))count++;
            if(exact<=2 || count==0){apply.run();return;}
            new DriveDialog(a).setTitle(FuelArchive.NAMES[exact]).setMessage(count+
                    " bestätigte Belege haben nur eine allgemeine Sortenangabe. Alle dieser Sorte zuordnen?")
                    .setPositiveButton("Zuordnen",(d,b)->{
                        if(!current() || !a.settingsAllowed())return;
                        try{FuelArchive.refine(db,exact);apply.run();}catch(JSONException bad){a.toast("Zuordnung fehlgeschlagen");}
                    }).setNegativeButton("Nur auswählen",(d,b)->apply.run()).show();
        }).setNegativeButton("Abbrechen",null).show();
    }
    private void reviewPrice(JSONObject row){
        if(!current() || !a.settingsAllowed())return;
        long id=row.optLong("id");
        boolean booked=prices.booked.contains(id);
        LinearLayout form=ui.column();
        ui.add(form,ui.text(booked?"Menge und Betrag stammen aus dem Tankbuch. Die Zuordnung gilt für die Preisberechnung.":
                "Nur für den Durchschnitt. Gib ausschließlich die Liter und den Betrag für den Kraftstoff ein.",14,TEXT));
        Spinner fuel=Cockpit97.spinner(a,form,"Kraftstoff",FuelArchive.NAMES,row.optInt("type"));
        EditText litres=ui.field(form,"Getankt in l","Liter",row.has("liters")?Logbook.fmt("%.3f",row.optDouble("liters")):"",8194);
        EditText paid=ui.field(form,"Kraftstoff in €","Betrag",row.has("total")?Logbook.fmt("%.2f",row.optDouble("total")):"",8194);
        litres.setEnabled(!booked);paid.setEnabled(!booked);
        TextView error=ui.text("",14,AMBER);ui.add(form,error);
        android.app.AlertDialog dialog=new DriveDialog(a).setTitle("Preisdaten prüfen").setView(ui.scroll(form))
                .setNegativeButton("Abbrechen",null).setPositiveButton("Übernehmen",null).create();
        dialog.show();
        dialog.getButton(-1).setOnClickListener(v->{
            if(!current() || !a.settingsAllowed()){dialog.dismiss();return;}
            try{
                int kind=fuel.getSelectedItemPosition();
                if(kind==FuelArchive.OTHER)FuelArchive.confirm(db,id,kind,0,0);
                else FuelArchive.confirm(db,id,kind,FuelModule.number(litres),FuelModule.number(paid),row.optLong("time"));
                dialog.dismiss();
                new FuelSummary(a,db,module).show(kind,0);
            }catch(IllegalArgumentException | JSONException ex){error.setText(R.string.price_fields_error);}
        });
    }
    void refresh(Button update,TextView status){
        if(!current() || !a.settingsAllowed())return;
        if(prices.type==0){status.setText(R.string.price_select_fuel);return;}
        String url=PaperJob.base(db);
        if(url.isEmpty()){status.setText(R.string.price_setup);return;}
        if(update!=null)update.setEnabled(false);
        status.setText(R.string.price_loading);
        new Thread(()->{
            String failure=null;
            try(Store worker=new Store(a.getApplicationContext())){
                String key=new ApiCredentials(a.getApplicationContext(),"paperless").load(url);
                if(!cache.equals(FuelArchive.key(worker)))return;
                FuelArchive.fetch(worker,url,key,()->cache.equals(FuelArchive.key(worker)));
            }catch(FuelArchive.ReadFailure unavailable){failure=unavailable.hint();}
            catch(Exception unavailable){failure=a.getString(R.string.price_check);}
            String error=failure;
            a.runOnUiThread(()->{
                if(!current() || !status.isAttachedToWindow())return;
                if(update!=null)update.setEnabled(true);
                if(error!=null)status.setText(a.getString(R.string.price_failed,error));
                else if(update==null)module.open();
                else new FuelSummary(a,db,module).show(prices.type,0);
            });
        },"Paperless-Spritpreise").start();
    }
}
