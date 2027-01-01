package at.mlautner.morlidrive;

import android.app.AlertDialog;
import android.app.DatePickerDialog;
import android.os.SystemClock;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.IOException;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.concurrent.atomic.AtomicReference;

final class AwdPanel {
    private static final AtomicReference<Session> active=new AtomicReference<>();

    static final class Session {
        final String mac;
        final long vehicle;
        final boolean series;
        final long start=SystemClock.elapsedRealtime();
        final StringBuilder log=new StringBuilder();
        volatile String report="Warte auf den nächsten OBD-Zyklus …";
        volatile boolean done;
        long next;
        Session(Store store,boolean record) {
            mac=store.obdMac();
            vehicle=store.activeVehicle();
            series=record;
        }
        void finish(String note) {
            if (!note.isEmpty()) report=log.toString()+note;
            done=true;
            active.compareAndSet(this,null);
        }
    }

    static void disconnected(String mac) {
        Session s=active.get();
        if (s!=null && s.mac.equals(mac)) s.finish("Verbindung unterbrochen. Bitte neu starten.");
    }

    static void poll(String mac,long vehicle,Awd.Link link) throws IOException {
        Session s=active.get();
        long now=SystemClock.elapsedRealtime();
        if (s==null || !s.mac.equals(mac) || now<s.next) return;
        if (s.vehicle!=vehicle) {s.finish("Fahrzeugprofil prüfen.");return;}
        if (now-s.start >= (s.series?60000:20000)) {s.finish("Zeitfenster beendet.");return;}
        String result=Awd.scan(cmd->{
            if (active.get()!=s && !cmd.startsWith("AT")) return "STOPPED";
            return link.send(cmd);
        },s.log.length()==0);
        if (active.get()!=s) return;
        s.log.append("+").append((now-s.start)/1000).append(" s\n").append(result).append("\n\n");
        s.report=s.log.toString();
        s.next=SystemClock.elapsedRealtime()+2500;
        if (!s.series || !result.contains("Räder") || s.next-s.start>=60000) s.finish("");
    }

    static void show(MainActivity a,Store store) {
        if (!a.settingsAllowed()) return;
        DriveUi ui=new DriveUi(a);
        LinearLayout box=ui.column();
        ui.add(box,ui.text("Golf VII Diesel · nur für 4Motion. Im Stand starten. Bei einer Messfahrt erst danach ablesen.",15,DriveUi.TEXT));
        TextView service=ui.text("",15,DriveUi.AMBER);
        String key=Cockpit97.key(store,"haldexService");
        Runnable refresh=()->{
            String saved=store.get(key,"");
            if (saved.isEmpty()) {service.setText("Haldex-Öl · letzter Wechsel unbekannt");return;}
            try {
                LocalDate last=LocalDate.parse(saved), due=last.plusYears(3);
                DateTimeFormatter fmt=DateTimeFormatter.ofPattern("dd.MM.yyyy",java.util.Locale.GERMANY);
                service.setText("Ölwechsel "+fmt.format(last)+"\n"+(due.isAfter(LocalDate.now())?"Nächster Termin ":"Fällig seit ")+fmt.format(due));
            } catch (java.time.DateTimeException e) {service.setText("Servicedatum prüfen");}
        };
        refresh.run();
        ui.add(box,service);
        Button date=ui.button("Letzten Ölwechsel eintragen",DriveUi.AMBER,false,()->{});
        date.setOnClickListener(v->{
            if (!a.settingsAllowed()) return;
            LocalDate today=LocalDate.now();
            DatePickerDialog picker=new DatePickerDialog(a,(view,y,m,d)->{
                store.set(key,LocalDate.of(y,m+1,d).toString());
                refresh.run();
            },today.getYear(),today.getMonthValue()-1,today.getDayOfMonth());
            picker.getDatePicker().setMaxDate(System.currentTimeMillis());
            picker.setButton(AlertDialog.BUTTON_NEUTRAL,"Unbekannt",(dialog,which)->{store.set(key,"");refresh.run();});
            picker.show();
        });
        ui.add(box,date);
        ui.add(box,ui.text("Nur lesen · keine Pumpenbetätigung. Ein leerer Fehlerspeicher beweist keine Kraftübertragung. — bedeutet kein verwertbarer Wert. Messreihe bleibt bis zum Schließen im Speicher.",14,DriveUi.MUTED));
        Button once=ui.button("Allrad und ABS auslesen",DriveUi.ACCENT,true,()->{});
        Button series=ui.button("Messreihe starten · 60 s",DriveUi.ACCENT,false,()->{});
        ui.add(box,once);ui.add(box,series);
        TextView state=ui.title("Bereit",16,DriveUi.TEXT), report=ui.text("",15,DriveUi.TEXT);
        report.setTextIsSelectable(true);
        ui.add(box,state);
        Button copy=ui.button("Bericht kopieren",DriveUi.ACCENT,false,()->{
            if (!a.settingsAllowed() || report.length()==0) return;
            android.content.ClipboardManager clipboard=a.getSystemService(android.content.ClipboardManager.class);
            if (clipboard!=null) {
                clipboard.setPrimaryClip(android.content.ClipData.newPlainText("4Motion",
                        "Spurfalke · 4Motion · ungeprüfte Messwertzuordnung\n"+report.getText()));
                state.setText("Bericht kopiert");
            }
        });
        copy.setVisibility(android.view.View.GONE);
        ui.add(box,copy);ui.add(box,report);
        ui.add(box,ui.text("Messwertquellen · OBDb Golf, Tiguan und Audi S3 · CC BY-SA 4.0 · github.com/OBDb",12,DriveUi.MUTED));
        AlertDialog dialog=new DriveDialog(a).setTitle("4Motion · Diagnose").setView(ui.scroll(box)).setNegativeButton("Schließen",null).create();
        Session[] local=new Session[1];
        android.view.View.OnClickListener start=v->{
            if (!a.settingsAllowed()) return;
            ObdClient.Snapshot data=ObdClient.latest;
            if (data==null || SystemClock.elapsedRealtime()-data.time>15000 || !data.adapter.equals(store.obdMac())) {
                state.setText("OBD verbinden und Zündung einschalten.");return;
            }
            Session s=new Session(store,v==series);
            if (!active.compareAndSet(null,s)) {state.setText("Abfrage läuft bereits.");return;}
            local[0]=s;
            once.setEnabled(false);series.setEnabled(false);date.setEnabled(false);
            report.setText("");copy.setVisibility(android.view.View.GONE);
            state.post(new Runnable(){
                public void run(){
                    if (!dialog.isShowing() || local[0]!=s) return;
                    long elapsed=SystemClock.elapsedRealtime()-s.start;
                    if (!s.done && elapsed>(s.series?67000:27000)) {
                        active.compareAndSet(s,null);
                        if (s.report.startsWith("Warte")) s.report="Keine aktuellen Daten vom Adapter.";
                        state.setText("Zeitüberschreitung · Ergebnis unvollständig");
                    } else if (!s.done) {
                        state.setText("Lese Daten · "+elapsed/1000+" s");
                        state.postDelayed(this,500);return;
                    } else state.setText("Abfrage beendet");
                    report.setText(s.report);
                    copy.setVisibility(android.view.View.VISIBLE);
                    once.setEnabled(true);series.setEnabled(true);date.setEnabled(true);
                }
            });
        };
        once.setOnClickListener(start);series.setOnClickListener(start);
        dialog.setOnDismissListener(d->active.compareAndSet(local[0],null));
        dialog.show();
    }
}
