package at.mlautner.morlidrive;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.Gravity;
import android.widget.FrameLayout;
import android.widget.ImageButton;
import android.widget.Button;

/** Recenter control shared by the cockpit, fullscreen map and offline navigator. */
final class CenterButton extends ImageButton {
    private final Paint ink = new Paint(Paint.ANTI_ALIAS_FLAG);
    Button compass;

    static CenterButton attach(FrameLayout parent, Runnable action, MapScene scene) {
        CenterButton b=attach(parent,action);
        DriveUi ui=new DriveUi(parent.getContext());
        b.compass=ui.button("0°",DriveUi.BLUE,false,()->{
            action.run();
            scene.centerHeading();
        });
        Button zero=b.compass;
        zero.setTag("compass-center");
        zero.setContentDescription("Kompass zentrieren · Fahrtrichtung oben");
        zero.setTooltipText("Kompass auf geradeaus ausrichten");
        zero.setBackground(new android.graphics.drawable.RippleDrawable(
                android.content.res.ColorStateList.valueOf(0x28ffffff),ui.panel(DriveUi.OVERLAY,27,DriveUi.BORDER),null));
        zero.setCompoundDrawablesWithIntrinsicBounds(0,R.drawable.ic_nav,0,0);
        zero.setTextColor(DriveUi.ACCENT);
        zero.setIncludeFontPadding(false);
        zero.setElevation(ui.dp(6));
        FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(ui.dp(54),ui.dp(54),Gravity.BOTTOM|Gravity.END);
        lp.setMarginEnd(ui.dp(72));
        lp.bottomMargin=ui.dp(20);
        parent.addView(zero,lp);
        return b;
    }

    void hidePair(){
        setVisibility(GONE);
        if(compass!=null)compass.setVisibility(GONE);
    }

    static CenterButton attach(FrameLayout parent, Runnable action) {
        CenterButton b = new CenterButton(parent);
        float dp = parent.getResources().getDisplayMetrics().density;
        int side = Math.round(54 * dp);
        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(side, side, Gravity.BOTTOM | Gravity.END);
        lp.setMarginEnd(Math.round(10 * dp));
        lp.bottomMargin=Math.round(20 * dp);
        b.setOnClickListener(v -> action.run());
        b.setOnLongClickListener(v->{
            android.content.SharedPreferences prefs=MapScene.settings(v.getContext());
            boolean north=!prefs.getBoolean("northUp",false);
            prefs.edit().putBoolean("northUp",north).apply();
            android.widget.Toast.makeText(v.getContext(),north?"Norden oben":"Fahrtrichtung oben",android.widget.Toast.LENGTH_SHORT).show();
            return true;
        });
        parent.addView(b, lp);
        return b;
    }

    private CenterButton(FrameLayout parent) {
        super(parent.getContext());
        setBackground(null);
        setElevation(6 * getResources().getDisplayMetrics().density);
        setContentDescription("GPS zentrieren · lang drücken für Kartenausrichtung");
        setTag("gps-center");
        setScaleType(ScaleType.CENTER);
    }

    @Override protected void onDraw(Canvas c) {
        float r = Math.min(getWidth(), getHeight()) / 2f;
        c.save();
        c.translate(getWidth()/2f, getHeight()/2f);
        ink.setStyle(Paint.Style.FILL);
        ink.setColor(isPressed() ? DriveUi.BORDER : DriveUi.OVERLAY);
        c.drawCircle(0, 0, r, ink);
        ink.setColor(isSelected() ? DriveUi.ACCENT : 0xffffffff);
        ink.setStrokeCap(Paint.Cap.ROUND);
        ink.setStrokeWidth(r * .10f);
        ink.setStyle(Paint.Style.STROKE);
        c.drawCircle(0, 0, r * .48f, ink);
        for (int i=0;i<4;i++) {
            c.drawLine(0, r*.49f, 0, r*.70f, ink);
            c.rotate(90);
        }
        ink.setStyle(Paint.Style.FILL);
        if (isSelected()) c.drawCircle(0,0,r*.23f,ink);
        c.restore();
    }
}
