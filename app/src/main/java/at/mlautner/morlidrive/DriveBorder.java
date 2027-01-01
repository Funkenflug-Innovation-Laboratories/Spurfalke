package at.mlautner.morlidrive;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.*;
import android.os.SystemClock;
import android.view.View;

/** Non-interactive overlay. Only fresh signals from the active vehicle are eligible. */
final class DriveBorder extends View {
    static final int RED=0xffff403b,YELLOW=0xffffd326,GREEN=0xff34e67e;
    private final Paint stroke=new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float density;
    private int current;
    private ValueAnimator pulse;
    DriveBorder(Context c){
        super(c);
        density=getResources().getDisplayMetrics().density;
        stroke.setStyle(Paint.Style.STROKE);
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        setVisibility(GONE);
    }
    static int color(int mode,int brakes,int clutch){
        if((mode&ChassisMonitor.BRAKES)!=0 && brakes>=0){
            if((brakes&ChassisMonitor.ABS)!=0)return RED;
            if((brakes&ChassisMonitor.ESP)!=0)return YELLOW;
        }
        return (mode&ChassisMonitor.HALDEX)!=0 && clutch>0?GREEN:0;
    }
    void update(Store db){
        int mode=Edition.OBD && VwCluster.golfTdi(db)?ChassisMonitor.mode(db):0;
        if(mode==0 || !"1".equals(db.get(Cockpit97.key(db,"border"),"1"))){show(0);return;}
        long vehicle=db.activeVehicle(),now=SystemClock.elapsedRealtime();
        show(color(mode,ChassisMonitor.value(false,vehicle,now),ChassisMonitor.value(true,vehicle,now)));
    }
    void show(int tint){
        if(tint==current)return;
        current=tint;
        if(pulse!=null){pulse.cancel();pulse=null;}
        setVisibility(tint==0?GONE:VISIBLE);
        if(tint==0)return;
        setAlpha(1f);invalidate();
        if(ValueAnimator.areAnimatorsEnabled()){
            pulse=ValueAnimator.ofFloat(1f,.26f,1f);
            pulse.setDuration(1250);pulse.setRepeatCount(ValueAnimator.INFINITE);
            pulse.addUpdateListener(v->setAlpha((Float)v.getAnimatedValue()));pulse.start();
        }
    }
    @Override protected void onDetachedFromWindow(){show(0);super.onDetachedFromWindow();}
    @Override protected void onDraw(Canvas canvas){
        if(current==0)return;
        stroke.setColor(current);
        float inset=3*density,radius=18*density;
        for(int i=3;i>0;i--){
            stroke.setAlpha(i==1?255:i==2?50:20);
            stroke.setStrokeWidth(density*(i==1?5:i==2?12:21));
            canvas.drawRoundRect(inset,inset,getWidth()-inset,getHeight()-inset,radius,radius,stroke);
        }
    }
}
