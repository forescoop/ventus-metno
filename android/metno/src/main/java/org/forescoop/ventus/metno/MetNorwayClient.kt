package org.forescoop.ventus.metno

import com.google.gson.JsonObject
import com.google.gson.JsonParser
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException
import java.io.InterruptedIOException
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

class MetNorwayException(val statusCode: Int?, message: String) : IOException(message)

data class MetNorwayResponse(val code: Int, val body: String, val expires: String? = null, val lastModified: String? = null)

class MetNorwayCache {
    data class Entry(val body: String, val expiresMillis: Long?, val lastModified: String?)

    private val entries = ConcurrentHashMap<String, Entry>()

    operator fun get(url: String): Entry? = entries[url]

    operator fun set(url: String, entry: Entry) {
        entries[url] = entry
    }

    fun clear() = entries.clear()

    companion object {
        val shared = MetNorwayCache()
    }
}

open class MetNorwayClient(
    private val userAgent: String = userAgent(DEFAULT_APP_VERSION),
    private val http: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .build(),
    private val cache: MetNorwayCache = MetNorwayCache.shared,
    private val clock: () -> Long = System::currentTimeMillis,
    private val retryDelaysMillis: List<Long> = listOf(1_000, 3_000)
) {
    open suspend fun get(url: HttpUrl): JsonObject = parse(load(url))

    suspend fun load(url: HttpUrl): String {
        val key = url.toString()
        val cached = cache[key]
        val fresh = cached?.expiresMillis
        if (cached != null && fresh != null && fresh > clock()) return cached.body
        val response = retrying { send(url, cached?.lastModified) }
        val expires = httpDate(response.expires)
        if (response.code == 304) {
            cached ?: throw MetNorwayException(304, "HTTP 304")
            cache[key] = cached.copy(expiresMillis = expires, lastModified = response.lastModified ?: cached.lastModified)
            return cached.body
        }
        cache[key] = MetNorwayCache.Entry(response.body, expires, response.lastModified)
        return response.body
    }

    private suspend fun retrying(operation: suspend () -> MetNorwayResponse): MetNorwayResponse {
        var attempt = 0
        while (true) {
            try {
                val response = operation()
                if (response.code != 304 && response.code !in 200..299) throw MetNorwayException(response.code, "HTTP ${response.code}")
                return response
            } catch (e: MetNorwayException) {
                if (!isRetryable(e.statusCode) || attempt >= retryDelaysMillis.size) throw e
            } catch (e: InterruptedIOException) {
                if (attempt >= retryDelaysMillis.size) throw e
            }
            delay(retryDelaysMillis[attempt++])
        }
    }

    protected open suspend fun send(url: HttpUrl, ifModifiedSince: String?): MetNorwayResponse = withContext(Dispatchers.IO) {
        val request = Request.Builder().url(url).header("User-Agent", userAgent)
            .apply { ifModifiedSince?.let { header("If-Modified-Since", it) } }
            .build()
        http.newCall(request).execute().use { response ->
            MetNorwayResponse(response.code, response.body?.string().orEmpty(), response.header("Expires"), response.header("Last-Modified"))
        }
    }

    companion object {
        const val DEFAULT_APP_VERSION = "1.0"

        fun userAgent(appVersion: String): String = "Ventus/$appVersion https://ventus.ar/support/"

        fun isRetryable(statusCode: Int?): Boolean = statusCode == 429 || statusCode in 500..599

        fun httpDate(text: String?): Long? =
            text?.let { runCatching { ZonedDateTime.parse(it, DateTimeFormatter.RFC_1123_DATE_TIME).toInstant().toEpochMilli() }.getOrNull() }

        fun parse(body: String): JsonObject {
            val element = runCatching { JsonParser.parseString(body) }.getOrNull()
            if (element == null || !element.isJsonObject) throw MetNorwayException(null, "Invalid response")
            return element.asJsonObject
        }
    }
}
