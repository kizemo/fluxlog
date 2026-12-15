package com.fluxlog.app

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.ContactsContract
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

    // B94 W3：通讯录生日 / 纪念日。上层（Dart）不碰 ContentProvider，只认这个
    // 通道交出去的结构化列表。名称必须与 Dart 侧 `kContactsChannelName` 逐字一致。
    private val contactsChannelName = "com.fluxlog.app/contacts"

    // 专用请求码（既有 5801 给 POST_NOTIFICATIONS），两者不得串用。
    private val contactsPermissionRequestCode = 4041

    // 一次权限请求可能压着多笔并发读（用户连点导入）：全部记账，回调里一并答复，
    // 不让任何一笔 Future 悬空。
    private val pendingContactsResults = mutableListOf<MethodChannel.Result>()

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
        // B94 W3：读系统通讯录的生日 / 纪念日（与上面三个通道并列）。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, contactsChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "readEvents" -> handleReadContactEvents(result)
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
        if (requestCode == contactsPermissionRequestCode) {
            val pending = pendingContactsResults.toList()
            pendingContactsResults.clear()
            if (pending.isEmpty()) return
            if (hasContactsPermission()) {
                // 用户同意了：把压着的这几笔读直接补上，不让 Dart 重试一次。
                pending.forEach { queryContactEventsAsync(it) }
            } else {
                pending.forEach {
                    it.error("permission_denied", "READ_CONTACTS not granted", null)
                }
            }
            return
        }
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

    // ---------------------------------------------------------------- B94 W3 --
    // 通讯录生日 / 纪念日。契约（与 Dart 侧逐字一致）：
    //   通道 `com.fluxlog.app/contacts`，方法 `readEvents`，无入参；
    //   返回 List<Map<String, Object?>>，键固定为
    //   contactKey / contactName / eventType / month / day / year。
    // 错误码只有两个：`permission_denied` / `read_failed`。

    /**
     * B94 W3：`readEvents` 入口。三条分支：
     * - 已授权 ⇒ 直接进后台查询；
     * - 未授权 ⇒ 记下这笔 result 并发起运行时权限请求，用户同意后在
     *   [onRequestPermissionsResult] 里接着查；
     * - 未授权且用户拒绝 ⇒ `result.error("permission_denied", ...)`。
     */
    private fun handleReadContactEvents(result: MethodChannel.Result) {
        if (hasContactsPermission()) {
            queryContactEventsAsync(result)
            return
        }
        pendingContactsResults.add(result)
        // 已有请求在途时不再重复弹窗：回调里会把压着的几笔一起答复。
        if (pendingContactsResults.size > 1) return
        requestPermissions(
            arrayOf(Manifest.permission.READ_CONTACTS),
            contactsPermissionRequestCode,
        )
    }

    private fun hasContactsPermission(): Boolean =
        checkSelfPermission(Manifest.permission.READ_CONTACTS) ==
            PackageManager.PERMISSION_GRANTED

    /**
     * ContentResolver 查询一律在后台线程做，查完回主线程再答复 ——
     * MethodChannel.Result 必须在平台线程上调用。
     *
     * 任何异常（含权限在请求与查询之间被收回的 SecurityException）都收敛成
     * `result.error("read_failed", ...)`，不许崩 app。
     */
    private fun queryContactEventsAsync(result: MethodChannel.Result) {
        Thread {
            try {
                val events = queryContactEvents()
                runOnUiThread { result.success(events) }
            } catch (e: Throwable) {
                Log.w(LOG_TAG, "读取通讯录纪念日失败", e)
                val reason = e.message ?: e.javaClass.simpleName
                runOnUiThread {
                    result.error("read_failed", "读取通讯录失败：$reason", null)
                }
            }
        }.start()
    }

    /**
     * 查 `ContactsContract.CommonDataKinds.Event`，只保留
     * `TYPE_BIRTHDAY`（生日）与 `TYPE_ANNIVERSARY`（纪念日），自定义类型一律忽略。
     *
     * 通讯录里没有生日时返回空列表 —— 那是正常结果，不是错误。
     */
    private fun queryContactEvents(): List<Map<String, Any?>> {
        val events = mutableListOf<Map<String, Any?>>()
        val identities = HashMap<Long, ContactIdentity>()
        // 「同一 CONTACT_ID + TYPE 保留第一条」的去重账本。
        val seen = mutableSetOf<String>()
        val projection = arrayOf(
            ContactsContract.CommonDataKinds.Event.CONTACT_ID,
            ContactsContract.CommonDataKinds.Event.START_DATE,
            ContactsContract.CommonDataKinds.Event.TYPE,
        )
        // 生日 / 纪念日挂在 Data 表里，`Event` 本身不暴露 CONTENT_URI，
        // 所以查 `Data.CONTENT_URI` 并用 MIMETYPE 限定成事件行（少了这个
        // 过滤会把电话、邮箱等所有 data 行都当事件读出来）。
        contentResolver.query(
            ContactsContract.Data.CONTENT_URI,
            projection,
            "${ContactsContract.Data.MIMETYPE} = ?",
            arrayOf(ContactsContract.CommonDataKinds.Event.CONTENT_ITEM_TYPE),
            null,
        )?.use { cursor ->
            val idIndex = cursor.getColumnIndex(
                ContactsContract.CommonDataKinds.Event.CONTACT_ID,
            )
            val dateIndex = cursor.getColumnIndex(
                ContactsContract.CommonDataKinds.Event.START_DATE,
            )
            val typeIndex = cursor.getColumnIndex(
                ContactsContract.CommonDataKinds.Event.TYPE,
            )
            if (idIndex < 0 || dateIndex < 0 || typeIndex < 0) {
                // 供应商没给这三列 ⇒ 读不出任何条目，按空列表如实返回。
                Log.w(LOG_TAG, "通讯录 Event 游标缺少 CONTACT_ID/START_DATE/TYPE 列")
                return@use
            }
            while (cursor.moveToNext()) {
                if (cursor.isNull(idIndex)) continue
                // 只认生日（TYPE=3）与纪念日（TYPE=4），自定义类型（1/2 等）忽略。
                val eventType = when (cursor.getInt(typeIndex)) {
                    ContactsContract.CommonDataKinds.Event.TYPE_BIRTHDAY -> "birthday"
                    ContactsContract.CommonDataKinds.Event.TYPE_ANNIVERSARY ->
                        "anniversary"
                    else -> null
                } ?: continue
                val contactId = cursor.getLong(idIndex)
                // 先解析再判重：解析不出月日的行本来就要跳过，不该占用
                // 「保留第一条」的名额，否则后面的有效行会被误吞。
                val date = parseContactDate(cursor.getString(dateIndex)) ?: continue
                if (!seen.add("$contactId/$eventType")) continue
                val identity = identities.getOrPut(contactId) {
                    contactIdentity(contactId)
                }
                val contactKey = identity.lookupKey?.let { "$it/$contactId" }
                    ?: "id/$contactId"
                events.add(
                    mapOf<String, Any?>(
                        "contactKey" to contactKey,
                        "contactName" to identity.name,
                        "eventType" to eventType,
                        "month" to date.month,
                        "day" to date.day,
                        "year" to date.year,
                    ),
                )
            }
        }
        return events
    }

    /**
     * 联系人的显示名 + `LOOKUP_KEY`。两者取不到都不影响这条纪念日：
     * 名字退化成空串，键退化成 `id/<CONTACT_ID>`。
     */
    private fun contactIdentity(contactId: Long): ContactIdentity {
        val cursor = contentResolver.query(
            ContentUris.withAppendedId(
                ContactsContract.Contacts.CONTENT_URI,
                contactId,
            ),
            arrayOf(
                ContactsContract.Contacts.DISPLAY_NAME_PRIMARY,
                ContactsContract.Contacts.LOOKUP_KEY,
            ),
            null,
            null,
            null,
        )
        cursor?.use {
            if (!it.moveToFirst()) return ContactIdentity("", null)
            val nameIndex = it.getColumnIndex(
                ContactsContract.Contacts.DISPLAY_NAME_PRIMARY,
            )
            val keyIndex = it.getColumnIndex(ContactsContract.Contacts.LOOKUP_KEY)
            val name = if (nameIndex >= 0 && !it.isNull(nameIndex)) {
                it.getString(nameIndex).orEmpty()
            } else {
                ""
            }
            val lookupKey = if (keyIndex >= 0 && !it.isNull(keyIndex)) {
                it.getString(keyIndex)?.takeIf { value -> value.isNotBlank() }
            } else {
                null
            }
            return ContactIdentity(name, lookupKey)
        }
        return ContactIdentity("", null)
    }

    /**
     * 解析 `START_DATE`，只认三种形态，其余一律返回 null 交由调用方跳过：
     * - `yyyy-MM-dd`（例 `1990-05-01`）⇒ 带年份；
     * - `--MM-dd`（例 `--05-01`）⇒ 无年份，每年重复；
     * - `MM-dd`（例 `05-01`）⇒ 无年份，每年重复。
     *
     * `1990-05` 只有年月、没有日 ⇒ 放不进日历，跳过；`--5-1` / `abc` / 空串
     * 同样跳过。月 / 日要求两位纯数字且在 1..12 / 1..31 内，2 月 29 日合法。
     */
    private fun parseContactDate(raw: String?): ContactDateParts? {
        val text = raw?.trim().orEmpty()
        if (text.isEmpty()) return null
        // `--05-01` 拆出来是 ["", "", "05", "01"]：两个前导连字符表示「没有年份」。
        val parts = text.split('-')
        val year: Int?
        val offset: Int
        when {
            parts.size == 4 && parts[0].isEmpty() && parts[1].isEmpty() -> {
                year = null
                offset = 2
            }
            parts.size == 3 -> {
                year = parseDigits(parts[0], 4) ?: return null
                offset = 1
            }
            parts.size == 2 -> {
                year = null
                offset = 0
            }
            else -> return null
        }
        val month = parseDigits(parts[offset], 2) ?: return null
        val day = parseDigits(parts[offset + 1], 2) ?: return null
        if (month !in 1..12 || day !in 1..31) return null
        return ContactDateParts(month, day, year)
    }

    /** 定长纯数字段；长度不符或含非数字一律 null（`--5-1` 靠这条判死）。 */
    private fun parseDigits(raw: String, length: Int): Int? {
        if (raw.length != length) return null
        if (raw.any { it !in '0'..'9' }) return null
        return raw.toIntOrNull()
    }

    /** 一条纪念日的月 / 日 / 年；`year == null` 表示「每年重复」。 */
    private data class ContactDateParts(val month: Int, val day: Int, val year: Int?)

    /** 联系人显示名 + `LOOKUP_KEY`（后者可能为 null）。 */
    private data class ContactIdentity(val name: String, val lookupKey: String?)

    private companion object {
        const val LOG_TAG = "FluxLogNotify"
    }
}