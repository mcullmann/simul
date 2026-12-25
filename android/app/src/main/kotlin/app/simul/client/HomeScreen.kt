package app.simul.client

import android.app.Activity
import android.app.role.RoleManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.LauncherActivityInfo
import android.content.pm.LauncherApps
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.UserHandle
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/** Simul als Startbildschirm: installierte Apps nennen, oeffnen und den Platz uebernehmen. */
class HomeScreen(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "app.simul/home")
    private val launcher = activity.getSystemService(Context.LAUNCHER_APPS_SERVICE) as LauncherApps
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    private val changes = object : LauncherApps.Callback() {
        override fun onPackageAdded(name: String, user: UserHandle) = changed()
        override fun onPackageRemoved(name: String, user: UserHandle) = changed()
        override fun onPackageChanged(name: String, user: UserHandle) = changed()
        override fun onPackagesAvailable(
            names: Array<out String>, user: UserHandle, replacing: Boolean,
        ) = changed()
        override fun onPackagesUnavailable(
            names: Array<out String>, user: UserHandle, replacing: Boolean,
        ) = changed()
    }

    init {
        channel.setMethodCallHandler(::handle)
        launcher.registerCallback(changes, main)
    }

    fun close() {
        launcher.unregisterCallback(changes)
        worker.shutdown()
    }

    /** Die Starttaste, waehrend Simul schon der Startbildschirm ist. */
    fun pressed() = channel.invokeMethod("pressed", null)

    private fun changed() = channel.invokeMethod("changed", null)

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val id = call.arguments as? String
        when (call.method) {
            "apps" -> worker.execute {
                val apps = runCatching { apps() }.getOrDefault(emptyList())
                main.post { result.success(apps) }
            }
            "open" -> result.success(id != null && open(id))
            "info" -> result.success(id != null && info(id))
            "isHome" -> result.success(isHome())
            "use" -> {
                use()
                result.success(null)
            }
            "leave" -> {
                offer(activity, false)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun apps(): List<Map<String, Any>> =
        launcher.getActivityList(null, Process.myUserHandle())
            .filter { it.componentName.packageName != activity.packageName }
            .map {
                mapOf(
                    "id" to it.componentName.flattenToString(),
                    "name" to it.label.toString(),
                    "icon" to icon(it),
                )
            }

    private fun icon(app: LauncherActivityInfo): ByteArray {
        val bitmap = Bitmap.createBitmap(ICON_SIZE, ICON_SIZE, Bitmap.Config.ARGB_8888)
        val drawable = app.getBadgedIcon(0)
        drawable.setBounds(0, 0, ICON_SIZE, ICON_SIZE)
        drawable.draw(Canvas(bitmap))
        val png = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, png)
        bitmap.recycle()
        return png.toByteArray()
    }

    private fun open(id: String): Boolean = onApp(id) {
        launcher.startMainActivity(it, Process.myUserHandle(), null, null)
    }

    private fun info(id: String): Boolean = onApp(id) {
        launcher.startAppDetailsActivity(it, Process.myUserHandle(), null, null)
    }

    private fun onApp(id: String, action: (ComponentName) -> Unit): Boolean {
        val component = ComponentName.unflattenFromString(id) ?: return false
        return try {
            action(component)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    private fun isHome(): Boolean {
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        val chosen = activity.packageManager
            .resolveActivity(home, PackageManager.MATCH_DEFAULT_ONLY)
        return chosen?.activityInfo?.packageName == activity.packageName
    }

    /** Bietet Simul als Startbildschirm an und laesst das System fragen. */
    private fun use() {
        offer(activity, true)
        val settings = Intent(Settings.ACTION_HOME_SETTINGS)
        val question = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            activity.getSystemService(RoleManager::class.java)
                ?.takeIf { it.isRoleAvailable(RoleManager.ROLE_HOME) }
                ?.createRequestRoleIntent(RoleManager.ROLE_HOME)
                ?: settings
        } else {
            settings
        }
        try {
            activity.startActivityForResult(question, ASK_HOME)
        } catch (_: ActivityNotFoundException) {
            offer(activity, false)
            changed()
        }
    }

    /** `true`: Es war die Antwort auf [use]. */
    fun onAnswer(request: Int): Boolean {
        if (request != ASK_HOME) return false
        if (!isHome()) offer(activity, false)
        changed()
        return true
    }

    companion object {
        private const val ICON_SIZE = 144
        private const val ASK_HOME = 7301

        private fun alias(context: Context) =
            ComponentName(context.packageName, "app.simul.client.HomeActivity")

        /** Ob das System Simul gerade als Startbildschirm kennt. Anfangs nicht. */
        fun isOffered(context: Context): Boolean =
            context.packageManager.getComponentEnabledSetting(alias(context)) ==
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED

        private fun offer(context: Context, on: Boolean) =
            context.packageManager.setComponentEnabledSetting(
                alias(context),
                if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                else PackageManager.COMPONENT_ENABLED_STATE_DEFAULT,
                PackageManager.DONT_KILL_APP,
            )
    }
}
