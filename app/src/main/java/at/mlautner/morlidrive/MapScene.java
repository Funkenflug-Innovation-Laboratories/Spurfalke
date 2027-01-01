package at.mlautner.morlidrive;

import android.app.AlertDialog;
import android.content.*;
import android.content.res.Configuration;
import android.graphics.*;
import android.hardware.*;
import android.view.*;
import android.widget.*;
import org.mapsforge.core.model.Rotation;
import org.mapsforge.core.model.LatLong;
import org.mapsforge.map.android.view.MapView;
import org.mapsforge.map.layer.renderer.TileRendererLayer;
import at.mlautner.morlidrive.OfflineBasemap.Style;

final class MapScene extends FrameLayout implements SensorEventListener {
    private final MapView map;
    private final DriveUi ui;
    private final SharedPreferences prefs;
    private final SensorManager sensors;
    private final Sensor light;
    private final MountCompass compass;
    private final TileRendererLayer renderer;
    private final MapZoom automatic;
    private final BuildingLayer buildings;
    private final VehicleArrow arrow;
    private final TextView street;
    private final RouteRibbon ribbon;
    private double override=Double.NaN;
    private LocalRoute preview;

    void clearDisplay(){
        automatic.cancel();
        stopPan();
        camera.clear();hasBearing=false;
        compass.tunnelCourse=Double.NaN;
        preview=null;previewGuidance=null;
        vehicle=null;arrow.setVisibility(INVISIBLE);
        override=Double.NaN;
        lastMono=-1;
        ribbon.setVisibility(GONE);
        street.setVisibility(GONE);
        roadGeneration++;
    }
    private Guidance previewGuidance;
    void replay(LocalRoute route,RouteMotion motion,Guidance guidance){
        previewGuidance=guidance;
        preview=route;
        plot(motion,true,null);
    }
    boolean estimate(TripEngine.Fix f,boolean follow){
        RouteOverlay.Trip active=RouteOverlay.active;
        RouteMotion motion=active==null?null:active.estimate;
        compass.tunnelCourse=motion!=null && motion.fix.kmh>=2?motion.heading:Double.NaN;
        if(motion!=null){
            plot(motion,follow,active.estimation());
            return true;
        }
        if(Double.isFinite(override)){
            vehicle=null;
            arrow.setVisibility(INVISIBLE);
            lastMono=-1;
        }
        override=Double.NaN;
        if(active==null || f==null || android.os.SystemClock.elapsedRealtime()-f.mono>=3000){
            if(active!=null && active.guidance!=null)ribbon.render(active.route,active.guidance,f,active.estimation());
            else ribbon.setVisibility(GONE);
            if(f==null || android.os.SystemClock.elapsedRealtime()-f.mono>=3000)street.setVisibility(GONE);
        }
        return false;
    }
    private void plot(RouteMotion m,boolean follow,String status){
        override=status==null?m.heading:compass.heading(m.heading);
        LatLong point=new LatLong(m.fix.lat,m.fix.lon);
        move(m.fix,follow,point);
        if(status!=null){
            LocalRoute r=RouteOverlay.active.route;
            ribbon.render(r,new Guidance(r,m.fix,m.segment),m.fix,status);
        }
    }
    private long manualUntil,zoomAt,lastMono=-1,roadGeneration;
    // ValueAnimator already samples once per display frame, including at 120 Hz.
    private android.animation.ValueAnimator pan;
    private int appliedWidth,appliedHeight;
    private float appliedAngle=Float.NaN;
    private void stopPan(){
        if(pan!=null){pan.cancel();pan=null;}
    }
    private void panTo(LatLong from,LatLong to){
        stopPan();
        int duration=MotionOptions.pan(getContext());
        if(duration==0 || !android.animation.ValueAnimator.areAnimatorsEnabled()){map.setCenter(to);return;}
        pan=android.animation.ValueAnimator.ofFloat(0,1);
        pan.setDuration(duration);
        pan.setInterpolator(new android.view.animation.LinearInterpolator());
        pan.addUpdateListener(v->{
            if(touching || !tracking || selecting)return;
            double t=(float)v.getAnimatedValue();

            map.setCenter(new LatLong(from.latitude+t*(to.latitude-from.latitude),
                    from.longitude+t*(to.longitude-from.longitude)));
        });
        pan.start();
    }
    private boolean touching,catchUp;
    private void pauseFollow(){
        catchUp=tracking && pan!=null && pan.isRunning();
        stopPan();
        stopSpin();
    }

    private void finishGesture(){
        touching=false;
        if(tracking && !selecting){
            orient(true);
            if(catchUp && vehicle!=null)panTo(map.getModel().mapViewPosition.getCenter(),vehicle);
        }
        catchUp=false;
    }
    private boolean spinning;
    private long spinFrame;
    private int turnMillis;
    private final Axis mapAxis=new Axis(),pointerAxis=new Axis();
    // Exact critically damped step. Keep angular velocity when another fix
    // arrives mid-turn, and always take the shortest path across north.
    static final class Axis {
        float speed;
        float step(float angle,float target,float seconds,int duration){
            float delta=arc(angle,target);
            if(duration<=0 || Math.abs(delta)<.015f && Math.abs(speed)<.25f){speed=0;return target;}
            float omega=6000f/duration;
            if(delta*speed<0)speed=0;
            float v=Math.copySign(Math.min(Math.abs(speed),omega*Math.abs(delta)),delta);
            float k=v-omega*delta;
            float decay=(float)Math.exp(-omega*seconds);
            speed=(v-omega*k*seconds)*decay;
            return angle+delta+(-delta+k*seconds)*decay;
        }
    }
    private void stopSpin(){
        if(spinning)Choreographer.getInstance().removeFrameCallback(turnFrame);
        spinning=false;
        mapAxis.speed=pointerAxis.speed=0;
    }
    // Use the display timestamp instead of measuring how late the UI thread ran.
    static float frameSeconds(long previous,long now){
        return Math.min(.1f,Math.max(0L,now-previous)*1e-9f);
    }
    private final Choreographer.FrameCallback turnFrame=new Choreographer.FrameCallback(){
        @Override public void doFrame(long now){
            if(!spinning)return;
            float dt=frameSeconds(spinFrame,now);
            spinFrame=Math.max(spinFrame,now);
            float next=mapAxis.step(rotation,targetRotation,dt,turnMillis);
            float pointer=pointerAxis.step(arrowCourse,targetCourse,dt,turnMillis);
            if(Math.abs(arc(next,targetRotation))+Math.abs(arc(pointer,targetCourse))<.02f){
                stopSpin();applyDirection(targetRotation,targetCourse);
            }else{
                applyDirection(next,pointer);
                Choreographer.getInstance().postFrameCallback(this);
            }
        }
    };
    private float arrowCourse,targetCourse,targetRotation;
    private boolean hasDirection,hasBearing;
    private final MapMode.Camera camera=new MapMode.Camera();
    private Runnable returnToGps;
    // A follow-mode pinch has exactly one pivot: the accepted camera center.
    // Keep Mapsforge from dragging it to the fingers and snapping it back later.
    private boolean beganFollowing,pinching;
    private final GestureDetector taps;
    private Runnable resumeFollow;
    private LatLong pinchCenter;
    private double initialSpan;
    private int initialLevel;
    private double pinchZoom;
    void onRestoreFollow(Runnable restore){resumeFollow=restore;}
    static double scaleZoom(int initial,double span,double base){
        if(base<1 || span<1)return initial;
        return Math.max(0,Math.min(20,initial+Math.log(span/base)/Math.log(2)));
    }
    private static double span(MotionEvent e){
        return Math.hypot(e.getX(1)-e.getX(0),e.getY(1)-e.getY(0));
    }
    void zoomBy(int steps){
        manualZoom();
        org.mapsforge.map.model.MapViewPosition pos=map.getModel().mapViewPosition;
        pos.setPivot(null);
        pos.setZoomLevel((byte)Math.max(0,Math.min(20,pos.getZoomLevel()+steps)),false);
    }
    @Override public boolean dispatchTouchEvent(MotionEvent event){
        int action=event.getActionMasked();
        org.mapsforge.map.model.MapViewPosition pos=map.getModel().mapViewPosition;
        if(action==MotionEvent.ACTION_DOWN){
            automatic.cancel();
            beganFollowing=tracking && !selecting;
            pinchCenter=pos.getCenter();
            map.getTouchGestureHandler().setDoubleTapEnabled(!beganFollowing);
        }
        if(beganFollowing)taps.onTouchEvent(event);
        if(!pinching && beganFollowing && !selecting && action==MotionEvent.ACTION_POINTER_DOWN && event.getPointerCount()==2){
            pinching=true;
            MotionEvent cancel=MotionEvent.obtain(event);
            cancel.setAction(MotionEvent.ACTION_CANCEL);
            super.dispatchTouchEvent(cancel);
            cancel.recycle();
            if(returnToGps!=null)removeCallbacks(returnToGps);
            if(!tracking && resumeFollow!=null)resumeFollow.run();
            manualZoom();stopSpin();
            touching=true;
            initialSpan=Math.max(1,span(event));
            initialLevel=pos.getZoomLevel();
            pinchZoom=initialLevel;
            pos.setPivot(null);
            pos.setMapPosition(new org.mapsforge.core.model.MapPosition(pinchCenter,(double)initialLevel,map.getMapRotation()),false);
        }
        if(!pinching)return super.dispatchTouchEvent(event);
        if(action==MotionEvent.ACTION_MOVE && event.getPointerCount()==2){
            pinchZoom=scaleZoom(initialLevel,span(event),initialSpan);
            pos.setScaleFactorAdjustment(Math.pow(2,pinchZoom-initialLevel));
        }
        if(action==MotionEvent.ACTION_UP || action==MotionEvent.ACTION_CANCEL){
            pinching=touching=beganFollowing=false;
            manualZoom();
            pos.setPivot(null);
            pos.setMapPosition(new org.mapsforge.core.model.MapPosition(pinchCenter,(double)Math.round(pinchZoom),map.getMapRotation()),false);
            map.getLayerManager().redrawLayers();
            finishGesture();
        }
        return true;
    }
    void manualZoom(){automatic.cancel();manualUntil=android.os.SystemClock.elapsedRealtime()+30000;}
    void gesture(MotionEvent event,boolean follow,Runnable center){
        int action=event.getActionMasked();
        if(pinching && action==MotionEvent.ACTION_CANCEL)return;
        if(returnToGps!=null)removeCallbacks(returnToGps);
        if(action==MotionEvent.ACTION_DOWN)pauseFollow();
        if(event.getPointerCount()>1)manualZoom();
        touching=action!=MotionEvent.ACTION_UP && action!=MotionEvent.ACTION_CANCEL;
        if(!touching)finishGesture();
        if(!touching && !follow && !selecting && NavTools.prefs(getContext()).getBoolean("center",true)){
            returnToGps=()->{
                if(!tracking && !selecting && isShown() && hasWindowFocus() &&
                        NavTools.prefs(getContext()).getBoolean("center",true))center.run();
            };
            postDelayed(returnToGps,1000L*NavTools.prefs(getContext()).getInt("delay",15));
        }
    }

    static LatLong zoomCenter(boolean first,LatLong center,LatLong fix){
        return first?fix:center;
    }
    // At 130 km/h the first step starts around 1 km before an exit. Preserve
    // the short-distance detail thresholds at city speeds.
    static int autoLevel(double speed,int turn){
        double mps=Math.min(160,Math.max(0,speed))/3.6;
        if(turn>=0 && turn<55 && speed<45)return 18;
        if(turn>=0 && turn<Math.max(130,7*mps))return 17;
        if(turn>=0 && turn<Math.max(370,15*mps))return 16;
        if(turn>=0 && turn<28*mps && speed>=95)return 15;
        return speed>=95?14:speed>=58?15:16;
    }
    // Avoid repeatedly invalidating the entire tile set near a speed threshold.
    static int stableZoom(int current,double speed,int turn){
        int next=autoLevel(speed,turn);
        if(next==current || Math.abs(next-current)>1)return next;
        if(current==14 && next==15 && speed<95 && speed>=90 && (turn<0 || turn>=370))return current;
        // Only hold a speed-triggered change at the 58 km/h threshold.
        // Faster approaches need the full 15 seconds before the turn.
        if(current==15 && next==16 && speed>=53 && speed<58 && (turn<0 || turn>=370))return current;
        if(current==18 && next==17 && turn>=0 && turn<65 && speed<50)return current;
        if(current==17 && next==16 && turn>=130 && turn<Math.max(155,8*speed/3.6))return current;
        if(current==16 && next==15 && turn>=370 && turn<Math.max(410,16*speed/3.6))return current;
        if(current==15 && next==14 && turn>=0 && turn<30*speed/3.6)return current;
        return next;
    }
    void move(TripEngine.Fix fix,boolean follow,LatLong here){
        if(lastMono==fix.mono){
            if(tracking!=(follow && !selecting))orient(follow);
            return;
        }
        long now=android.os.SystemClock.elapsedRealtime();
        boolean first=lastMono<0;
        SharedPreferences options=NavTools.prefs(getContext());
        RouteOverlay.Trip trip=RouteOverlay.active;
        LocalRoute route=preview!=null?preview:trip==null?null:trip.route;
        Guidance g=route==null?null:preview!=null?previewGuidance:Guidance.at(route,fix);
        if(!selecting)ribbon.render(route,g,fix,null);
        double heading=Double.isFinite(override)?override:DriveService.heading;
        LatLong projected=Route99.snap(route,g,fix,heading);
        boolean snapped=projected!=null && follow && !selecting;
        if(snapped)here=projected;
        // The arrow, camera and both recenter buttons share the same accepted
        // position. A rejected spike must not reappear after a gesture.
        if(!Double.isFinite(override)){
            TripEngine.Fix target=snapped?new TripEngine.Fix(fix.mono,fix.wall,
                    here.latitude,here.longitude,fix.kmh,fix.accuracy):fix;
            if(!camera.accept(target,heading)){
                if(tracking!=(follow && !selecting))orient(follow);
                return;
            }
        }else camera.clear();
        lastMono=fix.mono;
        vehicle=here;
        orient(follow);
        if(!tracking)invalidate();
        if(touching && tracking)catchUp=true;
        if(buildings!=null){
            long gen=++roadGeneration;
            buildings.minimal=style==Style.NIGHT && options.getBoolean("simpleNight",false);
            boolean showName=options.getBoolean("roads",true) && !buildings.minimal;
            if((showName || g!=null && options.getBoolean("voice",true)) && fix.accuracy<=25){
                LatLong next=g!=null && g.gap<35?RoadNames.after(route,g.next):null;
                buildings.roads(here,next,Double.NaN,(name,streetAfter)->post(()->{
                    if(g!=null && !streetAfter.isEmpty() && !g.end)route.streets.put(g.next,streetAfter);
                    if(gen!=roadGeneration)return;
                    DriveUi.updateText(street,name);
                    street.setVisibility(!showName||name.isEmpty()||selecting?GONE:VISIBLE);
                }));
            }else street.setVisibility(GONE);
        }
        // Fullscreen receives its first fix before attachment. Apply it now,
        // otherwise stationary updates are filtered and the arrow stays over
        // the centre of the entire offline region until the vehicle moves.
        if(!follow || touching || selecting || !first && !isAttachedToWindow())return;
        LatLong from=map.getModel().mapViewPosition.getCenter();
        int turn=g!=null && g.gap<=65?g.meters:-1;
        if(now>=manualUntil && !map.getModel().mapViewPosition.animationInProgress() && options.getBoolean("zoom",true)){
            int current=automatic.target();
            int level=stableZoom(current,fix.kmh,turn);
            if(first && level!=current){
                stopPan();
                map.getModel().mapViewPosition.setMapPosition(
                        new org.mapsforge.core.model.MapPosition(zoomCenter(first,from,here),(double)level,map.getMapRotation()),false);
                zoomAt=now;
                return;
            }
            if(isShown() && (now-zoomAt>=3500 || level==current || turn>=0 && level>current)){
                int predicted=turn<0?-1:Math.max(0,turn-(int)Math.round(fix.kmh/3.6*3));
                int upcoming=stableZoom(level,fix.kmh,predicted);
                automatic.update(here,level,upcoming);
                if(level!=current)zoomAt=now;
            }
        }else automatic.cancel();
        if(!automatic.busy() && renderer instanceof AheadTiles && isShown())
            ((AheadTiles)renderer).ahead(map,here,heading,fix.kmh,now);
        double shift=LocalRoute.distance(from.latitude,from.longitude,here.latitude,here.longitude);
        if(!first && fix.kmh<3 && shift<Math.min(10,fix.accuracy))return;
        if(first || shift>150){stopPan();map.setCenter(here);}
        else if(shift>.4)panTo(from,here);
    }

    private void direction(float mapAngle,float course,boolean animate){
        targetRotation=mapAngle;targetCourse=course;
        turnMillis=MotionOptions.turn(getContext());
        if(!animate || !hasDirection || turnMillis==0 || !android.animation.ValueAnimator.areAnimatorsEnabled()){
            stopSpin();applyDirection(mapAngle,course);
        }else if(!spinning && Math.abs(arc(rotation,mapAngle))+Math.abs(arc(arrowCourse,course))>.05f){
            spinFrame=System.nanoTime();
            spinning=true;
            Choreographer.getInstance().postFrameCallback(turnFrame);
        }
        hasDirection=true;
    }
    static float arc(float a,float b){return ((b-a)%360+540)%360-180;}
    private void applyDirection(float angle,float course){
        arrowCourse=course%360;
        arrow.course(arrowCourse);
        if(rotation!=angle%360){rotation=angle%360;rotateMap();}
    }
    private Style style;
    private boolean listening, tilted, selecting;
    void picking(boolean value){
        if(returnToGps!=null)removeCallbacks(returnToGps);
        selecting=value;
        if(value)ribbon.setVisibility(GONE);
        configure();
    }
    private float rotation;
    private boolean tracking;
    private Boolean pending;
    private final Runnable switchLight=()->{
        if (pending!=null) setNight(pending);
        pending=null;
    };

    static SharedPreferences settings(Context context) {
        return context.getSharedPreferences("map_scene",Context.MODE_PRIVATE);
    }

    static boolean initialNight(Context context) {
        SharedPreferences p=settings(context);
        int mode=p.getInt("mode",0);
        return mode==2 || (mode==0 && p.getBoolean("lastNight",false));
    }

    static void options(Context context) {
        SharedPreferences p=settings(context);
        DriveUi ui=new DriveUi(context);
        LinearLayout box=ui.column();
        box.setPadding(ui.dp(16),ui.dp(8),ui.dp(16),ui.dp(16));
        box.setBackground(ui.look.backdrop());
        ScrollView scroll=new ScrollView(context);
        scroll.addView(box);
        AlertDialog dialog=new DriveDialog(context).setView(scroll).create();
        ui.add(box,ui.title("Kartenansicht",20,DriveUi.TEXT));
        ui.add(box,ui.text("Ausrichtung bei GPS-Nachführung",14,DriveUi.TEXT));
        boolean north=p.getBoolean("northUp",false);
        for(int i=0;i<2;i++){
            boolean fixed=i==1;
            String name=fixed ? "Pfeil dreht · Norden oben" : "Karte dreht · Fahrtrichtung oben";
            ui.add(box,ui.button(name,DriveUi.GREEN,north==fixed,()->{
                p.edit().putBoolean("northUp",fixed).apply();
                dialog.dismiss();
            }));
        }
        MountCompass.controls(context,ui,box,dialog::dismiss);
        ui.add(box,ui.text("Beleuchtung",14,DriveUi.TEXT));
        String[] names={"Automatisch · Lichtsensor","Tag","Nacht"};
        for (int i=0;i<names.length;i++) {
            int mode=i;
            ui.add(box,ui.button(names[i],DriveUi.BLUE,p.getInt("mode",0)==i,()->{
                p.edit().putInt("mode",mode).apply();
                dialog.dismiss();
            }));
        }
        CheckBox details=new CheckBox(context);
        details.setText(R.string.nav_detailed_day);
        details.setTextColor(DriveUi.TEXT);
        details.setMinHeight(ui.dp(48));
        details.setChecked(p.getBoolean("detailedDay",false));
        details.setOnCheckedChangeListener((button,checked)->p.edit().putBoolean("detailedDay",checked).apply());
        ui.add(box,details);
        ui.action(box,"Neigung · "+p.getInt("angle",38)+"°",DriveUi.BLUE,()->{
            dialog.dismiss();
            new DriveDialog(context).setTitle("Kartenneigung").setItems(new String[]{"20°","30°","38°","45°"},
                    (d,i)->p.edit().putInt("angle",new int[]{20,30,38,45}[i]).putBoolean("tilt",true).apply()).show();
        });
        boolean tilt=p.getBoolean("tilt",true);
        ui.action(box,tilt ? "Zur flachen Ansicht" : "Zur Schrägansicht",DriveUi.GREEN,()->{
            p.edit().putBoolean("tilt",!tilt).apply();
            dialog.dismiss();
        });
        ui.action(box,Edition.OBD?"Fahransicht und OBD":"Fahransicht",DriveUi.BLUE,()->{dialog.dismiss();NavTools.options(context);});
        dialog.show();
    }

    MapScene(MapView vector) {
        super(vector.getContext());
        map=vector;
        // Mapsforge normally zooms into the tapped street. When following,
        // use the same fixed centre as pinch and the +/- buttons instead.
        taps=new GestureDetector(getContext(),new GestureDetector.SimpleOnGestureListener(){
            @Override public boolean onDoubleTapEvent(MotionEvent event){
                if(event.getActionMasked()==MotionEvent.ACTION_UP && tracking && !pinching)
                    zoomBy(1);
                return true;
            }
        });
        style=Style.forMode(getContext(),initialNight(getContext()));
        prefs=settings(getContext());
        compass=new MountCompass(getContext(),()->{
            if(tracking && !selecting && !touching && !Double.isFinite(override) && vehicle!=null)orient(true);
        });
        sensors=getContext().getSystemService(SensorManager.class);
        light=sensors==null ? null : sensors.getDefaultSensor(Sensor.TYPE_LIGHT);
        if (map.getLayerManager().getLayers().size()>0) {
            renderer=(TileRendererLayer)map.getLayerManager().getLayers().get(0);
            buildings=new BuildingLayer(renderer.getMapDataStore());
            buildings.dark=style==Style.NIGHT;
            map.getLayerManager().getLayers().add(buildings);
        } else { renderer=null; buildings=null; }
        automatic=new MapZoom(map,renderer instanceof AheadTiles?(AheadTiles)renderer:null);
        addView(map,-1,-1);
        arrow=new VehicleArrow(getContext());
        ui=new DriveUi(getContext());
        int side=ui.dp(56);
        arrow.setVisibility(GONE);
        addView(arrow,side,side);
        street=ui.title("",14,DriveUi.TEXT);
        street.setBackground(ui.panel(DriveUi.OVERLAY,12,DriveUi.BORDER));
        street.setPadding(ui.dp(10),ui.dp(5),ui.dp(10),ui.dp(5));
        street.setMaxLines(2);street.setEllipsize(android.text.TextUtils.TruncateAt.END);
        street.setVisibility(GONE);
        addView(street,-2,-2);
        ribbon=new RouteRibbon(getContext());addView(ribbon,-1,-2);
        map.getMapScaleBar().setVisible(false);
    }

    private final SharedPreferences.OnSharedPreferenceChangeListener changed=(prefs,key)->{ if (!"lastNight".equals(key)) configure(); };

    private void configure() {
        stopSensor();
        if(isAttachedToWindow() && isShown() && !selecting)compass.start();
        tilted=!selecting && prefs.getBoolean("tilt",true);
        arrow.angle=prefs.getInt("angle",38);arrow.pitch(tilted);arrow.invalidate();
        if(buildings!=null)buildings.pitch=arrow.angle;
        orient(tracking);
        if (buildings!=null) { buildings.raised=tilted; buildings.requestRedraw(); }
        requestLayout();
        int mode=prefs.getInt("mode",0);
        if (mode!=0) {
            setNight(mode==2);
            return;
        }
        if (light!=null && isShown()) listening=sensors.registerListener(this,light,SensorManager.SENSOR_DELAY_NORMAL);
        if (listening) setNight(style==Style.NIGHT);
        else if (light==null || isShown()) {
            int ui=getResources().getConfiguration().uiMode;
            setNight((ui & Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES);
        }
    }

    private void stopSensor() {
        compass.stop();
        if (listening) sensors.unregisterListener(this);
        listening=false;
        pending=null;
        removeCallbacks(switchLight);
    }

    // LayerManager skips frameFinished while scale and zoom disagree. Allow
    // normal pinch/zoom transitions, then repair a stranded scale in place.
    static final class ZoomGuard {
        private long since=-1;
        private byte level;
        private double scale;
        boolean check(org.mapsforge.map.model.MapViewPosition position,boolean interacting,long now){
            if(interacting || !position.animationInProgress()){since=-1;return false;}
            byte z=position.getZoomLevel();
            double s=position.getScaleFactor();
            if(since<0 || z!=level || s!=scale){
                since=now;level=z;scale=s;return false;
            }
            if(now-since<1000)return false;
            position.setZoomLevel(z,false);
            since=-1;
            return true;
        }
    }
    private final ZoomGuard zoomGuard=new ZoomGuard();
    private final Runnable checkZoom=new Runnable(){
        public void run(){
            if(!isAttachedToWindow())return;
            if(zoomGuard.check(map.getModel().mapViewPosition,touching || !isShown(),android.os.SystemClock.uptimeMillis()))
                map.getLayerManager().redrawLayers();
            postDelayed(this,500);
        }
    };

    @Override protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        postDelayed(checkZoom,500);
        getViewTreeObserver().addOnPreDrawListener(placeArrow);
        prefs.registerOnSharedPreferenceChangeListener(changed);
        configure();
    }

    @Override protected void onDetachedFromWindow() {
        automatic.cancel();
        removeCallbacks(checkZoom);
        map.animate().cancel();map.setAlpha(1f);
        stopPan();
        stopSpin();
        if(returnToGps!=null)removeCallbacks(returnToGps);
        touching=pinching=beganFollowing=catchUp=false;
        getViewTreeObserver().removeOnPreDrawListener(placeArrow);
        prefs.unregisterOnSharedPreferenceChangeListener(changed);
        stopSensor();
        super.onDetachedFromWindow();
    }

    @Override public void onVisibilityAggregated(boolean visible) {
        super.onVisibilityAggregated(visible);
        if (visible) configure(); else {automatic.cancel();stopSensor();}
    }

    @Override public void onAccuracyChanged(Sensor sensor,int accuracy) {}
    @Override public void onSensorChanged(SensorEvent event) {
        if (!listening || event.values[0]<0) return;
        boolean dark=style==Style.NIGHT;
        boolean next=MapMode.desired(dark,event.values[0]);
        if (next==dark) {
            pending=null;
            removeCallbacks(switchLight);
        } else if (pending==null) {
            pending=next;
            postDelayed(switchLight,MapMode.DELAY);
        }
    }

    private void setNight(boolean value) {
        if (prefs.getInt("mode",0)==0 && prefs.getBoolean("lastNight",false)!=value)
            prefs.edit().putBoolean("lastNight",value).apply();
        Style next=Style.forMode(getContext(),value);
        if (renderer==null) return;
        if (style==next) {
            map.animate().cancel();
            map.setAlpha(1f);
            return;
        }
        map.animate().cancel();
        map.animate().alpha(.48f).setDuration(180).withEndAction(()->{
            if(!isAttachedToWindow()){map.setAlpha(1f);return;}
            changeTheme(next);
            map.animate().alpha(1f).setDuration(440).start();
        }).start();
    }
    private void changeTheme(Style next){
        style=next;
        buildings.dark=style==Style.NIGHT;
        // Force Mapsforge to paint the entire tile, including reused bitmap backgrounds.
        map.getModel().displayModel.setBackgroundColor(style.background);
        org.mapsforge.map.rendertheme.rule.RenderThemeFuture previous=renderer.getRenderThemeFuture();
        renderer.setXmlRenderTheme(style.theme(getContext()));
        renderer.getTileCache().purge();
        if (previous!=null) previous.decrementRefCount();
        renderer.requestRedraw();
    }

    private LatLong vehicle;
    private final float[] pixel=new float[2];
    private final ViewTreeObserver.OnPreDrawListener placeArrow=this::projectArrow;

    boolean hasEstimate(){return Double.isFinite(override) && vehicle!=null;}

    void recenter(){
        if(returnToGps!=null)removeCallbacks(returnToGps);
        stopPan();
        map.getModel().mapViewPosition.setPivot(null);
        if(vehicle!=null)map.setCenter(vehicle);
    }

    void centerHeading(){
        compass.center(getContext());
        stopSpin();
        hasBearing=false;
        orient(true);
    }

    void orient(boolean follow) {
        tracking=follow && !selecting;
        if(!tracking){automatic.cancel();stopPan();}
        double bearing=Double.isFinite(override)?override:compass.heading(DriveService.heading);
        boolean north=prefs.getBoolean("northUp",false);
        // Keep the frame still while the user is exploring the map.
        float degrees=north || selecting ? 0 : tracking ? -MapMode.course(true,bearing) : rotation;
        // At launch or after a confirmed reversal, do not slide the map backwards
        // while a long 180-degree animation is catching up with the current bearing.
        float pointer=MapMode.course(true,bearing)+degrees;
        boolean largeTurn=Math.max(Math.abs(arc(rotation,degrees)),Math.abs(arc(arrowCourse,pointer)))>115;
        if(!touching){
            direction(degrees,pointer,tracking && hasBearing && !largeTurn);
            hasBearing=Double.isFinite(bearing);
        }
        if(selecting)street.setVisibility(GONE);
        arrow.setContentDescription(Double.isFinite(bearing) ? "GPS-Fahrtrichtung" : "GPS-Position");
        arrow.setVisibility(vehicle!=null ? VISIBLE : INVISIBLE);
        projectArrow();
    }

    // Follow map animations even between GPS fixes. Mapsforge applies rotation,
    // the Android view matrix adds perspective and scaling.
    private boolean projectArrow(){
        if(vehicle==null || !isShown())return true;
        if(tracking){
            arrow.setTranslationX(0);
            arrow.setTranslationY(0);
            arrow.setAlpha(1f);
            return true;
        }
        org.mapsforge.core.model.Point p=map.getMapViewProjection().toPixels(vehicle,true);
        if(p==null || p.x<0 || p.y<0 || p.x>map.getWidth() || p.y>map.getHeight()){
            arrow.setAlpha(0f);
            return true;
        }
        pixel[0]=(float)p.x;
        pixel[1]=(float)p.y;
        map.getMatrix().mapPoints(pixel);
        arrow.setTranslationX(map.getLeft()+pixel[0]-arrow.getLeft()-arrow.getWidth()/2f);
        arrow.setTranslationY(map.getTop()+pixel[1]-arrow.getTop()-arrow.getHeight()/2f);
        arrow.setAlpha(1f);
        return true;
    }

    private void rotateMap() {
        int w=map.getWidth(),h=map.getHeight();
        if(w==0 || h==0 || (appliedWidth==w && appliedHeight==h && appliedAngle==rotation))return;
        appliedWidth=w;appliedHeight=h;appliedAngle=rotation;
        map.rotate(new Rotation(rotation,w/2f,h/2f));
    }

    private View upperBar;
    private View[] lowerBars=new View[0];
    void surroundingBars(View top,View... bottom){
        upperBar=top;lowerBars=bottom;
        requestLayout();
    }
    private static int barHeight(View bar,boolean hidden){
        if(bar==null || (bar.getVisibility()==GONE)!=hidden || bar.getParent()==null)return 0;
        // A GONE view retains the actual extent of its last visible layout.
        int h=hidden?bar.getHeight():bar.getMeasuredHeight();
        if(bar.getLayoutParams() instanceof ViewGroup.MarginLayoutParams){
            ViewGroup.MarginLayoutParams p=(ViewGroup.MarginLayoutParams)bar.getLayoutParams();
            h+=p.topMargin+p.bottomMargin;
        }
        return h;
    }
    static int centerY(int height,int above,int below,boolean ahead){
        int visible=height-above-below;
        if(visible<=0)return height/2;
        return above+(ahead?Math.round(visible*.60f):visible/2);
    }
    private int below(boolean hidden){
        int below=0;
        for(View v:lowerBars)below+=barHeight(v,hidden);
        return below;
    }
    private int anchor(int height){
        return centerY(height,barHeight(upperBar,true),below(true),tilted && !prefs.getBoolean("northUp",false));
    }
    int displayCenterY(){return anchor(getHeight());}
    void drawForDisplay(android.graphics.Canvas canvas){
        long time=getDrawingTime();
        drawChild(canvas,map,time);
        if(arrow.getVisibility()==VISIBLE)drawChild(canvas,arrow,time);
    }
    static int surfaceHeight(int height,int cy,int top,int bottom,boolean tilted){
        // Size the tile buffer for the fully expanded viewport even with bars
        // visible. A fade must not recreate the buffer or change perspective.
        int full=height+top+bottom;
        int reach=2*Math.max(cy+top,height-cy+bottom);
        return Math.max(reach,tilted?Math.round(full*1.37f):full);
    }
    @Override protected void onMeasure(int widthSpec,int heightSpec) {
        super.onMeasure(widthSpec,heightSpec);
        if(street.getVisibility()==VISIBLE)street.measure(MeasureSpec.makeMeasureSpec(Math.max(1,getMeasuredWidth()-ui.dp(144)),MeasureSpec.AT_MOST),MeasureSpec.makeMeasureSpec(0,MeasureSpec.UNSPECIFIED));
        // Expand the tile surface in both directions around the stable screen pivot.
        int height=getMeasuredHeight(),cy=anchor(height);
        int extent=surfaceHeight(height,cy,barHeight(upperBar,false),below(false),tilted);
        map.measure(MeasureSpec.makeMeasureSpec(getMeasuredWidth(),MeasureSpec.EXACTLY),
                MeasureSpec.makeMeasureSpec(extent,MeasureSpec.EXACTLY));
    }

    @Override protected void onLayout(boolean changed,int left,int top,int right,int bottom) {
        int w=right-left,h=bottom-top;
        int cy=anchor(h);
        int mh=map.getMeasuredHeight();
        int tile=map.getModel().displayModel.getTileSize();
        long memory=Runtime.getRuntime().maxMemory();
        double factor=frameFactor(w,mh,tile,memory);
        org.mapsforge.map.model.FrameBufferModel buffer=map.getModel().frameBufferModel;
        if(w>0 && mh>0 && buffer.getOverdrawFactor()!=factor)buffer.setOverdrawFactor(factor);
        if(renderer!=null && renderer.getTileCache() instanceof org.mapsforge.map.layer.cache.InMemoryTileCache){
            org.mapsforge.map.layer.cache.InMemoryTileCache cache=
                    (org.mapsforge.map.layer.cache.InMemoryTileCache)renderer.getTileCache();
            int capacity=cacheCapacity(w,mh,tile,memory);
            if(capacity>cache.getCapacity())cache.setCapacity(capacity);
        }
        map.layout(0,cy-mh/2,w,cy-mh/2+mh);
        map.setPivotX(w/2f);
        map.setPivotY(mh/2f);
        map.setCameraDistance(Math.max(1,h+barHeight(upperBar,false)+below(false))*3f*getResources().getDisplayMetrics().densityDpi/72f);
        map.setRotationX(tilted ? arrow.angle : 0);
        automatic.setBase(tilted ? 1.30f : 1);
        int r=arrow.getLayoutParams().width/2;
        arrow.layout(w/2-r,cy-r,w/2+r,cy+r);
        if(street.getVisibility()==VISIBLE){
            int d=ui.dp(8),edge=h-d*3;
            street.layout(d,edge-street.getMeasuredHeight(),Math.min(w-d*9,d+street.getMeasuredWidth()),edge);
        }
        ribbon.layout(0,0,w,ribbon.getMeasuredHeight());
        rotateMap();
    }

    private static int tileLimit(int tile,long memory){
        long budget=memory/5/(4L*tile*tile);
        // On the A71 the tilted full-screen buffer can overlap eight rows
        // and columns, plus up to five look-ahead tiles.
        if(memory>=(256L<<20) && tile<=704)budget=Math.max(budget,69);
        return (int)Math.max(48,Math.min(256,budget));
    }

    static double frameFactor(int w,int h,int tile,long memory){
        double diagonal=Math.hypot(w,h);
        if(diagonal==0)return 1.2;
        // Double buffering, four bytes per pixel. Bound the extra area and
        // leave cache slots for tiles that straddle the edges and for turns.
        double baseline=1.2*diagonal;
        double maxSide=Math.sqrt(baseline*baseline+memory/12.0/8);
        double cachedSide=(Math.floor(Math.sqrt(tileLimit(tile,memory)-5))-1)*tile;
        return Math.max(1.2,Math.min(1.40,Math.min(maxSide,cachedSide)/diagonal));
    }

    static int cacheCapacity(int w,int h,int tile,long memory){
        int side=(int)Math.ceil(Math.hypot(w,h)*frameFactor(w,h,tile,memory)/tile)+3;
        return Math.min(tileLimit(tile,memory),side*side);
    }
}
