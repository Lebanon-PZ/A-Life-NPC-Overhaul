package alifenpcoverhaul.viewpoint;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import me.zed_0xff.zombie_buddy.Exposer;

/*
 * A-Life NPC Overhaul - Viewpoint.
 * Lets the main mod's Lua place its world overlays (hover line, head icons, popups, sign text,
 * last words, order names) in Project Viewpoint's 3D views instead of hiding them.
 *
 * Viewpoint keeps the camera it places over-head speech with in viewpoint.game.WorldText.screen
 * (package-private WorldToScreen, refreshed every 3D frame by WorldText.snapshot). This reuses it,
 * same as A-Life Stance Dots - Viewpoint. Checked against Viewpoint 0.1.7:
 *   boolean WorldToScreen.pixel(float x, float y, float z, float riseMetres, float[] out)
 *   x/y in tiles, z in levels; one level = 2.4494896 m; out = screen pixels of player 0.
 *
 * Reflection into Viewpoint internals: if a Viewpoint update renames them, ready() logs once,
 * pixel() returns false and the main mod keeps its overlays hidden in 3D (its old behaviour).
 *
 * Lua (class exposed by ZombieBuddy when the mod loads):
 *   ALifeViewpoint.pixel(x, y, z, riseMetres) -> true when in front of the camera
 *   ALifeViewpoint.pixelX(), ALifeViewpoint.pixelY() -> where, in UI pixels
 *   ALifeViewpoint.version() -> "1.0.0"
 *   ALifeViewpoint.ok() -> false when Viewpoint's camera was not found
 */
@Exposer.LuaClass(name = "ALifeViewpoint")
public final class Bridge {
    private static final String VERSION = "1.0.0";
    private static final float[] pixel = new float[2];
    private static Object screen;
    private static Method project;
    private static boolean broken;
    private static boolean said;

    private static boolean ready() {
        if (project != null) return true;
        if (broken) return false;
        try {
            Field field = Class.forName("viewpoint.game.WorldText").getDeclaredField("screen");
            field.setAccessible(true);
            Object s = field.get(null);
            if (s == null) throw new IllegalStateException("WorldText.screen is null");
            Method m = s.getClass().getDeclaredMethod("pixel",
                float.class, float.class, float.class, float.class, float[].class);
            m.setAccessible(true);
            screen = s;
            project = m;
            if (!said) {
                said = true;
                System.out.println("[ALifeViewpoint] ready v" + VERSION + ": overlays follow Viewpoint's 3D camera");
            }
            return true;
        } catch (ReflectiveOperationException | RuntimeException | LinkageError e) {
            broken = true;
            System.out.println("[ALifeViewpoint] Viewpoint camera not found, overlays stay hidden in 3D: " + e);
            return false;
        }
    }

    public static synchronized boolean pixel(double x, double y, double z, double rise) {
        if (!ready()) return false;
        try {
            Object r = project.invoke(screen, (float) x, (float) y, (float) z, (float) rise, pixel);
            return Boolean.TRUE.equals(r) && !Float.isNaN(pixel[0]) && !Float.isNaN(pixel[1]);
        } catch (ReflectiveOperationException | RuntimeException e) {
            return false;
        }
    }

    public static synchronized double pixelX() {
        return pixel[0];
    }

    public static synchronized double pixelY() {
        return pixel[1];
    }

    public static boolean ok() {
        return ready();
    }

    public static String version() {
        return VERSION;
    }

    private Bridge() {
    }
}
