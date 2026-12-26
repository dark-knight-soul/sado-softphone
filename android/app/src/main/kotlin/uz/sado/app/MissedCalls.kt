package uz.sado.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.UUID

/**
 * Уведомление о пропущенных звонках. Обычное уведомление, отдельное от службы (её номера — в [CallServiceRules]):
 * его можно смахнуть, оно не держит процесс и не мешает уведомлению «на связи».
 */
object MissedCalls {
    private const val CHANNEL = "missed"
    internal const val ID = 2
    private const val PREFS = "missed_calls"
    private const val KEY_TOKEN = "token"

    /**
     * Случайная метка «это намерение из нашего уведомления». Хранится в закрытых настройках приложения, а не живёт
     * до конца процесса, как [CallService.intentToken]: уведомление переживает перезапуск, и нажатие на него должно работать.
     */
    fun token(context: Context): String {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        prefs.getString(KEY_TOKEN, null)?.let { return it }
        return UUID.randomUUID().toString().also { prefs.edit().putString(KEY_TOKEN, it).apply() }
    }

    fun show(context: Context, title: String, text: String) {
        val manager = context.getSystemService(NotificationManager::class.java)
        // Пока человек видит окно, хватает отметки на вкладке истории. Открыта ли сама история, знает Dart: если да,
        // он уберёт и уведомление. Прежнее уведомление, если оно ещё висит, обновляем без звука: число в нём устарело.
        val seen = MainActivity.seen(context)
        if (seen) {
            MainActivity.reportSeen(context)
            if (manager.activeNotifications.none { it.id == ID }) return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val name = context.getString(R.string.channel_missed)
            val existing = manager.getNotificationChannel(CHANNEL)
            if (existing == null) {
                // Звук по умолчанию: пропущенный — не звонок, мелодия вызова тут не нужна.
                manager.createNotificationChannel(
                    NotificationChannel(CHANNEL, name, NotificationManager.IMPORTANCE_DEFAULT),
                )
            } else if (existing.name != name) {
                // Язык телефона сменили — поправляем название канала.
                existing.name = name
                manager.createNotificationChannel(existing)
            }
        }
        // Метка своя, а не службы: отвечать на звонок или показываться поверх блокировки окно не будет. Действие своё затем,
        // чтобы Android не спутал это намерение с намерениями службы: без него он различает их только по номеру.
        val open = PendingIntent.getActivity(
            context, 4,
            Intent(context, MainActivity::class.java)
                .setAction(MainActivity.ACTION_MISSED)
                .putExtra(MainActivity.EXTRA_TOKEN, token(context))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val notification = builder
            .setSmallIcon(R.drawable.ic_call)
            .setContentTitle(title)
            .setContentText(text)
            .setCategory(Notification.CATEGORY_MISSED_CALL)
            .setContentIntent(open)
            .setAutoCancel(true)
            .setOnlyAlertOnce(seen)
            .setShowWhen(true)
            .build()
        // Без разрешения на уведомления система просто промолчит.
        manager.notify(ID, notification)
    }

    fun clear(context: Context) {
        context.getSystemService(NotificationManager::class.java).cancel(ID)
    }
}
