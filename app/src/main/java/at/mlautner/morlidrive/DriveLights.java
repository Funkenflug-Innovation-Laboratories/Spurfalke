package at.mlautner.morlidrive;

import android.os.SystemClock;
import android.view.Gravity;
import android.view.View;
import android.widget.*;
import static at.mlautner.morlidrive.DriveUi.*;

final class DriveLights {
    private static final String[] NAMES={"ESP","TC","ABS","4×4"};
    private static final int[] ICONS={R.drawable.ic_drive_esp,R.drawable.ic_drive_tc,R.drawable.ic_drive_abs,R.drawable.ic_drive_awd};
    private static final int[] BITS={ChassisMonitor.ESP,ChassisMonitor.TC,ChassisMonitor.ABS};
    private final DriveUi ui;
    private final LinearLayout bar;
    private final LinearLayout[] cells=new LinearLayout[4];
    private final ImageView[] icons=new ImageView[4];
    private final TextView[] lamps=new TextView[4];
    private final TextView rec;
    private final Store db;

    DriveLights(MainActivity a,Store store,LinearLayout parent){
        db=store;ui=new DriveUi(a);
        bar=ui.row();
        bar.setGravity(Gravity.CENTER);
        bar.setVisibility(View.GONE);
        parent.addView(bar,-1,ui.dp(36));
        for(int i=0;i<4;i++){
            LinearLayout cell=cells[i]=ui.row();
            cell.setGravity(Gravity.CENTER);
            cell.setOnClickListener(v->{if(a.settingsAllowed())options(a,store);});
            LinearLayout.LayoutParams slot=new LinearLayout.LayoutParams(0,ui.dp(28),1);
            slot.setMargins(ui.dp(2),0,ui.dp(2),0);
            bar.addView(cell,slot);
            ImageView glyph=icons[i]=new ImageView(a);
            glyph.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            cell.addView(glyph,ui.dp(19),ui.dp(19));
            TextView light=lamps[i]=ui.title(NAMES[i],11,MUTED);
            light.setPadding(ui.dp(4),0,0,0);
            light.setGravity(Gravity.CENTER);
            light.setMaxLines(1);
            light.setAutoSizeTextTypeUniformWithConfiguration(9,12,1,android.util.TypedValue.COMPLEX_UNIT_SP);
            cell.addView(light,-2,ui.dp(24));
        }
        rec=ui.title("● REC",12,RED);
        rec.setPadding(ui.dp(7),0,ui.dp(7),0);
        rec.setGravity(Gravity.CENTER);
        rec.setBackground(ui.pressable(0x33ff4545,15));
        rec.setOnClickListener(v->DashcamActivity.open(a));
        bar.addView(rec,-2,ui.dp(30));
        update();
    }
    void update(){
        int mode=Edition.OBD && VwCluster.golfTdi(db)?ChassisMonitor.mode(db):0;
        boolean camera=DashcamService.active;
        bar.setVisibility(mode==0 && !camera?View.GONE:View.VISIBLE);
        if(bar.getVisibility()==View.GONE)return;
        rec.setVisibility(camera?View.VISIBLE:View.GONE);
        long now=SystemClock.elapsedRealtime();
        long vehicle=db.activeVehicle();
        for(int i=0;i<4;i++){
            TextView v=lamps[i];
            boolean awd=i==3;
            LinearLayout cell=cells[i];
            cell.setVisibility((mode&(awd?2:1))!=0?View.VISIBLE:View.GONE);
            if(cell.getVisibility()!=View.VISIBLE)continue;
            int value=ChassisMonitor.value(awd,vehicle,now);
            boolean on=value>=0 && (awd?value>0:(value&BITS[i])!=0);
            int state=value<0?-1:on?1:0;
            if(Integer.valueOf(state).equals(v.getTag()))continue;
            v.setTag(state);
            int tint=on?(awd?ui.look.accent:AMBER):MUTED;
            v.setTextColor(tint);
            updateText(v,NAMES[i]+(value<0?" ?":""));
            v.setContentDescription(NAMES[i]+(value<0?" · kein Signal":on?(awd?" · Ansteuerung gemeldet":" · aktiv gemeldet"):" · inaktiv gemeldet"));
            icons[i].setImageDrawable(ui.icon(ICONS[i],19,tint));
            cell.setBackground(ui.panel(on?(awd?0x2669eac2:0x2bffb733):0x0dffffff,14,0));
            cell.setAlpha(value<0?.75f:1f);
        }
    }
    static void options(MainActivity a,Store db){
        DriveUi ui=new DriveUi(a);
        LinearLayout box=ui.column();
        ui.add(box,ui.text("Golf VII Diesel · Abfragen im Test. Nur im Stand einrichten. Die Instrumente im Auto bleiben maßgeblich.",15,TEXT));
        for(int i=0;i<4;i++){
            TextView v=ui.title(new String[]{"ESP · Stabilitätseingriff","TC · Anforderung der Traktionskontrolle","ABS · ABS-Bremsung","4×4 · Haldex-Ansteuerung"}[i],15,TEXT);
            v.setCompoundDrawablesRelative(ui.icon(ICONS[i],22,i==3?ACCENT:AMBER),null,null,null);
            v.setCompoundDrawablePadding(ui.dp(10));ui.add(box,v);
        }
        ui.add(box,ui.text("Gelb zeigt eine aktuelle Meldung. Das Allradsymbol in der Akzentfarbe bedeutet Pumpenansteuerung über 0 % nach vorläufiger Zuordnung. Daraus lässt sich keine Kraftverteilung ableiten.",14,MUTED));
        ui.add(box,ui.text("Ein Fragezeichen bedeutet kein aktuelles Signal. Das Gateway kann Meldungen filtern. Die Abfragen teilen sich den Adapter mit den übrigen Messwerten und können kurze Eingriffe verpassen.",14,MUTED));
        long vehicle=db.activeVehicle();
        ui.add(box,ui.text("Rahmen in „Fahren“ bei aktuellen Signalen. ABS blinkt rot, ESP gelb und 4×4 grün. Bei mehreren Meldungen hat ABS Vorrang vor ESP und 4×4.",14,MUTED));
        for(String key:new String[]{"espRead","haldexRead","border"}){
            String pref=Cockpit97.key(db,key);
            CheckBox option=new CheckBox(a);
            option.setText("border".equals(key)?"Blinkender Rahmen in Fahren":"espRead".equals(key)?"ESP, TC und ABS mitlesen":"4Motion am Fahrzeug vorhanden · mitlesen");
            option.setMinHeight(ui.dp(50));option.setTextColor(TEXT);
            option.setChecked("1".equals(db.get(pref,"border".equals(key)?"1":"0")));
            option.setOnClickListener(v->{
                if(vehicle!=db.activeVehicle() || !VwCluster.golfTdi(db) || VehicleDashboard.moving()){
                    option.setChecked(!option.isChecked());
                    Toast.makeText(a,"Fahrzeugprofil prüfen und im Stand einstellen.",Toast.LENGTH_LONG).show();
                }else db.set(pref,option.isChecked()?"1":"0");
            });
            ui.add(box,option);
        }
        new DriveDialog(a).setTitle("Symbole im Cockpit").setView(ui.scroll(box)).setPositiveButton("Fertig",null).show();
    }
}
