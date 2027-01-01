package at.mlautner.morlidrive;

import android.Manifest;
import android.app.Activity;
import android.bluetooth.*;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.*;
import android.provider.Settings;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.json.JSONObject;
import static at.mlautner.morlidrive.DriveUi.*;

/** Separate passenger screen. Received data never enters the local trip recorder. */
public final class ObdShareActivity extends Activity {
    private DriveUi ui;
    private Store store;
    private BluetoothAdapter bt;
    private BluetoothDevice host;
    private int slot;
    private ObdShare.Receiver receiver;
    private final Handler timer=new Handler(Looper.getMainLooper());
    private final TextView[] channels=new TextView[ObdShare.SLOTS];
    private TextView connection,tankTest;
    private ImageView map;
    private TextView credit;
    private FrameLayout content;
    private ScrollView dashboard;
    private PassengerMap fullscreen;
    private boolean sendMapOnly;
    private android.graphics.Bitmap shown;
    private final Map<String,TextView> fields=new LinkedHashMap<>();

    @Override public void onCreate(Bundle state){
        super.onCreate(state);
        ui=new DriveUi(this);
        store=new Store(this);
        BluetoothManager manager=getSystemService(BluetoothManager.class);
        bt=manager==null?null:manager.getAdapter();
        if(state!=null && bt!=null && permitted() && state.containsKey("host")){
            host=bt.getRemoteDevice(state.getString("host"));
            slot=state.getInt("slot");
        }
    }
    @Override protected void onSaveInstanceState(Bundle state){
        if(host!=null){
            state.putString("host",host.getAddress());
            state.putInt("slot",slot);
        }
        super.onSaveInstanceState(state);
    }
    @Override protected void onResume(){
        super.onResume();
        DashAuto.resume(this);
        if(host!=null && ready() && store.obdMac().isEmpty())display();
        else menu();
    }
    @Override protected void onPause(){
        DashAuto.pause(this);
        stopReceiver();
        super.onPause();
    }
    @Override protected void onDestroy(){
        store.close();
        super.onDestroy();
    }
    private void stopReceiver(){
        timer.removeCallbacksAndMessages(null);
        if(receiver!=null)receiver.cancel();
        receiver=null;
        if(map!=null)map.setImageDrawable(null);
        if(fullscreen!=null)fullscreen.clear();
        fullscreen=null;
        shown=null;map=null;credit=null;
        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
    }
    private boolean permitted(){
        return Build.VERSION.SDK_INT<31 || checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT)
                ==PackageManager.PERMISSION_GRANTED;
    }
    private boolean ready(){
        try{return bt!=null && permitted() && bt.isEnabled();}
        catch(SecurityException e){return false;}
    }
    private void notice(String text){Toast.makeText(this,text,Toast.LENGTH_LONG).show();}
    private LinearLayout page(String title){
        LinearLayout body=ui.column();
        ui.add(body,ui.title(title,24,TEXT));
        ScrollView scroll=ui.scroll(body);
        scroll.setBackground(ui.look.backdrop());
        scroll.setOnApplyWindowInsetsListener((v,insets)->{
            v.setPadding(ui.dp(16)+insets.getSystemWindowInsetLeft(),ui.dp(12)+insets.getSystemWindowInsetTop(),
                    ui.dp(16)+insets.getSystemWindowInsetRight(),ui.dp(12)+insets.getSystemWindowInsetBottom());
            return insets;
        });
        content=new FrameLayout(this);
        dashboard=scroll;
        content.addView(scroll,-1,-1);
        setContentView(content);
        return body;
    }
    private void menu(){
        stopReceiver();
        host=null;
        Arrays.fill(channels,null);
        LinearLayout body=page("OBD teilen und Zweitdisplay");
        boolean local=!store.obdMac().isEmpty();
        boolean sending=local || sendMapOnly || ObdShare.sharing();
        LinearLayout how=ui.card(body,sending?"Dieses Gerät sendet auf Wunsch":"Dieses Gerät als Zweitdisplay",BLUE);
        ui.add(how,ui.text("Kopple die Handys per Bluetooth und wähle auf beiden denselben Platz. Für die Karte reicht GPS am vorderen Handy. Nur Fahrzeugwerte brauchen OBD.",15,TEXT));
        if(bt==null)ui.add(how,ui.text("Bluetooth ist hier nicht verfügbar.",15,AMBER));
        else{
            if(!permitted())ui.action(how,"Geräte in der Nähe erlauben",GREEN,
                    ()->requestPermissions(new String[]{Manifest.permission.BLUETOOTH_CONNECT},41));
            else if(!ready())ui.add(how,ui.text("Schalte Bluetooth in Android ein.",15,AMBER));
            ui.action(how,"Bluetooth-Einstellungen",BLUE,()->startActivity(new Intent(Settings.ACTION_BLUETOOTH_SETTINGS)));
        }
        if(sending){
            LinearLayout send=ui.card(body,"Freigabe für Bildschirme",GREEN);
            ui.add(send,ui.text("Gilt für das gewählte Gerät und dessen Apps bis zum Widerruf, Fahrzeugwechsel oder Ende des Fahrdienstes.",14,MUTED));
            if(!DriveService.running)ui.add(send,ui.text("Starte zuerst den Fahrdienst im Cockpit.",15,AMBER));
            for(int i=0;i<channels.length;i++){
                final int n=i;
                channels[i]=ui.text("",15,TEXT);
                ui.add(send,channels[i]);
                if(ObdShare.active(i)){
                    if(ObdShare.mapEnabled(i))ui.action(send,"Karte ausschalten · Platz "+(i+1),AMBER,()->{ObdShare.setMap(n,false);menu();});
                    else ui.action(send,"Karte teilen · Platz "+(i+1),BLUE,()->confirmMap(n));
                    ui.action(send,"Platz "+(i+1)+" sperren",RED,()->{ObdShare.stop(n);menu();});
                }
                else if(ready() && DriveService.running)
                    ui.action(send,(local?"Platz ":"Karte auf Platz ")+(i+1)+" freigeben",BLUE,()->choose(n,true));
            }
            if(ObdShare.sharing())ui.action(send,"Alle Freigaben beenden",RED,()->{ObdShare.stopAll();menu();});
            if(local)ui.add(body,ui.text("Für den Empfang zuerst den eigenen OBD-Adapter in Spurfalke deaktivieren.",14,MUTED));
            else if(!ObdShare.sharing())ui.action(body,"Als Zweitdisplay verwenden",BLUE,()->{sendMapOnly=false;menu();});
            updateChannels.run();
        }else{
            if(ready())ui.action(how,"Sender auswählen",GREEN,()->choose(0,false));
            ui.add(how,ui.text("Am vorderen Handy unter Einstellungen → OBD und Sensoren → OBD teilen und Zweitdisplay einen Platz für dieses Gerät freigeben.",14,MUTED));
            ui.action(body,"Eigene Karte ohne OBD senden",BLUE,()->{sendMapOnly=true;menu();});
        }
        ui.action(body,"Dashcam und Aufnahmen",ACCENT,()->DashcamActivity.open(this));
        ui.action(body,"Bluetooth-API anzeigen",VIOLET,this::api);
        ui.action(body,"Zurück",MUTED,this::finish);
    }
    private final Runnable updateChannels=new Runnable(){
        public void run(){
            for(int i=0;i<channels.length;i++)if(channels[i]!=null)
                DriveUi.updateText(channels[i],"Platz "+(i+1)+"   ·   "+ObdShare.status(i));
            timer.postDelayed(this,1000);
        }
    };
    private void api(){
        LinearLayout body=ui.column();
        ui.add(body,ui.text("Bluetooth Classic · RFCOMM · JSON v1\nEine UTF-8-Zeile pro Sekunde, Abschluss LF. Nur Lesezugriff. Keine FIN oder GPS-Koordinaten. Ein separat freigegebenes Kartenbild kann den Standort zeigen.",15,TEXT));
        for(int i=0;i<ObdShare.SLOTS;i++){
            ui.add(body,ui.title("Platz "+(i+1),15,BLUE));
            TextView id=ui.text(ObdShare.uuid(i).toString(),14,TEXT);
            id.setTextIsSelectable(true);
            ui.add(body,id);
        }
        ui.add(body,ui.text("Bei online = false nur Fahrzeugwerte leeren. tankPct und rangeKm stammen vom Auto. tankEstimatePct und rangeEstimateKm sind Schätzungen. mapLive gilt auch ohne OBD. mapJpeg enthält das Bild als Base64. Ohne mapLive das Bild sofort löschen.",14,MUTED));
        new DriveDialog(this).setTitle("Bluetooth-API").setView(ui.scroll(body)).setNegativeButton("Zurück",null).show();
    }
    private String label(BluetoothDevice d){
        String name=d.getName();
        return (name==null?"Bluetooth-Gerät":name)+" · "+d.getAddress().substring(12);
    }
    private static String[] places(){
        String[] result=new String[ObdShare.SLOTS];
        for(int i=0;i<result.length;i++)result[i]="Platz "+(i+1);
        return result;
    }
    private void choose(int index,boolean send){
        if(!ready()){menu();return;}
        try{
            List<BluetoothDevice> devices=new ArrayList<>();
            List<String> names=new ArrayList<>();
            for(BluetoothDevice device:bt.getBondedDevices()){
                if(device.getType()==BluetoothDevice.DEVICE_TYPE_LE || device.getAddress().equalsIgnoreCase(store.obdMac())
                        || "Android-Vlink".equalsIgnoreCase(device.getName()))continue;
                devices.add(device);
                names.add(label(device));
            }
            if(devices.isEmpty()){notice("Zuerst die beiden Geräte unter Bluetooth koppeln.");return;}
            new DriveDialog(this).setTitle(send?"Empfänger für Platz "+(index+1):"Sendendes Handy")
                    .setItems(names.toArray(new String[0]),(dialog,i)->{
                        BluetoothDevice device=devices.get(i);
                        if(send)confirm(index,device,names.get(i));
                        else new DriveDialog(this).setTitle("Am Sender freigegebener Platz")
                            .setItems(places(),(pick,n)->{
                                if(!ready() || !store.obdMac().isEmpty()){menu();return;}
                                host=device;slot=n;display();
                            }).setNegativeButton("Zurück",null).show();
                    }).setNegativeButton("Zurück",null).show();
        }catch(SecurityException denied){menu();}
    }
    private void confirm(int index,BluetoothDevice peer,String name){
        String adapter=store.obdMac();
        boolean onlyMap=adapter.isEmpty();
        new DriveDialog(this).setTitle((onlyMap?"Karte auf Platz ":"Platz ")+(index+1)+" freigeben?")
                .setMessage(name+(onlyMap?" und Apps auf diesem Gerät können deinen Kartenausschnitt mit Standort, Route und Markierungen sehen. Fahrzeugwerte sind aus.":
                        " und Apps auf diesem Gerät können Tempo, Motordaten und Verbrauch per Bluetooth lesen. Keine GPS-Daten, FIN oder Fahrzeugbefehle."))
                .setNegativeButton("Abbrechen",null).setPositiveButton("Freigeben",(d,i)->{
                    try{
                        if(NavTools.locked(this)){notice("Bitte im Stand freigeben.");return;}
                        if(!ready() || !adapter.equals(store.obdMac()) || !ObdShare.grant(bt,index,peer,store.activeVehicle(),adapter))
                            notice("Fahrdienst, Kopplung und bereits belegte Plätze prüfen.");
                        else if(onlyMap)ObdShare.setMap(index,true);
                    }catch(SecurityException denied){notice("Bluetooth-Berechtigung fehlt.");}
                    menu();
                }).show();
    }
    private void confirmMap(int index){
        new DriveDialog(this).setTitle("Karte auf Platz "+(index+1)+" teilen?")
                .setMessage(ObdShare.status(index)+"\n\nDieses Gerät und seine Apps können deinen Kartenausschnitt mit Standort, Route und Markierungen auch ohne OBD sehen. Die Freigabe endet mit dem Platz. Du kannst sie jederzeit einzeln ausschalten.")
                .setNegativeButton("Abbrechen",null).setPositiveButton("Karte teilen",(d,i)->{
                    if(NavTools.locked(this)){notice("Bitte im Stand freigeben.");return;}
                    if(ready() && ObdShare.active(index))ObdShare.setMap(index,true);
                    menu();
                }).show();
    }
    private void display(){
        stopReceiver();
        fields.clear();
        LinearLayout body=page("Zweitdisplay  ·  Platz "+(slot+1));
        connection=ui.title("Verbinde …",16,AMBER);
        ui.add(body,connection);
        map=new ImageView(this);
        map.setContentDescription("Kartenausschnitt vom Sender");
        map.setScaleType(ImageView.ScaleType.FIT_CENTER);
        map.setBackground(ui.panel(SURFACE,20,0));
        map.setClipToOutline(true);
        map.setVisibility(View.GONE);
        body.addView(map,-1,ui.dp(208));
        credit=ui.text("© OpenStreetMap-Mitwirkende · ODbL",11,MUTED);
        credit.setGravity(Gravity.CENTER);
        credit.setVisibility(View.GONE);
        ui.add(body,credit);
        fullscreen=new PassengerMap(this,ui,slot,this::menu);
        content.addView(fullscreen,-1,-1);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        boolean wide=getResources().getConfiguration().screenWidthDp>=600;
        String[] keys={"kmh","rpm","tankPct","rangeKm","lph","l100","coolantC","oilC","boostBar","volts","loadPct","airGps","dpf"};
        String[] titles={"Tempo · km/h","Drehzahl · U/min","Tank · %","Reichweite · km","Verbrauch · l/h","l/100 km","Kühlmittel · °C","Öl · °C",
                "Ladedruck · bar","Spannung · V","Motorlast · %","Luft · g/s","DPF-Reinigung"};
        LinearLayout row=null;
        int cols=wide?4:2;
        for(int i=0;i<keys.length;i++){
            if(i%cols==0){row=ui.row();ui.add(body,row);}
            LinearLayout cell=ui.column();
            cell.setBackground(ui.panel(SURFACE,18,0));
            cell.setPadding(ui.dp(10),ui.dp(10),ui.dp(10),ui.dp(10));
            LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(0,-2,1);
            lp.setMargins(ui.dp(3),0,ui.dp(3),0);
            row.addView(cell,lp);
            cell.addView(ui.text(titles[i],13,MUTED));
            TextView value=ui.title("–",i<2?32:23,i<2?ACCENT:TEXT);
            cell.addView(value);
            if("tankPct".equals(keys[i])){
                tankTest=ui.title("",14,AMBER);
                tankTest.setVisibility(View.GONE);
                cell.addView(tankTest);
            }
            fields.put(keys[i],value);
        }
        ui.add(body,ui.text("≈ geschätzt   ·   – kein aktueller Wert",14,MUTED));
        ui.action(body,"Verbindung beenden",BLUE,this::menu);
        boolean landscape=getResources().getConfiguration().orientation==android.content.res.Configuration.ORIENTATION_LANDSCAPE;
        receiver=new ObdShare.Receiver(host,slot,landscape?DisplayMap.LANDSCAPE:DisplayMap.PORTRAIT);
        receiver.start();
        refresh.run();
    }
    static String value(JSONObject packet,String key){
        if(packet==null || !packet.optBoolean("online"))return "–";
        Object raw=packet.opt(key);
        boolean tank="tankPct".equals(key),range="rangeKm".equals(key);
        boolean estimated=raw==null && (tank || range);
        if(estimated)raw=packet.opt(tank?"tankEstimatePct":"rangeEstimateKm");
        if("dpf".equals(key) && raw instanceof Boolean)return (Boolean)raw?"Aktiv":"Inaktiv";
        if(!(raw instanceof Number))return "–";
        double n=((Number)raw).doubleValue();
        if(!Double.isFinite(n) || Math.abs(n)>100000)return "–";
        if((tank || "tankTestPct".equals(key)) && (n<0 || n>100) || range && n<0)return "–";
        if("tankTestPct".equals(key))return Garage.fmt("VW-Test %.1f %%",n);
        if(tank && estimated && packet.has("tankTestPct"))return Garage.fmt("≈ %.1f",n);
        boolean flow="lph".equals(key) || "l100".equals(key);
        boolean decimals=flow || "boostBar".equals(key) || "volts".equals(key) || "airGps".equals(key);
        return (estimated || flow && packet.optBoolean("estimated")?"≈ ":"")+String.format(Locale.GERMANY,decimals?"%.2f":"%.0f",n);
    }
    private final Runnable refresh=new Runnable(){
        public void run(){
            if(receiver==null)return;
            long now=SystemClock.elapsedRealtime();
            JSONObject data=receiver.current(now);
            android.graphics.Bitmap picture=receiver.map(now);
            boolean onlyMap=picture!=null && data==null;
            if(picture!=shown || onlyMap!=(fullscreen.getVisibility()==View.VISIBLE)){
                shown=picture;
                dashboard.setVisibility(onlyMap?View.GONE:View.VISIBLE);
                if(onlyMap)fullscreen.show(picture);
                else fullscreen.clear();
                map.setImageBitmap(onlyMap?null:picture);
                map.setVisibility(picture==null || onlyMap?View.GONE:View.VISIBLE);
                credit.setVisibility(map.getVisibility());
            }
            String state=receiver.status;
            DriveUi.updateText(connection,data==null && "Live".equals(state)?"Warte auf aktuelle Daten":state);
            connection.setTextColor(data==null && picture==null?AMBER:GREEN);
            String test=value(data,"tankTestPct");
            tankTest.setVisibility("–".equals(test)?View.GONE:View.VISIBLE);
            DriveUi.updateText(tankTest,test);
            for(Map.Entry<String,TextView> e:fields.entrySet())DriveUi.updateText(e.getValue(),value(data,e.getKey()));
            timer.postDelayed(this,500);
        }
    };
}
