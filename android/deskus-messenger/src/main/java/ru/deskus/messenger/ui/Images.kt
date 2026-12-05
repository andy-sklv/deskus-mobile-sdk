package ru.deskus.messenger.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import ru.deskus.messenger.Deskus
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL

/**
 * Картинки окна (вложения, аватары, логотип): HttpURLConnection и кэш в
 * памяти, уменьшение до нужного размера при декодировании. Своё, без Coil:
 * нужно только «скачать и показать», и библиотека была бы больше окна.
 */
internal object WImages {
    private const val MAX_BYTES = 15L * 1024 * 1024

    private val cache = object : LruCache<String, Bitmap>((Runtime.getRuntime().maxMemory() / 8 / 1024).toInt().coerceAtMost(64 * 1024)) {
        override fun sizeOf(key: String, value: Bitmap) = value.byteCount / 1024
    }
    private val locks = HashMap<String, Mutex>()

    fun cached(url: String, maxPx: Int): Bitmap? = cache.get("$maxPx|$url")

    /** Памяти мало — отпустить картинки. */
    fun clear() = cache.evictAll()

    private fun lockFor(key: String): Mutex = synchronized(locks) { locks.getOrPut(key) { Mutex() } }

    suspend fun load(url: String, maxPx: Int): Bitmap? {
        val key = "$maxPx|$url"
        cache.get(key)?.let { return it }
        return lockFor(key).withLock {
            cache.get(key)?.let { return@withLock it }
            val bitmap = withContext(Dispatchers.IO) { runCatching { fetch(url, maxPx) }.getOrNull() }
            if (bitmap != null) cache.put(key, bitmap)
            bitmap
        }
    }

    private fun fetch(raw: String, maxPx: Int): Bitmap? {
        val client = Deskus.client
        val url = client?.absolute(raw) ?: raw
        if (!url.startsWith("http://") && !url.startsWith("https://")) return null
        val connection = URL(url).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 15_000
            connection.readTimeout = 20_000
            connection.instanceFollowRedirects = true
            // Сессию SDK — только своему кабинету: картинки с чужих адресов без неё.
            if (client != null && client.isOwn(url)) for ((k, v) in client.mediaHeaders()) connection.setRequestProperty(k, v)
            if (connection.responseCode !in 200..299) return null
            val out = ByteArrayOutputStream()
            connection.inputStream.use { input ->
                val buffer = ByteArray(32 * 1024)
                while (true) {
                    val read = input.read(buffer)
                    if (read < 0) break
                    out.write(buffer, 0, read)
                    if (out.size() > MAX_BYTES) return null
                }
            }
            return decode(out.toByteArray(), maxPx)
        } finally {
            connection.disconnect()
        }
    }

    /** Декодировать с уменьшением: длинная сторона — не больше maxPx (степенью двойки). */
    fun decode(bytes: ByteArray, maxPx: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= maxPx) sample *= 2
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
    }
}

/** Картинка по адресу: null, пока грузится или если не загрузилась. */
@Composable
internal fun rememberRemoteImage(url: String?, maxPx: Int = 1280): ImageBitmap? {
    val state by produceState<ImageBitmap?>(
        initialValue = url?.let { WImages.cached(it, maxPx)?.asImageBitmap() },
        key1 = url,
        key2 = maxPx,
    ) {
        if (url.isNullOrBlank()) {
            value = null
            return@produceState
        }
        if (value == null) value = WImages.load(url, maxPx)?.asImageBitmap()
    }
    return state
}
