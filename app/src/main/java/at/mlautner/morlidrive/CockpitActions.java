package at.mlautner.morlidrive;

/* JADX INFO: loaded from: classes.dex */
final class CockpitActions {
    static final String[] DEFAULT = {"Navi", "Radar", "Gefahr", "Dashcam", "Tanken", "Parken", "Fahrten", "Fahrzeug", "Taxometer"};
    private final Store db;

    CockpitActions(Store store) {
        this.db = store;
    }

    java.util.List<String> visible() {
        java.util.ArrayList<String> arrayList = new java.util.ArrayList<>();
        Store store = this.db;
        String[] strArr = DEFAULT;
        String str = store.get("cockpit_actions", String.join(",", strArr));
        java.util.List listAsList = java.util.Arrays.asList(strArr);
        for (String str2 : str.split(",")) {
            if (listAsList.contains(str2) && !arrayList.contains(str2)) {
                arrayList.add(str2);
            }
        }
        // Existing custom lists predate the Taxometer. An explicit removal
        // in the new editor must still be respected after the next restart.
        if(!arrayList.contains("Taxometer") && !"1".equals(db.get("cockpit_costs_seen","0"))){
            int after=arrayList.indexOf("Fahrzeug");
            arrayList.add(after<0?arrayList.size():after+1,"Taxometer");
        }
        return arrayList;
    }

    void save(java.util.List<String> list) {
        this.db.set("cockpit_actions", String.join(",", list));
        this.db.set("cockpit_costs_seen","1");
    }
}
