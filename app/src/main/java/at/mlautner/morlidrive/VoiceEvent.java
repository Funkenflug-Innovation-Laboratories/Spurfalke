package at.mlautner.morlidrive;

import android.content.SharedPreferences;

/** Preserve the preference keys of the original two pause reminders. */
enum VoiceEvent {
    START("start","Fahrtbeginn","lastStart"),
    RIDE("ride","Unterwegs","lastRide"),
    LONG("distance","Lange Fahrt","lastDrive"),
    TRAFFIC("congestion","Stop-and-go","lastTraffic"),
    MISSED("missed","Ausfahrt oder Abbiegung verpasst","lastMissed"),
    ARRIVAL("arrival","Ziel erreicht","lastArrival"),
    FUEL("fuel","Tankvorgang gespeichert","lastFuel");

    final String key,label,cursor;
    static final String MASTER="automaticVoiceLines";
    VoiceEvent(String key,String label,String cursor){
        this.key=key;this.label=label;this.cursor=cursor;
    }
    String setting(){
        if(this==LONG)return "breakLong";
        if(this==TRAFFIC)return "breakTraffic";
        return "voiceEvent."+key;
    }
    boolean enabled(SharedPreferences p){
        if(!p.getBoolean("voice",true) || !p.getBoolean(MASTER,true))return false;
        if(this==RIDE)return RideTimer.Frequency.of(p.getString(RideTimer.KEY,"OFF"))!=RideTimer.Frequency.OFF;
        return p.getBoolean(setting(),true);
    }
}
