package net.wedjaa.car_noise.auto

import android.content.Context
import android.os.Handler
import android.os.Looper
import org.json.JSONArray
import java.util.concurrent.CopyOnWriteArrayList

data class AutoCarItem(
    val id: String,
    val fullName: String,
    val shortName: String,
    val subtitle: String,
    val isActive: Boolean,
)

data class AutoTelemetryState(
    val engineConnected: Boolean = false,
    val activeCarId: String? = null,
    val activeCarName: String = "No Vehicle",
    val isEv: Boolean = false,
    val isRecording: Boolean = false,
    val isPaused: Boolean = false,
    val audioInterrupted: Boolean = false,
    val statusMessage: String? = null,
    val hasReading: Boolean = false,
    val currentDb: Double = 0.0,
    val quietnessIndex: Int = 0,
    val speedDisplay: String = "0 mph",
    val accelLabel: String = "Idle",
    val roadLabel: String = "Highway",
    val autoRoad: Boolean = true,
    val isWet: Boolean = false,
    val autoWet: Boolean = true,
    val tirePct: Int = 0,
    val enginePct: Int = 0,
    val windPct: Int = 0,
    val tonalityPct: Int = 0,
    val sharpness: Double = 0.0,
    val harshnessDb: Double = 0.0,
    val soundCharacter: String = "Standby",
    val voiceDetected: Boolean = false,
    val voiceSubtracted: Boolean = false,
    val elapsedFormatted: String = "00:00",
    val averagingSeconds: Int = 1,
    val cars: List<AutoCarItem> = emptyList(),
)

/**
 * In-process bridge sharing live telemetry from Flutter's DriveSensorController / StillStore
 * to the Android Auto CarAppService screens, and forwarding head-unit button actions back.
 */
object CarNoiseAutoBridge {
    const val CHANNEL_NAME = "net.wedjaa.car_noise/android_auto"

    private val mainHandler = Handler(Looper.getMainLooper())
    private val listeners = CopyOnWriteArrayList<() -> Unit>()
    private val pendingCommands = CopyOnWriteArrayList<Pair<String, String?>>()

    @Volatile
    var state: AutoTelemetryState = AutoTelemetryState()
        private set

    @Volatile
    var commandHandler: ((command: String, arg: String?) -> Unit)? = null

    fun addListener(listener: () -> Unit) {
        listeners.add(listener)
    }

    fun removeListener(listener: () -> Unit) {
        listeners.remove(listener)
    }

    /**
     * Reads saved Garage vehicles directly from FlutterSharedPreferences so Android Auto
     * can display the vehicle list immediately on cold launch before Dart finishes booting.
     */
    fun primeFromPrefs(context: Context) {
        if (state.engineConnected || state.cars.isNotEmpty()) return
        try {
            val prefs = context.getSharedPreferences(
                "FlutterSharedPreferences",
                Context.MODE_PRIVATE,
            )
            val raw = prefs.getString("flutter.still_cars_v1", null) ?: return
            val arr = JSONArray(raw)
            val parsed = mutableListOf<AutoCarItem>()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val id = obj.optString("id", "")
                if (id.isEmpty()) continue
                val year = obj.optInt("year", 0)
                val makeModel = obj.optString("makeModel", "")
                val shortName = obj.optString("shortName", makeModel)
                val powertrain = obj.optString("powertrain", "")
                val sessions = obj.optInt("sessionCount", 0)
                val fullName = if (year > 0) "$year $makeModel".trim() else makeModel
                val subtitle = listOfNotNull(
                    powertrain.takeIf { it.isNotBlank() },
                    if (sessions > 0) "$sessions drives logged" else "Ready to record",
                ).joinToString(" · ")
                parsed.add(
                    AutoCarItem(
                        id = id,
                        fullName = fullName,
                        shortName = shortName,
                        subtitle = subtitle,
                        isActive = i == 0,
                    ),
                )
            }
            if (parsed.isNotEmpty() && !state.engineConnected) {
                val first = parsed.first()
                state = state.copy(
                    activeCarId = first.id,
                    activeCarName = first.shortName,
                    isEv = first.subtitle.startsWith("EV"),
                    cars = parsed,
                )
                notifyListeners()
            }
        } catch (_: Throwable) {
            // Best-effort instant cache; FlutterEngine will push authoritative state shortly
        }
    }

    fun updateState(newState: AutoTelemetryState) {
        val wasConnected = state.engineConnected
        state = newState
        if (!wasConnected && newState.engineConnected && pendingCommands.isNotEmpty()) {
            val toFlush = pendingCommands.toList()
            pendingCommands.clear()
            mainHandler.post {
                val handler = commandHandler ?: return@post
                for ((cmd, arg) in toFlush) {
                    handler.invoke(cmd, arg)
                }
            }
        }
        notifyListeners()
    }

    private fun notifyListeners() {
        mainHandler.post {
            for (listener in listeners) {
                listener()
            }
        }
    }

    fun sendCommand(command: String, arg: String? = null): Boolean {
        val handler = commandHandler
        if (handler == null || !state.engineConnected) {
            // Queue command so it runs automatically the moment the headless FlutterEngine finishes booting
            pendingCommands.add(command to arg)
            return true
        }
        mainHandler.post {
            handler.invoke(command, arg)
        }
        return true
    }
}
