package at.mlautner.morlidrive;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.drawable.Drawable;
import android.view.Gravity;
import android.view.View;
import android.view.animation.PathInterpolator;
import android.widget.LinearLayout;

/** The last three children are the pinned tabs, even with shortcuts on their left. */
final class TabDock extends LinearLayout {
    private final Drawable indicator;
    private ValueAnimator slide;
    private float position,stretch;
    private int selected=-1;

    TabDock(Context context,DriveUi ui){
        super(context);
        setGravity(Gravity.CENTER_VERTICAL);
        setOrientation(HORIZONTAL);
        setWillNotDraw(false);
        indicator=ui.selection(28);
    }

    void select(int next,int millis){
        if(next==selected)return;
        if(slide!=null)slide.cancel();
        int previous=selected;
        selected=next;
        stretch=0;
        if(previous<0 || next<0 || millis==0 || !isLaidOut() || !isAttachedToWindow()){
            position=next;
            invalidate();
            return;
        }
        float start=position;
        slide=ValueAnimator.ofFloat(0,1);
        slide.setDuration(millis);
        slide.setInterpolator(new PathInterpolator(.28f,.22f,.20f,1f));
        slide.addUpdateListener(animation->{
            float t=animation.getAnimatedFraction();
            position=start+(next-start)*t;
            stretch=.15f*4*t*(1-t);
            invalidate();
        });
        slide.start();
    }

    @Override protected void onDraw(Canvas canvas){
        super.onDraw(canvas);
        if(selected<0 || getChildCount()<3)return;
        int base=getChildCount()-3;
        int index=Math.max(0,Math.min(1,(int)position));
        View a=getChildAt(base+index),b=getChildAt(base+index+1);
        float t=position-index;
        int width=a.getWidth(),height=a.getHeight();
        if(width<=0 || height<=0)return;
        float start=a.getLeft()+(b.getLeft()-a.getLeft())*t;
        float w=width+(b.getWidth()-width)*t;
        indicator.setBounds(0,0,width,height);
        canvas.save();
        canvas.translate(start-w*stretch/2,a.getTop());
        canvas.scale(w/width*(1+stretch),1-stretch*.42f,0,height*.5f);
        indicator.draw(canvas);
        canvas.restore();
    }

    @Override protected void onDetachedFromWindow(){
        if(slide!=null)slide.end();
        super.onDetachedFromWindow();
    }
}
