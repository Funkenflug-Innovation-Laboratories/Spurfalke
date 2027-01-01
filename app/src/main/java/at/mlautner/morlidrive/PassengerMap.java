package at.mlautner.morlidrive;

import android.app.Activity;
import android.graphics.Bitmap;
import android.os.Build;
import android.view.*;
import android.view.accessibility.AccessibilityManager;
import android.widget.*;

/** Full-bleed view of the sender's map while there are no live vehicle readings. */
@android.annotation.SuppressLint("ViewConstructor") // Created by ObdShareActivity, never inflated.
final class PassengerMap extends FrameLayout {
    private final Window window;
    private final ImageView picture;
    private final LinearLayout controls;
    private final Runnable hide=()->setControls(false);
    private int oldCutout,oldBarsBehavior;

    PassengerMap(Activity owner,DriveUi ui,int slot,Runnable disconnect){
        super(owner);
        window=owner.getWindow();
        setVisibility(GONE);
        setBackgroundColor(DriveUi.BACKGROUND);
        picture=new ImageView(owner);
        picture.setScaleType(ImageView.ScaleType.CENTER_CROP);
        picture.setContentDescription("Vollbildkarte · Platz "+(slot+1)+" · Bedienelemente ein- oder ausblenden");
        picture.setOnClickListener(v->setControls(controlsHidden()));
        addView(picture,-1,-1);

        controls=ui.row();
        controls.setPadding(ui.dp(14),ui.dp(12),ui.dp(14),0);
        TextView status=ui.title("Karte live · OBD offline",14,DriveUi.TEXT);
        status.setBackground(ui.panel(DriveUi.OVERLAY,24,0));
        status.setPadding(ui.dp(14),ui.dp(10),ui.dp(14),ui.dp(10));
        status.setCompoundDrawablesRelative(ui.icon(R.drawable.ic_maps,18,ui.look.accent),null,null,null);
        status.setCompoundDrawablePadding(ui.dp(8));
        status.setSingleLine(true);
        status.setMaxWidth(ui.dp(240));
        status.setAutoSizeTextTypeUniformWithConfiguration(11,14,1,android.util.TypedValue.COMPLEX_UNIT_SP);
        controls.addView(status,new LinearLayout.LayoutParams(-2,-2));
        controls.addView(new Space(owner),new LinearLayout.LayoutParams(0,0,1));
        ImageButton close=new ImageButton(owner);
        close.setContentDescription("Verbindung beenden");
        close.setBackground(ui.pressable(DriveUi.OVERLAY,24));
        close.setImageDrawable(ui.icon(R.drawable.ic_display_close,24,DriveUi.TEXT));
        close.setOnClickListener(v->disconnect.run());
        controls.addView(close,new LinearLayout.LayoutParams(ui.dp(48),ui.dp(48)));
        addView(controls,new LayoutParams(-1,-2,Gravity.TOP));

        TextView credit=ui.text("© OpenStreetMap-Mitwirkende · ODbL",11,DriveUi.TEXT);
        credit.setBackground(ui.panel(0xd9111517,12,0));
        credit.setPadding(ui.dp(9),ui.dp(4),ui.dp(9),ui.dp(4));
        LayoutParams bottom=new LayoutParams(-2,-2,Gravity.BOTTOM|Gravity.START);
        bottom.setMargins(ui.dp(12),0,ui.dp(12),ui.dp(12));
        addView(credit,bottom);
        setOnApplyWindowInsetsListener((v,insets)->{
            int left=0,top=0,right=0,base=0;
            if(Build.VERSION.SDK_INT>=28 && insets.getDisplayCutout()!=null){
                DisplayCutout cut=insets.getDisplayCutout();
                left=cut.getSafeInsetLeft();top=cut.getSafeInsetTop();
                right=cut.getSafeInsetRight();base=cut.getSafeInsetBottom();
            }
            controls.setPadding(ui.dp(14)+left,ui.dp(12)+top,ui.dp(14)+right,0);
            bottom.setMargins(ui.dp(12)+left,0,ui.dp(12)+right,ui.dp(12)+base);
            credit.setLayoutParams(bottom);
            return insets;
        });
    }

    private boolean controlsHidden(){
        return controls.getVisibility()!=VISIBLE || controls.getAlpha()<1;
    }

    private void setControls(boolean show){
        controls.removeCallbacks(hide);
        controls.animate().cancel();
        if(show){
            controls.setVisibility(VISIBLE);
            controls.setAlpha(1);
            AccessibilityManager access=getContext().getSystemService(AccessibilityManager.class);
            if(access==null || !access.isTouchExplorationEnabled())controls.postDelayed(hide,4000);
        }else{
            controls.animate().alpha(0).setDuration(180).withEndAction(()->controls.setVisibility(GONE)).start();
        }
    }

    void show(Bitmap image){
        picture.setImageBitmap(image);
        if(getVisibility()==VISIBLE)return;
        setVisibility(VISIBLE);
        immersive(true);
        requestApplyInsets();
        setControls(true);
    }

    void clear(){
        if(getVisibility()!=VISIBLE)return;
        controls.removeCallbacks(hide);
        controls.animate().cancel();
        picture.setImageDrawable(null);
        setVisibility(GONE);
        immersive(false);
    }

    private void immersive(boolean enabled){
        if(Build.VERSION.SDK_INT>=28){
            WindowManager.LayoutParams params=window.getAttributes();
            if(enabled)oldCutout=params.layoutInDisplayCutoutMode;
            params.layoutInDisplayCutoutMode=enabled?WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES:oldCutout;
            window.setAttributes(params);
        }
        if(Build.VERSION.SDK_INT>=30){
            window.setDecorFitsSystemWindows(!enabled);
            WindowInsetsController controller=window.getInsetsController();
            if(controller==null)return;
            if(enabled){
                oldBarsBehavior=controller.getSystemBarsBehavior();
                controller.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                controller.hide(WindowInsets.Type.systemBars());
            }else{
                controller.show(WindowInsets.Type.systemBars());
                controller.setSystemBarsBehavior(oldBarsBehavior);
            }
        }else{
            window.getDecorView().setSystemUiVisibility(enabled?
                    SYSTEM_UI_FLAG_IMMERSIVE_STICKY|SYSTEM_UI_FLAG_FULLSCREEN|SYSTEM_UI_FLAG_HIDE_NAVIGATION|
                    SYSTEM_UI_FLAG_LAYOUT_STABLE|SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN|SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION:0);
        }
    }
}
