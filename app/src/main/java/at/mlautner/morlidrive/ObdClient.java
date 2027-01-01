package at.mlautner.morlidrive;
import android.bluetooth.*;import android.content.*;import android.os.*;import java.io.*;import java.util.*;import java.util.concurrent.*;
/** Bluetooth Classic SPP; only paired adapters and fixed read-only commands. */
final class ObdClient implements AutoCloseable {
    volatile boolean recordExtra;
    private volatile VwCluster cluster;
    private volatile boolean golfTdi;
    private volatile long awdVehicle=-1;
    private final ChassisMonitor chassis=new ChassisMonitor();
    private long clusterRetry;
    void configureCluster(Store store){
        golfTdi=mac.equals(store.obdMac()) && VwCluster.golfTdi(store);
        awdVehicle=golfTdi?store.activeVehicle():-1;
        chassis.configure(store,awdVehicle);
        if(!"CAR".equals(BuildConfig.EDITION) || !mac.equals(store.obdMac()) ||
                !"1".equals(store.get(Cockpit97.key(store,"vwCluster"),"0"))){
            cluster=null;
            return;
        }
        long vehicle=store.activeVehicle();
        double capacity=Comfort.number(store.get(Cockpit97.key(store,"tank"),"0"));
        if(!(capacity>0 && capacity<=2000))capacity=0;
        VwCluster old=cluster;
        if(old==null || old.vehicle!=vehicle || old.capacity!=capacity || old.golfTdi!=golfTdi)
            cluster=new VwCluster(vehicle,capacity,golfTdi);
    }
    static volatile long exploreUntil,scanUntil,scannedAt;
    static volatile String diagnostic="";
    static volatile String status="OBD aus"; static volatile Snapshot latest; static volatile Set<Integer> supported=null; static volatile Set<Integer> requested=Collections.emptySet();
    private static final class Previous {
        final long at;
        final double value;
        Previous(long at,double value){this.at=at;this.value=value;}
    }
    static final class Snapshot {
        final String adapter;
        final long time;
        final Map<Integer,Double> values;
        final Map<Integer,Long> times;
        final Map<Integer,String> raw;
        final double lambdaMax;
        final boolean dieselEstimate;
        final String clusterStatus,tankStatus;
        private final Map<Integer,Previous> previous;
        private final VwCluster.Reading vwTank,vwOil,vwInjection,vwRange,vwProbe;
        final boolean golfTdi;
        Snapshot(Map<Integer,Double> v,Map<Integer,Long> t){this(v,t,"");}
        Snapshot(Map<Integer,Double> v,Map<Integer,Long> t,String mac){this(v,t,mac,Collections.emptyMap());}
        Snapshot(Map<Integer,Double> v,Map<Integer,Long> t,String mac,Map<Integer,String> hex){
            this(v,t,mac,hex,null);
        }
        Snapshot(Map<Integer,Double> v,Map<Integer,Long> t,String mac,Map<Integer,String> hex,VwCluster cluster){
            this(v,t,mac,hex,cluster,2,false,Collections.emptyMap(),cluster!=null && cluster.golfTdi);
        }
        private Snapshot(Map<Integer,Double> v,Map<Integer,Long> t,String mac,Map<Integer,String> hex,VwCluster cluster,
                         double lambdaMax,boolean inferDiesel,Map<Integer,Previous> earlier,boolean golfTdi){
            previous=new HashMap<>(earlier);
            this.lambdaMax=lambdaMax;
            clusterStatus=cluster==null?"":cluster.status();
            tankStatus=cluster==null?"":cluster.tankStatus();
            vwTank=cluster==null?null:cluster.tank;
            vwRange=cluster==null?null:cluster.range;
            vwProbe=cluster==null?null:cluster.tankProbe;
            vwOil=cluster==null?null:cluster.oil;
            this.golfTdi=golfTdi;
            vwInjection=cluster==null?null:cluster.injection;
            adapter=mac;
            time=SystemClock.elapsedRealtime();
            values=Collections.unmodifiableMap(new HashMap<>(v));
            times=Collections.unmodifiableMap(new HashMap<>(t));
            raw=Collections.unmodifiableMap(new HashMap<>(hex));
            dieselEstimate=inferDiesel && !values.containsKey(0x51) && fresh(1)
                    && ObdCodec.compressionIgnition(raw.get(1));
        }
        // GPS capture precedes delivery. A newer OBD response may have arrived
        // in between. Only use a real reading that already existed at the fix.
        double sampleAt(int pid,long fix){
            Long at=times.get(pid);
            if(at==null)return Double.NaN;
            if(at<=fix)return fix-at<=5000?values.getOrDefault(pid,Double.NaN):Double.NaN;
            Previous before=previous.get(pid);
            return before!=null && before.at<=fix && fix-before.at<=5000?before.value:Double.NaN;
        }
        private long sampleTime(int pid,long fix){
            Long at=times.get(pid);
            if(at!=null && at<=fix)return at;
            Previous before=previous.get(pid);
            return before!=null && before.at<=fix?before.at:-1;
        }
        double vwAt(long fix){
            return golfTdi && vwInjection!=null && fix>=vwInjection.at && fix-vwInjection.at<=3000?
                    vwInjection.value:Double.NaN;
        }
        double injectionFlow(long fix){
            double type=sampleAt(81,fix);
            if(!golfTdi || Double.isFinite(type) && type!=4)return Double.NaN;
            long rpmAt=sampleTime(12,fix),at=sampleTime(0xA2,fix);
            if(rpmAt<0 || fix-rpmAt>3000)return Double.NaN;
            double mg=sampleAt(0xA2,fix);
            if(!(mg>=0 && mg<=150) || at<0 || fix-at>3000 || Math.abs(rpmAt-at)>1500){
                mg=vwAt(fix);
                if(!Double.isFinite(mg) || Math.abs(rpmAt-vwInjection.at)>1500)return Double.NaN;
            }
            return ObdFuel.fromInjection(mg,sampleAt(12,fix));
        }
        // Standard PID 5E has priority. Keep estimates separate from reported PID values.
        ObdFuel.Reading fuelReading(){
            double direct=Double.isFinite(get(0x5E)) && recent(0x5E)?get(0x5E):Double.NaN;
            // A compression-ignition monitor permits a labelled diesel estimate
            // if the ECU does not advertise fuel type. Never synthesize PID 51.
            double type=get(0x51);
            if(!Double.isFinite(type) && (golfTdi || dieselEstimate && fresh(1)))type=4;
            if(type!=1 && type!=4)return new ObdFuel.Reading(direct,Double.NaN,Double.NaN);
            double density=type==1?745:832;
            double mass=get(0x9D);
            double fromMass=Double.isFinite(mass) && recent(0x9D)?ObdFuel.fromMass(mass,(int)type):Double.NaN;
            double air=get(0x10);
            double estimate=Double.NaN;
            // Measured front wide-band lambda only. Reject the clipped lean endpoint,
            // especially common on a diesel. Never substitute commanded lambda.
            if(air>0 && air<=200 && recent(0x10))for(int p:new int[]{0x24,0x34}){
                double lambda=get(p);
                if(lambda>=(type==4?0.9:0.5) && lambda<lambdaMax*0.9995 && recent(p)
                        && Math.abs(times.get(p)-times.get(0x10))<=1500){
                    estimate=3600*air/(density*(type==1?14.7:14.5)*lambda);
                    break;
                }
            }
            return new ObdFuel.Reading(direct,fromMass,estimate,type==4?injectionFlow(SystemClock.elapsedRealtime()):Double.NaN);
        }
        double litresPerHour(){return fuelReading().selected();}
        private boolean recent(int pid){return SystemClock.elapsedRealtime()-times.get(pid)<=3000;}
        double boostBar(){
            double map=get(0x0B),ambient=get(0x33);
            if(!(map>0 && ambient>0 && ambient<=120) || !recent(0x0B) ||
                    Math.abs(times.get(0x0B)-times.get(0x33))>6000)return Double.NaN;
            return (map-ambient)/100;
        }
        boolean estimatedFlow(){return fuelReading().best>0;}
        boolean stopped(){return SpeedDial.liveObd(this,SystemClock.elapsedRealtime())==0;}
        boolean fresh(int p){
            Long at=times.get(p);
            if(at==null)return false;
            long age=SystemClock.elapsedRealtime()-at;
            return age>=0 && age<=15000;
        }
        double get(int p){return fresh(p)?values.getOrDefault(p,Double.NaN):Double.NaN;}
        VwCluster.Reading alternative(int p){
            if(p==0xA2)return Double.isFinite(vwAt(SystemClock.elapsedRealtime())) && !Double.isFinite(get(p))?vwInjection:null;
            VwCluster.Reading r=p==0x2F?vwTank:p==0x5C?vwOil:null;
            return r!=null && r.fresh(SystemClock.elapsedRealtime()) && !Double.isFinite(get(p))?r:null;
        }
        int tankProbe(){
            return vwProbe!=null && vwProbe.fresh(SystemClock.elapsedRealtime())?(int)vwProbe.value:-1;
        }
        double rangeKm(){
            return vwRange!=null && vwRange.fresh(SystemClock.elapsedRealtime())?vwRange.value:Double.NaN;
        }
        double display(int p){
            if(p==0xA2 && !recentInjection(p))return vwAt(SystemClock.elapsedRealtime());
            VwCluster.Reading r=alternative(p);
            return r==null?get(p):r.value;
        }
        private boolean recentInjection(int pid){
            double mg=get(pid);
            return mg>=0 && mg<=150 && recent(pid);
        }
    }
    static String tankLabel(Snapshot data){
        double value=data==null?Double.NaN:data.display(0x2F);
        if(Double.isFinite(value))return Garage.fmt("%.0f %%",value)+(data.alternative(0x2F)==null?"":" · VW");
        return data==null?"OBD offline":"Kein Messwert";
    }
    static String tankInfo(Snapshot data){
        if(data==null)return "Kein aktueller Messwert vom Fahrzeug.";
        if(Double.isFinite(data.get(0x2F)))return "Vom Fahrzeug · "+tankLabel(data)+" · OBD 2F";
        VwCluster.Reading vw=data.alternative(0x2F);
        if(vw!=null)return "Vom Fahrzeug · "+Garage.fmt("%.0f %%",vw.value)+" · "+vw.label;
        return "Kein aktueller Tankwert über OBD 2F."+(data.tankStatus.isEmpty()?"":"\n"+data.tankStatus);
    }
    static boolean priority(int pid){return pid==0x2F || pid==0x5C || pid==0x5E || pid==0x9D || pid==0xA2;}
    static boolean pollPid(int pid,Set<Integer> reported,boolean probed){
        if(!ObdCodec.dataPid(pid))return false;
        if(reported==null)return ObdCodec.find(pid)!=null;
        return reported.contains(pid) || priority(pid) && !probed;
    }

    /** One discovery per socket. An ECU that is waking up can answer normal
     * reads before it answers the supported-PID query. */
    static final class Discovery {
        private int base,misses;
        private long retryAt;
        private final Set<Integer> detected=new HashSet<>();

        boolean due(long now){return base>=0 && now>=retryAt;}
        String command(){return String.format(Locale.US,"01%02X",base);}
        boolean accept(String response,long now){
            Set<Integer> page=ObdCodec.supportPage(response,base);
            if(page==null || (base==0 && page.isEmpty())){
                retryAt=now+1000L*retrySeconds(misses++);
                return false;
            }
            misses=0;
            for(int p:page)if(ObdCodec.dataPid(p))detected.add(p);
            base=base<0xE0 && page.contains(base+32)?base+32:-1;
            return true;
        }
        Set<Integer> signals(Set<Integer> known){
            Set<Integer> result=new HashSet<>(detected);
            if(known!=null)result.addAll(known);
            return result.isEmpty()?null:Collections.unmodifiableSet(result);
        }
    }

    private final Map<Integer,Long> timedOut=new HashMap<>();
    static final class Readings {
        final Map<Integer,Double> values=new HashMap<>();
        final Map<Integer,Long> times=new HashMap<>();
        final Map<Integer,String> raw=new HashMap<>();
        final Map<Integer,Long> retryAfter=new HashMap<>();
        private final Map<Integer,Integer> misses=new HashMap<>();
        private final Map<Integer,Previous> previous=new HashMap<>();
        private final ObdCodec.Ranges ranges=new ObdCodec.Ranges();
        boolean golfTdi;
        private boolean inferDiesel;
        Readings(){this(null);}
        Readings(Set<Integer> reported){configure(reported);}
        void configure(Set<Integer> reported){
            if(reported==null)return;
            inferDiesel=reported.contains(1) && !reported.contains(0x51);
            // Keep timestamps and already verified scales from this connection.
            // If a newly advertised scale is unknown, discard values decoded
            // using the default scale until the configuration PID is read.
            for(int pid:new int[]{0x4F,0x50}){
                if(!reported.contains(pid) || raw.containsKey(pid))continue;
                ranges.require(pid);
                retryAfter.remove(pid);
                for(int p:new ArrayList<>(raw.keySet()))
                    if(ObdCodec.Ranges.scalePid(p)==pid)forget(p);
            }
        }
        private void forget(int p){
            values.remove(p);times.remove(p);raw.remove(p);previous.remove(p);
        }
        Snapshot snapshot(String mac,VwCluster cluster){
            return new Snapshot(values,times,mac,raw,cluster,ranges.lambdaMax(),inferDiesel,previous,
                    golfTdi || cluster!=null && cluster.golfTdi);
        }

        boolean accept(int p,String response,long now){
            List<String> hex=ObdCodec.payloads(response,p);
            if(p==0x4F || p==0x50){
                if(!ranges.accept(p,hex)){
                    retryAfter.put(p,now+3000);
                    return false;
                }
                raw.put(p,String.join(" / ",hex));
                times.put(p,now);
                retryAfter.remove(p);
                return true;
            }
            double v=ranges.decode(hex,p);
            if(p==0xA2 && !(v>=0 && v<=150)){v=Double.NaN;hex=Collections.emptyList();}
            boolean slow=p==0x2F || p==0x5C;
            if(Double.isFinite(v) || !hex.isEmpty() && !slow){
                if(Double.isFinite(v) && values.containsKey(p))previous.put(p,new Previous(times.get(p),values.get(p)));
                else previous.remove(p);
                if(Double.isFinite(v))values.put(p,v);else values.remove(p);
                raw.put(p,String.join(" / ",hex));
                times.put(p,now);
                misses.remove(p);
                retryAfter.remove(p);
                return true;
            }
            if(priority(p)){
                int count=misses.getOrDefault(p,0)+1;
                misses.put(p,count);
                retryAfter.put(p,now+(count<=2?2500:30000));
                // Keep the original timestamp. A missed poll never makes an old value fresh.
                if(slow && hasRecent(p,now))return false;
            }
            forget(p);
            return false;
        }
        boolean hasRecent(int p,long now){
            Long at=times.get(p);
            return at!=null && now>=at && now-at<=15000 && values.containsKey(p);
        }
        boolean due(int p,long now){
            if(now<retryAfter.getOrDefault(p,0L))return false;
            Long at=times.get(p);
            if(at==null)return true;
            long interval;
            switch(p){
                case 0x4F:case 0x50: interval=10000;break;
                case 0x51: interval=3000;break;
                case 0x01:case 0x2F:case 0x5C:case 0x0F:case 0xA6:case 0x33: interval=3000;break;
                case 0x05:case 0x42:case 0x8B:interval=1800;break;
                default:interval=0;
            }
            return now-at>=interval;
        }
    }
    private final Context ctx;private final String mac;private volatile boolean closed;private volatile BluetoothSocket socket;private final ScheduledExecutorService timer=Executors.newSingleThreadScheduledExecutor();private final Thread thread;
    private final java.util.function.BiConsumer<Long,Double> speedListener;
    ObdClient(Context c,String m,java.util.function.BiConsumer<Long,Double> listener){speedListener=listener;ctx=c.getApplicationContext();mac=m;thread=new Thread(this::run,"OBD-SPP");thread.start();}
    private static volatile long manualUntil;
    static void testForFiveMinutes(){ manualUntil=SystemClock.elapsedRealtime()+300000L; }
    private boolean plugged;
    private long vinCooldown;
    private int vinRequest;
    private long nextBatteryCheck;
    private boolean powered(){
        Snapshot live=latest;
        if(live!=null && mac.equals(live.adapter) && live.get(12)>0)return true;
        if(DriveService.driving && (RouteOverlay.active!=null || DriveService.latest!=null && SystemClock.elapsedRealtime()-DriveService.latest.mono<15000))return true;if(SystemClock.elapsedRealtime()<manualUntil)return true;long now=SystemClock.elapsedRealtime();if(now<nextBatteryCheck)return plugged;Intent i=ctx.registerReceiver(null,new IntentFilter(Intent.ACTION_BATTERY_CHANGED));plugged=i!=null&&i.getIntExtra(BatteryManager.EXTRA_PLUGGED,0)!=0;nextBatteryCheck=now+3000;return plugged;}
    private void run(){int failures=0;while(!closed){String failure="OBD: Bluetooth prüfen";try{if (Build.VERSION.SDK_INT >= 31 && ctx.checkSelfPermission(android.Manifest.permission.BLUETOOTH_CONNECT) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
            status = "OBD: Bluetooth-Berechtigung fehlt";
            break;
        }
        if(!powered()){status="OBD: Ladekabel oder 5-Minuten-Test";latest=null;Thread.sleep(3000);continue;}BluetoothManager manager=(BluetoothManager)ctx.getSystemService(Context.BLUETOOTH_SERVICE);BluetoothAdapter a=manager.getAdapter();if(a==null||!a.isEnabled()){failure="OBD: Bluetooth aus";throw new IOException(failure);}BluetoothDevice d=a.getRemoteDevice(mac);if(d.getBondState()!=BluetoothDevice.BOND_BONDED){failure="OBD: Adapter nicht gekoppelt";throw new IOException(failure);}
        if(d.getType()==BluetoothDevice.DEVICE_TYPE_LE){status="OBD: Nur BLE, Classic erforderlich";break;}
        failure="OBD: Bluetooth Classic (SPP) fehlgeschlagen";
        status="OBD: Bluetooth verbindet …";BluetoothSocket s=d.createRfcommSocketToServiceRecord(UUID.fromString("00001101-0000-1000-8000-00805F9B34FB"));socket=s;if(closed){s.close();break;}ScheduledFuture<?> deadline=timer.schedule(()->quietClose(s),12,TimeUnit.SECONDS);try{s.connect();}finally{deadline.cancel(false);}
        status="Bluetooth verbunden – prüfe ELM327";
        failure="OBD: ELM327 antwortet nicht";
        InputStream in=s.getInputStream();OutputStream out=s.getOutputStream();for(String cmd:new String[]{"ATZ","ATE0","ATL0","ATS0","ATH0","ATSP0"})exchange(s,in,out,cmd,12000);
        status="Adapter antwortet – prüfe Fahrzeug";
        failure="Adapter verbunden · keine Antwort vom Fahrzeug";
            Discovery discovery=new Discovery();
            while(!closed && powered() && discovery.due(SystemClock.elapsedRealtime())){
                String reply=exchange(s,in,out,discovery.command(),discovery.base==0?18000:6000);
                if(!discovery.accept(reply,SystemClock.elapsedRealtime()))break;
            }
            if(closed)break;
            supported=discovery.signals(null);
            Readings readings=new Readings(supported);
            Map<Integer,Double> values=readings.values;
            Map<Integer,Long> times=readings.times;
            VwCluster current=null;
            int noData=0, cursor=0, vinAttempts=0;
            while(!closed&&powered()){
            int request=VehicleIdentity.request;
            if(vinRequest!=request){vinRequest=request;vinAttempts=0;vinCooldown=0;}
            if(VehicleIdentity.enabled(ctx) && vinAttempts<2 && SystemClock.elapsedRealtime()>=vinCooldown){
                // Even if the socket times out, leave room for normal polling after reconnect.
                vinCooldown=SystemClock.elapsedRealtime()+60000;
                vinAttempts++;
                VehicleIdentity.status="FIN wird abgefragt …";
                String vin=Telemetry.vin(exchange(s,in,out,"0902",6000));
                if(!closed && request==VehicleIdentity.request && VehicleIdentity.enabled(ctx)){
                    if(vin.isEmpty())VehicleIdentity.status="Keine gültige FIN vom Fahrzeug";
                    else{
                        vinAttempts=2;vinCooldown=0;
                        VehicleIdentity.pending=new VehicleIdentity(vin,mac);
                    }
                }
            }
            if(AwdPanel.busy())AwdPanel.poll(mac,awdVehicle,cmd->exchange(s,in,out,cmd,5000));
            else if(scanUntil<=SystemClock.elapsedRealtime())
                chassis.poll(cmd->exchange(s,in,out,cmd,3000),()->listenEsp(s,in,out));
            if(scanUntil>SystemClock.elapsedRealtime()){
                scanUntil=0;
                diagnostic=Faults.decode(exchange(s,in,out,"03",8000));
                scannedAt=SystemClock.elapsedRealtime();
            }
            readings.golfTdi=golfTdi;
            Set<Integer> poll=new LinkedHashSet<>();
            poll.add(0x0D);
            if(golfTdi || supported!=null && supported.contains(0xA2))poll.add(0xA2);
            poll.addAll(Arrays.asList(0x0C,0x4F,0x50,0x05,0x42,0x2F,0x5C,0x5E,0x04,0x0F,0x11));
            if(supported!=null && supported.contains(0xA6))poll.add(0xA6);
            if(supported!=null && supported.contains(0x0B) && supported.contains(0x33)){
                poll.add(0x0B);
                poll.add(0x33);
            }
            if(supported!=null){
                poll.add(supported.contains(0x51)?0x51:0x01);
                poll.add(0x9D);
                if(supported.contains(0x10) && (supported.contains(0x24) || supported.contains(0x34))){
                    poll.add(0x10);
                    poll.add(supported.contains(0x24)?0x24:0x34);
                }
            }
            poll.addAll(requested);
            if(recordExtra || SystemClock.elapsedRealtime()<exploreUntil){
                if(supported!=null && supported.contains(0x8B))poll.add(0x8B);
                cursor=LiveData.extend(poll,supported,cursor);
            }
            if(current!=cluster){
                current=cluster;
                if(current!=null)current.reconnect();
            }
            boolean got=false;
            for(int p:poll){
                if(closed||!powered())break;
                long now=SystemClock.elapsedRealtime();
                if(!pollPid(p,supported,false) || !readings.due(p,now) || now<timedOut.getOrDefault(p,0L))continue;
                // If a non-essential request hangs, omit it when reconnecting.
                boolean optional=priority(p) || ObdCodec.find(p)==null;
                if(optional)timedOut.put(p,now+120000);
                String response=exchange(s,in,out,String.format(Locale.US,"01%02X",p),6000);
                if(closed)break;
                timedOut.remove(p);
                boolean received=readings.accept(p,response,SystemClock.elapsedRealtime());
                if(p==0x0C && received && values.getOrDefault(12,0d)>0 && current!=null && current==cluster &&
                        current.golfTdi && golfTdi && !readings.hasRecent(0xA2,SystemClock.elapsedRealtime()) &&
                        SystemClock.elapsedRealtime()>=clusterRetry){
                    clusterRetry=SystemClock.elapsedRealtime()+120000;
                    current.pollInjection(cmd->exchange(s,in,out,cmd,3000),SystemClock.elapsedRealtime());
                    clusterRetry=0;
                }
                latest=readings.snapshot(mac,current==cluster?current:null);
                if(received){
                    double v=values.getOrDefault(p,Double.NaN);
                    if(Double.isFinite(v) && supported!=null && !supported.contains(p)){
                        Set<Integer> corrected=new HashSet<>(supported);
                        corrected.add(p);
                        supported=Collections.unmodifiableSet(corrected);
                    }
                    got=true;failures=0;
                    status="OBD verbunden";
                    if(p==0x0D && Double.isFinite(v))speedListener.accept(times.get(p),v);
                }
            }
            long at=SystemClock.elapsedRealtime();
            // Only retry after real ECU data, one missing page between normal
            // polling rounds. Do not reset the adapter or interrupt the trip.
            if(!closed && got && discovery.due(at) && powered()){
                String reply=exchange(s,in,out,discovery.command(),6000);
                at=SystemClock.elapsedRealtime();
                if(closed)break;
                if(discovery.accept(reply,at)){
                    Set<Integer> updated=discovery.signals(supported==null?readings.raw.keySet():supported);
                    readings.configure(updated);
                    supported=updated;
                    latest=readings.snapshot(mac,current==cluster?current:null);
                }
            }
            if(!closed && got && current!=null && current==cluster && at>=clusterRetry){
                clusterRetry=at+120000;
                current.poll(cmd->exchange(s,in,out,cmd,3000),at,
                        !readings.hasRecent(0x2F,at),!readings.hasRecent(0x5C,at));
                clusterRetry=0;
                if(!closed && current==cluster)latest=readings.snapshot(mac,current);
            }
            if(!got){status="OBD: keine ECU-Daten";if(++noData>=2)break;}else noData=0;Thread.sleep(150);}}catch(SecurityException denied){if (!closed) status = "OBD: Bluetooth-Berechtigung fehlt"; break;}catch(Exception e){if(!closed)status=failure;}finally{chassis.disconnect();AwdPanel.disconnected(mac);quietClose(socket);socket=null;if(!closed){VehicleIdentity.pending=null;VehicleIdentity.status="";latest=null;supported=null;}}if(!closed)try{int delay=retrySeconds(failures++);status+=" · Neuer Versuch in "+delay+" s";Thread.sleep(delay*1000L);}catch(InterruptedException ignored){}}}
    // A space stops ELM monitoring. Consume its prompt before any subsequent request.
    private String listenEsp(BluetoothSocket s,InputStream in,OutputStream out)throws IOException{
        ScheduledFuture<?> deadline=timer.schedule(()->quietClose(s),2500,TimeUnit.MILLISECONDS);
        try{
            out.write("ATMA\r".getBytes(java.nio.charset.StandardCharsets.US_ASCII));
            out.flush();
            long until=SystemClock.elapsedRealtime()+180;
            StringBuilder buffer=new StringBuilder();
            while(SystemClock.elapsedRealtime()<until && buffer.length()<4000){
                if(in.available()==0){SystemClock.sleep(4);continue;}
                int b=in.read();
                if(b<0)throw new EOFException();
                if(b=='>')return "";
                buffer.append((char)b);
            }
            out.write(' ');out.flush();
            while(buffer.length()<8192){
                int b=in.read();
                if(b<0)throw new EOFException();
                if(b=='>')return buffer.toString();
                buffer.append((char)b);
            }
            throw new IOException("Zu viele CAN-Daten");
        }finally{deadline.cancel(false);}
    }
    private String exchange(BluetoothSocket s,InputStream in,OutputStream out,String cmd,int ms)throws IOException{ScheduledFuture<?> deadline=timer.schedule(()->quietClose(s),ms,TimeUnit.MILLISECONDS);try{out.write((cmd+"\r").getBytes(java.nio.charset.StandardCharsets.US_ASCII));out.flush();StringBuilder b=new StringBuilder();while(b.length()<8192){int c=in.read();if(c<0)throw new EOFException();if(c=='>')return b.toString();b.append((char)c);}throw new IOException("Antwort zu lang");}finally{deadline.cancel(false);}}
    private static void quietClose(BluetoothSocket s){if(s!=null)try{s.close();}catch(IOException ignored){}}
    static int retrySeconds(int failures){return 2<<Math.min(3,failures);}
    boolean isRunning(){return !closed && thread.isAlive();}
    public void close(){closed=true;VehicleIdentity.pending=null;VehicleIdentity.status="";scanUntil=0;quietClose(socket);thread.interrupt();timer.shutdownNow();latest=null;supported=null;status="OBD aus";}
}
