package uz.sado.app

import android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE as MIC
import android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_PHONE_CALL as CALL
import android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE as SPECIAL
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import uz.sado.app.CallServiceRules.MicStep

/** Решения службы звонка без самого Android: типы службы и микрофон (см. [CallServiceRules]). */
class CallServiceRulesTest {
    @Test
    fun `в браузере открываются только страницы выпусков своего репозитория`() {
        val repo = "https://github.com/dark-knight-soul/sado-softphone"
        assertTrue(CallServiceRules.mayOpen("$repo/releases/tag/v1.8.0"))
        assertTrue(CallServiceRules.mayOpen("$repo/releases/tag/1.8.0-beta.1+7"))
        val foreign = listOf(
            "", repo, "$repo/", "$repo/releases/tag/", "$repo/releases/tag/..",
            "$repo/../../evil/app/releases/tag/v1", "$repo/%2e%2e/%2e%2e/evil/app", "$repo/releases/tag/v1/../../../../../evil/app",
            "$repo/releases/tag/v1?next=evil", "$repo/releases/tag/v1#x", "$repo/releases/tag/v1\n",
            "https://github.com.evil.test/dark-knight-soul/sado-softphone/releases/tag/v1",
            "http://github.com/dark-knight-soul/sado-softphone/releases/tag/v1",
            "https://githubXcom/dark-knight-soul/sado-softphone/releases/tag/v1",
        )
        for (url in foreign) assertFalse(url, CallServiceRules.mayOpen(url))
    }

    @Test
    fun `касание сквозь чужое окно не принимается, но звонок важнее`() {
        assertTrue(CallServiceRules.dropCoveredTouch(covered = true, sdk = 30, guarded = true, inCall = false))
        assertFalse(CallServiceRules.dropCoveredTouch(covered = true, sdk = 30, guarded = true, inCall = true))
        assertFalse(CallServiceRules.dropCoveredTouch(covered = false, sdk = 30, guarded = true, inCall = false))
        // Там, где чужое не подставить, касания нужны: с «ночным фильтром» иначе не позвонить.
        assertFalse(CallServiceRules.dropCoveredTouch(covered = true, sdk = 30, guarded = false, inCall = false))
        // С Android 12 чужие окна прячет сам телефон.
        assertFalse(CallServiceRules.dropCoveredTouch(covered = true, sdk = 31, guarded = true, inCall = false))
    }

    @Test
    fun `на Android 14 и новее в каждом режиме есть особое назначение`() {
        assertArrayEquals(intArrayOf(CALL, SPECIAL), CallServiceRules.typesFor(CallService.MODE_RING, 34))
        assertArrayEquals(intArrayOf(MIC or CALL, CALL, MIC, SPECIAL), CallServiceRules.typesFor(CallService.MODE_CALL, 36))
        assertArrayEquals(intArrayOf(SPECIAL, CALL), CallServiceRules.typesFor(CallService.MODE_STANDBY, 35))
    }

    @Test
    fun `до Android 14 типа особое назначение нет, и его не просим`() {
        assertArrayEquals(intArrayOf(CALL, CALL), CallServiceRules.typesFor(CallService.MODE_RING, 33))
        assertArrayEquals(intArrayOf(MIC or CALL, CALL, MIC, CALL), CallServiceRules.typesFor(CallService.MODE_CALL, 33))
        assertArrayEquals(intArrayOf(CALL, CALL), CallServiceRules.typesFor(CallService.MODE_STANDBY, 33))
    }

    @Test
    fun `звонок - это входящий и разговор, а не ожидание и не остановленная служба`() {
        assertTrue(CallServiceRules.isCall(CallService.MODE_RING))
        assertTrue(CallServiceRules.isCall(CallService.MODE_CALL))
        assertFalse(CallServiceRules.isCall(CallService.MODE_STANDBY))
        assertFalse(CallServiceRules.isCall(null))
    }

    @Test
    fun `у входящего своё уведомление, иначе Android не откроет экран звонка`() {
        val ring = CallServiceRules.notificationId(CallService.MODE_RING)
        assertTrue(ring != CallServiceRules.notificationId(CallService.MODE_STANDBY))
        assertEquals(
            CallServiceRules.notificationId(CallService.MODE_STANDBY),
            CallServiceRules.notificationId(CallService.MODE_CALL),
        )
        assertTrue("номер занят пропущенными", ring != MissedCalls.ID)
    }

    @Test
    fun `поверх блокировки окно видно только во время звонка и по просьбе уведомления`() {
        assertTrue(CallServiceRules.showOverLock(inCall = true, accept = true, ring = false))
        assertTrue(CallServiceRules.showOverLock(inCall = true, accept = false, ring = true))
        assertFalse(CallServiceRules.showOverLock(inCall = true, accept = false, ring = false))
        assertFalse(CallServiceRules.showOverLock(inCall = false, accept = true, ring = true))
    }

    @Test
    fun `после звонка на заблокированном телефоне окно закрыто шторкой`() {
        assertTrue(CallServiceRules.needsCurtain(overLock = false, locked = true, onScreen = true))
        assertFalse("идёт звонок", CallServiceRules.needsCurtain(overLock = true, locked = true, onScreen = true))
        assertFalse("телефон разблокирован", CallServiceRules.needsCurtain(overLock = false, locked = false, onScreen = true))
        assertFalse("экран погашен", CallServiceRules.needsCurtain(overLock = false, locked = true, onScreen = false))
    }

    @Test
    fun `окно увидел человек - только если оно на экране, без блокировки и открыто не самим звонком`() {
        assertTrue(CallServiceRules.windowSeen(visible = true, locked = false, unattended = false))
        assertFalse(CallServiceRules.windowSeen(visible = false, locked = false, unattended = false))
        assertFalse(CallServiceRules.windowSeen(visible = true, locked = true, unattended = false))
        assertFalse(CallServiceRules.windowSeen(visible = true, locked = false, unattended = true))
    }

    @Test
    fun `отказ одному типу не останавливает перебор`() {
        val refusals = listOf(SecurityException(), IllegalArgumentException(), IllegalStateException())
        for (refusal in refusals) {
            val tried = mutableListOf<Int>()
            val accepted = CallServiceRules.firstAccepted(intArrayOf(CALL, SPECIAL, MIC)) {
                tried += it
                if (it == CALL) throw refusal
            }
            assertTrue("$refusal", accepted)
            assertEquals("$refusal", listOf(CALL, SPECIAL), tried)
        }
    }

    @Test
    fun `отказали всем типам - служба на передний план не вышла`() {
        assertFalse(CallServiceRules.firstAccepted(intArrayOf(CALL, SPECIAL)) { throw IllegalStateException() })
    }

    private fun step(
        mode: String = CallService.MODE_CALL,
        granted: Int = SPECIAL,
        allowed: Boolean = true,
        visible: Boolean = true,
        renewed: Boolean = false,
    ) = CallServiceRules.micStep(mode, granted, allowed, visible, renewed)

    @Test
    fun `разговор без микрофона - ждём окна, а при открытом окне пересоздаём службу`() {
        assertEquals(MicStep.WAIT_FOR_WINDOW, step(visible = false))
        assertEquals(MicStep.RENEW, step(visible = true))
    }

    @Test
    fun `пересоздаём только один раз, иначе служба крутилась бы по кругу`() {
        assertEquals(MicStep.WAIT_FOR_WINDOW, step(renewed = true))
    }

    @Test
    fun `микрофон уже есть, не разрешён или не нужен - службу не трогаем`() {
        assertEquals(MicStep.NONE, step(granted = MIC or CALL))
        assertEquals(MicStep.NONE, step(allowed = false))
        assertEquals(MicStep.NONE, step(mode = CallService.MODE_RING))
        assertEquals(MicStep.NONE, step(mode = CallService.MODE_STANDBY))
    }
}
