package org.forescoop.ventus.metno

import kotlinx.coroutines.runBlocking
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class MetNorwayClientTest {
    private val url = "https://api.met.no/weatherapi/locationforecast/2.0/complete?lat=1.0000&lon=2.0000".toHttpUrl()
    private val lastModified = "Sun, 13 Dec 2026 11:42:18 GMT"
    private val expires = "Sun, 13 Dec 2026 12:30:00 GMT"

    private class FakeClient(
        private val responses: List<MetNorwayResponse>
    ) : MetNorwayClient("Ventus/1.0 https://ventus.ar/support/", cache = MetNorwayCache(), clock = { 0 }, retryDelaysMillis = listOf(0, 0)) {
        val sent = mutableListOf<String?>()

        override suspend fun send(url: HttpUrl, ifModifiedSince: String?): MetNorwayResponse {
            sent.add(ifModifiedSince)
            return responses[minOf(sent.size, responses.size) - 1]
        }
    }

    @Test
    fun reusesTheCacheUntilItExpiresThenRevalidates() = runBlocking {
        var now = 1_797_163_200_000L
        val responses = listOf(
            MetNorwayResponse(200, """{"a":1}""", expires, lastModified),
            MetNorwayResponse(304, "", expires, null),
        )
        val sent = mutableListOf<String?>()
        val client = object : MetNorwayClient("Ventus/1.0 https://ventus.ar/support/", cache = MetNorwayCache(), clock = { now }, retryDelaysMillis = emptyList()) {
            override suspend fun send(url: HttpUrl, ifModifiedSince: String?): MetNorwayResponse {
                sent.add(ifModifiedSince)
                return responses[sent.size - 1]
            }
        }
        assertEquals(1, client.get(url).get("a").asInt)
        assertEquals(1, client.get(url).get("a").asInt)
        assertEquals(listOf<String?>(null), sent)
        now = 1_797_165_060_000L
        assertEquals(1, client.get(url).get("a").asInt)
        assertEquals(listOf(null, lastModified), sent)
    }

    @Test
    fun retriesServerErrorsButNotBadRequests() = runBlocking {
        val flaky = FakeClient(listOf(MetNorwayResponse(503, ""), MetNorwayResponse(503, ""), MetNorwayResponse(200, "{}")))
        assertEquals(0, flaky.get(url).size())
        assertEquals(3, flaky.sent.size)
        val forbidden = FakeClient(listOf(MetNorwayResponse(403, "")))
        try {
            forbidden.get(url)
            fail("expected an error")
        } catch (e: MetNorwayException) {
            assertEquals(403, e.statusCode)
        }
        assertEquals(1, forbidden.sent.size)
    }

    @Test
    fun rejectsInvalidResponses() {
        try {
            MetNorwayClient.parse("not json")
            fail("expected an error")
        } catch (e: MetNorwayException) {
            assertNull(e.statusCode)
        }
    }

    @Test
    fun parsesHttpDatesAndBuildsTheUserAgent() {
        assertEquals(1_797_165_000_000L, MetNorwayClient.httpDate(expires))
        assertNull(MetNorwayClient.httpDate("soon"))
        assertEquals("Ventus/4.2 https://ventus.ar/support/", MetNorwayClient.userAgent("4.2"))
    }

    @Test
    fun describesItsModel() {
        val provider = MetNorwayForecastProvider()
        assertEquals("metno", provider.id)
        assertEquals("MET Norway", provider.name)
        assertEquals("MET", provider.shortName)
        assertEquals(listOf("9101"), provider.models.map { it.id })
        assertEquals(listOf("9101"), provider.defaultModelIds)
        assertEquals("Data from MET Norway", MetNorwayForecastProvider.ATTRIBUTION)
        assertTrue(runCatching { runBlocking { provider.searchPlaces("Bariloche", "es") } }.exceptionOrNull() is MetNorwayException)
    }

    @Test
    fun everyModelHasASummaryInEveryLanguage() {
        listOf("en", "es", "de", "fr", "pt").forEach { language ->
            MetNorwayModel.catalog.forEach { assertTrue("$language ${it.id}", MetNorwayModel.summaries[language]?.get(it.id) != null) }
        }
        assertEquals(MetNorwayModel.summary("9101", "en"), MetNorwayModel.summary("9101", "ja"))
    }
}
