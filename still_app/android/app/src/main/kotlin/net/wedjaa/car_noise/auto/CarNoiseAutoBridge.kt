package net.wedjaa.car_noise.auto

import android.os.Handler
import android.os.Looper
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

    fun updateState(newState: AutoTelemetryState) {
        state = newState
        mainHandler.post {
            for (listener in listeners) {
                listener()
            }
        }
    }

    fun sendCommand(command: String, arg: String? = null): Boolean {
        val handler = commandHandler ?: return false
        mainHandler.post {
            handler.invoke(command, arg)
        }
        return true
    }
}
