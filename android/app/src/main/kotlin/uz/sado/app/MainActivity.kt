package uz.sado.app

import android.Manifest
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.engine.FlutterEngine
import java.lang.ref.WeakReference

/**
 * Окно приложения. Сам «мотор» Flutter ему не принадлежит (см. [SadoEngine]): окно только
 * подключается к нему и отключается, поэтому связь с АТС не рвётся, когда окно закрыто.
 */
class MainActivity : FlutterActivity() {
    companion object {
        /** Окно открыто кнопкой «Ответить» в уведомлении. */
        const val ACTION_ACCEPT = "uz.sado.app.ACCEPT"

        /** Окно открыто входящим звонком — показать поверх экрана блокировки. */
        const val EXTRA_RING = "ring"

        /** Метка «это намерение создала наша служба» (см. [CallService.intentToken]). */
        const val EXTRA_TOKEN = "token"

        /** Окно открыто нажатием на плашку входящего: в отличие от [EXTRA_RING] самого по себе, это сделал человек. */
        const val EXTRA_TAPPED = "tapped"

        /** Окно открыто нажатием на уведомление о пропущенном — показать историю (см. [MissedCalls]). */
        const val ACTION_MISSED = "uz.sado.app.MISSED"

        private const val REQUEST_NOTIFICATIONS = 7

        /** Длиннее номер из ссылки не берём: это уже не номер, а мусор. */
        private const val MAX_DIAL_LENGTH = 64

        /** Длиннее ссылку настройки не передаём вовсе (обрезанная была бы испорченной). Та же граница в Dart. */
        private const val MAX_SETUP_LENGTH = 1000

        /** За это время шторка ([curtain]) успевает нарисоваться. */
        private const val CURTAIN_DRAW_MS = 100L

        /** Как часто проверять, не разблокировали ли телефон, пока окно закрыто шторкой. */
        private const val CURTAIN_CHECK_MS = 300L

        /** Наши собственные данные намерения; всё остальное выбрасывает [onlyOurs]. */
        private val OUR_EXTRAS = arrayOf(EXTRA_RING, EXTRA_TOKEN, EXTRA_TAPPED)

        /** Окно приложения сейчас на экране. Тогда входящий показывает само приложение, без всплывающего уведомления. */
        @Volatile
        var visible = false
            private set

        /** Какое именно окно на экране: пока старое закрывается, новое уже может быть открыто. */
        private var shown: WeakReference<MainActivity>? = null

        /**
         * Входящий застал окно закрытым: если оно теперь на экране, его мог открыть сам звонок, а не человек.
         * Снимается, только когда человек коснулся окна или нажал на уведомление. Само появление окна ничего не значит:
         * после короткого вызова оно открывается уже после отбоя, а позже может вернуться из-под чужого окна.
         */
        @Volatile
        private var unattended = false

        /** На экране то, что могла подставить чужая ссылка (вход, номер из ссылки): решает код Dart. */
        @Volatile
        var guardTouches = false

        /** Человек видит приложение: см. [CallServiceRules.windowSeen]. */
        fun seen(context: Context): Boolean = CallServiceRules.windowSeen(
            visible = visible,
            locked = context.getSystemService(KeyguardManager::class.java).isKeyguardLocked,
            unattended = unattended,
        )

        /** Если человек видит окно, сообщает об этом Dart: при открытой истории он уберёт уведомление о пропущенных. */
        fun reportSeen(context: Context) {
            if (seen(context)) SadoEngine.send("missedSeen")
        }

        /** Начался входящий. */
        fun ringStarted() {
            if (!visible) unattended = true
        }
    }

    override fun onStart() {
        super.onStart()
        // Просьбы кода Dart к окну (разрешения, показ поверх блокировки) должны попадать в то, которое видно.
        SadoEngine.activity = WeakReference(this)
        shown = WeakReference(this)
        visible = true
        reportSeen(this)
        checkCurtain.run()
        // Звонок кончился, пока окно только открывалось поверх блокировки: шторки ещё не было.
        if (endedUnseen && phoneLocked()) setOverLockScreen(false)
        endedUnseen = false
    }

    // Одного onStart мало: сразу после разблокировки телефон ещё может считать себя заблокированным, а внимание
    // (фокус) окно получает, когда блокировка уже снята.
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus) return
        reportSeen(this)
        checkCurtain.run()
    }

    // Касание, кнопка или палец программы чтения с экрана: у телефона точно есть человек, даже если окно открыл входящий.
    // Готовый onUserInteraction не подходит: Android зовёт его и тогда, когда окно закрыло чужое.
    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        // Поверх нас чужое окно: человек мог нажать не то, что видел (например, «Войти» под нарисованной картинкой).
        if (curtain != null || coveredTouch(event)) return true
        attended()
        return super.dispatchTouchEvent(event)
    }

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean {
        if (curtain != null) return true
        attended()
        return super.dispatchGenericMotionEvent(event)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (curtain != null) return true
        attended()
        return super.dispatchKeyEvent(event)
    }

    /** Человек себя проявил: окно, открытое звонком, больше не «ничейное». */
    private fun attended() {
        if (!unattended) return
        unattended = false
        reportSeen(this)
    }

    override fun onResume() {
        super.onResume()
        CallService.windowOpened(this)
    }

    override fun onStop() {
        if (shown?.get() === this) {
            shown = null
            visible = false
        }
        // Вернуться без разблокировки окно может только с новым звонком. Шторку здесь не снимаем: Android 17 зовёт onStop,
        // когда окно ещё плавно уходит. Снимут её разблокировка ([checkCurtain]) или новый звонок ([setOverLockScreen]).
        if (curtain != null) {
            main.removeCallbacks(leaveLockScreen)
            main.removeCallbacks(checkCurtain)
            showOverLockScreen(false)
        }
        super.onStop()
    }

    /** Текущий жест пришёл сквозь чужое окно: до отрыва пальца ничего из него не принимаем. */
    private var droppingGesture = false

    /**
     * Касание сквозь чужое окно там, где оно опасно ([guardTouches]), — такое не принимаем. С Android 12 чужие окна
     * над нашим убирает сам телефон (см. [onCreate]), поэтому здесь только прежние версии. Смотрим на
     * каждое событие, а не только на начало: чужая ссылка могла подставить номер, пока палец уже на экране.
     */
    private fun coveredTouch(event: MotionEvent): Boolean {
        val start = event.actionMasked == MotionEvent.ACTION_DOWN
        if (droppingGesture && !start) return true
        val covered = event.flags and MotionEvent.FLAG_WINDOW_IS_OBSCURED != 0
        droppingGesture =
            CallServiceRules.dropCoveredTouch(covered, Build.VERSION.SDK_INT, guardTouches, CallService.inCall)
        // Начало жеста экран уже получил: отменяем его, иначе он считал бы, что палец всё ещё на кнопке.
        if (droppingGesture && !start) {
            val cancel = MotionEvent.obtain(event)
            cancel.action = MotionEvent.ACTION_CANCEL
            super.dispatchTouchEvent(cancel)
            cancel.recycle()
        }
        // Сообщение показывает сам экран: всплывающая подсказка Android — тоже окно поверх, она мешала бы нажимать.
        if (droppingGesture) SadoEngine.send("coveredTouch")
        return droppingGesture
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine = SadoEngine.get(context)

    // Ответы ниже Flutter по умолчанию берёт из намерения, которым открыли окно, а открыть его может любое приложение.
    // Так чужое приложение могло бы попросить уничтожить мотор вместе с окном: телефон выглядел бы «на связи»,
    // но не звонил. Мотор живёт дольше окна всегда, что бы ни было в намерении.
    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun getCachedEngineId(): String? = null

    override fun getCachedEngineGroupId(): String? = null

    override fun getBackgroundMode(): BackgroundMode = BackgroundMode.opaque

    /**
     * Оставляет в намерении только наши данные. Остальное (начальный экран, флаги мотора, способ показа) читает сам
     * Flutter, и верить этому нельзя: намерение могло прислать чужое приложение.
     */
    private fun onlyOurs(intent: Intent) {
        val clean = Bundle()
        try {
            val extras = intent.extras ?: return
            for (key in OUR_EXTRAS) {
                if (!extras.containsKey(key)) continue
                if (key == EXTRA_TOKEN) clean.putString(key, extras.getString(key)) else clean.putBoolean(key, extras.getBoolean(key))
            }
        } catch (e: RuntimeException) {
            // Данные не разобрать (чужой тип внутри) — значит, они точно не наши.
            clean.clear()
        }
        intent.replaceExtras(clean)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // До super: Flutter читает намерение уже в своём onCreate.
        intent?.let(::onlyOurs)
        super.onCreate(savedInstanceState)
        SadoEngine.activity = WeakReference(this)
        // Чужие окна поверх нашего (подложная кнопка над «Войти») телефон прячет сам, пока открыто приложение.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) window.setHideOverlayWindows(true)
        // Окно, восстановленное системой, получает своё старое намерение ещё раз — его выполнять нельзя:
        // иначе «ответить» и показ поверх блокировки сработали бы повторно, уже без звонка.
        if (savedInstanceState == null) handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        onlyOurs(intent)
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    private fun handleIntent(intent: Intent?) {
        if (intent == null) return
        // Ссылки tel: и sip: приходят от чужих приложений и без метки, поэтому разбираются отдельно,
        // до проверки метки. Проверка ниже для «ответить» и показа поверх блокировки остаётся прежней.
        handleDialLink(intent)
        // Ссылка настройки sado://login (обычно из QR-кода) — тоже без метки и тоже до проверки.
        handleSetupLink(intent)
        // Нажали на уведомление о пропущенном. Метка у него своя (см. [MissedCalls.token]): без неё чужое приложение могло бы
        // незаметно отметить пропущенные прочитанными.
        if (intent.action == ACTION_MISSED && intent.getStringExtra(EXTRA_TOKEN) == MissedCalls.token(this) &&
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0
        ) {
            attended()
            SadoEngine.requestHistory()
        }
        // Отвечать на звонок и показывать окно поверх блокировки просит только наше же уведомление.
        // Намерение без метки (от другого приложения или от рабочего стола) просто открывает окно.
        if (intent.getStringExtra(EXTRA_TOKEN) != CallService.intentToken) return
        // То же, если окно открыли из списка недавних приложений: система подставляет прежнее намерение.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val accept = intent.action == ACTION_ACCEPT
        // Звонок мог закончиться, пока окно открывалось: просьба Dart «убрать из-под блокировки» уже прошла мимо, и окно
        // с контактами и историей осталось бы доступным без разблокировки.
        val ring = intent.getBooleanExtra(EXTRA_RING, false)
        if (CallServiceRules.showOverLock(CallService.inCall, accept, ring)) setOverLockScreen(true)
        if (accept || intent.getBooleanExtra(EXTRA_TAPPED, false)) attended()
        if (accept) SadoEngine.send("accept")
    }

    /**
     * Ссылка tel: или sip: — передаём номер на экран набора. Сам звонок не начинаем: иначе веб-страница
     * могла бы заставить телефон набирать номер. Поверх экрана блокировки окно здесь не показываем никогда.
     */
    private fun handleDialLink(intent: Intent) {
        if (intent.action != Intent.ACTION_DIAL && intent.action != Intent.ACTION_VIEW) return
        // Из списка недавних система подставляет прежнее намерение — номер второй раз не подставляем.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val uri = intent.data ?: return
        val scheme = uri.scheme?.lowercase()
        if (scheme != "tel" && scheme != "sip") return
        var number = uri.schemeSpecificPart ?: return
        number = number.substringBefore('?') // заголовки sip:...?subject=...
        if (scheme == "sip") number = number.substringBefore('@') // sip:100@host — нужен только номер
        number = number.substringBefore(';').trim() // параметры вроде ;phone-context=...
        if (number.isEmpty()) return
        SadoEngine.requestDial(number.take(MAX_DIAL_LENGTH))
    }

    /**
     * Ссылка sado://login?server=…&number=…&password=… — передаём её в Dart как есть, там она проверяется
     * и только заполняет форму входа (входит человек сам). Поверх экрана блокировки окно здесь не показываем.
     * Ссылку не пишем в журнал: в ней может быть пароль.
     */
    private fun handleSetupLink(intent: Intent) {
        if (intent.action != Intent.ACTION_VIEW) return
        // Из списка недавних система подставляет прежнее намерение — форму второй раз не заполняем.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val uri = intent.data ?: return
        if (uri.scheme?.lowercase() != "sado" || uri.host?.lowercase() != "login") return
        val link = uri.toString()
        if (link.length > MAX_SETUP_LENGTH) return
        SadoEngine.requestSetup(link)
    }

    /**
     * Чёрная шторка поверх окна: звонок закончился, а телефон заблокирован. Android 16 возвращает экран блокировки только
     * через 5 секунд, и всё это время окно с историей и контактами было видно и принимало касания.
     */
    private var curtain: View? = null

    private val main = Handler(Looper.getMainLooper())

    private val leaveLockScreen = Runnable { showOverLockScreen(false) }

    /** Телефон разблокировали раньше, чем окно ушло под блокировку, — шторка больше не нужна. */
    private val checkCurtain: Runnable = object : Runnable {
        override fun run() {
            main.removeCallbacks(this)
            if (curtain == null) return
            if (phoneLocked()) main.postDelayed(this, CURTAIN_CHECK_MS) else removeCurtain()
        }
    }

    private fun phoneLocked(): Boolean = getSystemService(KeyguardManager::class.java).isKeyguardLocked

    private fun removeCurtain() {
        main.removeCallbacks(checkCurtain)
        curtain?.let { (it.parent as? ViewGroup)?.removeView(it) }
        if (curtain != null) {
            hideFromReader(false)
            showPicture(true)
        }
        curtain = null
    }

    /**
     * Картинка Flutter лежит в отдельном слое под окном. Когда окно уходит под блокировку, Android 17 на миг показывает
     * этот слой уже без шторки — с историей или контактами. Поэтому под шторкой убираем и сам слой.
     */
    private fun showPicture(on: Boolean) {
        val flutter = findViewById<ViewGroup>(FLUTTER_VIEW_ID) ?: return
        for (i in 0 until flutter.childCount) {
            val layer = flutter.getChildAt(i)
            if (layer is SurfaceView) layer.visibility = if (on) View.VISIBLE else View.INVISIBLE
        }
    }

    /**
     * Программа чтения с экрана (TalkBack) не замечает, что окно закрыто шторкой, и нажимает мимо [dispatchTouchEvent]:
     * содержимое на это время прячем от неё отдельно.
     */
    private fun hideFromReader(on: Boolean) {
        val content = findViewById<ViewGroup>(android.R.id.content)
        for (i in 0 until content.childCount) {
            val view = content.getChildAt(i)
            if (view !== curtain) {
                view.importantForAccessibility =
                    if (on) View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS else View.IMPORTANT_FOR_ACCESSIBILITY_AUTO
            }
        }
    }

    /** Просили ли показывать окно поверх блокировки и сняли ли эту просьбу раньше, чем окно открылось. */
    private var overLock = false
    private var endedUnseen = false

    /** Показывать окно поверх экрана блокировки и включать экран — только на время звонка. */
    fun setOverLockScreen(on: Boolean) {
        endedUnseen = !on && (overLock || endedUnseen) && shown?.get() !== this
        overLock = on
        main.removeCallbacks(leaveLockScreen)
        if (!CallServiceRules.needsCurtain(overLock = on, locked = phoneLocked(), onScreen = shown?.get() === this)) {
            removeCurtain()
            showOverLockScreen(on)
            return
        }
        if (curtain == null) {
            curtain = View(this).apply { setBackgroundColor(Color.BLACK) }
            addContentView(curtain, ViewGroup.LayoutParams(MATCH_PARENT, MATCH_PARENT))
            hideFromReader(true)
            showPicture(false)
        }
        main.removeCallbacks(checkCurtain)
        main.postDelayed(checkCurtain, CURTAIN_CHECK_MS)
        // Сначала шторка должна нарисоваться: потом Android остановит окно, и на экране застынет последний кадр.
        main.postDelayed(leaveLockScreen, CURTAIN_DRAW_MS)
    }

    private fun showOverLockScreen(on: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(on)
            setTurnScreenOn(on)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (on) window.addFlags(flags) else window.clearFlags(flags)
        }
    }

    /**
     * Просит разблокировать телефон, если он заблокирован; [done] получает «да», когда он разблокирован. Окно звонка
     * видно и поверх блокировки, а переводить чужой звонок куда угодно вправе только хозяин телефона.
     * До Android 8 попросить нельзя: там ответ «нет», пока телефон не разблокируют обычным способом.
     */
    fun unlock(done: (Boolean) -> Unit) {
        val keyguard = getSystemService(KeyguardManager::class.java)
        if (!keyguard.isKeyguardLocked) return done(true)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return done(false)
        keyguard.requestDismissKeyguard(
            this,
            object : KeyguardManager.KeyguardDismissCallback() {
                override fun onDismissSucceeded() = done(true)

                override fun onDismissCancelled() = done(false)

                override fun onDismissError() = done(false)
            },
        )
    }

    /** Пока на экране открытый пароль, его не видно на снимках экрана и в списке недавних приложений. */
    fun hideFromCapture(on: Boolean) {
        val flag = WindowManager.LayoutParams.FLAG_SECURE
        if (on) window.addFlags(flag) else window.clearFlags(flag)
    }

    /** С Android 13 уведомления нужно разрешить. Без разрешения служба работает, но уведомления не видно. */
    fun askForNotifications() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
    }

    /** Код запроса разрешения на контакты (отдельный от остальных, чтобы ответы не путались). */
    private val contactsRequestCode = 8

    /** Кто ждёт ответа на вопрос о контактах. */
    private var contactsCallback: ((Boolean) -> Unit)? = null

    /** Просит разрешение читать контакты; [done] получает ответ человека (или «да» сразу, если уже разрешено). */
    fun requestContacts(done: (Boolean) -> Unit) {
        if (checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED) {
            done(true)
            return
        }
        // Если прошлый вопрос ещё висит, он остаётся без ответа «да».
        contactsCallback?.invoke(false)
        contactsCallback = done
        requestPermissions(arrayOf(Manifest.permission.READ_CONTACTS), contactsRequestCode)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != contactsRequestCode) return
        val callback = contactsCallback
        contactsCallback = null
        callback?.invoke(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
    }

    /** Код запроса окна выбора мелодии (отдельный, чтобы не путать с ответами на разрешения). */
    private val ringtoneRequestCode = 9

    /**
     * Открывает системный выбор мелодии звонка с отмеченной текущей ([current], null — «как в телефоне»).
     * Ответ придёт в [onActivityResult]. Возвращает false, если окно выбора открыть не удалось.
     */
    fun pickRingtone(current: Uri?): Boolean {
        val intent = Intent(RingtoneManager.ACTION_RINGTONE_PICKER)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_RINGTONE)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_DEFAULT_URI, Settings.System.DEFAULT_RINGTONE_URI)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, current ?: Settings.System.DEFAULT_RINGTONE_URI)
        return try {
            startActivityForResult(intent, ringtoneRequestCode)
            true
        } catch (e: Exception) {
            // На телефоне нет окна выбора мелодии.
            false
        }
    }

    /** Код запроса экрана сканера QR-кода. */
    private val scanRequestCode = 10

    /**
     * Открывает сканер QR-кода с подсказкой [hint] и надписью кнопки закрытия [close].
     * Ответ придёт в [onActivityResult]. Возвращает false, если экран открыть не удалось.
     */
    fun scanQr(hint: String, close: String): Boolean {
        val intent = Intent(this, ScanActivity::class.java)
            .putExtra(ScanActivity.EXTRA_HINT, hint)
            .putExtra(ScanActivity.EXTRA_CLOSE, close)
        return try {
            startActivityForResult(intent, scanRequestCode)
            true
        } catch (e: Exception) {
            false
        }
    }

    // Старый способ чтения адреса нужен до Android 13 — отсюда подавление предупреждения.
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == scanRequestCode) {
            val status = when (resultCode) {
                RESULT_OK -> "ok"
                ScanActivity.RESULT_NO_CAMERA -> "denied"
                else -> "cancelled"
            }
            SadoEngine.qrScanned(status, data?.getStringExtra(ScanActivity.EXTRA_TEXT))
            return
        }
        if (requestCode != ringtoneRequestCode) return
        // «Назад» в окне выбора — человек передумал, мелодия остаётся прежней.
        val picked = resultCode == RESULT_OK && data != null
        val uri: Uri? = when {
            !picked -> null
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ->
                data?.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI, Uri::class.java)
            else -> data?.getParcelableExtra<Uri>(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
        }
        SadoEngine.ringtonePicked(applicationContext, picked, uri)
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        if (SadoEngine.activity?.get() === this) SadoEngine.activity = null
        super.onDestroy()
    }
}
