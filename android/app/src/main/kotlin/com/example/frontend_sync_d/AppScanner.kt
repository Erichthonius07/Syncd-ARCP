package com.example.frontend_sync_d

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Build
import java.io.ByteArrayOutputStream

/**
 * Finds the apps installed on this phone that can be launched, flags the ones
 * Android knows are games, and launches one by package name.
 *
 * Package visibility (Android 11+) is covered by the MAIN/LAUNCHER <queries>
 * entry in AndroidManifest.xml, so QUERY_ALL_PACKAGES is not needed.
 */
object AppScanner {

    private const val ICON_PX = 96

    fun scan(context: Context): List<Map<String, Any?>> {
        val pm = context.packageManager
        val launcherIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val activities = if (Build.VERSION.SDK_INT >= 33) {
            pm.queryIntentActivities(launcherIntent, PackageManager.ResolveInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(launcherIntent, 0)
        }

        val seen = HashSet<String>()
        val out = ArrayList<Map<String, Any?>>()
        for (info in activities) {
            val app = info.activityInfo?.applicationInfo ?: continue
            val pkg = app.packageName
            if (pkg == context.packageName || !seen.add(pkg)) continue
            val label = info.loadLabel(pm)?.toString()?.takeIf { it.isNotBlank() } ?: pkg
            out.add(
                mapOf(
                    "packageName" to pkg,
                    "name" to label,
                    "isGame" to isGame(app),
                    "isSystem" to ((app.flags and ApplicationInfo.FLAG_SYSTEM) != 0 &&
                            (app.flags and ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) == 0),
                    "icon" to iconPng(info.loadIcon(pm)),
                )
            )
        }
        out.sortWith(compareBy({ it["isGame"] != true }, { (it["name"] as String).lowercase() }))
        return out
    }

    fun launch(context: Context, packageName: String): Boolean {
        val intent = context.packageManager.getLaunchIntentForPackage(packageName) ?: return false
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            context.startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    fun isInstalled(context: Context, packageName: String): Boolean =
        context.packageManager.getLaunchIntentForPackage(packageName) != null

    @Suppress("DEPRECATION")
    private fun isGame(app: ApplicationInfo): Boolean {
        if (Build.VERSION.SDK_INT >= 26 && app.category == ApplicationInfo.CATEGORY_GAME) return true
        return (app.flags and ApplicationInfo.FLAG_IS_GAME) != 0
    }

    private fun iconPng(drawable: android.graphics.drawable.Drawable?): ByteArray? {
        if (drawable == null) return null
        return try {
            val bitmap = Bitmap.createBitmap(ICON_PX, ICON_PX, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            drawable.setBounds(0, 0, ICON_PX, ICON_PX)
            drawable.draw(canvas)
            val stream = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
            bitmap.recycle()
            stream.toByteArray()
        } catch (e: Exception) {
            null
        }
    }
}
