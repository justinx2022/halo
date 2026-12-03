package com.justinx.halo

import android.Manifest
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.provider.Settings
import android.view.Gravity
import android.view.KeyEvent
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.Space
import android.widget.TextView
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var lock: WifiManager.MulticastLock? = null
    private var tone: Ringtone? = null
    private var pill: LinearLayout? = null
    private val handler by lazy { Handler(mainLooper) }
    private val hidePill = Runnable { removePill() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val perms = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= 33) perms += Manifest.permission.POST_NOTIFICATIONS
        if (perms.isNotEmpty()) requestPermissions(perms.toTypedArray(), 1)
        // Foreground service: keeps the connection alive with the screen off.
        val svc = Intent(this, HaloService::class.java)
        if (Build.VERSION.SDK_INT >= 26) startForegroundService(svc) else startService(svc)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        // Needed to receive UDP discovery broadcasts.
        lock = (applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager)
            .createMulticastLock("halo").apply { setReferenceCounted(false); acquire() }
        MethodChannel(engine.dartExecutor.binaryMessenger, "halo/native").setMethodCallHandler { call, result ->
            when (call.method) {
                "ring" -> { ring(); result.success(true) }
                "stopRing" -> { tone?.stop(); result.success(true) }
                "media" -> {
                    val code = when (call.arguments as String) { "next" -> KeyEvent.KEYCODE_MEDIA_NEXT; "prev" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS; else -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE }
                    val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                    am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, code)); am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, code))
                    result.success(true)
                }
                "live" -> {
                    HaloService.update(this, call.argument<String>("title") ?: "HALO", call.argument<String>("text") ?: "",
                        call.argument<Int>("progress") ?: -1, call.argument<String>("chip"))
                    result.success(true)
                }
                "pill" -> {
                    showPill(call.argument<String>("left") ?: "", call.argument<String>("right") ?: "", (call.argument<Number>("color") ?: 0xFF4FD1FF).toInt())
                    result.success(true)
                }
                "canOverlay" -> result.success(Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(this))
                "askOverlay" -> {
                    startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Island-style pill around the front camera: [left] (camera gap) [right], over any app, for 4 s. */
    private fun showPill(left: String, right: String, color: Int) {
        if (Build.VERSION.SDK_INT >= 23 && !Settings.canDrawOverlays(this)) return
        val d = resources.displayMetrics.density
        val wm = getSystemService(WINDOW_SERVICE) as WindowManager
        val view = pill ?: LinearLayout(applicationContext).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding((14 * d).toInt(), (7 * d).toInt(), (14 * d).toInt(), (7 * d).toInt())
            fun label() = TextView(context).apply { setTextColor(Color.WHITE); textSize = 12f; maxLines = 1 }
            addView(label()); addView(Space(context), LinearLayout.LayoutParams((34 * d).toInt(), 1)); addView(label())
            val lp = WindowManager.LayoutParams(
                WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
                if (Build.VERSION.SDK_INT >= 26) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY else @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
                PixelFormat.TRANSLUCENT).apply { gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL; y = (6 * d).toInt() }
            wm.addView(this, lp)
            pill = this
        }
        view.background = GradientDrawable().apply { cornerRadius = 100 * d; setColor(Color.BLACK); setStroke((1 * d).toInt(), color) }
        (view.getChildAt(0) as TextView).apply { text = left; setTextColor(color) }
        (view.getChildAt(2) as TextView).text = right
        handler.removeCallbacks(hidePill)
        handler.postDelayed(hidePill, 4000)
    }

    private fun removePill() {
        pill?.let { try { (getSystemService(WINDOW_SERVICE) as WindowManager).removeView(it) } catch (_: Throwable) {} }
        pill = null
    }

    // Rings at full alarm volume, even on silent, for 15 s.
    private fun ring() {
        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        am.setStreamVolume(AudioManager.STREAM_ALARM, am.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0)
        val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        tone?.stop()
        tone = RingtoneManager.getRingtone(this, uri)?.apply {
            audioAttributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
            play()
        }
        handler.postDelayed({ tone?.stop() }, 15000)
    }

    override fun onDestroy() {
        removePill()
        lock?.release()
        super.onDestroy()
    }
}
