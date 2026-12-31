package at.mlautner.morlidrive;

import android.graphics.drawable.Drawable;
import android.text.*;
import android.view.*;
import android.widget.*;
import java.util.*;
import static at.mlautner.morlidrive.DriveUi.*;

final class SettingsPanel {
    final MainActivity owner;
    final DriveUi ui;
    final LinearLayout root,groups,summary;
    private final List<Group> items=new ArrayList<>();
    private final TextView empty;
    private Group current,open;
    private Button themes;
    final EditText search;

    SettingsPanel(MainActivity a,Store db){
        owner=a;ui=new DriveUi(a);
        root=ui.column();
        root.setFocusableInTouchMode(true);
        search=new EditText(a);
        search.setHint(Edition.OBD?"Suche · FIN, Karte, API …":"Suche · GPS, Karte, API …");
        search.setSingleLine(true);search.setTextSize(17);
        search.setTextColor(TEXT);search.setHintTextColor(MUTED);
        search.setMinHeight(ui.dp(48));search.setPadding(ui.dp(12),0,ui.dp(12),0);
        search.setCompoundDrawablesRelative(ui.icon(R.drawable.ic_search,22,MUTED),null,null,null);
        search.setCompoundDrawablePadding(ui.dp(6));
        search.setBackground(ui.panel(SURFACE,14,0));
        LinearLayout.LayoutParams searchLayout=new LinearLayout.LayoutParams(-1,-2);
        searchLayout.bottomMargin=ui.dp(16);
        root.addView(search,searchLayout);

        summary=ui.card(root,db.vehicle().optString("name",Edition.TITLE),TEXT);
        String size=db.get(Cockpit97.key(db,"tank"),"");
        String info=db.calibrated()?Garage.fmt("%,.0f km",db.odo()):"Kilometerstand offen";
        ui.add(summary,ui.text(info+"  ·  "+(size.isEmpty()?"Tankgröße offen":size+" l Tank"),15,MUTED));
        String report=db.get("import_check","").replace("1 API-Zugänge geprüft","1 API-Zugang geprüft");
        if(!report.isEmpty())ui.add(summary,ui.text("Umzug · "+report,12,MUTED));
        if(Edition.OBD){
            String last=db.get("vin_seen_"+db.vehicleArg(),"");
            ui.add(summary,ui.text((last.isEmpty()?"FIN offen":"FIN gespeichert")+"   ·   "+ObdClient.status,13,MUTED));
            Button identify=ui.link("Fahrzeugerkennung",()->VehicleCatalog.show(a,db));
            identify.setCompoundDrawablesRelative(null,null,ui.icon(R.drawable.ic_right,16,MUTED),null);
            identify.setGravity(Gravity.CENTER_VERTICAL|Gravity.START);
            identify.setPadding(0,0,0,0);
            ui.add(summary,identify);
            summary.setPadding(ui.dp(16),ui.dp(9),ui.dp(16),ui.dp(2));
        }
        groups=ui.column();
        groups.setBackground(ui.panel(SURFACE,20,0));
        groups.setDividerDrawable(ui.divider());
        groups.setShowDividers(LinearLayout.SHOW_DIVIDER_MIDDLE);
        groups.setDividerPadding(ui.dp(16));
        root.addView(groups,-1,-2);
        empty=ui.text("Keine passende Einstellung",15,MUTED);empty.setVisibility(View.GONE);
        ui.add(root,empty);
        TextView version=ui.text(Edition.TITLE+"  ·  "+BuildConfig.VERSION_NAME,12,MUTED);
        version.setGravity(Gravity.CENTER_HORIZONTAL);
        version.setPadding(0,ui.dp(8),0,ui.dp(8));
        ui.add(root,version);
        search.addTextChangedListener(new TextWatcher(){
            public void onTextChanged(CharSequence s,int start,int before,int count){filter();}
            public void beforeTextChanged(CharSequence s,int start,int count,int after){}
            public void afterTextChanged(Editable s){}
        });
    }
    private final class Group{
        final LinearLayout card,rows;
        final Button title;
        Group(String name,int icon,int color){
            card=ui.column();
            groups.addView(card,-1,-2);
            title=ui.button(name,TEXT,false,()->{
                if(search.length()>0)search.setText("");
                open=open==this?null:this;filter();
            });
            title.setTextSize(17);title.setGravity(Gravity.CENTER_VERTICAL|Gravity.START);
            title.setMaxLines(2);
            title.setMinHeight(ui.dp(58));
            title.setPadding(ui.dp(14),ui.dp(8),ui.dp(14),ui.dp(8));
            title.setBackground(ui.pressable(0,16));
            title.setCompoundDrawablePadding(ui.dp(12));
            title.setCompoundDrawablesRelative(ui.badge(icon,color),null,null,null);
            card.addView(title,-1,-2);
            rows=ui.column();rows.setVisibility(View.GONE);card.addView(rows,-1,-2);
            rows.setDividerDrawable(ui.divider());
            rows.setShowDividers(LinearLayout.SHOW_DIVIDER_BEGINNING|LinearLayout.SHOW_DIVIDER_MIDDLE);
            rows.setDividerPadding(ui.dp(16));
        }
        boolean display(String query){
            boolean match=!query.isEmpty() && title.getText().toString().toLowerCase(Locale.ROOT).contains(query);
            int found=0;
            for(int i=0;i<rows.getChildCount();i++){
                View row=rows.getChildAt(i);
                boolean show=match || row.getTag().toString().contains(query);
                row.setVisibility(show?View.VISIBLE:View.GONE);
                if(show)found++;
            }
            boolean expanded=!query.isEmpty() || open==this;
            rows.setVisibility(expanded?View.VISIBLE:View.GONE);
            card.setVisibility(found>0?View.VISIBLE:View.GONE);
            Drawable more=ui.icon(expanded?R.drawable.ic_down:R.drawable.ic_right,16,expanded?ACCENT:MUTED);
            title.setCompoundDrawablesRelative(title.getCompoundDrawablesRelative()[0],null,more,null);
            title.setSelected(expanded);
            if(android.os.Build.VERSION.SDK_INT>=30)title.setStateDescription(expanded?"Geöffnet":"Geschlossen");
            return found>0;
        }
    }
    void themes(){
        themes=ui.button(ThemeManager.TITLE,TEXT,false,()->{
            if(owner.settingsAllowed())new ThemeManager(owner).show();
        });
        themes.setTextSize(17);
        themes.setGravity(Gravity.CENTER_VERTICAL|Gravity.START);
        themes.setMinHeight(ui.dp(58));
        themes.setPadding(ui.dp(14),ui.dp(8),ui.dp(14),ui.dp(8));
        themes.setBackground(ui.pressable(0,16));
        themes.setCompoundDrawablePadding(ui.dp(12));
        themes.setCompoundDrawablesRelative(ui.badge(R.drawable.ic_theme,ACCENT),null,ui.icon(R.drawable.ic_right,16,MUTED),null);
        groups.addView(themes,-1,-2);
    }
    void group(String name,int icon,int color){current=new Group(name,icon,color);items.add(current);}
    void action(String name,String tags,Runnable task){
        Button b=ui.button(name,TEXT,false,()->{if(owner.settingsAllowed())task.run();});
        b.setGravity(Gravity.START|Gravity.CENTER_VERTICAL);
        b.setBackground(ui.pressable(0,12));
        b.setMaxLines(3);b.setTextSize(16);
        b.setTypeface(android.graphics.Typeface.DEFAULT);
        b.setPadding(ui.dp(22),ui.dp(9),ui.dp(12),ui.dp(9));
        b.setTag((name+" "+tags).toLowerCase(Locale.ROOT));
        current.rows.addView(b,-1,-2);
    }
    void lock(){
        NavTools.addLock(owner,current.rows);
        current.rows.getChildAt(current.rows.getChildCount()-1).setTag("bedienung nur im stand sperre stillstand");
    }
    void filter(){
        String q=search.getText().toString().trim().toLowerCase(Locale.ROOT);
        summary.setVisibility(q.isEmpty()?View.VISIBLE:View.GONE);
        boolean any=themes!=null && "theme-manager design glas matt farben animation bewegung tabwechsel oberfläche".contains(q);
        if(themes!=null)themes.setVisibility(any?View.VISIBLE:View.GONE);
        for(Group g:items)any|=g.display(q);
        empty.setVisibility(any?View.GONE:View.VISIBLE);
    }
}
