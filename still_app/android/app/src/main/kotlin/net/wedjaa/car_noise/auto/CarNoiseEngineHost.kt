package net.wedjaa.car_noise.auto

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * Owns a single shared [FlutterEngine] cached in [FlutterEngineCache] so both
 * [net.wedjaa.car_noise.MainActivity] and [CarNoiseCarAppService] (Android Auto)
 * share the exact same live StillStore + DriveSensorController instance.
 *
 * When Android Auto launches Car Noise without the phone app open, this boots
 * the Flutter engine headlessly so Garage, vehicle selection, and live recording
 * work immediately from the car display.
 */
object CarNoiseEngineHost {
    const val ENGINE_ID = "car_noise_main_engine"

    private val mainHandler = Handler(Looper.getMainLooper())
    private var channelAttached = false

    fun ensureEngineAsync(context: Context) {
        val appContext = context.applicationContext
        // Prime Garage cars synchronously from SharedPreferences for instant frame-1 UI
        CarNoiseAutoBridge.primeFromPrefs(appContext)
        if (Looper.myLooper() == Looper.getMainLooper()) {
            ensureEngine(appContext)
        } else {
            mainHandler.post { ensureEngine(appContext) }
        }
    }

    @Synchronized
    fun ensureEngine(context: Context): FlutterEngine {
        val appContext = context.applicationContext
        CarNoiseAutoBridge.primeFromPrefs(appContext)

        val cache = FlutterEngineCache.getInstance()
        val existing = cache.get(ENGINE_ID)
        if (existing != null) {
            if (!channelAttached) {
                attachChannel(existing)
            }
            return existing
        }

        val engine = FlutterEngine(appContext)
        attachChannel(engine)
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault(),
        )
        cache.put(ENGINE_ID, engine)
        return engine
    }

    private fun attachChannel(engine: FlutterEngine) {
        val channel = MethodChannel(
            engine.dartExecutor.binaryMessenger,
            CarNoiseAutoBridge.CHANNEL_NAME,
        )

        CarNoiseAutoBridge.commandHandler = { command, arg ->
            channel.invokeMethod("autoCommand", mapOf("command" to command, "arg" to arg))
        }

        channel.setMethodCallHandler { call, result ->
            if (call.method == "updateState") {
                val args = call.arguments as? Map<*, *>
                if (args != null) {
                    val rawCars = args["cars"] as? List<*> ?: emptyList<Any>()
                    val cars = rawCars.mapNotNull { item ->
                        val m = item as? Map<*, *> ?: return@mapNotNull null
                        AutoCarItem(
                            id = m["id"] as? String ?: return@mapNotNull null,
                            fullName = m["fullName"] as? String ?: "",
                            shortName = m["shortName"] as? String ?: "",
                            subtitle = m["subtitle"] as? String ?: "",
                            isActive = m["isActive"] as? Boolean ?: false,
                        )
                    }
                    CarNoiseAutoBridge.updateState(
                        AutoTelemetryState(
                            engineConnected = true,
                            activeCarId = args["activeCarId"] as? String,
                            activeCarName = args["activeCarName"] as? String ?: "No Vehicle",
                            isEv = args["isEv"] as? Boolean ?: false,
                            isRecording = args["isRecording"] as? Boolean ?: false,
                            isPaused = args["isPaused"] as? Boolean ?: false,
                            audioInterrupted = args["audioInterrupted"] as? Boolean ?: false,
                            statusMessage = args["statusMessage"] as? String,
                            hasReading = args["hasReading"] as? Boolean ?: false,
                            currentDb = (args["currentDb"] as? Number)?.toDouble() ?: 0.0,
                            quietnessIndex = (args["quietnessIndex"] as? Number)?.toInt() ?: 0,
                            speedDisplay = args["speedDisplay"] as? String ?: "0 mph",
                            accelLabel = args["accelLabel"] as? String ?: "Idle",
                            roadLabel = args["roadLabel"] as? String ?: "Highway",
                            autoRoad = args["autoRoad"] as? Boolean ?: true,
                            isWet = args["isWet"] as? Boolean ?: false,
                            autoWet = args["autoWet"] as? Boolean ?: true,
                            tirePct = (args["tirePct"] as? Number)?.toInt() ?: 0,
                            enginePct = (args["enginePct"] as? Number)?.toInt() ?: 0,
                            windPct = (args["windPct"] as? Number)?.toInt() ?: 0,
                            tonalityPct = (args["tonalityPct"] as? Number)?.toInt() ?: 0,
                            sharpness = (args["sharpness"] as? Number)?.toDouble() ?: 0.0,
                            harshnessDb = (args["harshnessDb"] as? Number)?.toDouble() ?: 0.0,
                            soundCharacter = args["soundCharacter"] as? String ?: "Standby",
                            voiceDetected = args["voiceDetected"] as? Boolean ?: false,
                            voiceSubtracted = args["voiceSubtracted"] as? Boolean ?: false,
                            elapsedFormatted = args["elapsedFormatted"] as? String ?: "00:00",
                            averagingSeconds = (args["averagingSeconds"] as? Number)?.toInt() ?: 1,
                            cars = cars,
                        ),
                    )
                }
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        channelAttached = true
    }
}
