package com.my.kizzy.feature_rpc_base.services

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.IBinder
import android.os.SystemClock
import androidx.core.content.ContextCompat
import com.my.kizzy.domain.interfaces.Logger
import com.my.kizzy.resources.R
import dagger.hilt.android.AndroidEntryPoint
import io.ktor.client.HttpClient
import io.ktor.client.call.body
import io.ktor.client.request.get
import kizzy.gateway.DiscordWebSocket
import kizzy.gateway.entities.presence.Activity
import kizzy.gateway.entities.presence.Assets
import kizzy.gateway.entities.presence.Presence
import kizzy.gateway.entities.presence.Timestamps
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.drop
import com.my.kizzy.data.gateway.DiscordAccount
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import javax.inject.Inject

/** Proposal: an opt-in game bridge behind RoutineGate, separate from existing RPC services.
 * The game chooses the member-list field. This service never starts a second cycling timer.
 */
@AndroidEntryPoint
class GamePresenceService : Service() {
    @Inject lateinit var socket: DiscordWebSocket
    @Inject lateinit var logger: Logger
    @Inject lateinit var http: HttpClient
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var latest: GamePresence? = null
    private var lastSequence = -1L
    private var receivedAt = 0L
    private var dirty = false
    private val retired = LinkedHashSet<String>()
    private val sends = ArrayDeque<Long>()
    private var assetsFor = ""
    private var assetsJob: Job? = null
    private var assetIds: Map<String, String> = emptyMap()

    override fun onCreate() {
        super.onCreate()
        running = this
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(
            CHANNEL, getString(R.string.game_presence_channel), NotificationManager.IMPORTANCE_LOW,
        ))
        startForeground(ID, Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_dev_rpc)
            .setContentTitle(getString(R.string.game_presence_title))
            .setContentText(getString(R.string.game_presence_text))
            .setOngoing(true).build())
        scope.launch { DiscordAccount.changes.drop(1).collect { stopSelf() } }
        scope.launch {
            while (isActive) {
                delay(1000)
                if (latest != null && SystemClock.elapsedRealtime() - receivedAt > LEASE_MS) stopSelf()
            }
        }
        scope.launch {
            while (isActive) {
                delay(250)
                val now = SystemClock.elapsedRealtime()
                if (latest != null && now - receivedAt > LEASE_MS) {
                    stopSelf()
                    break
                }
                while (sends.isNotEmpty() && now - sends.first() >= 20_000L) sends.removeFirst()
                val p = latest ?: continue
                if (!dirty || sends.size >= 5) continue
                dirty = false
                sends.addLast(now)
                try {
                    socket.connect()
                    socket.sendActivity(p.toPresence(assetIds))
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    logger.e(TAG, "Presence update failed: ${e.javaClass.simpleName}")
                    dirty = true
                }
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val text = intent?.getStringExtra(EXTRA) ?: return stopInvalid()
        if (text.length > 8192) return stopInvalid()
        val p = runCatching { JSON.decodeFromString<GamePresence>(text) }.getOrNull()
            ?: return stopInvalid()
        if (!p.valid()) return stopInvalid()
        val previous = latest
        if (p.session in retired) return START_NOT_STICKY
        if (previous?.session == p.session && p.sequence < lastSequence) return START_NOT_STICKY
        if (previous?.session == p.session && p.sequence == lastSequence) {
            if (p == previous) receivedAt = SystemClock.elapsedRealtime()
            return START_NOT_STICKY
        }
        if (previous != null && previous.session != p.session) {
            retired += previous.session
            if (retired.size > 16) retired.remove(retired.first())
        }
        latest = p
        lastSequence = p.sequence
        receivedAt = SystemClock.elapsedRealtime()
        dirty = true
        if (assetsFor != p.applicationId) {
            assetsFor = p.applicationId
            assetIds = emptyMap()
            assetsJob?.cancel()
            assetsJob = scope.launch {
                val found = runCatching {
                    withTimeout(5000) {
                        http.get("https://discord.com/api/v10/oauth2/applications/${p.applicationId}/assets")
                            .body<List<GameAsset>>().associate { it.name to it.id }
                    }
                }.getOrDefault(emptyMap())
                if (assetsFor == p.applicationId && found.isNotEmpty()) {
                    assetIds = found
                    dirty = true
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun stopInvalid(): Int {
        // A malformed update must not terminate an already valid game session.
        if (latest == null) stopSelf()
        return START_NOT_STICKY
    }
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onDestroy() {
        if (running === this) running = null
        scope.cancel()
        // close() cancels heartbeat/reconnect/reapply jobs and clears this socket's presence.
        socket.close()
        super.onDestroy()
    }

    companion object {
        const val UPDATE = "com.my.kizzy.intent.action.SET_GAME_PRESENCE"
        const val STOP = "com.my.kizzy.intent.action.STOP_GAME_PRESENCE"
        const val EXTRA = "game_presence"
        private const val CHANNEL = "game_presence"
        private const val ID = 64015
        private const val TAG = "GamePresence"
        private const val LEASE_MS = 45_000L
        private val JSON = Json { ignoreUnknownKeys = true }
        @Volatile private var running: GamePresenceService? = null

        /** Called only after RoutineGate admits the automation key. */
        fun deliver(context: Context, request: Intent) {
            val text = request.getStringExtra(EXTRA) ?: return
            if (text.length > 8192) return
            val p = runCatching { JSON.decodeFromString<GamePresence>(text) }.getOrNull() ?: return
            if (!p.valid()) return
            ContextCompat.startForegroundService(context,
                Intent(context, GamePresenceService::class.java).putExtra(EXTRA, text))
        }
        fun stop(context: Context, request: Intent) {
            val text = request.getStringExtra(EXTRA) ?: return
            if (text.length > 8192) return
            val stop = runCatching { JSON.decodeFromString<GameStop>(text) }.getOrNull() ?: return
            if (stop.version != 1 || stop.session != running?.latest?.session) return
            context.stopService(Intent(context, GamePresenceService::class.java))
        }
    }
}

@Serializable
internal data class GameAsset(val name: String, val id: String)

@Serializable
internal data class GameStop(val version: Int, val session: String)

@Serializable
internal data class GamePresence(
    val version: Int,
    val session: String,
    val sequence: Long,
    @SerialName("application_id") val applicationId: String,
    val name: String,
    val details: String = "",
    val state: String = "",
    @SerialName("large_image") val largeImage: String = "",
    @SerialName("large_text") val largeText: String = "",
    @SerialName("small_image") val smallImage: String = "",
    @SerialName("small_text") val smallText: String = "",
    @SerialName("start_timestamp") val start: Long = 0,
    @SerialName("end_timestamp") val end: Long = 0,
    @SerialName("status_display_type") val display: Int = 0,
) {
    fun valid(): Boolean = version == 1 && session.length == 32 && session.all { it in "0123456789abcdef" } &&
        sequence > 0 && applicationId.length in 1..19 && applicationId.all { it.isDigit() } &&
        applicationId.toLongOrNull()?.let { it > 0 } == true && display in 0..2 && name.isNotBlank() &&
        listOf(name, details, state, largeImage, largeText, smallImage, smallText).all { it.toByteArray().size <= 127 } &&
        start in 0L..4_102_444_800L && end in 0L..4_102_444_800L

    fun toPresence(ids: Map<String, String>): Presence = Presence(
        activities = listOf(Activity(
            name = name, details = details.takeIf { it.isNotBlank() }, state = state.takeIf { it.isNotBlank() },
            type = 0, platform = "android", applicationId = applicationId,
            // Gateway timestamps use milliseconds; SG64's desktop/RPC timestamps use seconds.
            timestamps = Timestamps(start = start.takeIf { it > 0 }?.times(1000),
                end = end.takeIf { it > 0 }?.times(1000)),
            assets = Assets(largeImage = ids[largeImage], smallImage = ids[smallImage],
                largeText = largeText.takeIf { it.isNotBlank() }, smallText = smallText.takeIf { it.isNotBlank() }),
            statusDisplayType = display,
        )), status = "online", afk = false, since = 0L,
    )
}
