package com.example.my_offline_gps

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.valhalla.valhalla.Valhalla
import com.valhalla.valhalla.config.ValhallaConfigFactory
import java.io.File
import java.io.FileOutputStream
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    private val assetChannel = "com.example.my_offline_gps/asset_extractor"
    private val routingChannel = "com.example.my_offline_gps/offline_valhalla"
    private val valhallaLock = Any()
    private var valhallaActor: Valhalla? = null
    private var activeTileExtractPath: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, assetChannel).setMethodCallHandler { call, result ->
            if (call.method == "extractAsset") {
                val assetPath = call.argument<String>("assetPath")
                val targetPath = call.argument<String>("targetPath")
                if (assetPath == null || targetPath == null) {
                    result.error("INVALID_ARGS", "assetPath and targetPath are required", null)
                    return@setMethodCallHandler
                }

                Thread {
                    try {
                        val targetFile = File(targetPath)
                        if (targetFile.exists() && targetFile.length() > 0) {
                            runOnUiThread { result.success(targetFile.absolutePath) }
                            return@Thread
                        }

                        targetFile.parentFile?.mkdirs()

                        // Flutter assets bundled in the APK are located under flutter_assets/
                        val apkAssetPath = "flutter_assets/$assetPath"
                        val inputStream = context.assets.open(apkAssetPath)
                        val outputStream = FileOutputStream(targetFile)
                        val buffer = ByteArray(64 * 1024) // 64 KB memory-safe streaming buffer
                        var bytesRead: Int
                        while (inputStream.read(buffer).also { bytesRead = it } != -1) {
                            outputStream.write(buffer, 0, bytesRead)
                        }
                        outputStream.flush()
                        outputStream.close()
                        inputStream.close()

                        runOnUiThread { result.success(targetFile.absolutePath) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("EXTRACT_FAILED", e.message, null) }
                    }
                }.start()
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, routingChannel).setMethodCallHandler { call, result ->
            if (call.method != "routeOffline") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val tilePath = call.argument<String>("tilePath")
            val startLat = call.argument<Double>("startLat")
            val startLon = call.argument<Double>("startLon")
            val endLat = call.argument<Double>("endLat")
            val endLon = call.argument<Double>("endLon")
            if (tilePath == null || startLat == null || startLon == null ||
                endLat == null || endLon == null) {
                result.error("INVALID_ARGS", "Tile path and route coordinates are required", null)
                return@setMethodCallHandler
            }

            Thread({
                try {
                    val response = routeWithValhalla(
                        tilePath, startLat, startLon, endLat, endLon
                    )
                    runOnUiThread { result.success(response) }
                } catch (error: Exception) {
                    runOnUiThread {
                        result.error("VALHALLA_ROUTE_FAILED", error.message ?: "Valhalla route failed", null)
                    }
                }
            }, "offline-valhalla-route").start()
        }
    }

    private fun routeWithValhalla(
        tilePath: String,
        startLat: Double,
        startLon: Double,
        endLat: Double,
        endLon: Double,
    ): String = synchronized(valhallaLock) {
        val tileFile = File(tilePath)
        if (!tileFile.isFile || tileFile.length() == 0L) {
            throw IllegalArgumentException("Valhalla tile extract is missing or empty: $tilePath")
        }

        if (activeTileExtractPath != tileFile.absolutePath || valhallaActor == null) {
            valhallaActor?.close()
            val config = ValhallaConfigFactory.usingTileExtract(tileFile.absolutePath)
            valhallaActor = Valhalla(applicationContext, config)
            activeTileExtractPath = tileFile.absolutePath
        }

        val request = JSONObject()
            .put("locations", org.json.JSONArray()
                .put(JSONObject().put("lat", startLat).put("lon", startLon).put("type", "break"))
                .put(JSONObject().put("lat", endLat).put("lon", endLon).put("type", "break")))
            .put("costing", "auto")
            .put("units", "kilometers")
            .put("shape_format", "polyline6")
            .put("directions_options", JSONObject().put("units", "kilometers"))

        valhallaActor!!.routeRaw(request.toString())
    }

    override fun onDestroy() {
        synchronized(valhallaLock) {
            valhallaActor?.close()
            valhallaActor = null
            activeTileExtractPath = null
        }
        super.onDestroy()
    }
}
