package com.example.anti_spoofing_poc

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity(){
    private val CHANNEL = "com.jbhr.jbjobdispatch/image_processor"
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "removeExif" -> {
                    val imagePath = call.argument<String>("imagePath")
                    if (imagePath == null) {
                        result.error("INVALID_ARGUMENTS", "缺少 imagePath 參數", null)
                        return@setMethodCallHandler
                    }
                    
                    executor.execute {
                        try {
                            val outputPath = ImageProcessor.removeExif(imagePath)
                            mainHandler.post { result.success(outputPath) }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("REMOVE_EXIF_ERROR", e.message, null) }
                        }
                    }
                }
                
                "cropImage" -> {
                    val imagePath = call.argument<String>("imagePath")
                    val left = call.argument<Double>("left")
                    val top = call.argument<Double>("top")
                    val width = call.argument<Double>("width")
                    val height = call.argument<Double>("height")
                    val quality = call.argument<Int>("quality") ?: 85
                    
                    if (imagePath == null || left == null || top == null || width == null || height == null) {
                        result.error("INVALID_ARGUMENTS", "參數不完整", null)
                        return@setMethodCallHandler
                    }
                    
                    executor.execute {
                        try {
                            val outputPath = ImageProcessor.cropImage(
                                imagePath,
                                left.toFloat(),
                                top.toFloat(),
                                width.toFloat(),
                                height.toFloat(),
                                quality
                            )
                            mainHandler.post { result.success(outputPath) }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("CROP_ERROR", e.message, null) }
                        }
                    }
                }
                
                "removeExifAndCrop" -> {
                    val imagePath = call.argument<String>("imagePath")
                    val left = call.argument<Double>("left")
                    val top = call.argument<Double>("top")
                    val width = call.argument<Double>("width")
                    val height = call.argument<Double>("height")
                    val quality = call.argument<Int>("quality") ?: 85
                    
                    if (imagePath == null || left == null || top == null || width == null || height == null) {
                        result.error("INVALID_ARGUMENTS", "參數不完整", null)
                        return@setMethodCallHandler
                    }
                    
                    executor.execute {
                        try {
                            val outputPath = ImageProcessor.removeExifAndCrop(
                                imagePath,
                                left.toFloat(),
                                top.toFloat(),
                                width.toFloat(),
                                height.toFloat(),
                                quality
                            )
                            mainHandler.post { result.success(outputPath) }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("PROCESS_ERROR", e.message, null) }
                        }
                    }
                }
                
                else -> result.notImplemented()
            }
        }
    }
    
    override fun onDestroy() {
        super.onDestroy()
        executor.shutdown()
    }
}
