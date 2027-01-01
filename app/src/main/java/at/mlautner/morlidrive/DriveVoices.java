package at.mlautner.morlidrive;

import android.content.Context;

/** Main-thread events. One short-lived pending line, never a backlog of old remarks. */
final class DriveVoices {
    private static VoiceEvent pending;
    private static long queuedAt, lastMissed=-1;
    private static RouteOverlay.Trip rerouted;

    static void clear(){
        pending=null;
        rerouted=null;
    }

    static void queue(VoiceEvent event,long now,RouteOverlay.Trip route){
        if(event==VoiceEvent.MISSED && lastMissed>=0 && now-lastMissed<90000)return;
        if(event==VoiceEvent.START && pending==VoiceEvent.ARRIVAL)return;
        pending=event;
        queuedAt=now;
        rerouted=route;
    }

    static boolean clearToSpeak(RouteOverlay.Trip trip,TripEngine.Fix fix,long now){
        if(trip==null)return true;
        if(trip.editing || trip.off>0 || trip.job!=null || trip.guidance==null ||
                Navigator.stale(fix,now) || !fix.valid() || fix.accuracy>25)return false;
        Guidance g=trip.guidance;
        return g.gap<=30 && !g.arrived && g.meters>Math.max(80,fix.kmh*3.5);
    }

    static void tick(Context c,long now){
        if(pending==null)return;
        RouteOverlay.Trip active=RouteOverlay.active;
        if(now<queuedAt || now-queuedAt>15000 ||
                pending==VoiceEvent.MISSED && rerouted!=active ||
                pending==VoiceEvent.ARRIVAL && active!=null ||
                !pending.enabled(NavTools.prefs(c))){
            clear();return;
        }
        if(now-queuedAt<1200 || NavTools.busy() || VoicePlayer.active() ||
                !clearToSpeak(active,DriveService.latest,now))return;
        VoiceEvent event=pending;
        clear();
        if(NavTools.announce(c,event) && event==VoiceEvent.MISSED)lastMissed=now;
    }

    /** A recent approach followed by two distinct, moving, off-route positions. */
    static final class Turn {
        private long approach=-1,previous=-1;
        private int away;
        void observe(TripEngine.Fix f,boolean offRoute,boolean approaching){
            if(f.mono<=previous)return;
            if(previous>=0 && f.mono-previous>5000){approach=-1;away=0;}
            previous=f.mono;
            if(!f.valid() || f.accuracy>20 || f.kmh<5){approach=-1;away=0;return;}
            if(offRoute)away++;
            else{
                if(away>0)approach=-1;
                away=0;
                if(approaching)approach=f.mono;
            }
        }
        boolean missed(long now){
            return away>=2 && approach>=0 && now>=previous && now-previous<3000 && now-approach<=16000;
        }
    }
}
