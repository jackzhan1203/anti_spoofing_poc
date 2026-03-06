package com.example.anti_spoofing_poc

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import androidx.exifinterface.media.ExifInterface
import java.io.File
import java.io.FileOutputStream

object ImageProcessor {
    
    /**
     * 去除圖片 EXIF 資訊（先根據 EXIF 旋轉圖片）
     */
    fun removeExif(imagePath: String): String {
        // 讀取 EXIF 方向
        val exif = ExifInterface(imagePath)
        val orientation = exif.getAttributeInt(
            ExifInterface.TAG_ORIENTATION,
            ExifInterface.ORIENTATION_NORMAL
        )
        
        // 讀取圖片
        var bitmap = BitmapFactory.decodeFile(imagePath)
            ?: throw IllegalArgumentException("無法讀取圖片: $imagePath")
        
        // 根據 EXIF 旋轉圖片
        bitmap = rotateImageIfRequired(bitmap, orientation)
        
        // 生成輸出路徑
        val outputPath = generateOutputPath("no_exif")
        
        // 儲存（不含 EXIF，圖片已正確旋轉）
        FileOutputStream(outputPath).use { out ->
            bitmap.compress(Bitmap.CompressFormat.JPEG, 95, out)
        }
        
        bitmap.recycle()
        return outputPath
    }
    
    /**
     * 裁切圖片
     */
    fun cropImage(
        imagePath: String,
        left: Float,
        top: Float,
        width: Float,
        height: Float,
        quality: Int
    ): String {
        // 讀取圖片
        val bitmap = BitmapFactory.decodeFile(imagePath)
            ?: throw IllegalArgumentException("無法讀取圖片: $imagePath")
        
        // 確保裁切區域在圖片範圍內
        val safeLeft = left.toInt().coerceAtLeast(0)
        val safeTop = top.toInt().coerceAtLeast(0)
        val safeWidth = width.toInt().coerceAtMost(bitmap.width - safeLeft)
        val safeHeight = height.toInt().coerceAtMost(bitmap.height - safeTop)
        
        // 裁切
        val croppedBitmap = Bitmap.createBitmap(
            bitmap,
            safeLeft,
            safeTop,
            safeWidth,
            safeHeight
        )
        
        // 生成輸出路徑
        val outputPath = generateOutputPath("cropped")
        
        // 儲存
        FileOutputStream(outputPath).use { out ->
            croppedBitmap.compress(Bitmap.CompressFormat.JPEG, quality, out)
        }
        
        bitmap.recycle()
        croppedBitmap.recycle()
        return outputPath
    }
    
    /**
     * 去除 EXIF 並裁切（一次完成，先根據 EXIF 旋轉）
     */
    fun removeExifAndCrop(
        imagePath: String,
        left: Float,
        top: Float,
        width: Float,
        height: Float,
        quality: Int
    ): String {
        // 讀取 EXIF 方向
        val exif = ExifInterface(imagePath)
        val orientation = exif.getAttributeInt(
            ExifInterface.TAG_ORIENTATION,
            ExifInterface.ORIENTATION_NORMAL
        )
        
        // 讀取圖片
        var bitmap = BitmapFactory.decodeFile(imagePath)
            ?: throw IllegalArgumentException("無法讀取圖片: $imagePath")
        
        // 根據 EXIF 旋轉圖片
        bitmap = rotateImageIfRequired(bitmap, orientation)
        
        // 確保裁切區域在圖片範圍內
        val safeLeft = left.toInt().coerceAtLeast(0)
        val safeTop = top.toInt().coerceAtLeast(0)
        val safeWidth = width.toInt().coerceAtMost(bitmap.width - safeLeft)
        val safeHeight = height.toInt().coerceAtMost(bitmap.height - safeTop)
        
        // 裁切
        val croppedBitmap = Bitmap.createBitmap(
            bitmap,
            safeLeft,
            safeTop,
            safeWidth,
            safeHeight
        )
        
        // 生成輸出路徑
        val outputPath = generateOutputPath("processed")
        
        // 儲存（不含 EXIF，圖片已正確旋轉）
        FileOutputStream(outputPath).use { out ->
            croppedBitmap.compress(Bitmap.CompressFormat.JPEG, quality, out)
        }
        
        bitmap.recycle()
        croppedBitmap.recycle()
        return outputPath
    }
    
    /**
     * 根據 EXIF 方向旋轉圖片
     */
    private fun rotateImageIfRequired(bitmap: Bitmap, orientation: Int): Bitmap {
        val matrix = Matrix()
        
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> {
                matrix.postRotate(90f)
                matrix.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_TRANSVERSE -> {
                matrix.postRotate(270f)
                matrix.postScale(-1f, 1f)
            }
            else -> return bitmap // ORIENTATION_NORMAL 或 UNDEFINED，不需要旋轉
        }
        
        return try {
            val rotated = Bitmap.createBitmap(
                bitmap,
                0,
                0,
                bitmap.width,
                bitmap.height,
                matrix,
                true
            )
            if (rotated != bitmap) {
                bitmap.recycle()
            }
            rotated
        } catch (e: Exception) {
            bitmap // 旋轉失敗則返回原圖
        }
    }
    
    /**
     * 生成輸出路徑
     */
    private fun generateOutputPath(prefix: String): String {
        val tempDir = System.getProperty("java.io.tmpdir")
        val timestamp = System.currentTimeMillis()
        return "$tempDir${File.separator}${prefix}_$timestamp.jpg"
    }
}
