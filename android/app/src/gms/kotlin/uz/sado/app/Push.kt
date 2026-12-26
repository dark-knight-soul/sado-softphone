package uz.sado.app

import android.content.Context
import android.util.Log
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailabilityLight
import com.google.android.gms.tasks.Task
import com.google.android.gms.tasks.Tasks
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/**
 * Push-уведомления через Google (Firebase Cloud Messaging) — только в сборке «gms».
 *
 * Зачем: приложению не нужно постоянно держать связь с АТС. При звонке АТС шлёт телефону срочный push,
 * телефон будит приложение ([PushService]), оно подключается и принимает звонок обычным путём.
 * В самом push данных о звонке нет — только команда «проснись».
 */
object Push {
    /** Пометка «адрес надо отозвать у Google». */
    private const val REVOKE = "revoke"

    /** Может ли push работать на этом телефоне. Только проверка на месте: к Google не обращаемся. */
    fun available(context: Context): Boolean = FirebaseApp.getApps(context).isNotEmpty() &&
        GoogleApiAvailabilityLight.getInstance().isGooglePlayServicesAvailable(context) == ConnectionResult.SUCCESS

    /**
     * Последняя просьба к Google. Следующая ждёт её конца: иначе, если режим выключили и сразу включили, [info] отдал бы
     * адрес, который Google в этот миг удаляет, и АТС будила бы телефон впустую.
     */
    private var last: Task<*> = Tasks.forResult(null)

    private fun notes(context: Context) = context.getSharedPreferences("push", Context.MODE_PRIVATE)

    /** Режим выключили: отзываем адрес телефона у Google и больше сами к нему не обращаемся. */
    fun stop(context: Context) {
        // Без сети отозвать не выйдет — помним об этом до следующего запуска ([resume]).
        notes(context).edit().putBoolean(REVOKE, true).apply()
        resume(context)
    }

    /** Приложение запустилось: доделываем отзыв адреса, который не вышел раньше. */
    fun resume(context: Context) {
        if (!notes(context).getBoolean(REVOKE, false) || FirebaseApp.getApps(context).isEmpty()) return
        val messaging = FirebaseMessaging.getInstance()
        messaging.isAutoInitEnabled = false
        last = Tasks.whenAllComplete(last)
            .continueWithTask { messaging.deleteToken() }
            .addOnSuccessListener { notes(context).edit().remove(REVOKE).apply() }
            .addOnFailureListener { Log.w("SADO", "адрес для push не отозван, повторим при запуске: ${it.javaClass.simpleName}") }
    }

    /**
     * Включает push и отдаёт сведения для АТС. Звать, только когда режим «будить по звонку» выбран: телефон при этом
     * регистрируется у Google. Сведения: «provider» (всегда fcm), «project» (проект Firebase, из которого можно слать)
     * и «token» (адрес этого телефона). null — push здесь не работает: на телефоне нет сервисов Google
     * или сборка сделана без настроек Firebase.
     */
    fun info(context: Context, done: (Map<String, String>?) -> Unit) {
        try {
            val project = context.getString(R.string.project_id)
            val messaging = FirebaseMessaging.getInstance()
            // С этого момента Firebase сам следит за сменой адреса (в манифесте это выключено).
            messaging.isAutoInitEnabled = true
            notes(context).edit().remove(REVOKE).apply()
            val token = Tasks.whenAllComplete(last).continueWithTask { messaging.token }
            last = token
            token
                .addOnSuccessListener { address ->
                    done(if (address.isNullOrEmpty()) null else mapOf("provider" to "fcm", "project" to project, "token" to address))
                }
                .addOnFailureListener { done(null) }
        } catch (e: Exception) {
            // Firebase не настроен или сервисы Google недоступны.
            done(null)
        }
    }
}

/** Принимает push от Google. Система запускает эту службу сама, даже если приложение закрыто. */
class PushService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        if (message.data["type"] != "wake") return
        SadoEngine.pushWake(applicationContext)
    }

    override fun onNewToken(token: String) {
        // Google сменил адрес телефона — приложение должно сообщить АТС новый, даже если оно сейчас спит.
        SadoEngine.pushTokenChanged(applicationContext)
    }
}
