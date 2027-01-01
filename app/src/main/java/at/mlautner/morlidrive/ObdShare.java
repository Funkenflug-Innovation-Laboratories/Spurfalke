package at.mlautner.morlidrive;

import android.bluetooth.*;
import android.os.SystemClock;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import org.json.*;

/** Read-only car display protocol. No commands, credentials or vehicle identifiers on the wire. */
final class ObdShare {
    static final int SLOTS=6, MAX_BYTES=4096, MAP_BYTES=48*1024;
    static final int HD_BYTES=DisplayMap.MAX_HD*4/3+MAX_BYTES;
    static UUID uuid(int slot){
        if(slot<0 || slot>=SLOTS)throw new IllegalArgumentException("slot");
        return UUID.fromString("72d28075-a563-437c-9a03-12fe03c7bb3"+(slot+1));
    }

    private static double fresh(ObdClient.Snapshot data,int pid,long now){
        Long at=data.times.get(pid);
        return at!=null && now>=at && now-at<=3000?data.get(pid):Double.NaN;
    }
    private static void put(JSONObject json,String key,double value)throws JSONException{
        if(Double.isFinite(value))json.put(key,Math.round(value*1000)/1000d);
    }
    static final String OFFLINE="{\"v\":1,\"online\":false}";
    static String encode(ObdClient.Snapshot data,long now){
        return encode(data,now,null);
    }
    static String encode(ObdClient.Snapshot data,long now,Cockpit97 cockpit){
        if(data==null || now<data.time || now-data.time>3000)return OFFLINE;
        try{
            JSONObject j=new JSONObject();
            double speed=fresh(data,13,now);
            put(j,"kmh",speed);
            put(j,"rpm",fresh(data,12,now));
            put(j,"coolantC",fresh(data,5,now));
            put(j,"volts",fresh(data,0x42,now));
            put(j,"loadPct",fresh(data,4,now));
            put(j,"airGps",fresh(data,0x10,now));
            if(j.length()==0)return OFFLINE;
            put(j,"boostBar",data.boostBar());
            put(j,"oilC",data.display(0x5C));
            double tank=data.display(0x2F),range=data.rangeKm();
            put(j,"tankPct",tank);
            put(j,"rangeKm",range);
            if(cockpit!=null){
                TankComparison second=cockpit.compareTank(data);
                if(second!=null && second.live)put(j,"tankTestPct",second.percent);
                if(!Double.isFinite(tank)){
                    tank=cockpit.estimate();
                    put(j,"tankEstimatePct",tank);
                }
                if(!Double.isFinite(range))put(j,"rangeEstimateKm",cockpit.estimatedRange(tank));
            }
            if(data.fresh(0x8B)){
                int dpf=Regeneration.state(data.raw.get(0x8B),Regeneration.DPF);
                if(dpf>=0)j.put("dpf",dpf==Regeneration.ACTIVE);
            }
            ObdFuel.Reading r=data.fuelReading();
            if(r.best>=0){
                put(j,"lph",r.selected());
                j.put("estimated",r.best!=0);
                if(speed>=5)put(j,"l100",100*r.selected()/speed);
                String[] keys={"directLph","massLph","airLph","injectionLph"};
                for(int i=0;i<keys.length;i++)put(j,keys[i],r.flow[i]);
            }
            return j.put("v",1).put("online",true).toString();
        }catch(JSONException invalid){return OFFLINE;}
    }

    static JSONObject read(InputStream input)throws IOException{
        return read(input,false);
    }
    static JSONObject read(InputStream input,boolean hd)throws IOException{
        ByteArrayOutputStream bytes=new ByteArrayOutputStream();
        int limit=hd?HD_BYTES:MAP_BYTES;
        for(int i=0;i<=limit;i++){
            int b=input.read();
            if(b<0)throw new EOFException();
            if(b=='\n'){
                try{
                    JSONObject j=new JSONObject(bytes.toString("UTF-8"));
                    if(!Integer.valueOf(1).equals(j.opt("v")) || !(j.opt("online") instanceof Boolean))
                        throw new IOException("Unbekanntes Datenformat");
                    if(i>MAX_BYTES && !(j.opt("mapJpeg") instanceof String))throw new IOException("Datenzeile zu lang");
                    return j;
                }catch(JSONException invalid){throw new IOException(invalid);}
            }
            bytes.write(b);
        }
        throw new IOException("Datenzeile zu lang");
    }

    // Grants only live for the current drive service, vehicle and adapter.
    // All changes to the slots and publish() run on Android's main thread.
    private static final Sender[] senders=new Sender[SLOTS];
    static String status(int slot){
        Sender s=senders[slot];
        return s==null?"Aus":s.displayName+"\n"+s.status;
    }
    static boolean active(int slot){return senders[slot]!=null;}
    static boolean mapEnabled(int slot){return active(slot) && senders[slot].map!=null;}
    static void setMap(int slot,boolean enabled){
        Sender s=senders[slot];
        if(s!=null)s.map=enabled?new DisplayMap():null;
    }
    static void captureMap(DriveMap view){
        if(!sharing())return;
        long now=SystemClock.elapsedRealtime();
        if(!DisplayMap.due(now))return;
        DisplayMap[] recipients=null;
        for(Sender s:senders)if(s!=null && s.map!=null && s.client!=null){
            if(recipients==null)recipients=new DisplayMap[SLOTS];
            recipients[s.slot]=s.map;
        }
        if(recipients!=null)DisplayMap.capture(view,recipients,now);
    }
    static String withMap(String json,DisplayMap.Frame map,DisplayMap.Frame sent){
        // "online" only describes the vehicle. A map has its own opt-in and lifetime.
        if(map==null)return json;
        return json.substring(0,json.length()-1)+",\"mapLive\":true"+
                (map==sent?"":",\"mapJpeg\":\""+map.jpeg+"\"")+"}";
    }
    // A display may select one image shape after the sender offers it. No vehicle
    // commands or changes to the grant are accepted on this connection.
    static int displayFormat(int value){
        return value==DisplayMap.PORTRAIT || value==DisplayMap.LANDSCAPE?value:DisplayMap.STANDARD;
    }
    static boolean sharing(){
        for(Sender s:senders)if(s!=null)return true;
        return false;
    }
    static void stop(int slot){
        Sender s=senders[slot];
        senders[slot]=null;
        if(s!=null)s.cancel();
    }
    static void stopAll(){for(int i=0;i<SLOTS;i++)stop(i);}
    static boolean grant(BluetoothAdapter bt,int slot,BluetoothDevice peer,long vehicle,String adapter){
        if(!DriveService.running || adapter.equalsIgnoreCase(peer.getAddress())
                || peer.getBondState()!=BluetoothDevice.BOND_BONDED)return false;
        for(Sender s:senders)if(s!=null && s.peer.equals(peer))return false;
        stop(slot);
        Sender s=new Sender(bt,slot,peer,vehicle,adapter);
        senders[slot]=s;
        s.start();
        return true;
    }
    static void publish(long vehicle,String adapter,ObdClient.Snapshot data,long now,Cockpit97 cockpit){
        String packet=null;
        for(int i=0;i<SLOTS;i++){
            Sender s=senders[i];
            if(s==null)continue;
            if(s.vehicle!=vehicle || !s.adapter.equals(adapter) || !s.bonded()){
                stop(i);
                continue;
            }
            if(packet==null)packet=encode(!adapter.isEmpty() && data!=null && adapter.equals(data.adapter)?data:null,now,cockpit);
            s.frame=packet;
            s.published=now;
        }
    }

    private static void close(Closeable c){
        if(c!=null)try{c.close();}catch(IOException ignored){}
    }
    static boolean allowed(String granted,String actual,boolean bonded){
        return bonded && granted!=null && !granted.isEmpty() && granted.equalsIgnoreCase(actual);
    }
    // Each display has its own secure RFCOMM channel and writer. A slow
    // display can never hold up the adapter socket or the other displays.
    private static final class Sender extends Thread {
        final BluetoothAdapter bt;
        final BluetoothDevice peer;
        final int slot;
        final long vehicle;
        final String adapter,displayName;
        volatile String status="Startet …",frame=OFFLINE;
        volatile long published;
        volatile BluetoothServerSocket listener;
        volatile BluetoothSocket client;
        volatile DisplayMap map;
        volatile boolean stopped;
        Sender(BluetoothAdapter bt,int slot,BluetoothDevice peer,long vehicle,String adapter){
            super("OBD-Display-"+(slot+1));
            this.bt=bt;this.slot=slot;this.peer=peer;this.vehicle=vehicle;this.adapter=adapter;
            String name=peer.getName();
            displayName=(name==null?"Bluetooth-Gerät":name)+" · "+peer.getAddress().substring(12);
        }
        boolean bonded(){
            try{return bt.isEnabled() && peer.getBondState()==BluetoothDevice.BOND_BONDED;}
            catch(SecurityException denied){return false;}
        }
        void cancel(){
            stopped=true;
            map=null;
            interrupt();
            close(listener);
            close(client);
        }
        public void run(){
            while(!stopped){
                try{
                    listener=bt.listenUsingRfcommWithServiceRecord("Spurfalke "+(slot+1),uuid(slot));
                    if(stopped)return;
                    status="Wartet auf Display";
                    client=listener.accept();
                    close(listener);listener=null;
                    if(stopped)return;
                    if(!allowed(peer.getAddress(),client.getRemoteDevice().getAddress(),bonded()))continue;
                    OutputStream out=client.getOutputStream();
                    InputStream capabilities=client.getInputStream();
                    int format=DisplayMap.STANDARD;
                    boolean offered=false,answered=false;
                    DisplayMap.Frame sent=null;
                    while(!stopped && bonded()){
                        long now=SystemClock.elapsedRealtime();
                        long tick=published;
                        boolean active=tick>0 && now>=tick && now-tick<=3000;
                        String json=active?frame:OFFLINE;
                        DisplayMap grant=map;
                        if(offered && !answered && capabilities.available()>0){
                            format=displayFormat(capabilities.read());
                            answered=true;
                        }
                        boolean mapOnly=grant!=null && active && OFFLINE.equals(json);
                        if(grant!=null)grant.requested=mapOnly?format:DisplayMap.STANDARD;
                        DisplayMap.Frame image=grant==null || !active?null:grant.current(now);
                        if(image!=null && image.format!=DisplayMap.STANDARD && image.format!=format)image=null;
                        if(mapOnly && !offered){
                            json="{\"v\":1,\"online\":false,\"mapHd\":true}";
                            offered=true;
                        }
                        String payload=withMap(json,image,sent);
                        if(stopped)return;
                        if(grant!=map)continue;
                        out.write((payload+"\n").getBytes(StandardCharsets.UTF_8));
                        out.flush();
                        sent=image;
                        status=active && !OFFLINE.equals(frame)?"Verbunden · sendet":image!=null?"Verbunden · sendet Karte":
                                grant!=null?"Verbunden · wartet auf Karte":"Verbunden · wartet auf OBD";
                        Thread.sleep(1000);
                    }
                }catch(InterruptedException end){return;}
                catch(IOException | SecurityException lost){status="Verbindung unterbrochen";}
                finally{close(listener);close(client);listener=null;client=null;}
                if(!stopped)try{Thread.sleep(1500);}catch(InterruptedException end){return;}
            }
        }
    }

    private static volatile long lastReceived=-1;
    static boolean receiving(long now){
        long last=lastReceived;
        return last>=0 && now>=last && now-last<=3500;
    }
    static final class Receiver extends Thread {
        final BluetoothDevice host;
        final int slot;
        final int format;
        volatile BluetoothSocket socket;
        volatile boolean stopped;
        volatile long last,deadline;
        volatile String status="Verbinde …";
        volatile JSONObject data;
        private volatile android.graphics.Bitmap picture;
        private volatile long pictureAt;
        private boolean connected(long now){
            return !stopped && now>=last && now-last<=3500;
        }
        android.graphics.Bitmap map(long now){
            return connected(now) && now>=pictureAt && now-pictureAt<=DisplayMap.EXPIRY_MS?picture:null;
        }
        void receive(JSONObject incoming,long now){
            boolean live=incoming.optBoolean("online");
            Object jpeg=incoming.remove("mapJpeg");
            if(!Boolean.TRUE.equals(incoming.opt("mapLive")))picture=null;
            else if(jpeg!=null){
                picture=jpeg instanceof String?DisplayMap.decode((String)jpeg,format):null;
                pictureAt=now;
            }else if(!connected(now))picture=null;
            data=live?incoming:null;
            last=now;
        }
        Receiver(BluetoothDevice host,int slot){
            this(host,slot,DisplayMap.STANDARD);
        }
        Receiver(BluetoothDevice host,int slot,int format){
            super("OBD-Empfang");
            this.host=host;this.slot=slot;this.format=displayFormat(format);
        }
        void cancel(){stopped=true;interrupt();close(socket);}
        JSONObject current(long now){
            if(deadline>0 && now>deadline)close(socket);
            return connected(now)?data:null;
        }
        public void run(){
            while(!stopped){
                try{
                    status="Verbinde …";
                    if(host.getBondState()!=BluetoothDevice.BOND_BONDED)throw new IOException();
                    socket=host.createRfcommSocketToServiceRecord(uuid(slot));
                    if(stopped)return;
                    deadline=SystemClock.elapsedRealtime()+12000;
                    socket.connect();
                    InputStream in=new BufferedInputStream(socket.getInputStream());
                    boolean hd=false;
                    while(!stopped){
                        deadline=SystemClock.elapsedRealtime()+6000;
                        JSONObject incoming=read(in,hd);
                        if(!hd && format!=DisplayMap.STANDARD && Boolean.TRUE.equals(incoming.opt("mapHd"))){
                            OutputStream reply=socket.getOutputStream();
                            reply.write(format);
                            reply.flush();
                            hd=true;
                        }
                        receive(incoming,SystemClock.elapsedRealtime());
                        lastReceived=last;
                        status=data==null?"Verbunden · wartet auf OBD":"Live";
                    }
                }catch(IOException | SecurityException lost){
                    status="Keine Verbindung · prüfe Freigabe und Platz";
                }finally{
                    deadline=0;data=null;picture=null;
                    close(socket);socket=null;
                }
                if(!stopped)try{Thread.sleep(4000);}catch(InterruptedException end){return;}
            }
        }
    }
}
