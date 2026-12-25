package app.simul.client

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity

/** Der Dialog zum Entsperren braucht eine FragmentActivity. */
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        val wasRunning = SimulEngine.isRunning
        SimulEngine.ensure(this)
        super.onCreate(savedInstanceState)
        SimulEngine.onOpened(this)
        // Bei einem frischen Start fragt Dart selbst nach der angetippten Meldung.
        if (wasRunning && savedInstanceState == null) openTappedRoom(intent)
    }

    override fun onDestroy() {
        super.onDestroy()
        SimulEngine.onClosed(this)
        if (isFinishing) SimulEngine.release()
    }

    /**
     * Über die Kennung und nicht über `provideFlutterEngine`: Nur so bleibt die App am Leben, wenn
     * das Fenster verschwindet.
     */
    override fun getCachedEngineId(): String = SimulEngine.ID

    override fun shouldDestroyEngineWithHost(): Boolean = false

    /** Vor Android 13 geht das nur zusammen mit Bildschirmfotos. */
    fun hideFromRecents(hide: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(!hide)
        } else if (hide) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    /** Aktion und Feld stammen aus flutter_local_notifications. */
    private fun openTappedRoom(intent: Intent) {
        if (intent.action != "SELECT_NOTIFICATION") return
        // Aus der Liste der letzten Apps geöffnet trägt das Fenster noch die alte Meldung.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        intent.getStringExtra("payload")?.let(SimulEngine::openRoom)
    }
}
