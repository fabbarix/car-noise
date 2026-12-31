package net.wedjaa.car_noise.auto

import android.content.Intent
import android.content.pm.ApplicationInfo
import android.os.Handler
import android.os.Looper
import androidx.car.app.CarAppService
import androidx.car.app.CarContext
import androidx.car.app.CarToast
import androidx.car.app.Screen
import androidx.car.app.Session
import androidx.car.app.model.Action
import androidx.car.app.model.ActionStrip
import androidx.car.app.model.CarColor
import androidx.car.app.model.CarIcon
import androidx.car.app.model.ItemList
import androidx.car.app.model.ListTemplate
import androidx.car.app.model.Pane
import androidx.car.app.model.PaneTemplate
import androidx.car.app.model.Row
import androidx.car.app.model.Template
import androidx.car.app.validation.HostValidator
import androidx.core.graphics.drawable.IconCompat
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import java.util.Locale

class CarNoiseCarAppService : CarAppService() {
    override fun onCreate() {
        super.onCreate()
        // Boot headless FlutterEngine immediately so Garage & controls work without opening the phone app
        CarNoiseEngineHost.ensureEngineAsync(applicationContext)
    }

    override fun createHostValidator(): HostValidator {
        return if ((applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
            HostValidator.ALLOW_ALL_HOSTS_VALIDATOR
        } else {
            HostValidator.Builder(applicationContext)
                .addAllowedHosts(androidx.car.app.R.array.hosts_allowlist_sample)
                .build()
        }
    }

    override fun onCreateSession(): Session = CarNoiseSession()
}

class CarNoiseSession : Session() {
    override fun onCreateScreen(intent: Intent): Screen {
        CarNoiseEngineHost.ensureEngineAsync(carContext.applicationContext)
        return CarNoiseMainScreen(carContext)
    }
}

/**
 * Primary Android Auto screen: PaneTemplate with 3 glanceable telemetry rows
 * (including dedicated Psychoacoustics row), right-side hero card bitmap, and Start/Pause + Save actions.
 */
class CarNoiseMainScreen(carContext: CarContext) : Screen(carContext), DefaultLifecycleObserver {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var lastInvalidateMs = 0L
    private var lastControlSignature: String? = null
    private var pendingInvalidate: Runnable? = null

    private fun controlSignature(s: AutoTelemetryState): String =
        "${s.engineConnected}|${s.activeCarId}|${s.isRecording}|${s.isPaused}|${s.audioInterrupted}|${s.autoRoad}|${s.hasReading}|${s.statusMessage}"

    private val bridgeListener: () -> Unit = {
        val s = CarNoiseAutoBridge.state
        val sig = controlSignature(s)
        val now = System.currentTimeMillis()
        if (sig != lastControlSignature) {
            // Control/mode state changed (Start, Pause, Resume, Save, Interruption) -> update immediately
            pendingInvalidate?.let { mainHandler.removeCallbacks(it) }
            pendingInvalidate = null
            lastControlSignature = sig
            lastInvalidateMs = now
            invalidate()
        } else if (now - lastInvalidateMs >= 850L) {
            pendingInvalidate?.let { mainHandler.removeCallbacks(it) }
            pendingInvalidate = null
            lastInvalidateMs = now
            invalidate()
        } else if (pendingInvalidate == null) {
            val delayMs = (850L - (now - lastInvalidateMs)).coerceAtLeast(50L)
            val runnable = Runnable {
                pendingInvalidate = null
                lastInvalidateMs = System.currentTimeMillis()
                lastControlSignature = controlSignature(CarNoiseAutoBridge.state)
                invalidate()
            }
            pendingInvalidate = runnable
            mainHandler.postDelayed(runnable, delayMs)
        }
    }

    init {
        lifecycle.addObserver(this)
    }

    override fun onStart(owner: LifecycleOwner) {
        CarNoiseAutoBridge.addListener(bridgeListener)
        lastControlSignature = controlSignature(CarNoiseAutoBridge.state)
        invalidate()
    }

    override fun onStop(owner: LifecycleOwner) {
        CarNoiseAutoBridge.removeListener(bridgeListener)
        pendingInvalidate?.let { mainHandler.removeCallbacks(it) }
        pendingInvalidate = null
    }

    override fun onGetTemplate(): Template {
        val s = CarNoiseAutoBridge.state
        lastControlSignature = controlSignature(s)
        val paneBuilder = Pane.Builder()

        // Row 1: Cabin dB(A) or Interruption / Standby status
        val dbHeadline = when {
            s.isRecording && s.audioInterrupted -> "Paused · Announcement"
            s.isRecording && s.isPaused -> "Paused · ${s.elapsedFormatted}"
            s.hasReading -> String.format(Locale.US, "%.1f dB(A) · IDX %d", s.currentDb, s.quietnessIndex)
            !s.engineConnected && s.cars.isEmpty() -> "Starting Car Noise…"
            else -> "Standby · ${s.activeCarName}"
        }
        val roadTag = if (s.autoRoad) "${s.roadLabel} (Auto)" else s.roadLabel
        val wetTag = if (s.isWet) "Wet" else "Dry"
        val row1Subtext = when {
            s.isRecording && s.audioInterrupted ->
                "Auto-resumes when done · or tap Resume"
            !s.isRecording && !s.statusMessage.isNullOrBlank() ->
                s.statusMessage
            else ->
                "${s.speedDisplay} · $roadTag · $wetTag · ${s.elapsedFormatted}"
        }
        paneBuilder.addRow(
            Row.Builder()
                .setTitle(dbHeadline)
                .addText(row1Subtext)
                .build()
        )

        // Row 2: Frequency Mix + Voice Subtraction status
        val driveLabel = if (s.isEv) "Motor" else "Engine"
        val mixTitle = if (s.hasReading) {
            "Tire ${s.tirePct}% · Wind ${s.windPct}% · $driveLabel ${s.enginePct}%"
        } else {
            "Tire --% · Wind --% · $driveLabel --%"
        }
        val voiceLine = when {
            s.voiceDetected && s.voiceSubtracted -> "Voice Subtraction active · AVG ${s.averagingSeconds}s"
            s.voiceDetected -> "Voice excluded · AVG ${s.averagingSeconds}s"
            else -> "${s.accelLabel} · Voice Sub ON · AVG ${s.averagingSeconds}s"
        }
        paneBuilder.addRow(
            Row.Builder()
                .setTitle(mixTitle)
                .addText(voiceLine)
                .build()
        )

        // Row 3: Dedicated Psychoacoustics row (Tonality, Sharpness, Harshness)
        val psychoDetails = if (s.hasReading) {
            String.format(
                Locale.US,
                "Tonality %d%% · Sharp %.2f · Harsh %.1f dB",
                s.tonalityPct,
                s.sharpness,
                s.harshnessDb,
            )
        } else {
            "Tonality -- · Sharpness -- · Harshness --"
        }
        paneBuilder.addRow(
            Row.Builder()
                .setTitle("Sound Quality: ${s.soundCharacter}")
                .addText(psychoDetails)
                .build()
        )

        // Right-side Hero Card graphic (Car App API >= 4)
        if (carContext.carAppApiLevel >= 4) {
            try {
                val heroBitmap = AutoHeroRenderer.render(s)
                val heroIcon = CarIcon.Builder(IconCompat.createWithBitmap(heroBitmap)).build()
                paneBuilder.setImage(heroIcon)
            } catch (_: Throwable) {
                // Never crash the head-unit template if bitmap rendering fails
            }
        }

        // Primary Action 1: Start / Pause / Resume
        val effectivelyPaused = s.isPaused || s.audioInterrupted
        val primaryLabel = when {
            !s.isRecording -> "Start"
            effectivelyPaused -> "Resume"
            else -> "Pause"
        }
        paneBuilder.addAction(
            Action.Builder()
                .setTitle(primaryLabel)
                .setBackgroundColor(CarColor.PRIMARY)
                .setOnClickListener {
                    if (!CarNoiseAutoBridge.sendCommand("toggleRecordPause")) {
                        CarToast.makeText(
                            carContext,
                            "Open Car Noise on phone first",
                            CarToast.LENGTH_SHORT,
                        ).show()
                    }
                }
                .build()
        )

        // Primary Action 2: Save Drive (when recording) or Road Auto toggle (when standby)
        if (s.isRecording) {
            paneBuilder.addAction(
                Action.Builder()
                    .setTitle("Save Drive")
                    .setOnClickListener {
                        if (CarNoiseAutoBridge.sendCommand("saveDrive")) {
                            CarToast.makeText(
                                carContext,
                                "Drive saved",
                                CarToast.LENGTH_SHORT,
                            ).show()
                        } else {
                            CarToast.makeText(
                                carContext,
                                "Open Car Noise on phone first",
                                CarToast.LENGTH_SHORT,
                            ).show()
                        }
                    }
                    .build()
            )
        } else {
            paneBuilder.addAction(
                Action.Builder()
                    .setTitle(if (s.autoRoad) "Road: Auto" else "Road: Manual")
                    .setOnClickListener {
                        if (!CarNoiseAutoBridge.sendCommand("toggleAutoRoad")) {
                            CarToast.makeText(
                                carContext,
                                "Open Car Noise on phone first",
                                CarToast.LENGTH_SHORT,
                            ).show()
                        }
                    }
                    .build()
            )
        }

        // Top ActionStrip: ACTIONS_CONSTRAINTS_SIMPLE allows at most 1 custom-titled action
        val actionStrip = ActionStrip.Builder()
            .addAction(
                Action.Builder()
                    .setTitle("Garage")
                    .setOnClickListener {
                        screenManager.push(CarNoiseGarageScreen(carContext))
                    }
                    .build()
            )
            .build()

        return PaneTemplate.Builder(paneBuilder.build())
            .setTitle("Car Noise · ${s.activeCarName}")
            .setHeaderAction(Action.APP_ICON)
            .setActionStrip(actionStrip)
            .build()
    }
}

/**
 * Companion ListTemplate screen for switching active vehicles and comparing Garage stats.
 * Subscribes to [CarNoiseAutoBridge] so cold-launched Garage lists populate automatically.
 */
class CarNoiseGarageScreen(carContext: CarContext) : Screen(carContext), DefaultLifecycleObserver {
    private var lastCarsSignature: String? = null

    private fun carsSignature(cars: List<AutoCarItem>): String =
        cars.joinToString("|") { "${it.id}:${it.isActive}:${it.fullName}:${it.subtitle}" }

    private val bridgeListener: () -> Unit = {
        val sig = carsSignature(CarNoiseAutoBridge.state.cars)
        if (sig != lastCarsSignature) {
            lastCarsSignature = sig
            invalidate()
        }
    }

    init {
        lifecycle.addObserver(this)
    }

    override fun onStart(owner: LifecycleOwner) {
        CarNoiseEngineHost.ensureEngineAsync(carContext.applicationContext)
        CarNoiseAutoBridge.addListener(bridgeListener)
        lastCarsSignature = carsSignature(CarNoiseAutoBridge.state.cars)
        invalidate()
    }

    override fun onStop(owner: LifecycleOwner) {
        CarNoiseAutoBridge.removeListener(bridgeListener)
    }

    override fun onGetTemplate(): Template {
        val cars = CarNoiseAutoBridge.state.cars
        lastCarsSignature = carsSignature(cars)
        val listBuilder = ItemList.Builder()
            .setNoItemsMessage("No vehicles in Garage yet. Add one on your phone.")

        // Car App Library recommends <= 6 items in driving lists
        for (car in cars.take(6)) {
            val title = if (car.isActive) "${car.fullName} (Active)" else car.fullName
            listBuilder.addItem(
                Row.Builder()
                    .setTitle(title)
                    .addText(car.subtitle)
                    .setOnClickListener {
                        CarNoiseAutoBridge.sendCommand("selectCar", car.id)
                        CarToast.makeText(
                            carContext,
                            "Selected ${car.shortName}",
                            CarToast.LENGTH_SHORT,
                        ).show()
                        screenManager.pop()
                    }
                    .build()
            )
        }

        return ListTemplate.Builder()
            .setTitle("Garage")
            .setHeaderAction(Action.BACK)
            .setSingleList(listBuilder.build())
            .build()
    }
}
