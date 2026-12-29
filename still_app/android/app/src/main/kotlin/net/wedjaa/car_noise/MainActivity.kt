package net.wedjaa.car_noise

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import net.wedjaa.car_noise.auto.AutoCarItem
import net.wedjaa.car_noise.auto.AutoTelemetryState
import net.wedjaa.car_noise.auto.CarNoiseAutoBridge

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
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
                        )
                    )
                }
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        CarNoiseAutoBridge.commandHandler = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
