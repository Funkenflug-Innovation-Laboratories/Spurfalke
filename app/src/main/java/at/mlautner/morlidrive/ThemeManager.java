package at.mlautner.morlidrive;

import android.graphics.Color;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.LayerDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.function.IntConsumer;
import static at.mlautner.morlidrive.Appearance.*;
import static at.mlautner.morlidrive.DriveUi.*;

/** The preview uses the same surfaces, page transitions and dock as the main UI. */
final class ThemeManager {
    static final String TITLE="Theme-Manager";
    private final MainActivity owner;
    private final DriveUi ui;
    private final LinearLayout body,preview;
    private final Button[] colors=new Button[Theme.values().length],materials=new Button[2],
            motions=new Button[Motion.values().length];
    private final Button save;
    private Theme theme;
    private boolean glass;
    private Motion motion;
    private int tab;
    private PageStack samples;
    private TabDock dock;
    private DriveUi sample;

    ThemeManager(MainActivity owner){
        this.owner=owner;
        ui=new DriveUi(owner);
        theme=ui.look.theme;glass=ui.look.glass;motion=ui.look.motion;
        body=ui.column();
        preview=ui.column();
        preview.setPadding(ui.dp(10),ui.dp(10),ui.dp(10),ui.dp(10));
        body.addView(preview,-1,-2);
        TextView hint=ui.text("Tippe auf die Tabs, um den Wechsel zu testen.",14,MUTED);
        hint.setGravity(Gravity.CENTER);
        ui.add(body,hint);

        heading("Farbwelt");
        LinearLayout swatches=ui.row();
        ui.add(body,swatches);
        for(Theme choice:Theme.values()){
            Button b=ui.button(choice.label,TEXT,false,()->{theme=choice;refresh();});
            b.setPadding(0,ui.dp(7),0,ui.dp(4));
            b.setCompoundDrawablePadding(ui.dp(5));
            b.setAutoSizeTextTypeUniformWithConfiguration(11,14,1,TypedValue.COMPLEX_UNIT_SP);
            b.setBackground(ui.pressable(0,14));
            swatches.addView(b,new LinearLayout.LayoutParams(0,ui.dp(78),1));
            colors[choice.ordinal()]=b;
        }
        heading("Oberfläche");
        segments(materials,new String[]{"Glas","Matt"},i->{glass=i==0;refresh();});
        heading("Tabwechsel");
        segments(motions,new String[]{Motion.SMOOTH.label,Motion.QUICK.label,Motion.OFF.label},i->{
            motion=Motion.values()[i];
            updateControls();
            showSample((tab+1)%3);
        });

        save=ui.button("Übernehmen",TEXT,false,()->{
            if(!owner.settingsAllowed())return;
            new Appearance(owner,theme,glass,motion).save(owner);
            owner.recreate();
        });
        save.setTypeface(android.graphics.Typeface.DEFAULT_BOLD);
        save.setTextSize(17);
        save.setTextColor(BACKGROUND);
        LinearLayout.LayoutParams layout=new LinearLayout.LayoutParams(-1,-2);
        layout.topMargin=ui.dp(22);
        body.addView(save,layout);
        ui.add(body,ui.text("Gilt für alle Fahrzeuge auf diesem Gerät. Eigene Farbzuweisungen und Warnfarben bleiben erhalten.",14,MUTED));
        refresh();
    }

    void show(){owner.showThemeManager(body);}

    private void heading(String text){
        TextView title=ui.title(text,18,TEXT);
        title.setPadding(ui.dp(3),ui.dp(17),0,0);
        body.addView(title,-1,-2);
    }

    private void segments(Button[] buttons,String[] labels,IntConsumer select){
        LinearLayout group=ui.row();
        group.setBackground(ui.panel(SURFACE,18,0));
        group.setPadding(ui.dp(4),ui.dp(4),ui.dp(4),ui.dp(4));
        for(int i=0;i<labels.length;i++){
            int index=i;
            Button b=ui.button(labels[i],TEXT,false,()->select.accept(index));
            buttons[i]=b;
            group.addView(b,new LinearLayout.LayoutParams(0,-2,1));
        }
        ui.add(body,group);
    }

    private void selected(Button[] group,int index){
        for(int i=0;i<group.length;i++){
            Button button=group[i];
            button.setSelected(i==index);
            button.setTextColor(i==index?theme.accent:MUTED);
            button.setBackground(i==index?sample.selection(14):ui.pressable(0,14));
        }
    }

    private void updateControls(){
        for(Theme choice:Theme.values()){
            boolean active=choice==theme;
            Button b=colors[choice.ordinal()];
            b.setSelected(active);
            b.setTextColor(active?TEXT:MUTED);
            GradientDrawable ring=ui.panel(0,22,0);
            if(active)ring.setStroke(ui.dp(2),choice.accent);
            LayerDrawable swatch=new LayerDrawable(new Drawable[]{ring,ui.panel(choice.accent,20,0),
                    ui.icon(R.drawable.ic_check,20,active?BACKGROUND:Color.TRANSPARENT)});
            int gap=ui.dp(4),padding=ui.dp(11);
            swatch.setLayerInset(1,gap,gap,gap,gap);
            swatch.setLayerInset(2,padding,padding,padding,padding);
            swatch.setBounds(0,0,ui.dp(42),ui.dp(42));
            b.setCompoundDrawables(null,swatch,null,null);
        }
        selected(materials,glass?0:1);
        selected(motions,motion.ordinal());
        save.setBackground(ui.pressable(theme.accent,16));
    }

    private void refresh(){
        sample=new DriveUi(owner,new Appearance(owner,theme,glass,motion));
        updateControls();
        preview.removeAllViews();
        GradientDrawable backdrop=sample.look.backdrop();
        backdrop.setCornerRadius(ui.dp(26));
        backdrop.setStroke(Math.max(1,ui.dp(1)/2),BORDER);
        preview.setBackground(backdrop);
        samples=new PageStack(owner);
        preview.addView(samples,-1,ui.dp(98));
        dock=new TabDock(owner,sample);
        dock.setBackground(sample.panel(SURFACE,30,BORDER));
        dock.setPadding(ui.dp(4),ui.dp(4),ui.dp(4),ui.dp(4));
        sample.add(preview,dock);
        showSample(tab);
    }

    private void showSample(int index){
        int duration=android.animation.ValueAnimator.areAnimatorsEnabled()?motion.duration:0;
        int direction=Integer.compare(index,tab);
        tab=index;
        LinearLayout row=sample.row();
        row.setBackground(sample.panel(SURFACE,19,0));
        if(tab==0){
            reading(row,"GPS · km/h","72",true);
            reading(row,"Fahrtstrecke","12,6 km",false);
        }else if(tab==1){
            reading(row,"Tankstand","63 %",true);
            reading(row,"Reichweite","583 km",false);
        }else{
            reading(row,"Farbwelt",theme.label,true);
            reading(row,"Oberfläche",glass?"Glas":"Matt",false);
        }
        samples.show(row,null,direction,duration);
        dock.removeAllViews();
        String[] names={"Fahren","Tanken","Einstellungen"};
        int[] icons={Edition.VEHICLE_ICON,R.drawable.ic_fuel,R.drawable.ic_sliders};
        for(int i=0;i<3;i++){
            int target=i;
            Button b=sample.tab(names[i],icons[i],tab==i,()->showSample(target));
            b.setContentDescription("Vorschau · "+names[i]);
            b.setAutoSizeTextTypeUniformWithConfiguration(9,11,1,TypedValue.COMPLEX_UNIT_SP);
            dock.addView(b,new LinearLayout.LayoutParams(0,ui.dp(50),1));
        }
        dock.select(tab,duration);
    }

    private void reading(LinearLayout row,String label,String value,boolean accent){
        LinearLayout column=ui.column();
        column.setGravity(Gravity.CENTER);
        TextView caption=ui.title(label,14,MUTED);
        caption.setGravity(Gravity.CENTER);
        caption.setMaxLines(1);
        caption.setAutoSizeTextTypeUniformWithConfiguration(11,14,1,TypedValue.COMPLEX_UNIT_SP);
        column.addView(caption,-1,ui.dp(21));
        TextView number=sample.title(value,28,accent?ACCENT:TEXT);
        number.setGravity(Gravity.CENTER);
        number.setMaxLines(1);
        number.setAutoSizeTextTypeUniformWithConfiguration(14,accent && tab==0?40:26,1,TypedValue.COMPLEX_UNIT_SP);
        column.addView(number,-1,ui.dp(48));
        row.addView(column,new LinearLayout.LayoutParams(0,-1,1));
    }
}
