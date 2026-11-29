package ru.orex.ray

import android.app.Activity
import android.content.Intent
import android.os.Bundle

class OrexRayLauncherActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Keep the Flutter task rooted at the permanent activity. Some
        // launchers remove tasks rooted at an alias when it is disabled.
        startActivity(
            Intent(this, MainActivity::class.java)
                .setAction(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        finish()
    }
}
