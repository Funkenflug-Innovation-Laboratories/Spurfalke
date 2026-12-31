package at.mlautner.morlidrive;

import android.animation.Animator;
import android.animation.AnimatorListenerAdapter;
import android.animation.ValueAnimator;
import android.content.Context;
import android.view.MotionEvent;
import android.view.View;
import android.view.animation.PathInterpolator;
import android.widget.FrameLayout;

/** Only the drive page stays mounted after a transition. Never snapshot forms or the map. */
final class PageStack extends FrameLayout {
    private View current;
    private ValueAnimator transition;

    PageStack(Context context){super(context);}

    void finishTransition(){
        if(transition!=null)transition.end();
    }

    private void retire(View old,View drive){
        if(old==null)return;
        if(old==drive)old.setVisibility(GONE);
        else removeView(old);
    }

    void show(View next,View drive,int direction,int millis){
        finishTransition();
        View old=current;
        current=next;
        if(old==next)return;
        if(next.getParent()==null)addView(next,new LayoutParams(-1,-1));
        else next.bringToFront();
        next.setVisibility(VISIBLE);
        if(old==null || old.getParent()!=this || !isAttachedToWindow() || !isLaidOut() || millis==0 || direction==0){
            retire(old,drive);
            return;
        }
        int accessibility=old.getImportantForAccessibility();
        old.setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        // Keep both pages side by side so text never appears on top of a moving map.
        float distance=direction*getWidth();
        next.setTranslationX(distance);
        transition=ValueAnimator.ofFloat(0,1);
        transition.setDuration(millis);
        transition.setInterpolator(new PathInterpolator(.28f,.22f,.20f,1));
        transition.addUpdateListener(animation->{
            float t=animation.getAnimatedFraction();
            old.setAlpha(1-.42f*t);
            old.setTranslationX(-distance*t);
            old.setScaleX(1-.035f*t);
            old.setScaleY(1-.035f*t);
            next.setTranslationX(distance*(1-t));
            next.setAlpha(.76f+.24f*t);
            float scale=1-.025f*(1-t);
            next.setScaleX(scale);
            next.setScaleY(scale);
        });
        transition.addListener(new AnimatorListenerAdapter(){
            @Override public void onAnimationEnd(Animator animator){
                transition=null;
                retire(old,drive);
                old.setImportantForAccessibility(accessibility);
                old.setAlpha(1);old.setTranslationX(0);
                old.setScaleX(1);old.setScaleY(1);
                next.setAlpha(1);next.setTranslationX(0);
                next.setScaleX(1);next.setScaleY(1);
            }
        });
        transition.start();
    }

    @Override public boolean dispatchTouchEvent(MotionEvent event){
        if(event.getActionMasked()==MotionEvent.ACTION_DOWN)finishTransition();
        return super.dispatchTouchEvent(event);
    }

    @Override protected void onDetachedFromWindow(){
        finishTransition();
        super.onDetachedFromWindow();
    }
}
