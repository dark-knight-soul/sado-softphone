package uz.sado.app

import android.content.pm.ServiceInfo
import android.os.Build

/**
 * Решения о службе и окне звонка, которым не нужен сам Android: какие типы службы просить, что делать, если типа
 * «микрофон» не дали, когда показывать окно поверх блокировки. Вынесены отдельно, чтобы их проверяли обычные тесты (CallServiceRulesTest).
 */
internal object CallServiceRules {
    /** Что делать со службой после того, как она вышла на передний план. */
    enum class MicStep {
        /** Всё в порядке: микрофон есть или сейчас не нужен. */
        NONE,

        /** Микрофона нет, и сейчас его не дадут (окно закрыто или уже пробовали): ждём, когда окно откроют снова. */
        WAIT_FOR_WINDOW,

        /** Окно открыто: создаём службу заново, новой микрофон дадут. */
        RENEW,
    }

    /** Режим звонка — входящий, исходящий или разговор; null — служба остановлена. */
    fun isCall(mode: String?): Boolean = mode == CallService.MODE_RING || mode == CallService.MODE_CALL

    /** Постоянное уведомление службы: «на связи» или «идёт разговор». Номер 2 занят пропущенными (см. [MissedCalls]). */
    const val LINK_NOTIFICATION = 1

    /** Уведомление о входящем. */
    const val RING_NOTIFICATION = 3

    /**
     * Под каким номером показывать уведомление. У входящего он свой: экран звонка на заблокированном телефоне Android
     * открывает только по новому уведомлению, а обновление прежнего («на связи») многие его версии пропускают —
     * телефон звонил бы, но экрана не показал.
     */
    fun notificationId(mode: String): Int = if (mode == CallService.MODE_RING) RING_NOTIFICATION else LINK_NOTIFICATION

    /** Закрыть ли окно шторкой: звонка больше нет, телефон заблокирован, а окно ещё на экране. */
    fun needsCurtain(overLock: Boolean, locked: Boolean, onScreen: Boolean): Boolean = !overLock && locked && onScreen

    /** Показывать ли окно без разблокировки: только пока идёт звонок и только по просьбе его уведомления. */
    fun showOverLock(inCall: Boolean, accept: Boolean, ring: Boolean): Boolean = inCall && (accept || ring)

    /**
     * Отбросить ли касание, пришедшее сквозь чужое окно ([covered]). С Android 12 чужие окна над нашим прячет сам
     * телефон; раньше отбрасываем только там, где на экране могли подставить чужое ([guarded]), иначе на телефоне
     * с «ночным фильтром» не работало бы ничего. Во время звонка ([inCall]) касания нужны всегда: ответить важнее.
     */
    fun dropCoveredTouch(covered: Boolean, sdk: Int, guarded: Boolean, inCall: Boolean): Boolean =
        covered && sdk < Build.VERSION_CODES.S && guarded && !inCall

    /** Страницы, которые приложение вправе открыть в браузере: выпуски своего репозитория — и ничего больше. */
    private val releasePage =
        Regex("https://github\\.com/dark-knight-soul/sado-softphone/releases/tag/[0-9A-Za-z][0-9A-Za-z.+-]*")

    /** Адрес сверяется целиком: «..» и «%2e» в пути увели бы с этих страниц на чужие. */
    fun mayOpen(url: String): Boolean = releasePage.matches(url)

    /**
     * Видит ли окно человек. Входящий открывает окно сам: поверх блокировки ([locked]), а на телефоне без неё —
     * просто на погасшем экране. Пока такого окна никто не коснулся ([unattended]), считать его увиденным нельзя.
     */
    fun windowSeen(visible: Boolean, locked: Boolean, unattended: Boolean): Boolean = visible && !locked && !unattended

    /**
     * Наборы типов службы по убыванию пользы. С Android 14 в каждом режиме есть «особое назначение»: службу, поднятую
     * при включении телефона, Android 15+ не пускает с типами «звонок» и «микрофон», и без него входящий после
     * перезагрузки не появился бы на экране. Раньше такого типа не было — вместо него повторяется «звонок».
     */
    fun typesFor(mode: String, sdk: Int): IntArray {
        val mic = ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
        val call = ServiceInfo.FOREGROUND_SERVICE_TYPE_PHONE_CALL
        val special =
            if (sdk >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE else call
        return when (mode) {
            CallService.MODE_CALL -> intArrayOf(mic or call, call, mic, special)
            CallService.MODE_RING -> intArrayOf(call, special)
            else -> intArrayOf(special, call)
        }
    }

    /** Пробует наборы по очереди. Отказ одному — не повод сдаваться: следующий Android может принять. */
    fun firstAccepted(attempts: IntArray, start: (Int) -> Unit): Boolean {
        for (types in attempts) {
            try {
                start(types)
                return true
            } catch (_: SecurityException) {
                // Нет нужного разрешения (например, на микрофон).
            } catch (_: IllegalArgumentException) {
                // То же самое на некоторых версиях Android.
            } catch (_: IllegalStateException) {
                // Android 12+ запретил этому типу запуск из фона.
            }
        }
        return false
    }

    /**
     * Без типа «микрофон» Android глушит микрофон, как только окно свернули. Пересоздаём службу один раз ([renewed]):
     * если тип не дали и новой, повторы по кругу не помогут.
     */
    fun micStep(mode: String, grantedTypes: Int, micAllowed: Boolean, windowVisible: Boolean, renewed: Boolean): MicStep =
        when {
            mode != CallService.MODE_CALL || !micAllowed -> MicStep.NONE
            grantedTypes and ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE != 0 -> MicStep.NONE
            windowVisible && !renewed -> MicStep.RENEW
            else -> MicStep.WAIT_FOR_WINDOW
        }
}
