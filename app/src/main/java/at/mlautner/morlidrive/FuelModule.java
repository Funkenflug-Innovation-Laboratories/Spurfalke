package at.mlautner.morlidrive;

/* JADX INFO: loaded from: classes.dex */
final class FuelModule {
    private static final int DECIMAL = 8194;
    private static final int TEXT = 1;
    private final MainActivity activity;
    private final java.util.function.BooleanSupplier allowed;
    private final android.content.Context context;
    private final Store db;
    private volatile int generation;
    private final ApiCredentials secrets;
    private final DriveUi ui;

    FuelModule(MainActivity mainActivity, Store store, DriveUi driveUi, java.util.function.BooleanSupplier booleanSupplier) {
        this.activity = mainActivity;
        android.content.Context applicationContext = mainActivity.getApplicationContext();
        this.context = applicationContext;
        this.db = store;
        this.ui = driveUi;
        this.allowed = booleanSupplier;
        this.secrets = new ApiCredentials(applicationContext, "paperless");
    }

    void deactivate() {
        this.generation += TEXT;
    }

    private boolean current(int i) {
        return (this.generation != i || this.activity.isFinishing() || this.activity.isDestroyed()) ? false : true;
    }

    private long reviewVehicle;
    private int reviewKind;
    private void tagHint(android.widget.LinearLayout box,boolean choose){
        FuelTags tags=new FuelTags(db);
        String vehicle=db.vehicle().optString("name","");
        String filter=db.get("fuel_query","tag:Tankbeleg");
        ui.add(box,ui.title(vehicle.isEmpty()?"Aktuelles Fahrzeug":vehicle,16,DriveUi.GREEN));
        String required="tag:Tankbeleg".equals(filter)?"Tag „Tankbeleg“":"Suchfilter „"+filter+"“";
        ui.add(box,ui.text("Paperless braucht "+required+" und "+
                (tags.id==0?"den Fahrzeug-Tag.":"den Tag „"+tags.name+"“."),15,DriveUi.TEXT));
        if(choose)ui.action(box,tags.id==0?"Fahrzeug-Tag wählen":"Fahrzeug-Tag ändern",DriveUi.BLUE,this::pickTag);
    }

    private void pickTag(){
        if(!allowed.getAsBoolean())return;
        String url=db.get("paperless_url","");
        if(url.isEmpty()){activity.toast("Zuerst Paperless speichern");return;}
        FuelTags before=new FuelTags(db);
        android.widget.LinearLayout box=ui.column();
        android.widget.EditText input=ui.field(box,"Fahrzeug-Tag in Paperless","Genauen Namen eingeben",before.name,TEXT);
        ui.add(box,ui.text("Wähle für jedes Fahrzeug einen eigenen Tag. Die Zuordnung wird nur auf diesem Handy gespeichert.",14,DriveUi.MUTED));
        android.app.AlertDialog dialog=new DriveDialog(activity).setTitle("Tag für "+db.vehicle().optString("name","Fahrzeug"))
                .setView(ui.scroll(box)).setNegativeButton("Abbrechen",null).create();
        android.widget.Button save=ui.button("Prüfen und zuordnen",DriveUi.GREEN,true,()->{});
        ui.add(box,save);
        save.setOnClickListener(v->{
            String name=value(input);
            if(name.isEmpty()){input.setError("Fahrzeug-Tag eingeben");return;}
            save.setEnabled(false);
            save.setText("Tag wird geprüft …");
            new Thread(()->{
                java.util.Map<String,Integer> choices=null;
                try{choices=FuelTags.choices(url,secrets.load(url));}catch(Exception ignored){}
                final java.util.Map<String,Integer> result=choices;
                activity.runOnUiThread(()->{
                    if(!dialog.isShowing() || activity.isDestroyed() || activity.isFinishing())return;
                    save.setEnabled(true);
                    save.setText("Prüfen und zuordnen");
                    if(!allowed.getAsBoolean() || before.vehicle!=db.activeVehicle() || !url.equals(db.get("paperless_url",""))){dialog.dismiss();return;}
                    if(result==null){input.setError("Paperless nicht erreichbar. Zugang prüfen.");return;}
                    Integer id=result.get(name);
                    if(id==null){input.setError("Tag in Paperless nicht gefunden");return;}
                    if(!new FuelTags(db).select(id,name)){input.setError("Eigenen, freien Fahrzeug-Tag wählen");return;}
                    dialog.dismiss();
                    inbox();
                });
            },"Paperless tags").start();
        });
        dialog.show();
    }

    void open() {
        deactivate();
        android.widget.LinearLayout linearLayoutColumn = this.ui.column();
        FuelSummary summary=new FuelSummary(activity,db,this);
        summary.header(linearLayoutColumn);
        android.widget.LinearLayout linearLayoutCard = this.ui.card(linearLayoutColumn, "Tankbuch", DriveUi.GREEN);
        if(VehicleDashboard.moving())
            ui.add(linearLayoutCard,ui.text("Während der Fahrt nur vom Beifahrersitz aus bedienen.",14,DriveUi.AMBER));
        ui.primary(linearLayoutCard,"Tankvorgang erfassen",()->review(null));
        ui.rowAction(linearLayoutCard,"Tankstand · "+new Cockpit97(db).fuel(ObdClient.latest),
                R.drawable.ic_fuel,()->Comfort.tank(activity,db,this::open));
        ui.rowAction(linearLayoutCard,"Wartung und Abgleich",R.drawable.ic_sliders,()->PaperJob.menu(activity,db,this));
        android.widget.LinearLayout receipts=ui.card(linearLayoutColumn,"Paperless",DriveUi.TEXT);
        ui.rowAction(receipts,"Paperless-Belege öffnen",R.drawable.ic_history,new FuelModule$$ExternalSyntheticLambda0(this));
        ui.rowAction(receipts,"Paperless sortieren",R.drawable.ic_sliders,()->summary.show(FuelArchive.selection(db),0));
        tagHint(receipts,true);
        Store store = this.db;
        org.json.JSONArray jSONArrayQuery = store.query("SELECT * FROM fuel WHERE vehicle_id=? ORDER BY time DESC,id DESC LIMIT 50", store.vehicleArg());
        android.widget.LinearLayout linearLayoutCard2 = this.ui.card(linearLayoutColumn, "Letzte Tankvorgänge", DriveUi.TEXT);
        if (jSONArrayQuery.length() == 0) {
            DriveUi driveUi = this.ui;
            driveUi.add(linearLayoutCard2, driveUi.text("Noch keine Tankvorgänge erfasst.", 15, DriveUi.MUTED));
        }
        java.text.SimpleDateFormat simpleDateFormat = new java.text.SimpleDateFormat("dd.MM.yyyy", java.util.Locale.GERMANY);
        for (int i = 0; i < jSONArrayQuery.length(); i += TEXT) {
            org.json.JSONObject jSONObjectOptJSONObject = jSONArrayQuery.optJSONObject(i);
            String str = "";
            String strOptString = jSONObjectOptJSONObject.optString("station", "");
            String str2 = simpleDateFormat.format(new java.util.Date(jSONObjectOptJSONObject.optLong("time"))) + (strOptString.isEmpty() ? "" : " · " + strOptString);
            DriveUi driveUi2 = this.ui;
            driveUi2.add(linearLayoutCard2, driveUi2.title(str2, 16, DriveUi.TEXT));
            if (!jSONObjectOptJSONObject.optString("paperless", "").isEmpty()) {
                str = " · Paperless";
            }
            DriveUi driveUi3 = this.ui;
            driveUi3.add(linearLayoutCard2, driveUi3.text(Logbook.fmt("%.2f l  ·  %.3f €/l  ·  %.2f €%s",
                    jSONObjectOptJSONObject.optDouble("liters"),jSONObjectOptJSONObject.optDouble("price"),
                    jSONObjectOptJSONObject.optDouble("total"),str), 15, DriveUi.MUTED));
        }
        this.activity.showFuel("Tanken", linearLayoutColumn, null);
    }

    void settings() {
        android.widget.LinearLayout linearLayoutColumn = this.ui.column();
        android.widget.LinearLayout linearLayoutCard = this.ui.card(linearLayoutColumn, "Paperless-ngx", DriveUi.GREEN);
        final String str = this.db.get("paperless_url", "");
        final android.widget.EditText editTextField = this.ui.field(linearLayoutCard, "Serveradresse", "https://paperless.example.at", str, 17);
        final android.widget.EditText editTextField2 = this.ui.field(linearLayoutCard, "API-Token", "Leer lassen, um den gespeicherten Token zu behalten", "", 129);
        SecretField.attach(ui,editTextField2,activity.getWindow(),
                ()->secrets.load(HomeLabApi.base(editTextField.getText().toString())),editTextField);
        ui.add(linearLayoutCard,ui.text("Leer lassen zum Behalten. Mit dem Auge 20 Sekunden anzeigen.",13,DriveUi.MUTED));
        editTextField2.setHint(secrets.status(str));
        final android.widget.EditText editTextField3 = this.ui.field(linearLayoutCard, "Suchfilter", "tag:Tankbeleg", this.db.get("fuel_query", "tag:Tankbeleg"), TEXT);
        tagHint(linearLayoutCard,false);
        ui.add(linearLayoutCard,ui.text("Den Fahrzeug-Tag unter Tanken zuordnen. Bereits importierte Belege sind ausgeblendet.",14,DriveUi.MUTED));
        this.ui.action(linearLayoutCard, "Paperless speichern", DriveUi.GREEN, new Runnable() { // from class: FuelModule$$ExternalSyntheticLambda13
            @Override // Runnable
            public final void run() {
                m16lambda$settings$1$atmlautnermorlidriveFuelModule(editTextField, editTextField3, str, editTextField2);
            }
        });
        ServiceCheck.add(activity,ui,linearLayoutCard,db,secrets,true);
        this.ui.action(linearLayoutCard, "API-Token entfernen", DriveUi.AMBER, new Runnable() { // from class: FuelModule$$ExternalSyntheticLambda14
            @Override // Runnable
            public final void run() {
                m17lambda$settings$2$atmlautnermorlidriveFuelModule(editTextField2);
            }
        });
        this.activity.showSettings("Paperless", linearLayoutColumn);
    }

    /* JADX INFO: renamed from: lambda$settings$1$at-mlautner-morlidrive-FuelModule, reason: not valid java name */
    /* synthetic */ void m16lambda$settings$1$atmlautnermorlidriveFuelModule(android.widget.EditText editText, android.widget.EditText editText2, String str, android.widget.EditText editText3) {
        if (this.allowed.getAsBoolean()) {
            try {
                String strBase = HomeLabApi.base(value(editText));
                String strValue = value(editText2);
                if (!str.isEmpty() && !str.equals(strBase) && this.db.sum("SELECT (SELECT count(*) FROM service_receipt)+COUNT(*) FROM fuel WHERE paperless IS NOT NULL AND paperless<>''", new String[0]) > 0.0d) {
                    editText.setError("Dieses Tankbuch enthält bereits Belege vom bisherigen Server.");
                    return;
                }
                String strValue2 = value(editText3);
                if (strValue2.isEmpty()) {
                    strValue2 = this.secrets.load(strBase);
                }
                if (strValue2.isEmpty() || strValue.isEmpty()) {
                    throw new IllegalArgumentException();
                }
                if (!editText3.getText().toString().trim().isEmpty()) this.secrets.save(strBase, strValue2);
                editText3.setHint(secrets.status(strBase));
                this.db.set("paperless_url", strBase);
                this.db.set("fuel_query", strValue);
                editText3.setText("");
                this.activity.toast("Paperless gespeichert");
            } catch (Exception unused) {
                this.activity.toast("HTTPS-Adresse, Suchfilter und API-Token prüfen.");
            }
        }
    }

    /* JADX INFO: renamed from: lambda$settings$2$at-mlautner-morlidrive-FuelModule, reason: not valid java name */
    /* synthetic */ void m17lambda$settings$2$atmlautnermorlidriveFuelModule(android.widget.EditText editText) {
        if (this.allowed.getAsBoolean()) {
            this.secrets.clear();
            editText.setHint("Noch kein Schlüssel gespeichert");
            editText.setText("");
            this.activity.toast("Paperless-Token entfernt");
        }
    }

    /* JADX INFO: Access modifiers changed from: private */
    void cached(org.json.JSONArray docs){
        if(allowed.getAsBoolean())showInbox(docs,"Letzter Abruf · zum Prüfen mit Paperless verbinden",false);
    }

    public void inbox() {
        if (this.allowed.getAsBoolean()) {
            final int i = this.generation + TEXT;
            this.generation = i;
            final String str = this.db.get("paperless_url", "");
            final String str2 = this.db.get("fuel_query", "tag:Tankbeleg");
            try {
                final String strLoad = this.secrets.load(str);
                if (str.isEmpty() || strLoad.isEmpty()) {
                    showInbox(null, "Paperless ist noch nicht eingerichtet.", false);
                } else {
                    if(new FuelTags(db).id==0){showInbox(null,"Bitte zuerst den Fahrzeug-Tag wählen.",false);return;}
                    showInbox(null, "Belege werden geladen …", false);
                    new Thread(new Runnable() { // from class: FuelModule$$ExternalSyntheticLambda12
                        @Override // Runnable
                        public final void run() {
                            m11lambda$inbox$5$atmlautnermorlidriveFuelModule(str, strLoad, str2, i);
                        }
                    }, "Paperless inbox").start();
                }
            } catch (Exception unused) {
                showInbox(null, "Token kann nicht gelesen werden. Bitte in den Einstellungen erneuern.", false);
            }
        }
    }

    /* JADX INFO: renamed from: lambda$inbox$5$at-mlautner-morlidrive-FuelModule, reason: not valid java name */
    /* synthetic */ void m11lambda$inbox$5$atmlautnermorlidriveFuelModule(String str, String str2, String str3, final int i) {
        try {
            Store store = new Store(this.context);
            try {
                final org.json.JSONArray jSONArray = new org.json.JSONArray();
                FuelTags tags=new FuelTags(store);
                boolean more = false;
                for (int i2 = TEXT; i2 <= 10; i2 += TEXT) {
                    org.json.JSONObject jSONObjectReceiptPage = HomeLabApi.fuelPage(str,str2,str3,i2,tags.id);
                    org.json.JSONArray jSONArray2 = jSONObjectReceiptPage.getJSONArray("results");
                    for (int i3 = 0; i3 < jSONArray2.length(); i3 += TEXT) {
                        org.json.JSONObject jSONObject = jSONArray2.getJSONObject(i3);
                        long j = jSONObject.getLong("id");
                        if (j > 0 && tags.accepts(jSONObject) && !store.hasReceipt(Long.toString(j))) {
                            jSONArray.put(jSONObject);
                        }
                    }
                    more = (jSONObjectReceiptPage.isNull("next") || jSONObjectReceiptPage.optString("next", "").isEmpty()) ? false : true;
                    if (!more) {
                        break;
                    }
                }
                final boolean z = more;
                this.activity.runOnUiThread(new Runnable() { // from class: FuelModule$$ExternalSyntheticLambda6
                    @Override // Runnable
                    public final void run() {
                        m9lambda$inbox$3$atmlautnermorlidriveFuelModule(i, jSONArray, z);
                    }
                });
                store.close();
            } catch (Throwable th) {
                try {
                    store.close();
                    throw th;
                } catch (Throwable th2) {
                    th.addSuppressed(th2);
                    throw th;
                }
            }
        } catch (Exception unused) {
            this.activity.runOnUiThread(new Runnable() { // from class: FuelModule$$ExternalSyntheticLambda7
                @Override // Runnable
                public final void run() {
                    m10lambda$inbox$4$atmlautnermorlidriveFuelModule(i);
                }
            });
        }
    }

    /* JADX INFO: renamed from: lambda$inbox$3$at-mlautner-morlidrive-FuelModule, reason: not valid java name */
    /* synthetic */ void m9lambda$inbox$3$atmlautnermorlidriveFuelModule(int i, org.json.JSONArray jSONArray, boolean z) {
        if (current(i)) {
            showInbox(jSONArray, jSONArray.length() == 0 ? "Keine offenen Tankbelege." : "Beleg zum Prüfen auswählen.", z);
        }
    }

    /* JADX INFO: renamed from: lambda$inbox$4$at-mlautner-morlidrive-FuelModule, reason: not valid java name */
    /* synthetic */ void m10lambda$inbox$4$atmlautnermorlidriveFuelModule(int i) {
        if (current(i)) {
            showInbox(null, "Paperless nicht erreichbar. Adresse, Token und Suchfilter prüfen.", false);
        }
    }

    private void showInbox(org.json.JSONArray jSONArray, String str, boolean z) {
        android.widget.LinearLayout linearLayoutColumn = this.ui.column();
        android.widget.LinearLayout linearLayoutCard = this.ui.card(linearLayoutColumn, "Offene Belege", DriveUi.GREEN);
        DriveUi driveUi = this.ui;
        tagHint(linearLayoutCard,true);
        driveUi.add(linearLayoutCard, driveUi.text(str, 15, DriveUi.MUTED));
        this.ui.action(linearLayoutCard, "Belege aktualisieren", DriveUi.GREEN, new FuelModule$$ExternalSyntheticLambda0(this));
        DriveUi driveUi2 = this.ui;
        MainActivity mainActivity = this.activity;
        java.util.Objects.requireNonNull(mainActivity);
        driveUi2.action(linearLayoutCard, "Paperless-Einstellungen", DriveUi.VIOLET, new FuelModule$$ExternalSyntheticLambda9(mainActivity));
        if (jSONArray != null) {
            for (int i = 0; i < jSONArray.length(); i += TEXT) {
                org.json.JSONObject jSONObjectOptJSONObject = jSONArray.optJSONObject(i);
                final long jOptLong = jSONObjectOptJSONObject.optLong("id");
                android.widget.LinearLayout linearLayoutCard2 = this.ui.card(linearLayoutColumn, jSONObjectOptJSONObject.optString("title", "Tankbeleg"), DriveUi.TEXT);
                DriveUi driveUi3 = this.ui;
                driveUi3.add(linearLayoutCard2, driveUi3.text(jSONObjectOptJSONObject.optString("created", "") + " · #" + jOptLong, 14, DriveUi.MUTED));
                this.ui.action(linearLayoutCard2, "Beleg prüfen", DriveUi.GREEN, new Runnable() { // from class: FuelModule$$ExternalSyntheticLambda10
                    @Override // Runnable
                    public final void run() {
                        m18lambda$showInbox$6$atmlautnermorlidriveFuelModule(jOptLong);
                    }
                });
            }
        }
        if (z) {
            DriveUi driveUi4 = this.ui;
            driveUi4.add(linearLayoutColumn, driveUi4.text("Die ersten 200 Suchtreffer wurden durchsucht.", 14, DriveUi.MUTED));
        }
        this.activity.showFuel("Paperless-Belege", linearLayoutColumn, new FuelModule$$ExternalSyntheticLambda11(this));
    }

    /* JADX INFO: Access modifiers changed from: private */
    /* JADX INFO: renamed from: fetch, reason: merged with bridge method [inline-methods] */
    public void m18lambda$showInbox$6$atmlautnermorlidriveFuelModule(final long j) {
        if (this.allowed.getAsBoolean()) {
            final int i = this.generation + TEXT;
            this.generation = i;
            final String str = this.db.get("paperless_url", "");
            android.widget.LinearLayout linearLayoutColumn = this.ui.column();
            DriveUi driveUi = this.ui;
            driveUi.add(linearLayoutColumn, driveUi.text("Beleg wird geladen …", 16, DriveUi.MUTED));
            this.activity.showFuel("Beleg prüfen", linearLayoutColumn, new FuelModule$$ExternalSyntheticLambda0(this));
            new Thread(new Runnable() { // from class: FuelModule$$ExternalSyntheticLambda15
                @Override // Runnable
                public final void run() {
                    m8lambda$fetch$9$atmlautnermorlidriveFuelModule(str, j, i);
                }
            }, "Paperless receipt").start();
        }
    }

    /* JADX INFO: renamed from: lambda$fetch$9$at-mlautner-morlidrive-FuelModule, reason: not valid java name */
    /* synthetic */ void m8lambda$fetch$9$atmlautnermorlidriveFuelModule(String str, long j, final int i) {
        try {
            final org.json.JSONObject jSONObjectReceipt = HomeLabApi.receipt(str, this.secrets.load(str), j);
            this.activity.runOnUiThread(new Runnable() { // from class: FuelModule$$ExternalSyntheticLambda16
                @Override // Runnable
                public final void run() {
                    m6lambda$fetch$7$atmlautnermorlidriveFuelModule(i, jSONObjectReceipt);
                }
            });
        } catch (Exception unused) {
            this.activity.runOnUiThread(new Runnable() { // from class: FuelModule$$ExternalSyntheticLambda17
                @Override // Runnable
                public final void run() {
                    m7lambda$fetch$8$atmlautnermorlidriveFuelModule(i);
                }
            });
        }
    }

    /* JADX INFO: renamed from: lambda$fetch$7$at-mlautner-morlidrive-FuelModule, reason: not valid java name */
    /* synthetic */ void m6lambda$fetch$7$atmlautnermorlidriveFuelModule(int i, org.json.JSONObject jSONObject) {
        if (current(i)) {
            if (this.allowed.getAsBoolean()) {
                review(jSONObject);
            } else {
                open();
            }
        }
    }

    /* JADX INFO: renamed from: lambda$fetch$8$at-mlautner-morlidrive-FuelModule, reason: not valid java name */
    /* synthetic */ void m7lambda$fetch$8$atmlautnermorlidriveFuelModule(int i) {
        if (current(i)) {
            showInbox(null, "Beleg konnte nicht geladen werden.", false);
        }
    }

    void archiveReceipt(long id){
        if(!allowed.getAsBoolean())return;
        int step=++generation;
        String scope=FuelArchive.key(db),url=PaperJob.base(db);
        new Thread(()->{
            try{
                org.json.JSONObject receipt=HomeLabApi.receipt(url,secrets.load(url),id);
                activity.runOnUiThread(()->{
                    if(!current(step) || !scope.equals(FuelArchive.key(db)) || receipt.optLong("id")!=id
                            || !allowed.getAsBoolean() || new FuelTags(db).foreign(receipt))return;
                    String content=receipt.optString("content","");
                    int kind=FuelArchive.kind(receipt.optString("title")+"\n"+content);
                    DriveDialog dialog=new DriveDialog(activity);
                    dialog.setTitle("Beleg · "+FuelArchive.NAMES[kind]);
                    dialog.setMessage(content.isEmpty()?"Kein Text erkannt":content);
                    dialog.setNegativeButton("Zurück",null);
                    if(kind!=0 && kind!=FuelArchive.HEATING && FuelArchive.compatible(kind,FuelArchive.selection(db)) && !db.hasReceipt(""+id)){
                        dialog.setPositiveButton("Für dieses Fahrzeug prüfen",(d,k)->{
                            if(current(step) && scope.equals(FuelArchive.key(db)))review(receipt,true);
                        });
                    }
                    dialog.show();
                });
            }catch(Exception e){activity.runOnUiThread(()->{if(current(step))activity.toast("Beleg konnte nicht geladen werden");});}
        },"Tankbeleg").start();
    }

    private void review(org.json.JSONObject jSONObject){review(jSONObject,false);}
    private void review(org.json.JSONObject jSONObject,boolean fromArchive) {
        String str;
        if (this.allowed.getAsBoolean()) {
            deactivate();
            reviewVehicle=db.activeVehicle();
            if(jSONObject!=null && (fromArchive?new FuelTags(db).foreign(jSONObject):!new FuelTags(db).accepts(jSONObject))){
                activity.toast("Fahrzeug-Tags des Belegs prüfen");
                inbox();
                return;
            }
            final String string = jSONObject == null ? "" : Long.toString(jSONObject.optLong("id"));
            if (jSONObject != null && (jSONObject.optLong("id") <= 0 || this.db.hasReceipt(string))) {
                this.activity.toast("Beleg bereits übernommen oder ungültig");
                inbox();
                return;
            }
            String strOptString = jSONObject == null ? "" : jSONObject.optString("content", "");
            reviewKind=FuelArchive.selection(db);
            ReceiptParser.Result result = ReceiptParser.parse(strOptString);
            if(jSONObject!=null){
                try{
                    org.json.JSONObject parsed=FuelArchive.parse(jSONObject);
                    int kind=parsed.optInt("type"),selected=FuelArchive.selection(db);
                    org.json.JSONObject checked=FuelArchive.edits(db).optJSONObject(string);
                    if(checked!=null){
                        kind=checked.optInt("type");
                        parsed=checked;
                    }
                    if(kind>=FuelArchive.HEATING || !FuelArchive.compatible(kind,selected)){
                        activity.toast("Andere Kraftstoffsorte · Fahrzeug prüfen");open();return;
                    }
                    if(kind>0)reviewKind=kind;
                    if(parsed.has("liters"))result=new ReceiptParser.Result(parsed.optDouble("liters"),
                            parsed.optDouble("price",parsed.optDouble("total")/parsed.optDouble("liters")),parsed.optDouble("total"),false);
                }catch(org.json.JSONException ignored){}
            }
            android.widget.LinearLayout linearLayoutColumn = this.ui.column();
            if (jSONObject != null) {
                android.widget.LinearLayout linearLayoutCard = this.ui.card(linearLayoutColumn, jSONObject.optString("title", "Tankbeleg") + " · #" + string, DriveUi.GREEN);
                DriveUi driveUi = this.ui;
                if (result.ambiguous || result.liters == null || result.price == null || result.mismatch()) {
                    str = "OCR-Angaben bitte ergänzen oder korrigieren.";
                } else {
                    str = "OCR-Angaben bitte mit dem Beleg vergleichen.";
                }
                driveUi.add(linearLayoutCard, driveUi.text(str, 15, DriveUi.MUTED));
                DriveUi driveUi2 = this.ui;
                if (strOptString.isEmpty()) {
                    strOptString = "Noch kein OCR-Text verfügbar.";
                }
                final android.widget.TextView textViewText = driveUi2.text(strOptString, 14, DriveUi.MUTED);
                textViewText.setTextIsSelectable(true);
                textViewText.setVisibility(android.view.View.GONE);
                this.ui.action(linearLayoutCard, "OCR-Originaltext ein- oder ausblenden", DriveUi.GREEN, new Runnable() { // from class: FuelModule$$ExternalSyntheticLambda1
                    @Override // Runnable
                    public final void run() {
                        android.widget.TextView textView = textViewText;
                        textView.setVisibility(textView.isShown() ? android.view.View.GONE : android.view.View.VISIBLE);
                    }
                });
                this.ui.add(linearLayoutCard, textViewText);
            }
            android.widget.LinearLayout linearLayoutCard2 = this.ui.card(linearLayoutColumn, "Tankdaten", DriveUi.GREEN);
            android.widget.Button grade=ui.button("Sorte  ·  "+(reviewKind==0?"Auswählen":FuelArchive.NAMES[reviewKind]),DriveUi.GREEN,false,()->{});
            grade.setOnClickListener(v->new DriveDialog(activity).setTitle("Kraftstoff").setItems(
                    java.util.Arrays.copyOfRange(FuelArchive.NAMES,3,jSONObject==null?9:8),(dialog,index)->{
                reviewKind=FuelArchive.GRADES[index];
                DriveUi.updateText(grade,"Sorte  ·  "+FuelArchive.NAMES[reviewKind]);
            }).setNegativeButton("Abbrechen",null).show());
            ui.add(linearLayoutCard2,grade);
            if(jSONObject==null)ui.add(linearLayoutCard2,ui.text("Heizöl zählt nur in der eigenen Preisübersicht.",13,DriveUi.MUTED));
            String string2 = jSONObject == null ? java.time.LocalDate.now().toString() : jSONObject.optString("created", "");
            DriveUi driveUi3 = this.ui;
            if (string2.length() >= 10) {
                string2 = string2.substring(0, 10);
            }
            final android.widget.EditText editTextField = driveUi3.field(linearLayoutCard2, "Tankdatum", "JJJJ-MM-TT", string2, 20);
            final android.widget.EditText editTextField2 = this.ui.field(linearLayoutCard2, "Liter", "", format(result.liters, 3), DECIMAL);
            final android.widget.EditText editTextField3 = this.ui.field(linearLayoutCard2, "Preis pro Liter (€)", "", format(result.price, 3), DECIMAL);
            final android.widget.EditText editTextField4 = this.ui.field(linearLayoutCard2, "Belegbetrag (€)", "Optional", format(result.total, 2), DECIMAL);
            final android.widget.EditText editTextField5 = this.ui.field(linearLayoutCard2, "Kilometerstand zum Tankzeitpunkt", "Optional", (jSONObject == null && this.db.calibrated()) ? format(Double.valueOf(this.db.odo()), TEXT) : "", DECIMAL);
            final android.widget.EditText editTextField6 = this.ui.field(linearLayoutCard2, "Tankstelle", "Optional", "", TEXT);
            if (this.db.calibrated()) {
                this.ui.action(linearLayoutCard2, "Aktuellen GPS-Kilometerstand übernehmen", DriveUi.ACCENT, new Runnable() { // from class: FuelModule$$ExternalSyntheticLambda2
                    @Override // Runnable
                    public final void run() {
                        m13lambda$review$11$atmlautnermorlidriveFuelModule(editTextField5);
                    }
                });
            }
            final android.widget.CheckBox checkBox = new android.widget.CheckBox(this.activity);
            checkBox.setText("Vollgetankt");
            checkBox.setTextColor(DriveUi.TEXT);
            this.ui.add(linearLayoutCard2, checkBox);
            final android.widget.TextView textViewTitle = this.ui.title("", 17, DriveUi.GREEN);
            this.ui.add(linearLayoutCard2, textViewTitle);
            android.text.TextWatcher textWatcher = new android.text.TextWatcher() { // from class: FuelModule.1
                @Override // android.text.TextWatcher
                public void afterTextChanged(android.text.Editable editable) {
                }

                @Override // android.text.TextWatcher
                public void beforeTextChanged(CharSequence charSequence, int i, int i2, int i3) {
                }

                @Override // android.text.TextWatcher
                public void onTextChanged(CharSequence charSequence, int i, int i2, int i3) {
                    try {
                        double dNumber = FuelModule.number(editTextField2) * FuelModule.number(editTextField3);
                        textViewTitle.setText(String.format(java.util.Locale.GERMANY, "%.2f €%s", Double.valueOf(dNumber), !FuelModule.value(editTextField4).isEmpty() && (Math.abs(FuelModule.number(editTextField4) - dNumber) > 0.03d ? 1 : (Math.abs(FuelModule.number(editTextField4) - dNumber) == 0.03d ? 0 : -1)) > 0 ? " · Abweichung zum Belegbetrag" : " · berechnet"));
                    } catch (IllegalArgumentException unused) {
                        textViewTitle.setText("Liter und gültigen Preis eingeben.");
                    }
                }
            };
            editTextField2.addTextChangedListener(textWatcher);
            editTextField3.addTextChangedListener(textWatcher);
            editTextField4.addTextChangedListener(textWatcher);
            textWatcher.onTextChanged("", 0, 0, 0);
            this.ui.action(linearLayoutCard2, "Tankvorgang speichern", DriveUi.GREEN, new Runnable() { // from class: FuelModule$$ExternalSyntheticLambda3
                @Override // Runnable
                public final void run() {
                    m15lambda$review$14$atmlautnermorlidriveFuelModule(editTextField2, editTextField3, editTextField5, editTextField4, editTextField, editTextField6, checkBox, string);
                }
            });
            this.activity.showFuel(jSONObject == null ? "Tankvorgang erfassen" : "Tankbeleg prüfen", linearLayoutColumn, jSONObject == null ? new FuelModule$$ExternalSyntheticLambda11(this) : new FuelModule$$ExternalSyntheticLambda0(this));
        }
    }

    /* JADX INFO: renamed from: lambda$review$11$at-mlautner-morlidrive-FuelModule, reason: not valid java name */
    /* synthetic */ void m13lambda$review$11$atmlautnermorlidriveFuelModule(android.widget.EditText editText) {
        editText.setText(format(Double.valueOf(this.db.odo()), TEXT));
    }

    /* JADX WARN: Type inference failed for: r0v11, types: [java.time.ZonedDateTime] */
    /* JADX INFO: renamed from: lambda$review$14$at-mlautner-morlidrive-FuelModule, reason: not valid java name */
    /* synthetic */ void m15lambda$review$14$atmlautnermorlidriveFuelModule(android.widget.EditText editText, android.widget.EditText editText2, android.widget.EditText editText3, android.widget.EditText editText4, android.widget.EditText editText5, android.widget.EditText editText6, android.widget.CheckBox checkBox, final String str) {
        if (this.allowed.getAsBoolean()) {
            try {
                final double dNumber = number(editText);
                final double dNumber2 = number(editText2);
                final double dNumber3 = value(editText3).isEmpty() ? -1.0d : number(editText3);
                final double dRound = value(editText4).isEmpty() ? Math.round((dNumber * dNumber2) * 100.0d) / 100.0d : number(editText4);
                java.time.LocalDate localDate = java.time.LocalDate.parse(value(editText5));
                boolean heat=reviewKind==FuelArchive.HEATING;
                if (dNumber <= 0.0d || dNumber > (heat?50000:300) || dNumber2 <= 0.0d || dNumber2 > 10.0d || dNumber3 < -1.0d || dNumber3 > 3000000.0d || dRound <= 0.0d || dRound > (heat?500000:3000) || localDate.isAfter(java.time.LocalDate.now())) {
                    throw new IllegalArgumentException();
                }
                final long jCurrentTimeMillis = localDate.equals(java.time.LocalDate.now()) ? System.currentTimeMillis() : localDate.atTime(12, 0).atZone(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli();
                final String strValue = value(editText6);
                final boolean zIsChecked = checkBox.isChecked();
                final Runnable runnable = new Runnable() { // from class: FuelModule$$ExternalSyntheticLambda4
                    @Override // Runnable
                    public final void run() {
                        m14lambda$review$12$atmlautnermorlidriveFuelModule(jCurrentTimeMillis, dNumber3, dNumber, dNumber2, dRound, strValue, zIsChecked, str);
                    }
                };
                if (Math.abs(dRound - (dNumber * dNumber2)) > 0.03d) {
                    new DriveDialog(this.activity).setTitle("Abweichender Belegbetrag").setMessage("Soll der eingegebene Belegbetrag gespeichert werden?").setNegativeButton("Korrigieren", (android.content.DialogInterface.OnClickListener) null).setPositiveButton("Speichern", new android.content.DialogInterface.OnClickListener() { // from class: FuelModule$$ExternalSyntheticLambda5
                        @Override // android.content.DialogInterface.OnClickListener
                        public final void onClick(android.content.DialogInterface dialogInterface, int i) {
                            runnable.run();
                        }
                    }).show();
                } else {
                    runnable.run();
                }
            } catch (IllegalArgumentException | java.time.DateTimeException unused) {
                this.activity.toast("Datum, Liter, Preis und Betrag prüfen.");
            }
        }
    }

    /* JADX INFO: renamed from: lambda$review$12$at-mlautner-morlidrive-FuelModule, reason: not valid java name */
    /* synthetic */ void m14lambda$review$12$atmlautnermorlidriveFuelModule(long j, double d, double d2, double d3, double d4, String str, boolean z, String str2) {
        if (this.allowed.getAsBoolean()) {
            try {
                if(reviewVehicle!=db.activeVehicle()){activity.toast("Fahrzeug gewechselt. Beleg erneut prüfen.");open();return;}
                if(reviewKind==FuelArchive.HEATING){
                    FuelArchive.heating(db,j,d2,d4);
                    activity.toast("Heizölpreis gespeichert");open();return;
                }
                if(!FuelArchive.compatible(reviewKind,FuelArchive.selection(db))){
                    activity.toast("Andere Kraftstoffsorte · Fahrzeug prüfen");return;
                }
                boolean saved=this.db.fuel(j, d, d2, d3, d4, str, z, str2,reviewKind);
                this.activity.toast(saved ? "Tankvorgang gespeichert" : "Beleg bereits übernommen");
                if(saved && DriveVoices.clearToSpeak(RouteOverlay.active,DriveService.latest,android.os.SystemClock.elapsedRealtime()))
                    NavTools.announce(activity,VoiceEvent.FUEL);
                open();
            } catch (Exception unused) {
                this.activity.toast("Speichern fehlgeschlagen");
            }
        }
    }

    /* JADX INFO: Access modifiers changed from: private */
    public static String value(android.widget.EditText editText) {
        return editText.getText().toString().trim();
    }

    /* JADX INFO: Access modifiers changed from: private */
    public static double number(android.widget.EditText editText) {
        double d = Double.parseDouble(value(editText).replace(',', '.'));
        if (Double.isFinite(d)) {
            return d;
        }
        throw new NumberFormatException();
    }

    private static String format(Double d, int i) {
        return d == null ? "" : String.format(java.util.Locale.US, "%." + i + "f", d);
    }
}
