package app.simul.client

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

/** Der Dialog zum Entsperren braucht eine FragmentActivity. */
class MainActivity : FlutterFragmentActivity() {
    private var home: HomeScreen? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        val wasRunning = SimulEngine.isRunning
        SimulEngine.ensure(this)
        super.onCreate(savedInstanceState)
        SimulEngine.onOpened(this)
        // Bei einem frischen Start fragt Dart selbst nach der angetippten Meldung.
        if (wasRunning && savedInstanceState == null) openTappedRoom(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        home?.close()
        home = HomeScreen(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.hasCategory(Intent.CATEGORY_HOME)) home?.pressed()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (home?.onAnswer(requestCode) != true) super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        home?.close()
        home = null
        super.onDestroy()
        SimulEngine.onClosed(this)
        if (isFinishing) SimulEngine.release()
    }

    /**
     * Über die Kennung und nicht über `provideFlutterEngine`: Nur so bleibt die App am Leben, wenn
     * das Fenster verschwindet. Als Startbildschirm kann es zwei Fenster geben, das des Systems und
     * eines, das eine Meldung öffnet. Auch die zeigen so dieselbe laufende App.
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
