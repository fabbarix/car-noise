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
        // 960x960 px targets Android Auto's 480x480 dp PaneTemplate image bounding box at 2x density
        val w = 960
        val h = 960
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)

        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#191B20") }
        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#353942")
            style = Paint.Style.STROKE
            strokeWidth = 6f
        }
        c.drawRoundRect(RectF(3f, 3f, w - 3f, h - 3f), 40f, 40f, bgPaint)
        c.drawRoundRect(RectF(3f, 3f, w - 3f, h - 3f), 40f, 40f, borderPaint)

        // Status dot & label (larger, tighter top margin)
        val statusColor = when {
            state.isRecording && state.audioInterrupted -> Color.parseColor("#E6C77A")
            state.isRecording && !state.isPaused -> Color.parseColor("#D96B47")
            else -> Color.parseColor("#A6A39B")
        }
        val recDotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = statusColor }
        c.drawCircle(54f, 62f, 15f, recDotPaint)

        val monoPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = statusColor
            textSize = 42f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }
        val statusText = when {
            state.isRecording && state.audioInterrupted -> "INTERRUPTED · ${state.elapsedFormatted}"
            state.isRecording && !state.isPaused -> "REC · ${state.elapsedFormatted}"
            state.isRecording && state.isPaused -> "PAUSED · ${state.elapsedFormatted}"
            else -> "STANDBY · MIC"
        }
        c.drawText(statusText, 88f, 76f, monoPaint)

        // Giant dB(A) readout
        val dbPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (state.voiceDetected) Color.parseColor("#B8AEDF") else Color.parseColor("#F6F4EF")
            textSize = 228f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        val dbStr = if (state.hasReading) String.format(Locale.US, "%.1f", state.currentDb) else "--.-"
        c.drawText(dbStr, 42f, 294f, dbPaint)

        val unitPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#9DA3AE")
            textSize = 58f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }
        val dbWidth = dbPaint.measureText(dbStr)
        c.drawText("dB(A)", (56f + dbWidth).coerceAtMost(w - 210f), 286f, unitPaint)

        // Full-width Quietness Index pill
        val pillBg = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#223A30") }
        val pillText = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#80D4B4")
            textSize = 44f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }
        c.drawRoundRect(RectF(42f, 328f, w - 42f, 412f), 42f, 42f, pillBg)
        val idxStr = if (state.hasReading) {
            "QUIETNESS IDX ${state.quietnessIndex}"
        } else {
            "READY TO MEASURE"
        }
        c.drawText(idxStr, 76f, 385f, pillText)

        // 3 bold horizontal frequency mix bars
        val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#C5C2BA")
            textSize = 42f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        val trackPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#2A2E37") }
        val barPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        val bars = listOf(
            Triple("Tire", state.tirePct, "#558ED1"),
            Triple("Wind", state.windPct, "#56A387"),
            Triple(if (state.isEv) "Mtr" else "Eng", state.enginePct, "#E27450"),
        )
        var by = 486f
        val barLeft = 184f
        val barRight = w - 42f
        val barMaxW = barRight - barLeft
        for ((lbl, pct, hex) in bars) {
            c.drawText(lbl, 42f, by, labelPaint)
            c.drawRoundRect(RectF(barLeft, by - 32f, barRight, by + 4f), 18f, 18f, trackPaint)
            val fillW = (barMaxW * (pct.coerceIn(0, 100) / 100f)).coerceAtLeast(if (pct > 0) 20f else 0f)
            if (fillW > 0f) {
                barPaint.color = Color.parseColor(hex)
                c.drawRoundRect(RectF(barLeft, by - 32f, barLeft + fillW, by + 4f), 18f, 18f, barPaint)
            }
            by += 68f
        }

        // Divider + Psychoacoustics section
        val divPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#353942")
            strokeWidth = 3f
        }
        c.drawLine(42f, 668f, w - 42f, 668f, divPaint)

        val secPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#9DA3AE")
            textSize = 34f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }
        c.drawText("PSYCHOACOUSTICS", 42f, 718f, secPaint)

        val tileBg = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#242830") }
        val tileLbl = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#A0A6B2")
            textSize = 32f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }
        val tileVal = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = 66f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }

        val tiles = listOf(
            Triple("TONAL", if (state.hasReading) "${state.tonalityPct}%" else "--", "#80D4B4"),
            Triple("SHARP", if (state.hasReading) String.format(Locale.US, "%.2f", state.sharpness) else "--", "#F0CF7E"),
            Triple("HARSH", if (state.hasReading) String.format(Locale.US, "%.1fdB", state.harshnessDb) else "--", "#E27450"),
        )
        val gap = 22f
        val tw = (w - 84f - gap * 2f) / 3f
        for (i in tiles.indices) {
            val (tLbl, tVal, tHex) = tiles[i]
            val tx = 42f + i * (tw + gap)
            c.drawRoundRect(RectF(tx, 742f, tx + tw, 922f), 26f, 26f, tileBg)
            c.drawText(tLbl, tx + 22f, 792f, tileLbl)
            tileVal.color = Color.parseColor(tHex)
            c.drawText(tVal, tx + 22f, 886f, tileVal)
        }

        return bmp
    }
}
