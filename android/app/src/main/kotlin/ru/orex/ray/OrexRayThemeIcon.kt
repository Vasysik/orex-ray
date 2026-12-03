package ru.orex.ray

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.system.Os
import android.util.Log
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException

internal enum class OrexRayThemeIcon(
    private val themeId: String,
    private val activitySuffix: String,
    val resource: Int,
) {
    CLASSIC("preset_classic", "Classic", R.mipmap.ic_launcher),
    NOIR("preset_noir", "Noir", R.drawable.orex_icon_noir),
    CABBAGE("preset_cabbage", "Cabbage", R.drawable.orex_icon_cabbage),
    HARDCORE("preset_hardcore", "Hardcore", R.drawable.orex_icon_hardcore),
    HACKER("preset_hacker", "Hacker", R.drawable.orex_icon_hacker);

    private fun component(context: Context): ComponentName =
        ComponentName(context, MainActivity::class.java.name + activitySuffix)

    companion object {
        const val ACTION_CHANGED = "ru.orex.ray.action.THEME_ICON_CHANGED"

        private fun fromId(id: String?): OrexRayThemeIcon =
            entries.firstOrNull { it.themeId == id } ?: CLASSIC

        private fun stateFile(context: Context): File =
            File(context.filesDir, "theme-icon")

        private fun readState(context: Context): String? =
            try {
                stateFile(context).readText()
            } catch (_: FileNotFoundException) {
                null
            } catch (error: IOException) {
                Log.w("OrexRay", "Could not load the notification icon", error)
                null
            }

        fun load(context: Context): OrexRayThemeIcon =
            fromId(readState(context)?.substringBefore('\n'))

        fun select(context: Activity, themeId: String?): OrexRayThemeIcon {
            val selected = fromId(themeId)
            val previousState = readState(context)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && previousState?.contains('\n') == true) {
                // Discard the previous build's override so Android uses the launcher's icon.
                context.splashScreen.setSplashScreenTheme(0)
            }
            if (previousState == selected.themeId) return selected
            val file = stateFile(context)
            val pending = File.createTempFile("theme-icon-", null, context.filesDir)
            try {
                pending.writeText(selected.themeId)
                Os.rename(pending.absolutePath, file.absolutePath)
            } finally {
                pending.delete()
            }
            context.sendBroadcast(Intent(ACTION_CHANGED).setPackage(context.packageName))
            return selected
        }

        fun selectLauncher(context: Context, themeId: String?) {
            if (context.packageName.endsWith(".debug")) return
            val selected = fromId(themeId)
            val manager = context.packageManager
            val changes = (listOf(selected) + entries.filter { it != selected })
                .mapNotNull { icon ->
                    val component = icon.component(context)
                    val current = manager.getComponentEnabledSetting(component)
                    val enabled = current == PackageManager.COMPONENT_ENABLED_STATE_ENABLED ||
                        (current == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT && icon == CLASSIC)
                    val shouldEnable = icon == selected
                    if (enabled == shouldEnable) return@mapNotNull null
                    component to if (shouldEnable) {
                        PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                    } else {
                        PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                    }
                }
            val flags = PackageManager.DONT_KILL_APP
            if (changes.isNotEmpty()) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    manager.setComponentEnabledSettings(changes.map { (component, state) ->
                        PackageManager.ComponentEnabledSetting(component, state, flags)
                    })
                } else {
                    changes.forEach { (component, state) ->
                        manager.setComponentEnabledSetting(component, state, flags)
                    }
                }
            }
        }
    }
}
