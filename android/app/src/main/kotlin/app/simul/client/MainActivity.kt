package app.simul.client

import android.content.Context
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var home: HomeScreen? = null

    /**
     * Als Startbildschirm kann es zwei Fenster geben: das des Systems und eines, das eine Meldung
     * oeffnet. Beide zeigen dann dieselbe laufende App, sonst liefe der Kern doppelt.
     */
    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        shared?.let { return it }
        if (!HomeScreen.isOffered(context)) return null
        return FlutterEngine(context.applicationContext).also { shared = it }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
    }

    private companion object {
        var shared: FlutterEngine? = null
    }
}
