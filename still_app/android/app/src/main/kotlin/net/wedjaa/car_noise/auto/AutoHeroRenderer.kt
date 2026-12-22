package net.wedjaa.car_noise.auto

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import java.util.Locale

/**
 * Renders the high-contrast Coolwalk dark hero card bitmap for Android Auto's PaneTemplate,
 * displaying live dB(A), Quietness Index, Tire/Wind/Engine mix, and Psychoacoustic tiles.
 */
object AutoHeroRenderer {
    fun render(state: AutoTelemetryState): Bitmap {
        val w = 480
        val h = 480
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)

        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#191B20") }
        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#2E3138")
            style = Paint.Style.STROKE
            strokeWidth = 4f
        }
        c.drawRoundRect(RectF(4f, 4f, w - 4f, h - 4f), 28f, 28f, bgPaint)
        c.drawRoundRect(RectF(4f, 4f, w - 4f, h - 4f), 28f, 28f, borderPaint)

        // Status dot & label
        val recDotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = when {
                state.isRecording && state.audioInterrupted -> Color.parseColor("#E6C77A")
                state.isRecording && !state.isPaused -> Color.parseColor("#D96B47")
                else -> Color.parseColor("#8F949E")
            }
        }
        c.drawCircle(38f, 38f, 8f, recDotPaint)

        val monoPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = when {
                state.isRecording && state.audioInterrupted -> Color.parseColor("#E6C77A")
                state.isRecording && !state.isPaused -> Color.parseColor("#D96B47")
                else -> Color.parseColor("#A6A39B")
            }
            textSize = 20f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }
        val statusText = when {
            state.isRecording && state.audioInterrupted -> "INTERRUPTED · ${state.elapsedFormatted}"
            state.isRecording && !state.isPaused -> "REC · ${state.elapsedFormatted}"
            state.isRecording && state.isPaused -> "PAUSED · ${state.elapsedFormatted}"
            else -> "STANDBY · PHONE MIC"
        }
        c.drawText(statusText, 58f, 45f, monoPaint)

        // Giant dB(A) readout
        val dbPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (state.voiceDetected) Color.parseColor("#B8AEDF") else Color.parseColor("#F6F4EF")
            textSize = 96f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        val dbStr = if (state.hasReading) String.format(Locale.US, "%.1f", state.currentDb) else "--.-"
        c.drawText(dbStr, 32f, 148f, dbPaint)

        val unitPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#8F949E")
            textSize = 28f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }
        c.drawText("dB(A)", 270f, 144f, unitPaint)

        // Quietness Index pill
        val pillBg = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#22372E") }
        val pillText = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#7AC7A9")
            textSize = 21f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }
        c.drawRoundRect(RectF(32f, 168f, 290f, 210f), 21f, 21f, pillBg)
        val idxStr = if (state.hasReading) "QUIETNESS IDX ${state.quietnessIndex}" else "READY TO MEASURE"
        c.drawText(idxStr, 50f, 196f, pillText)

        // 3 horizontal frequency mix bars
        val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#A6A39B")
            textSize = 20f
        }
        val trackPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#262930") }
        val barPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        val bars = listOf(
            Triple("Tire", state.tirePct, "#4C7EB3"),
            Triple("Wind", state.windPct, "#4D8C76"),
            Triple("Eng", state.enginePct, "#D96B47"),
        )
        var by = 246f
        for ((lbl, pct, hex) in bars) {
            c.drawText(lbl, 32f, by, labelPaint)
            c.drawRoundRect(RectF(104f, by - 14f, 444f, by + 2f), 8f, 8f, trackPaint)
            val fillW = (340f * (pct.coerceIn(0, 100) / 100f)).coerceAtLeast(if (pct > 0) 8f else 0f)
            if (fillW > 0f) {
                barPaint.color = Color.parseColor(hex)
                c.drawRoundRect(RectF(104f, by - 14f, 104f + fillW, by + 2f), 8f, 8f, barPaint)
            }
            by += 32f
        }

        // Divider + Psychoacoustics section
        val divPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#2E3138")
            strokeWidth = 2f
        }
        c.drawLine(28f, 338f, w - 28f, 338f, divPaint)

        val secPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#8F949E")
            textSize = 17f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }
        c.drawText("PSYCHOACOUSTICS", 32f, 366f, secPaint)

        val tileBg = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#22252C") }
        val tileLbl = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#8F949E")
            textSize = 15f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }
        val tileVal = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = 26f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }

        val tiles = listOf(
            Triple("TONALITY", if (state.hasReading) "${state.tonalityPct}%" else "--", "#7AC7A9"),
            Triple("SHARP", if (state.hasReading) String.format(Locale.US, "%.2f", state.sharpness) else "--", "#E6C77A"),
            Triple("HARSH", if (state.hasReading) String.format(Locale.US, "%.1fdB", state.harshnessDb) else "--", "#D96B47"),
        )
        val tw = 132f
        val gap = 12f
        for (i in tiles.indices) {
            val (tLbl, tVal, tHex) = tiles[i]
            val tx = 30f + i * (tw + gap)
            c.drawRoundRect(RectF(tx, 380f, tx + tw, 456f), 14f, 14f, tileBg)
            c.drawText(tLbl, tx + 12f, 404f, tileLbl)
            tileVal.color = Color.parseColor(tHex)
            c.drawText(tVal, tx + 12f, 442f, tileVal)
        }

        return bmp
    }
}
