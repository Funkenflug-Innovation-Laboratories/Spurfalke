package at.mlautner.morlidrive;

import android.animation.Animator;
import android.animation.AnimatorListenerAdapter;
import android.animation.ValueAnimator;
import android.os.SystemClock;
import org.mapsforge.core.model.LatLong;
import org.mapsforge.map.android.view.MapView;
import org.mapsforge.map.model.MapViewPosition;

/** Automatic zoom. Keep the coarser of the two layers under the camera
 * throughout each step, so the viewport never shrinks inside its frame. */
final class MapZoom {
    private final MapView map;
    private final MapViewPosition position;
    private final AheadTiles layer;
    private LatLong focus;
    private int goal=-1,from,to;
    private long deadline;
    private float base=1,scale=1;
    private ValueAnimator animation;
    private final Runnable retry=this::prepare;

    MapZoom(MapView map,AheadTiles layer){
        this.map=map;
        this.layer=layer;
        position=map.getModel().mapViewPosition;
    }

    static int step(int from,int goal){return from+Integer.compare(goal,from);}
    static float magnification(boolean closer,float progress){
        return (float)Math.pow(2,closer?progress:1-progress);
    }
    void setBase(float value){base=value;apply(scale);}
    private void apply(float value){
        scale=value;
        map.setScaleX(base*scale);
        map.setScaleY(base*scale);
    }
    int target(){return goal<0?position.getZoomLevel():goal;}
    boolean busy(){return goal>=0;}

    void update(LatLong point,int desired,int upcoming){
        focus=point;
        int level=position.getZoomLevel();
        if(animation!=null){goal=desired;return;}
        if(desired==level){
            cancel();
            if(upcoming!=level && layer!=null)layer.prepare(map,point,step(level,upcoming));
            return;
        }
        if(desired==goal)return;
        goal=desired;
        schedule();
    }
    private void schedule(){
        map.removeCallbacks(retry);
        from=position.getZoomLevel();
        if(from==goal){goal=-1;return;}
        to=step(from,goal);
        deadline=SystemClock.uptimeMillis()+1000;
        prepare();
    }
    private void prepare(){
        if(!busy() || !map.isShown() || position.getZoomLevel()!=from ||
                position.animationInProgress()){cancel();return;}
        if(layer!=null && !layer.prepare(map,focus,to) && SystemClock.uptimeMillis()<deadline){
            map.postDelayed(retry,80);
            return;
        }
        if(!ValueAnimator.areAnimatorsEnabled()){
            position.setZoomLevel((byte)goal,false);
            goal=-1;
            return;
        }
        position.setPivot(null);
        boolean closer=to>from;
        if(!closer){
            position.setZoomLevel((byte)to,false);
            apply(2);
        }
        animation=ValueAnimator.ofFloat(0,1);
        animation.setDuration(closer?850:1050);
        animation.setInterpolator(new android.view.animation.AccelerateDecelerateInterpolator());
        animation.addUpdateListener(v->apply(magnification(closer,(float)v.getAnimatedValue())));
        animation.addListener(new AnimatorListenerAdapter(){
            @Override public void onAnimationEnd(Animator a){
                if(a!=animation)return;
                animation=null;
                if(closer && position.getZoomLevel()==from)position.setZoomLevel((byte)to,false);
                apply(1);
                if(position.getZoomLevel()!=to){goal=-1;return;}
                schedule();
            }
        });
        animation.start();
    }
    void cancel(){
        map.removeCallbacks(retry);
        goal=-1;
        if(animation==null)return;
        ValueAnimator running=animation;
        animation=null;
        running.cancel();
        if(scale>=Math.sqrt(2) && position.getZoomLevel()==Math.min(from,to))
            position.setZoomLevel((byte)Math.max(from,to),false);
        apply(1);
    }
}
