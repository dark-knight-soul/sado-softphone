package uz.sado.app

import android.content.Context

/**
 * Push-уведомления — в этой сборке («foss», без сервисов Google) их нет.
 *
 * Тот же объект с настоящей работой лежит в сборке «gms» (src/gms). Приложение спрашивает [info]
 * и, получив null, остаётся на постоянной связи с АТС, как и раньше.
 */
object Push {
    /** Может ли push работать на этом телефоне. */
    fun available(context: Context): Boolean = false

    /** Доделать отзыв адреса, который не вышел раньше, — здесь адреса нет. */
    fun resume(context: Context) = Unit

    /** Режим выключили — здесь выключать нечего. */
    fun stop(context: Context) = Unit

    /** Сведения для АТС: кому и как слать push. Здесь всегда null — слать некуда. */
    fun info(context: Context, done: (Map<String, String>?) -> Unit) = done(null)
}
