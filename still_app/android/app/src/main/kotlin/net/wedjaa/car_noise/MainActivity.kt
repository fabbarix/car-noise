package net.wedjaa.car_noise

import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import net.wedjaa.car_noise.auto.CarNoiseEngineHost

class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine {
        return CarNoiseEngineHost.ensureEngine(context.applicationContext)
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false
}
