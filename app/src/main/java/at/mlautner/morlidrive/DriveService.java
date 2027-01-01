package at.mlautner.morlidrive;

/* JADX INFO: loaded from: classes.dex */
public final class DriveService extends android.app.Service implements android.location.LocationListener {
    static final TripTrail trail=new TripTrail();
    static final ObdFuel.Live fuel=new ObdFuel.Live();
    private final MapMode.Course course = new MapMode.Course();
    static volatile double heading = Double.NaN;
    public static volatile boolean driving = false;
    static volatile TripEngine.Fix lastMeasurement;
    public static volatile TripEngine.Fix latest = null;
    public static volatile boolean running = false;
    public static volatile String status = "GPS wartet";
    public static volatile double tripMeters;
    public static volatile long tripStarted;
    private android.os.Handler handler;
    private android.location.LocationManager lm;
    private ObdClient obd;
    private long observedVehicle;
    private Cockpit97 sharedCockpit;
    private long refreshCockpit;
    private VehicleIdentity checkedVin;
    private final BreakReminder breaks=new BreakReminder();
    private final RideTimer rideTimer=new RideTimer();
    private Store store;
    private String obdMac = "";
    private TripEngine engine = new TripEngine();
    private long trip = -1;
    private final java.util.ArrayList<TripEngine.Fix> pre = new java.util.ArrayList<>();
    private long lastValid = -1, nextUpload;
    static final SensorHistory history=new SensorHistory();
    static final Regeneration regeneration=new Regeneration();
    private final Runnable collect=new Runnable(){
        @Override public void run(){
            long now=android.os.SystemClock.elapsedRealtime();
            VehicleIdentity found=VehicleIdentity.pending;
            if(found!=checkedVin){
                checkedVin=found;
                if(found!=null)VehicleIdentity.status=found.accept(DriveService.this,store,false);
            }
            ensureVehicle();
            DashAuto.tick(DriveService.this);
            Navigator.tick(DriveService.this,latest);
            DriveVoices.tick(DriveService.this,now);
            SpeedLimits.request(DriveService.this,latest,now);
            long vehicle=store.activeVehicle();
            if(obd!=null){
                obd.recordExtra="1".equals(store.get("record_extra","1"));
                obd.configureCluster(store);
            }
            ObdClient.Snapshot data=ObdClient.latest;
            if(data!=null && !data.adapter.equals(store.obdMac()))data=null;
            if(driving){
                double speed=SpeedDial.liveObd(data,now);
                TripEngine.Fix fix=latest;
                if(!Double.isFinite(speed) && fix!=null && fix.valid() && now>=fix.mono && now-fix.mono<=3000)
                    speed=fix.kmh;
                android.content.SharedPreferences prefs=NavTools.prefs(DriveService.this);
                if(breaks.due(now,speed,VoiceEvent.LONG.enabled(prefs),VoiceEvent.TRAFFIC.enabled(prefs))
                        && DriveVoices.clearToSpeak(RouteOverlay.active,fix,now)
                        && NavTools.announce(DriveService.this,breaks.trafficReason?VoiceEvent.TRAFFIC:VoiceEvent.LONG))breaks.spoken(now);
                RideTimer.Frequency mode=VoiceEvent.RIDE.enabled(prefs) && !ObdShare.receiving(now)
                        ?RideTimer.Frequency.of(prefs.getString(RideTimer.KEY,"OFF")):RideTimer.Frequency.OFF;
                if(rideTimer.due(now,speed,mode,prefs.getInt(RideTimer.MIN,10),prefs.getInt(RideTimer.MAX,15))
                        && NavTools.quietForRide(now)
                        && DriveVoices.clearToSpeak(RouteOverlay.active,fix,now)){
                    NavTools.announce(DriveService.this,VoiceEvent.RIDE);
                    rideTimer.restart();
                }
            }
            if(Edition.OBD){
                history.collect(vehicle,now,data,latest,tripMeters);
                regeneration.collect(store,vehicle,now,data);
                if(ObdShare.sharing()){
                    if(sharedCockpit==null || !sharedCockpit.vehicle.equals(store.vehicleArg()) || now>=refreshCockpit){
                        sharedCockpit=new Cockpit97(store);
                        refreshCockpit=now+15000;
                    }
                    ObdShare.publish(vehicle,store.obdMac(),data,now,sharedCockpit);
                }else sharedCockpit=null;
            }
            handler.postDelayed(this,1000-now%1000);
        }
    };
    private final Runnable watchdog = new Runnable() { // from class: DriveService.1
        @Override // Runnable
        public void run() {
            long now=android.os.SystemClock.elapsedRealtime();
            if (lastValid >= 0 && now-lastValid > 30000) {
                DriveService.status = "GPS-Signal fehlt";
            }
            engine.navigating=RouteOverlay.active!=null;
            long lastMotion=engine.lastMoving;
            if(engine.checkStop(now)==TripEngine.Event.STOP){
                // On complete signal loss, close at the last observation. Do not
                // invent a point or add the timeout to the recorded driving time.
                long end=System.currentTimeMillis()-(now-lastMotion);
                if(latest!=null && latest.mono>=lastMotion)end=latest.wall;
                finishTrip(end);
            }
            DriveService.this.handler.postDelayed(this, 5000L);
        }
    };

    @Override // android.app.Service
    public android.os.IBinder onBind(android.content.Intent intent) {
        return null;
    }

    @Override // android.location.LocationListener
    public void onStatusChanged(String str, int i, android.os.Bundle bundle) {
    }

    @Override // android.app.Service
    public void onCreate() {
        super.onCreate();
        Store store = new Store(this);
        this.store = store;
        trail.clear();
        trip=store.resumeRecent(engine,System.currentTimeMillis(),android.os.SystemClock.elapsedRealtime());
        fuel.clear();
        if(trip>=0){
            trail.resume(store,trip,System.currentTimeMillis(),android.os.SystemClock.elapsedRealtime());
            if(Edition.OBD)fuel.start(store);
        }
        SyncJob.schedule(this,store);
        this.observedVehicle = this.store.activeVehicle();
        heading = Double.NaN;
        lastMeasurement = null;
        latest = null;
        driving = engine.active;
        tripMeters = engine.distanceM;
        tripStarted = driving?(long)store.sum("SELECT started FROM trips WHERE id=?",Long.toString(trip)):0;
        running = true;
        android.os.Handler handler = new android.os.Handler(android.os.Looper.getMainLooper());
        this.handler = handler;
        handler.post(this.watchdog);
        handler.post(collect);
    }

    @Override // android.app.Service
    public int onStartCommand(android.content.Intent intent, int i, int i2) {
        if (intent != null && "stop".equals(intent.getAction())) {
            Navigator.cancel(RouteOverlay.active);
            stopSelf();
            return START_NOT_STICKY;
        }
        ((android.app.NotificationManager) getSystemService(android.app.NotificationManager.class)).createNotificationChannel(new android.app.NotificationChannel("drive", "GPS-Fahrtenbuch", android.app.NotificationManager.IMPORTANCE_LOW));
        android.app.Notification notificationBuild = new android.app.Notification.Builder(this, "drive").setSmallIcon(android.R.drawable.ic_menu_mylocation).setContentTitle(Edition.TITLE+" – GPS aktiv").setContentText("Automatische Fahrterkennung läuft").setContentIntent(android.app.PendingIntent.getActivity(this, 0, new android.content.Intent(this, (Class<?>) MainActivity.class), android.app.PendingIntent.FLAG_IMMUTABLE | android.app.PendingIntent.FLAG_UPDATE_CURRENT)).setOngoing(true).addAction(new android.app.Notification.Action.Builder((android.graphics.drawable.Icon) null, "GPS stoppen", android.app.PendingIntent.getService(this, 1, new android.content.Intent(this, (Class<?>) DriveService.class).setAction("stop"), android.app.PendingIntent.FLAG_IMMUTABLE)).build()).build();
        String strObdMac = this.store.obdMac();
        boolean z = android.os.Build.VERSION.SDK_INT < 31 || checkSelfPermission("android.permission.BLUETOOTH_CONNECT") == android.content.pm.PackageManager.PERMISSION_GRANTED;
        try {
            if (android.os.Build.VERSION.SDK_INT >= 29) {
                startForeground(12, notificationBuild, android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION | (z && !strObdMac.isEmpty() ? android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE : 0));
            } else {
                startForeground(12, notificationBuild);
            }
            if (!z || !strObdMac.equals(this.obdMac) || (obd!=null && !obd.isRunning())) {
                ObdShare.stopAll();
                ObdClient obdClient = this.obd;
                if (obdClient != null) {
                    obdClient.close();
                }
                this.obd = null;
                this.obdMac = "";
            }
            if (z && !strObdMac.isEmpty() && this.obd == null) {
                int generation=++obdGeneration;
                this.obd = new ObdClient(this, strObdMac,(at,speed)->handler.post(()->{
                    if(running && obd!=null && generation==obdGeneration && obdMac.equals(store.obdMac()))
                        onSpeed(at,speed);
                }));
                this.obdMac = strObdMac;
            }
            if (this.lm == null) {
                try {
                    android.location.LocationManager locationManager = (android.location.LocationManager) getSystemService(android.location.LocationManager.class);
                    this.lm = locationManager;
                    locationManager.requestLocationUpdates("gps", 1000L, 0.0f, this, android.os.Looper.getMainLooper());
                } catch (Exception unused) {
                    status = "GPS nicht verfügbar / Berechtigung fehlt";
                    stopSelf();
                }
            }
            return START_NOT_STICKY;
        } catch (SecurityException unused2) {
            stopSelf();
            return START_NOT_STICKY;
        }
    }

    private int obdGeneration;
    private void ensureVehicle(){
        long vehicle=store.activeVehicle();
        if(vehicle==observedVehicle)return;
        DashAuto.end(this);
        ObdShare.stopAll();
        if(trip>=0)store.end(trip,Math.max(tripStarted,System.currentTimeMillis()));
        observedVehicle=vehicle;
        breaks.reset();
        rideTimer.reset();
        DriveVoices.clear();
        trip=-1;driving=false;tripMeters=0;
        engine=new TripEngine();
        pre.clear();trail.clear();fuel.clear();history.clear();regeneration.clear();
    }
    private void beginTrace(boolean buffered){
        DriveVoices.queue(VoiceEvent.START,android.os.SystemClock.elapsedRealtime(),null);
        trail.clear();
        if(Edition.OBD)fuel.start(store);
        if(buffered)for(TripEngine.Fix point:pre){
            trail.add(point);fuel.add(point,engine.distanceM);
        }
        pre.clear();
    }
    void onSpeed(long at,double speed){
        long age=android.os.SystemClock.elapsedRealtime()-at;
        if(age<0 || age>3000)return;
        ensureVehicle();
        engine.navigating=RouteOverlay.active!=null;
        long wall=System.currentTimeMillis()-age;
        TripEngine.Event event=engine.obdSpeed(at,speed);
        if(event==TripEngine.Event.START){
            boolean buffered=engine.candidateFirst!=null && !pre.isEmpty();
            tripStarted=buffered?engine.candidateFirst.wall:wall;
            trip=buffered?store.startBuffered(pre,engine.distanceM):store.start(wall);
            beginTrace(buffered);
            tripMeters=engine.distanceM;
            driving=true;
        }else if(event==TripEngine.Event.STOP)finishTrip(wall);
    }
    private void finishTrip(long wall){
        DashAuto.end(this);
        breaks.reset();
        rideTimer.reset();
        DriveVoices.clear();
        VoicePlayer.stopAutomatic();
        if(trip<0)return;
        store.end(trip,Math.max(tripStarted,wall));
        NasJob.schedule(this);
        Garage.commute(this,store,trip);
        SyncJob.schedule(this,store);
        trail.clear();fuel.clear();
        trip=-1;
        tripMeters=0;
        driving=false;
    }

    @Override // android.location.LocationListener
    public void onLocationChanged(android.location.Location location) {
        ensureVehicle();
        engine.navigating=RouteOverlay.active!=null;
        long elapsedRealtimeNanos = location.getElapsedRealtimeNanos() / 1000000;
        if (android.os.SystemClock.elapsedRealtime() - elapsedRealtimeNanos > TripEngine.MAX_GAP_MS) {
            return;
        }
        TripEngine.Fix fix = new TripEngine.Fix(elapsedRealtimeNanos, location.getTime(), location.getLatitude(), location.getLongitude(), location.hasSpeed() ? ((double) location.getSpeed()) * 3.6d : Double.NaN, location.hasAccuracy() ? location.getAccuracy() : 999.0d);
        if(lastMeasurement==null || fix.mono>lastMeasurement.mono)lastMeasurement=fix;
        if (!fix.valid()) {
            status = "GPS ungenau / Geschwindigkeit fehlt";
            return;
        }
        if (latest == null || elapsedRealtimeNanos > latest.mono) {
            boolean reliable = location.hasBearing() &&
                    (!location.hasBearingAccuracy() || location.getBearingAccuracyDegrees()<=35);
            if(reliable && (!location.hasBearingAccuracy() || location.getBearingAccuracyDegrees()<=20))
                fix.measuredCourse=location.getBearing();
            heading = course.update(fix,reliable ? location.getBearing() : Double.NaN,heading);
            latest = fix;
            this.lastValid = android.os.SystemClock.elapsedRealtime();
            status = "GPS ±" + Math.round(fix.accuracy) + " m";
            boolean z = this.engine.active;
            ObdClient.Snapshot data=ObdClient.latest;
            if(obd==null || data==null || !obdMac.equals(data.adapter) || !obdMac.equals(store.obdMac()))data=null;
            boolean recording=Edition.OBD && (engine.navigating || engine.active || fix.kmh>=8) && Telemetry.enabled(store);
            if(recording && data!=null){
                fix.sensors=Telemetry.sample(data,fix.mono);
                fix.vwInjection=data.vwAt(fix.mono);
                fix.injectionFlow=data.injectionFlow(fix.mono);
            }
            boolean stopped=data!=null && data.stopped();
            TripEngine.Event eventAccept = this.engine.accept(fix,stopped);
            if (!z) {
                if (this.engine.candidate < 0) {
                    this.pre.clear();
                } else {
                    if (!this.pre.isEmpty()) {
                        java.util.ArrayList<TripEngine.Fix> arrayList = this.pre;
                        if (arrayList.get(arrayList.size() - 1).mono < this.engine.candidate) {
                            this.pre.clear();
                        }
                    }
                    this.pre.add(fix);
                }
            }
            if (eventAccept == TripEngine.Event.START) {
                this.trip = store.startBuffered(pre,engine.distanceM);
                beginTrace(true);
                tripStarted = engine.candidateFirst.wall;
            } else if (z) {
                long j = this.trip;
                if (j >= 0) {
                    this.store.point(j, fix, this.engine.distanceM);
                    if(engine.active){trail.add(fix);fuel.add(fix,engine.distanceM);}
                    if(eventAccept==TripEngine.Event.STOP)finishTrip(fix.wall);
                }
            }
            driving = this.engine.active;
            Navigator.tick(this,fix);
            SpeedLimits.request(this,fix,lastValid);
            if(driving && fix.mono>=nextUpload){
                nextUpload=fix.mono+10000;
                SyncJob.schedule(this,store);
            }
            tripMeters = this.engine.active ? this.engine.distanceM : 0.0d;
        }
    }

    @Override // android.location.LocationListener
    public void onProviderDisabled(String str) {
        lastMeasurement=null;
        status = "GPS deaktiviert";
    }

    @Override // android.location.LocationListener
    public void onProviderEnabled(String str) {
        status = "GPS wartet";
    }

    @Override protected void dump(java.io.FileDescriptor fd, java.io.PrintWriter out, String[] args) {
        out.println("MorliDrive: gps="+running+" configured="+!store.obdMac().isEmpty()+" obdWorker="+(obd!=null && obd.isRunning())+" status="+ObdClient.status);
        // Only sensor availability, no measurements, adapter ID, VIN or location.
        ObdClient.Snapshot live=ObdClient.latest;
        if(args!=null && java.util.Arrays.asList(args).contains("obd-health"))
            out.println("Trip recording="+driving+" navigating="+(RouteOverlay.active!=null)+" gpsFresh="+
                    (lastValid>=0 && android.os.SystemClock.elapsedRealtime()-lastValid<5000));
        if(live!=null && args!=null && java.util.Arrays.asList(args).contains("obd-health")){
            java.util.Set<Integer> reported=ObdClient.supported;
            java.util.Set<String> fresh=new java.util.TreeSet<>(),rawOnly=new java.util.TreeSet<>();
            for(int p:live.raw.keySet())if(live.fresh(p)){
                (live.values.containsKey(p)?fresh:rawOnly).add(String.format(java.util.Locale.ROOT,"%02X",p));
            }
            out.println("Mode01 supported="+(reported==null?"?":reported.size())+" decoded="+fresh+" raw="+rawOnly);
            long now=android.os.SystemClock.elapsedRealtime();
            out.println("Regeneration dpf="+regeneration.dpf.current(now)+" nox="+regeneration.cat.current(now));
            out.println("Boost available="+Double.isFinite(live.boostBar())+" sampleSeconds="+history.seconds(VehicleDashboard.BOOST));
            out.println("VW="+live.clusterStatus+" flow="+(live.estimatedFlow()?"estimated":Double.isFinite(live.get(94))?"direct":"missing")
                    +" recording="+driving+" sampleSeconds="+history.seconds(12));
        }
        if((getApplicationInfo().flags & android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE)!=0){
            ObdClient.Snapshot data=ObdClient.latest;
            out.println("Voice: "+NavTools.voiceState+" limit="+SpeedLimits.current(latest,android.os.SystemClock.elapsedRealtime()));
            out.println("Drive: recording="+driving+" trail="+trail.size()+" gpsStopped="+
                    (latest!=null && android.os.SystemClock.elapsedRealtime()-latest.mono<5000 && latest.kmh<3));
            if(data!=null)out.println("OBD: pids="+ObdClient.supported+" active="+data.values.keySet()
                    +" speed="+SpeedDial.liveObd(data,android.os.SystemClock.elapsedRealtime())+" rpm="+data.get(12)
                    +" tank="+data.get(47)+" oil="+data.get(92)+" flow="+data.get(94)+" fuelType="+data.get(81)
                    +" history="+history.seconds(12));
        }
    }

    @Override // android.app.Service
    public void onDestroy() {
        DashAuto.end(this);
        ObdShare.stopAll();
        regeneration.clear();
        VoicePlayer.stopAutomatic();
        if(RouteOverlay.active==null)NavTools.closeVoice();
        obdGeneration++;
        ObdClient obdClient = this.obd;
        if (obdClient != null) {
            obdClient.close();
        }
        android.location.LocationManager locationManager = this.lm;
        if (locationManager != null) {
            locationManager.removeUpdates(this);
        }
        long j = this.trip;
        if (j >= 0) {
            this.store.end(j, Math.max(tripStarted,latest != null ? latest.wall : System.currentTimeMillis()));NasJob.schedule(this);SyncJob.schedule(this,store);
        }
        this.handler.removeCallbacksAndMessages(null);
        DriveVoices.clear();
        this.store.close();
        trail.clear();fuel.clear();
        history.clear();
        running = false;
        driving = false;
        heading = Double.NaN;
        lastMeasurement = null;
        latest = null;
        status = "GPS aus";
        super.onDestroy();
    }
}
