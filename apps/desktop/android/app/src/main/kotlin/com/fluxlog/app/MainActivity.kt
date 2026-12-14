package com.fluxlog.app

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.fluxlog.app/notify"
    private val permissionRequestCode = 5801
    private val notificationChannelId = FluxLogNotifications.CHANNEL_ID
    private val notificationId = 5801
    private var pendingPermissionResult: MethodChannel.Result? = null

    // B82-Q：扫码配对深链通道。名称必须与 Dart 侧
    // `kDeepLinkChannelName` 逐字一致。
    private val deepLinkChannelName = "com.fluxlog.app/deeplink"

    // B88 W2：安卓在线升级。Flutter 侧下好 APK 后只能给出文件路径，把它交给
    // 系统安装器必须由原生做（file:// 在 Android 7+ 会被 FileUriExposedException
    // 挡住，得先用 FileProvider 换成 content://）。名称必须与 Dart 侧
    // `kAppUpdateChannelName` 逐字一致。
    private val updateChannelName = "fluxlog/app_update"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "init" -> handleInit(result)
                    "schedule" -> handleSchedule(call, result)
                    "cancel" -> handleCancel(call, result)
                    else -> result.notImplemented()
                }
            }
        // 冷启动：Dart 首帧后主动来问一次初始深链（没有就是 null）。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, deepLinkChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialLink" -> result.success(intent?.data?.toString())
                    else -> result.notImplemented()
                }
            }
        // B88 W2：拉起系统安装界面（同一实例内，与上面两个通道并列）。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updateChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> handleInstallApk(call, result)
                    else -> result.notImplemented()
                }
            }
    }

    // 热启动：App 已存在时系统复用当前 Activity（launchMode=singleTop），
    // 扫码产生的新 Intent 从这里进来。必须先 super + setIntent，
    // 否则随后 getIntent() 拿到的仍是启动时那个旧 Intent。
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val url = intent.data?.toString() ?: return
        val messenger = flutterEngine?.dartExecutor?.binaryMessenger ?: return
        MethodChannel(messenger, deepLinkChannelName).invokeMethod("onDeepLink", url)
    }

    // B88 W2：把缓存目录里的 APK 交给系统安装界面。
    //
    // 返回一律是 `{ok, error}` 字典而不是抛异常 —— Dart 侧只需要一个
    // 布尔判定，错误码留给自己排查（日志里带路径）。
    private fun handleInstallApk(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        val mimeType = call.argument<String>("mimeType")
            ?: "application/vnd.android.package-archive"
        if (path.isNullOrBlank()) {
            result.success(mapOf("ok" to false, "error" to "bad_args"))
            return
        }
        val file = File(path)
        if (!file.exists()) {
            Log.w(LOG_TAG, "安装包不存在：$path")
            result.success(mapOf("ok" to false, "error" to "file-not-found"))
            return
        }
        val uri = try {
            FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        } catch (e: Exception) {
            // 路径不在 file_paths.xml 登记范围内时这里会抛 IllegalArgumentException。
            Log.w(LOG_TAG, "FileProvider 取 URI 失败：$path", e)
            result.success(mapOf("ok" to false, "error" to "bad_args"))
            return
        }
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mimeType)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        if (intent.resolveActivity(packageManager) == null) {
            Log.w(LOG_TAG, "没有可处理 APK 的安装器")
            result.success(mapOf("ok" to false, "error" to "no-installer"))
            return
        }
        try {
            startActivity(intent)
            result.success(mapOf("ok" to true))
        } catch (e: Exception) {
            Log.w(LOG_TAG, "拉起安装界面失败", e)
            result.success(mapOf("ok" to false, "error" to "intent-failed"))
        }
    }

    private fun handleInit(result: MethodChannel.Result) {
        ensureNotificationChannel()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            pendingPermissionResult = result
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                permissionRequestCode,
            )
            return
        }
        completeInit(result)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != permissionRequestCode) return
        val result = pendingPermissionResult ?: return
        pendingPermissionResult = null
        completeInit(result)
    }

    private fun completeInit(result: MethodChannel.Result) {
        val granted =
            Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        if (granted) {
            postWelcomeNotification()
        }
        result.success(if (granted) "granted" else "denied")
    }

    private fun ensureNotificationChannel() {
        FluxLogNotifications.ensureChannel(this)
    }

    private fun postWelcomeNotification() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val icon = applicationInfo.icon.takeIf { it != 0 }
            ?: android.R.drawable.ic_dialog_info
        val notification: Notification =
            Notification.Builder(this, notificationChannelId)
                .setSmallIcon(icon)
                .setContentTitle("FluxLog")
                .setContentText("应用已启动，今日记录等你填写。")
                .setAutoCancel(true)
                .build()
        manager.notify(notificationId, notification)
    }

    /**
     * B79：排一条到点提醒。
     *
     * 返回串：`"OK exact=true"` / `"OK exact=false"`（精确闹钟不可用，已降级为
     * setAndAllowWhileIdle） / `"ERR:past"`（时刻已过，未排）。参数不合法走
     * `result.error("bad_args", ...)`。
     */
    private fun handleSchedule(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val id = args?.get("id") as? String
        // Dart 的 int 在标准编解码里可能落地成 Integer 或 Long，统一按 Number 取。
        val atMs = (args?.get("atMs") as? Number)?.toLong()
        val title = args?.get("title") as? String
        val body = args?.get("body") as? String
        if (id == null || atMs == null || title == null || body == null) {
            result.error(
                "bad_args",
                "schedule expects id:String, atMs:int, title:String, body:String",
                null,
            )
            return
        }
        if (atMs <= System.currentTimeMillis()) {
            result.success("ERR:past")
            return
        }
        val alarmManager = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        if (alarmManager == null) {
            result.success("ERR:no_alarm_manager")
            return
        }
        val pendingIntent = reminderPendingIntent(id, title, body)
        val exactAllowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            alarmManager.canScheduleExactAlarms()
        if (!exactAllowed) {
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pendingIntent)
            result.success("OK exact=false")
            return
        }
        try {
            alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pendingIntent)
            result.success("OK exact=true")
        } catch (e: SecurityException) {
            // 用户在设置里临时收回精确闹钟权限时会走到这里：降级并如实标注，不假装精确。
            Log.w(LOG_TAG, "exact alarm denied at schedule time, downgrade to inexact", e)
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pendingIntent)
            result.success("OK exact=false")
        }
    }

    /** B79：撤销一条提醒。返回 `"OK"`；参数不合法走 `result.error("bad_args", ...)`。 */
    private fun handleCancel(call: MethodCall, result: MethodChannel.Result) {
        val id = (call.arguments as? Map<*, *>)?.get("id") as? String
        if (id == null) {
            result.error("bad_args", "cancel expects id:String", null)
            return
        }
        val alarmManager = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val pendingIntent = reminderPendingIntent(id)
        alarmManager?.cancel(pendingIntent)
        pendingIntent.cancel()
        result.success("OK")
    }

    /**
     * 排/撤共用同一身份：requestCode = id.hashCode()，component 固定为
     * ReminderReceiver，extras 不参与 PendingIntent 相等判定 ⇒ 撤得掉排的那条。
     */
    private fun reminderPendingIntent(
        id: String,
        title: String? = null,
        body: String? = null,
    ): PendingIntent {
        val intent = Intent(this, ReminderReceiver::class.java)
        intent.putExtra(FluxLogNotifications.EXTRA_ID, id)
        if (title != null) intent.putExtra(FluxLogNotifications.EXTRA_TITLE, title)
        if (body != null) intent.putExtra(FluxLogNotifications.EXTRA_BODY, body)
        return PendingIntent.getBroadcast(
            this,
            id.hashCode(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private companion object {
        const val LOG_TAG = "FluxLogNotify"
    }
}