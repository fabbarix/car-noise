package net.wedjaa.car_noise.auto

import android.content.Intent
import android.content.pm.ApplicationInfo
import androidx.car.app.CarAppService
import androidx.car.app.CarContext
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
    override fun onCreateScreen(intent: Intent): Screen = CarNoiseMainScreen(carContext)
}

/**
 * Primary Android Auto screen: PaneTemplate with 3 glanceable telemetry rows
 * (including dedicated Psychoacoustics row), right-side hero card bitmap, and Start/Pause + Save actions.
 */
class CarNoiseMainScreen(carContext: CarContext) : Screen(carContext), DefaultLifecycleObserver {
    private var lastInvalidateMs = 0L

    private val bridgeListener: () -> Unit = {
        val now = System.currentTimeMillis()
        if (now - lastInvalidateMs >= 850L) {
            lastInvalidateMs = now
            invalidate()
        }
    }

    init {
        lifecycle.addObserver(this)
    }

    override fun onStart(owner: LifecycleOwner) {
        CarNoiseAutoBridge.addListener(bridgeListener)
        invalidate()
    }

    override fun onStop(owner: LifecycleOwner) {
        CarNoiseAutoBridge.removeListener(bridgeListener)
    }

    override fun onGetTemplate(): Template {
        val s = CarNoiseAutoBridge.state
        val paneBuilder = Pane.Builder()

        // Row 1: Cabin dB(A), Speed, Road (Auto/Manual), Wet/Dry
        val dbHeadline = if (s.hasReading) {
            String.format(Locale.US, "%.1f dB(A) · IDX %d", s.currentDb, s.quietnessIndex)
        } else if (!s.engineConnected) {
            "Open Car Noise on phone"
        } else {
            "Standby · ${s.activeCarName}"
        }
        val roadTag = if (s.autoRoad) "${s.roadLabel} (Auto)" else s.roadLabel
        val wetTag = if (s.isWet) "Wet" else "Dry"
        paneBuilder.addRow(
            Row.Builder()
                .setTitle(dbHeadline)
                .addText("${s.speedDisplay} · $roadTag · $wetTag · ${s.elapsedFormatted}")
                .build()
        )

        // Row 2: Frequency Mix + Voice Subtraction status
        val mixTitle = if (s.hasReading) {
            "Tire ${s.tirePct}% · Wind ${s.windPct}% · Engine ${s.enginePct}%"
        } else {
            "Tire --% · Wind --% · Engine --%"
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
            val heroBitmap = AutoHeroRenderer.render(s)
            val heroIcon = CarIcon.Builder(IconCompat.createWithBitmap(heroBitmap)).build()
            paneBuilder.setImage(heroIcon)
        }

        // Primary Action 1: Start / Pause / Resume
        val primaryLabel = when {
            !s.isRecording -> "Start"
            s.isPaused -> "Resume"
            else -> "Pause"
        }
        paneBuilder.addAction(
            Action.Builder()
                .setTitle(primaryLabel)
                .setBackgroundColor(CarColor.PRIMARY)
                .setOnClickListener {
                    CarNoiseAutoBridge.sendCommand("toggleRecordPause")
                    invalidate()
                }
                .build()
        )

        // Primary Action 2: Save Drive (when recording) or Switch Car (when standby)
        if (s.isRecording) {
            paneBuilder.addAction(
                Action.Builder()
                    .setTitle("Save Drive")
                    .setOnClickListener {
                        CarNoiseAutoBridge.sendCommand("saveDrive")
                        invalidate()
                    }
                    .build()
            )
        } else {
            paneBuilder.addAction(
                Action.Builder()
                    .setTitle("Garage")
                    .setOnClickListener {
                        screenManager.push(CarNoiseGarageScreen(carContext))
                    }
                    .build()
            )
        }

        // Top ActionStrip: Garage switcher + Auto Road toggle
        val actionStrip = ActionStrip.Builder()
            .addAction(
                Action.Builder()
                    .setTitle(if (s.autoRoad) "Road: Auto" else "Road: Manual")
                    .setOnClickListener {
                        CarNoiseAutoBridge.sendCommand("toggleAutoRoad")
                        invalidate()
                    }
                    .build()
            )
            .addAction(
                Action.Builder()
                    .setTitle("Cars")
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
 */
class CarNoiseGarageScreen(carContext: CarContext) : Screen(carContext) {
    override fun onGetTemplate(): Template {
        val cars = CarNoiseAutoBridge.state.cars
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
