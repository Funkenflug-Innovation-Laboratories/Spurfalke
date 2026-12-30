package at.mlautner.morlidrive;

import android.view.DragEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ScrollView;
import java.util.ArrayList;
import java.util.function.BiConsumer;
import java.util.function.BooleanSupplier;

/** One local drag at a time. Only a drop inside the grid commits the preview. */
final class MeterGrid extends ViewGroup implements View.OnDragListener {
    private final ScrollView window;
    private final int columns,margin,rowHeight,edge,step;
    private final BooleanSupplier allowed;
    private final BiConsumer<Integer,Integer> moved;
    private final ArrayList<View> order=new ArrayList<>();
    private final int[] location=new int[2];
    private View held;
    private int origin=-1,dy;
    private float x,y;
    private boolean animate;

    MeterGrid(ScrollView window,int columns,BooleanSupplier allowed,BiConsumer<Integer,Integer> moved){
        super(window.getContext());
        this.window=window;
        this.columns=columns;
        this.allowed=allowed;
        this.moved=moved;
        window.setOnDragListener(this);
        float density=getResources().getDisplayMetrics().density;
        margin=Math.round(4*density);
        rowHeight=Math.round(168*density);
        edge=Math.round(56*density);
        step=Math.round(6*density);
    }

    void addMeter(View meter,boolean wide){
        order.add(meter);
        addView(meter,new LayoutParams(wide?LayoutParams.MATCH_PARENT:LayoutParams.WRAP_CONTENT,rowHeight-2*margin));
        meter.setOnLongClickListener(v->{
            if(held!=null || !allowed.getAsBoolean())return true;
            held=v;
            origin=order.indexOf(v);
            if(v.startDragAndDrop(null,new DragShadowBuilder(v),this,0))v.setAlpha(.28f);
            else cancel();
            return true;
        });
    }

    private boolean wide(View child){return child.getLayoutParams().width==LayoutParams.MATCH_PARENT;}

    @Override protected void onMeasure(int widthSpec,int heightSpec){
        int width=MeasureSpec.getSize(widthSpec),column=0,rows=0;
        for(View child:order){
            int span=wide(child)?columns:1;
            if(column+span>columns)column=0;
            if(column==0)rows++;
            child.measure(MeasureSpec.makeMeasureSpec(Math.max(0,width*span/columns-2*margin),MeasureSpec.EXACTLY),
                    MeasureSpec.makeMeasureSpec(rowHeight-2*margin,MeasureSpec.EXACTLY));
            column=(column+span)%columns;
        }
        setMeasuredDimension(width,resolveSize(rows*rowHeight,heightSpec));
    }

    @Override protected void onLayout(boolean changed,int left,int top,int right,int bottom){
        int col=0,row=0;
        for(View child:order){
            int span=wide(child)?columns:1;
            if(col+span>columns){row++;col=0;}
            int nextX=col*getWidth()/columns+margin,nextY=row*rowHeight+margin;
            float oldX=child.getX(),oldY=child.getY();
            child.layout(nextX,nextY,nextX+child.getMeasuredWidth(),nextY+child.getMeasuredHeight());
            if(animate && child!=held && (oldX!=nextX || oldY!=nextY)){
                child.animate().cancel();
                child.setTranslationX(oldX-nextX);
                child.setTranslationY(oldY-nextY);
                child.animate().translationX(0).translationY(0).setDuration(145).start();
            }
            col+=span;
            if(col==columns){row++;col=0;}
        }
        animate=false;
    }

    private boolean preview(){
        window.getLocationInWindow(location);
        float px=x+location[0],py=y+location[1];
        getLocationInWindow(location);
        px-=location[0];py-=location[1];
        if(px<0 || px>=getWidth() || py<0 || py>=getHeight())return false;
        int target=-1;
        for(int i=0;i<order.size();i++){
            View child=order.get(i);
            if(py<child.getTop()-margin || py>=child.getBottom()+margin)continue;
            target=i;
            if(px<child.getRight()+margin)break;
        }
        if(target<0)return false;
        if(order.get(target)!=held){
            order.remove(held);
            order.add(target,held);
            animate=true;
            requestLayout();
        }
        return true;
    }

    private final Runnable pan=new Runnable(){
        @Override public void run(){
            if(held==null || dy==0 || !window.canScrollVertically(dy))return;
            window.scrollBy(0,dy);
            preview();
            window.postOnAnimation(this);
        }
    };

    boolean dragging(){return held!=null;}

    void cancel(){
        window.removeCallbacks(pan);
        dy=0;
        if(held==null)return;
        held.setAlpha(1);
        order.remove(held);
        order.add(origin,held);
        held=null;
        animate=true;
        requestLayout();
    }

    @Override protected void onDetachedFromWindow(){
        cancel();
        super.onDetachedFromWindow();
    }

    @Override public boolean onDrag(View view,DragEvent e){
        if(e.getLocalState()!=this || held==null)return false;
        switch(e.getAction()){
            case DragEvent.ACTION_DRAG_STARTED:return true;
            case DragEvent.ACTION_DRAG_LOCATION:
                x=e.getX();y=e.getY();
                preview();
                dy=y<edge?-step:y>window.getHeight()-edge?step:0;
                window.removeCallbacks(pan);
                if(dy!=0)window.postOnAnimation(pan);
                return true;
            case DragEvent.ACTION_DRAG_EXITED:
                window.removeCallbacks(pan);
                return true;
            case DragEvent.ACTION_DROP:
                x=e.getX();y=e.getY();
                if(!allowed.getAsBoolean() || !preview()){cancel();return false;}
                int from=origin,to=order.indexOf(held);
                cancel();
                if(from!=to)moved.accept(from,to);
                return true;
            case DragEvent.ACTION_DRAG_ENDED:cancel();return true;
            default:return true;
        }
    }
}
