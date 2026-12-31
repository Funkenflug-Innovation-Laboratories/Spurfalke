package at.mlautner.morlidrive;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.RippleDrawable;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

final class DriveUi {
    static final int BACKGROUND = 0xff09090b;
    static final int SURFACE = 0xff1c1c1e;
    static final int RAISED = 0xff303033;
    static final int BORDER = 0xff414145;
    static final int OVERLAY = 0xf21c1c1e;
    static final int TEXT = 0xfffafafa;
    static final int MUTED = 0xffb1b1b8;
    static final int ACCENT = 0xff69eac2;
    // Older screens refer to the default menu accent as BLUE.
    static final int BLUE = ACCENT;
    static final int GREEN = 0xff81e99e;
    static final int VIOLET = 0xffc6afff;
    static final int AMBER = 0xffffcc83;
    static final int RED = 0xffff8983;

    private final Context context;
    final Appearance look;

    DriveUi(Context context) {
        this(context,Appearance.load(context));
    }

    DriveUi(Context context,Appearance look) {
        this.context = context;
        this.look = look;
    }

    int dp(int size) {
        return Math.round(context.getResources().getDisplayMetrics().density * size);
    }

    int tint(int color) {
        return color == ACCENT ? look.accent : color;
    }

    Drawable icon(int resource, int size, int color) {
        Drawable glyph = context.getDrawable(resource).mutate();
        glyph.setTint(tint(color));
        glyph.setBounds(0, 0, dp(size), dp(size));
        return glyph;
    }

    Drawable badge(int resource, int color) {
        android.graphics.drawable.LayerDrawable badge = new android.graphics.drawable.LayerDrawable(
                new Drawable[]{panel(tint(color), 9, 0), icon(resource, 20, BACKGROUND)});
        int inset = dp(6);
        badge.setLayerInset(1, inset, inset, inset, inset);
        badge.setBounds(0, 0, dp(32), dp(32));
        return badge;
    }

    LinearLayout column() {
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.VERTICAL);
        return layout;
    }

    LinearLayout row() {
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(LinearLayout.HORIZONTAL);
        layout.setGravity(Gravity.CENTER_VERTICAL);
        return layout;
    }

    TextView text(String content, int size, int color) {
        TextView view = new TextView(context);
        view.setText(content);
        view.setTextSize(size);
        view.setTextColor(tint(color));
        return view;
    }

    // TextView.setText can trigger a full measure pass, even for equal strings.
    static void updateText(TextView label,String text){
        if(!android.text.TextUtils.equals(label.getText(),text))label.setText(text);
    }

    TextView title(String content, int size, int color) {
        TextView view = text(content, size, color);
        view.setTypeface(size >= 18 ? Typeface.DEFAULT_BOLD : Typeface.create("sans-serif-medium", Typeface.NORMAL));
        if (size >= 18) view.setLetterSpacing(-0.02f);
        view.setFontFeatureSettings("tnum");
        return view;
    }

    TextView heading(String label) {
        TextView heading = title(label, 32, TEXT);
        heading.setIncludeFontPadding(false);
        heading.setPadding(0, dp(4), 0, dp(12));
        if (android.os.Build.VERSION.SDK_INT >= 28) heading.setAccessibilityHeading(true);
        return heading;
    }

    GradientDrawable panel(int color, int radius, int stroke) {
        if(color==SURFACE || color==RAISED || color==OVERLAY){
            int fill=color==RAISED?look.raised:look.surface;
            if(look.glass)return glass(fill,radius,false);
            color=fill;
        }
        GradientDrawable background = new GradientDrawable();
        background.setColor(color==BACKGROUND?look.theme.base:color);
        background.setCornerRadius(dp(radius));
        if (stroke != Color.TRANSPARENT) background.setStroke(Math.max(1, dp(1)/2), stroke);
        return background;
    }

    private GradientDrawable glass(int fill,int radius,boolean bright){
        return new Appearance.Glass(fill,look.accent,dp(radius),context.getResources().getDisplayMetrics().density,bright);
    }

    GradientDrawable selection(int radius){
        return look.glass?glass(look.raised,radius,true):panel(RAISED,radius,0);
    }

    RippleDrawable pressable(int fill, int radius) {
        return new RippleDrawable(ColorStateList.valueOf(0x28ffffff),
                panel(fill, radius, Color.TRANSPARENT), panel(Color.WHITE, radius, Color.TRANSPARENT));
    }

    Button button(String text, int accent, boolean selected, Runnable action) {
        accent=tint(accent);
        Button button = new Button(context);
        button.setStateListAnimator(null);
        button.setBackground(pressable(selected ? accent : RAISED, 14));
        button.setText(text);
        button.setTextColor(selected ? BACKGROUND : accent);
        button.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        button.setLetterSpacing(0);
        button.setTextSize(15);
        button.setAllCaps(false);
        button.setMaxLines(1);
        button.setGravity(Gravity.CENTER);
        button.setHorizontallyScrolling(false);
        button.setEllipsize(TextUtils.TruncateAt.END);
        button.setMinHeight(dp(48));
        button.setMinimumHeight(dp(48));
        button.setMinWidth(0);
        button.setMinimumWidth(0);
        button.setPadding(dp(8), dp(4), dp(8), dp(4));
        button.setSelected(selected);
        button.setOnClickListener(v -> action.run());
        return button;
    }

    Button tile(String label, int icon, int accent, boolean active, Runnable action) {
        Button b = button(label, accent, active, action);
        if (!active) {
            b.setBackground(pressable(SURFACE, 17));
            b.setTextColor(TEXT);
        }
        b.setTextSize(12);
        b.setIncludeFontPadding(false);
        b.setPadding(dp(3), dp(7), dp(3), dp(3));
        Drawable glyph = icon(icon, 22, active ? BACKGROUND : accent);
        b.setCompoundDrawables(null,glyph,null,null);
        b.setCompoundDrawablePadding(dp(3));
        return b;
    }

    void compactTile(Button button){
        android.graphics.drawable.Drawable icon=button.getCompoundDrawables()[1];
        icon.setBounds(0,0,dp(17),dp(17));
        button.setCompoundDrawables(null,icon,null,null);
        button.setCompoundDrawablePadding(dp(2));
        button.setTextSize(11);
        button.setPadding(dp(3),dp(4),dp(3),dp(3));
        button.setMinWidth(dp(54));
    }

    Button tab(String label, int icon, boolean active, Runnable action) {
        int color = active ? ACCENT : MUTED;
        if (active && icon == R.drawable.ic_car) icon = R.drawable.ic_car_selected;
        if (active && icon == R.drawable.ic_fuel) icon = R.drawable.ic_fuel_selected;
        Button b = tile(label,icon,color,false,action);
        b.setTextColor(tint(color));
        b.setTextSize(11);
        b.setBackground(pressable(Color.TRANSPARENT, 28));
        b.setSelected(active);
        return b;
    }

    void add(LinearLayout parent, View child) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(7);
        parent.addView(child, lp);
    }

    void action(LinearLayout parent, String label, int accent, Runnable task) {
        Button button = button(label, accent, false, task);
        button.setMaxLines(2);
        add(parent, button);
    }

    void primary(LinearLayout parent, String label, Runnable task) {
        Button b = button(label, TEXT, false, task);
        b.setBackground(pressable(tint(ACCENT), 14));
        b.setTextColor(BACKGROUND);
        b.setTextSize(16);
        b.setTypeface(Typeface.DEFAULT_BOLD);
        b.setMaxLines(2);
        add(parent, b);
    }

    Button link(String label, Runnable task) {
        Button b = button(label, ACCENT, false, task);
        b.setBackground(pressable(Color.TRANSPARENT, 12));
        b.setTextSize(16);
        b.setMaxLines(2);
        return b;
    }

    void rowAction(LinearLayout parent, String label, int icon, Runnable task) {
        Button row = link(label, task);
        row.setTextColor(TEXT);
        row.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
        row.setPadding(0, dp(7), 0, dp(7));
        row.setCompoundDrawablePadding(dp(10));
        row.setCompoundDrawablesRelative(icon(icon, 21, ACCENT), null, icon(R.drawable.ic_right, 16, MUTED), null);
        add(parent, row);
    }

    GradientDrawable divider() {
        GradientDrawable line = new GradientDrawable();
        line.setColor(BORDER);
        line.setSize(1, Math.max(1, dp(1)/2));
        return line;
    }

    LinearLayout card(LinearLayout parent, String label, int color) {
        LinearLayout card = column();
        card.setBackground(panel(SURFACE, 20, Color.TRANSPARENT));
        card.setPadding(dp(16), dp(9), dp(16), dp(15));
        TextView heading = title(label, 19, color == RED || color == AMBER ? color : TEXT);
        if (android.os.Build.VERSION.SDK_INT >= 28) heading.setAccessibilityHeading(true);
        add(card, heading);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(16);
        parent.addView(card, lp);
        return card;
    }

    EditText field(LinearLayout layout, String label, String hint, String value, int type) {
        TextView caption = text(label, 14, MUTED);
        add(layout, caption);
        EditText edit = new EditText(context);
        edit.setId(View.generateViewId());
        caption.setLabelFor(edit.getId());
        edit.setSingleLine(true);
        edit.setInputType(type);
        edit.setText(value);
        edit.setHint(hint);
        edit.setTextColor(TEXT);
        edit.setHintTextColor(MUTED);
        edit.setTextSize(17);
        edit.setBackground(panel(RAISED, 12, Color.TRANSPARENT));
        edit.setPadding(dp(12), dp(7), dp(12), dp(7));
        edit.setMinHeight(dp(48));
        add(layout, edit);
        return edit;
    }

    ScrollView scroll(View content) {
        ScrollView scroll = new ScrollView(context);
        scroll.setFillViewport(true);
        scroll.setClipToPadding(false);
        scroll.setPadding(dp(16), dp(13), dp(16), dp(16));
        scroll.addView(content);
        return scroll;
    }
}
