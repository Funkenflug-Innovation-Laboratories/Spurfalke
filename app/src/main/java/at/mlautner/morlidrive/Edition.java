package at.mlautner.morlidrive;

final class Edition {
    static final boolean BIKE="Motorcycle".equals(BuildConfig.EDITION);
    static final boolean TRUCK="LKW".equals(BuildConfig.EDITION);
    static final boolean OBD=!BIKE;
    static final int VEHICLE_ICON=BIKE?R.drawable.ic_bike:TRUCK?R.drawable.ic_truck:R.drawable.ic_car;
    static final String TITLE="Lab".equals(BuildConfig.EDITION)?"Spurfalke":"Spurfalke "+BuildConfig.EDITION;
    static final String PROFILE=BIKE?"z. B. Tourenbike":TRUCK?"z. B. Zugmaschine":"z. B. Golf";
    static final String TRUCK_NOTICE="PKW-Route · Höhe, Gewicht und Lkw-Verbote ungeprüft";
}
