package app.simul.client

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.net.wifi.WifiManager
import android.os.Build
import android.os.PersistableBundle
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * Die eine laufende App dieses Prozesses. Fenster und Hintergrunddienst teilen sie sich, sonst
 * liefe der Kern doppelt auf denselben Daten.
 */
object SimulEngine {
    const val ID = "simul"

    /**
     * ClipDescription.EXTRA_IS_SENSITIVE gibt es erst ab Android 13, den Namen benutzen Apps auch
     * vorher.
     */
    private const val SENSITIVE = "android.content.extra.IS_SENSITIVE"

    private var activity = WeakReference<MainActivity>(null)

    /** Als Startbildschirm kann Simul zwei Fenster haben. */
    private var openWindows = 0

    private var window: MethodChannel? = null

    /** Ob die Übersicht der offenen Apps nichts zeigen soll. Gilt auch für spätere Fenster. */
    private var hideFromRecents = false

    /** Ohne diese Sperre verwirft Android Rundrufe im WLAN, um Strom zu sparen. */
    private var multicast: WifiManager.MulticastLock? = null

    val isRunning: Boolean
        get() = FlutterEngineCache.getInstance().contains(ID)

    /** Startet die App, falls sie nicht schon läuft. */
    fun ensure(context: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(ID)?.let { return it }
        val app = context.applicationContext
        val engine = FlutterEngine(app)
        FlutterEngineCache.getInstance().put(ID, engine)
        listen(app, engine)
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        return engine
    }

    /** Beendet die App, wenn kein Dienst sie mehr braucht. */
    fun release() {
        if (openWindows > 0 || BackgroundService.isRunning) return
        FlutterEngineCache.getInstance().get(ID)?.destroy()
        FlutterEngineCache.getInstance().remove(ID)
        window = null
        multicast?.let { if (it.isHeld) it.release() }
        multicast = null
    }

    fun onOpened(opened: MainActivity) {
        openWindows++
        activity = WeakReference(opened)
        opened.hideFromRecents(hideFromRecents)
    }

    fun onClosed(closed: MainActivity) {
        openWindows--
        if (activity.get() === closed) activity.clear()
    }

    /** Eine Meldung wurde angetippt, während es kein Fenster gab. */
    fun openRoom(roomId: String) {
        window?.invokeMethod("openRoom", roomId)
    }

    private fun listenNearby(app: Context, on: Boolean) {
        val held = multicast
        if (on && held == null) {
            val wifi = app.getSystemService(Context.WIFI_SERVICE) as? WifiManager ?: return
            multicast =
                wifi.createMulticastLock("simul:emergency").apply {
                    setReferenceCounted(false)
                    acquire()
                }
        } else if (!on && held != null) {
            if (held.isHeld) held.release()
            multicast = null
        }
    }

    private fun clipboard(app: Context) =
        app.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

    /**
     * Der Zeitpunkt des Kopierens, ab Android 8. Ohne offenes Fenster verrät Android nichts.
     */
    private fun clipboardChange(app: Context): Long? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            clipboard(app).primaryClipDescription?.timestamp
        } else {
            null
        }

    private fun writeSecret(app: Context, text: String) {
        val clip = ClipData.newPlainText("Simul", text)
        clip.description.extras = PersistableBundle().apply { putBoolean(SENSITIVE, true) }
        clipboard(app).setPrimaryClip(clip)
    }

    private fun readClipboard(app: Context): Map<String, Any?>? {
        val clipboard = clipboard(app)
        val description = clipboard.primaryClipDescription ?: return null
        if (description.extras?.getBoolean(SENSITIVE) == true) {
            return mapOf("secret" to true)
        }
        val clip = clipboard.primaryClip
        val text = if (clip != null && clip.itemCount > 0) clip.getItemAt(0).text else null
        return mapOf("text" to text?.toString(), "secret" to false)
    }

    private fun listen(app: Context, engine: FlutterEngine) {
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "app.simul/lock").setMethodCallHandler { call, result ->
            if (call.method == "hideFromRecents") {
                hideFromRecents = call.arguments == true
                activity.get()?.hideFromRecents(hideFromRecents)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(messenger, "app.simul/emergency").setMethodCallHandler { call, result ->
            if (call.method == "listenNearby") {
                listenNearby(app, call.arguments == true)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(messenger, "app.simul/clipboard").setMethodCallHandler { call, result ->
            when (call.method) {
                "change" -> result.success(clipboardChange(app))
                "read" -> result.success(readClipboard(app))
                "writeSecret" -> {
                    writeSecret(app, call.arguments as String)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        window = MethodChannel(messenger, "app.simul/window").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "keepRunning" -> {
                        BackgroundService.setEnabled(app, call.arguments == true)
                        result.success(null)
                    }
                    "inCall" -> {
                        BackgroundService.setInCall(app, call.arguments == true)
                        result.success(null)
                    }
                    "batteryLimited" -> result.success(BackgroundService.isBatteryLimited(app))
                    "allowBattery" ->
                        result.success(
                            activity.get()?.let(BackgroundService::askForBattery) ?: false
                        )
                    else -> result.notImplemented()
                }
            }
        }
    }
}
