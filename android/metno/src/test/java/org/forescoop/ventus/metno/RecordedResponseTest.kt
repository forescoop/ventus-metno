package org.forescoop.ventus.metno

import com.google.gson.JsonObject
import com.google.gson.JsonParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class RecordedResponseTest {
    private fun fixture(): JsonObject =
        JsonParser.parseString(File("../../Fixtures/locationforecast-bariloche.json").readText()).asJsonObject

    private fun translate(timeZone: String? = "America/Argentina/Salta"): JsonObject =
        MetNorwayTranslator.spotForecastJson(fixture(), timeZone = timeZone)!!

    private fun series(json: JsonObject, key: String): JsonObject =
        json.getAsJsonObject("forecast").getAsJsonObject("9101").getAsJsonObject(key) ?: JsonObject()

    private fun value(json: JsonObject, key: String, hour: Int): Double? =
        series(json, key).get(hour.toString())?.asDouble

    @Test
    fun timestampsBecomeHourOffsetsFromTheFirstStep() {
        val json = translate()
        val info = json.getAsJsonObject("forecast").getAsJsonObject("9101")
        assertEquals(1_797_163_200L, info.get("initstamp").asLong)
        assertEquals("MET Norway", info.get("model_name").asString)
        assertEquals(setOf("0", "1", "2", "3", "9", "15"), series(json, "WINDSPD").keySet())
        assertEquals(9101, json.getAsJsonArray("models")[0].asInt)
    }

    @Test
    fun windIsConvertedFromMetersPerSecondToKnots() {
        val json = translate()
        assertEquals(9.7, value(json, "WINDSPD", 0)!!, 0.0)
        assertEquals(19.4, value(json, "WINDSPD", 2)!!, 0.0)
        assertEquals(0.0, value(json, "WINDSPD", 15)!!, 0.0)
        assertEquals(19.0, value(json, "GUST", 0)!!, 0.0)
        assertEquals(33.8, value(json, "GUST", 2)!!, 0.0)
    }

    @Test
    fun otherUnitsPassThrough() {
        val json = translate()
        assertEquals(14.2, value(json, "TMP", 0)!!, 0.0)
        assertEquals(-0.5, value(json, "TMPE", 9)!!, 0.0)
        assertEquals(1012.4, value(json, "SLP", 0)!!, 0.0)
        assertEquals(359.0, value(json, "WINDDIR", 2)!!, 0.0)
        assertEquals("N", series(json, "WINDIRNAME").get("2").asString)
        assertEquals("W", series(json, "WINDIRNAME").get("1").asString)
        assertEquals(4.0, value(json, "TCDC", 0)!!, 0.0)
        assertEquals(29.0, value(json, "TCDC", 1)!!, 0.0)
        assertEquals(62.0, value(json, "LCDC", 2)!!, 0.0)
        assertEquals(44.0, value(json, "RH", 0)!!, 0.0)
    }

    @Test
    fun missingValuesStayMissing() {
        val json = translate()
        assertNull(series(json, "GUST").get("1"))
        assertNull(series(json, "LCDC").get("1"))
        assertNull(series(json, "RH").get("2"))
        assertNull(series(json, "SLP").get("9"))
        assertNull(series(json, "APCP1").get("0"))
        assertEquals(0, series(json, "FLHGT").size())
    }

    @Test
    fun precipitationCoversThePrecedingHour() {
        val json = translate()
        assertEquals(0.0, value(json, "APCP1", 1)!!, 0.0)
        assertEquals(0.3, value(json, "APCP1", 2)!!, 0.0)
        assertEquals(1.2, value(json, "APCP1", 3)!!, 0.0)
        assertEquals(1.0, value(json, "APCP1", 9)!!, 0.0)
        assertEquals(0.5, value(json, "APCP1", 15)!!, 0.0)
        assertEquals(5, series(json, "APCP1").size())
    }

    @Test
    fun locationTimeZoneAndSun() {
        val json = translate()
        assertEquals("America/Argentina/Salta", json.get("tz").asString)
        assertEquals(-3, json.get("gmt_hour_offset").asInt)
        assertEquals(-41.13, json.get("lat").asDouble, 0.0)
        assertEquals(-71.31, json.get("lon").asDouble, 0.0)
        assertEquals(795, json.get("alt").asInt)
        assertEquals("06:06", json.get("sunrise").asString)
        assertEquals("21:13", json.get("sunset").asString)
    }

    @Test
    fun unknownTimeZoneFallsBackToLongitude() {
        val json = translate(timeZone = null)
        assertNull(json.get("tz"))
        assertEquals(-5, json.get("gmt_hour_offset").asInt)
    }

    @Test
    fun translatesIntoASpotForecast() {
        val spot = MetNorwayRepository.spotForecast(translate())
        val forecast = spot.forecasts.first().info!!
        assertEquals(9.7, forecast.windSpeed("0")!!, 0.0)
        assertEquals(1.2, forecast.precipitation1("3")!!, 0.0)
    }

    @Test
    fun emptyOrBrokenResponses() {
        assertNull(MetNorwayTranslator.spotForecastJson(JsonObject()))
        assertNull(MetNorwayTranslator.spotForecastJson(JsonParser.parseString("""{"properties":{"timeseries":[]}}""").asJsonObject))
        val noWind = """{"properties":{"timeseries":[{"time":"2026-12-13T12:00:00Z","data":{"instant":{"details":{"air_temperature":3.0}}}}]}}"""
        assertNull(MetNorwayTranslator.spotForecastJson(JsonParser.parseString(noWind).asJsonObject))
    }

    @Test
    fun symbolCodes() {
        val steps = fixture().getAsJsonObject("properties").getAsJsonArray("timeseries")
        val symbols = steps.map { MetNorwayTranslator.symbolCode(it.asJsonObject.getAsJsonObject("data")) }
        assertEquals(listOf("clearsky_day", "partlycloudy_day", "rain", "heavyrainshowers_day", "snow", null), symbols)
        assertEquals(listOf(0, 2, 63, 82, 73, null), symbols.map { it?.let(MetNorwayTranslator::weatherCode) })
    }

    @Test
    fun symbolMapping() {
        mapOf(
            "clearsky_night" to 0, "fair_polartwilight" to 1, "partlycloudy_night" to 2, "cloudy" to 3, "fog" to 45,
            "lightrain" to 61, "heavyrain" to 65, "lightrainshowers_day" to 80, "rainshowers_night" to 81,
            "lightsleet" to 68, "sleetshowers_day" to 69, "lightsnow" to 71, "heavysnow" to 75, "snowshowers_night" to 85,
            "heavysnowshowers_day" to 86, "rainandthunder" to 95, "heavyrainshowersandthunder_day" to 95,
        ).forEach { (symbol, code) -> assertEquals(symbol, code, MetNorwayTranslator.weatherCode(symbol)) }
        assertNull(MetNorwayTranslator.weatherCode("unknown"))
    }

    @Test
    fun forecastUrl() {
        assertEquals(
            "https://api.met.no/weatherapi/locationforecast/2.0/complete?lat=-41.1335&lon=-71.3100",
            MetNorwayTranslator.forecastUrl(-41.13349, -71.31004).toString()
        )
        assertTrue(MetNorwayTranslator.forecastUrl(60.0, 10.0, 90).toString().endsWith("lat=60.0000&lon=10.0000&altitude=90"))
    }
}
