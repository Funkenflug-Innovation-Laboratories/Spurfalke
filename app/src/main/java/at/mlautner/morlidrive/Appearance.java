package at.mlautner.morlidrive;

import android.animation.ValueAnimator;
import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;

/** Per-device defaults. Individual cockpit, route and warning colors remain independent. */
final class Appearance {
    enum Theme {
        MINT("Minze",DriveUi.ACCENT,0xff080c0d,0xff1a2021),
        GRAPHITE("Graphit",0xfff2f2f5,0xff070709,0xff1c1c1e),
        APRICOT("Aprikose",0xffffba89,0xff100c0b,0xff28201e),
        LILAC("Flieder",0xffceb4ff,0xff0d0a11,0xff211e2a);

        final String label;
        final int accent,base,surface;
        Theme(String label,int accent,int base,int surface){
            this.label=label;this.accent=accent;this.base=base;this.surface=surface;
        }
    }

    enum Motion {
        SMOOTH("Sanft",340), QUICK("Kurz",190), OFF("Aus",0);
        final String label;
        final int duration;
        Motion(String label,int duration){this.label=label;this.duration=duration;}
    }

    final Theme theme;
    final boolean glass;
    final Motion motion;
    final int accent,surface,raised;

    Appearance(Context context,Theme theme,boolean glass,Motion motion){
        this.theme=theme;
        this.glass=glass;
        this.motion=motion;
        accent=Palette.color(context,"menu",theme.accent);
        surface=Palette.color(context,"surface",theme.surface);
        raised=blend(surface,Color.WHITE,.085f);
    }

    static Appearance load(Context context){
        SharedPreferences p=Palette.prefs(context);
        Theme theme=Theme.MINT;
        Motion motion=Motion.SMOOTH;
        try{theme=Theme.valueOf(p.getString("design",theme.name()));}catch(IllegalArgumentException ignored){}
        try{motion=Motion.valueOf(p.getString("transition",motion.name()));}catch(IllegalArgumentException ignored){}
        return new Appearance(context,theme,p.getBoolean("glass",true),motion);
    }

    void save(Context context){
        Palette.prefs(context).edit().putString("design",theme.name()).putBoolean("glass",glass)
                .putString("transition",motion.name()).apply();
    }

    int duration(){
        return ValueAnimator.areAnimatorsEnabled()?motion.duration:0;
    }

    static int blend(int base,int tint,float amount){
        return Color.rgb(Math.round(Color.red(base)*(1-amount)+Color.red(tint)*amount),
                Math.round(Color.green(base)*(1-amount)+Color.green(tint)*amount),
                Math.round(Color.blue(base)*(1-amount)+Color.blue(tint)*amount));
    }

    GradientDrawable backdrop(){
        int base=theme.base;
        return new GradientDrawable(GradientDrawable.Orientation.TL_BR,
                glass ? new int[]{blend(base,accent,.085f),base,blend(base,accent,.03f)}
                      : new int[]{base,base});
    }

    /** A translucent fill with grazing light on the rim. No copies of live map pixels. */
    static final class Glass extends GradientDrawable {
        private final Paint rim=new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF rect=new RectF();
        private final float radius;

        Glass(int base,int tint,float radius,float density,boolean bright){
            super(Orientation.TL_BR,new int[]{
                    translucent(blend(base,tint,bright?.23f:.075f),235),
                    translucent(blend(base,Color.WHITE,bright?.085f:.018f),228),
                    translucent(base,241)});
            this.radius=radius;
            setCornerRadius(radius);
            rim.setStyle(Paint.Style.STROKE);
            rim.setStrokeWidth(Math.max(1f,density*.8f));
        }

        private static int translucent(int rgb,int alpha){return (rgb & 0x00ffffff) | (alpha<<24);}

        @Override protected void onBoundsChange(Rect bounds){
            super.onBoundsChange(bounds);
            rect.set(bounds);
            rect.inset(rim.getStrokeWidth()/2,rim.getStrokeWidth()/2);
            if(!bounds.isEmpty())rim.setShader(new LinearGradient(bounds.left,bounds.top,bounds.right,bounds.bottom,
                    new int[]{0x48ffffff,0x19ffffff,0x09ffffff,0x29ffffff},null,Shader.TileMode.CLAMP));
        }

        @Override public void draw(Canvas canvas){
            super.draw(canvas);
            rim.setAlpha(getAlpha());
            canvas.drawRoundRect(rect,radius,radius,rim);
        }
    }
}
