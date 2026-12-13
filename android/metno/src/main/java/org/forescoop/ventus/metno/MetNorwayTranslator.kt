package org.forescoop.ventus.metno

import com.google.gson.JsonArray
import com.google.gson.JsonElement
import com.google.gson.JsonObject
import com.google.gson.JsonPrimitive
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.forescoop.ventus.data.model.TypeOfWeather
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.Locale
import kotlin.math.acos
import kotlin.math.asin
import kotlin.math.atan
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.roundToInt
import kotlin.math.roundToLong
import kotlin.math.sin
import kotlin.math.tan

object MetNorwayTranslator {
    const val KNOTS_PER_METER_PER_SECOND = 3600.0 / 1852.0

    private val windFields = listOf(
        "wind_speed" to TypeOfWeather.WINDSPD, "wind_speed_of_gust" to TypeOfWeather.GUST,
    )

    private val doubleFields = listOf(
        "wind_from_direction" to TypeOfWeather.WINDDIR, "air_temperature" to TypeOfWeather.TMP,
        "air_temperature" to TypeOfWeather.TMPE, "air_pressure_at_sea_level" to TypeOfWeather.SLP,
    )

    private val integerFields = listOf(
        "cloud_area_fraction" to TypeOfWeather.TCDC, "cloud_area_fraction_low" to TypeOfWeather.LCDC,
        "cloud_area_fraction_medium" to TypeOfWeather.MCDC, "cloud_area_fraction_high" to TypeOfWeather.HCDC,
        "relative_humidity" to TypeOfWeather.RH,
    )

    private val compass = listOf("N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW")

    private fun coordinate(value: Double) = String.format(Locale.US, "%.4f", value)

    fun forecastUrl(latitude: Double, longitude: Double, altitude: Int? = null): HttpUrl =
        "https://api.met.no/weatherapi/locationforecast/2.0/complete".toHttpUrl().newBuilder()
            .addQueryParameter("lat", coordinate(latitude))
            .addQueryParameter("lon", coordinate(longitude))
            .apply { altitude?.let { addQueryParameter("altitude", it.toString()) } }
            .build()

    fun spotForecastJson(
        forecast: JsonObject,
        spotId: String = "0",
        name: String? = null,
        country: String? = null,
        latitude: Double? = null,
        longitude: Double? = null,
        timeZone: String? = null,
    ): JsonObject? {
        val series = forecast.obj("properties")?.arr("timeseries") ?: return null
        val steps = series.mapNotNull { element ->
            val item = element.takeIf { it.isJsonObject }?.asJsonObject ?: return@mapNotNull null
            val text = item.get("time")?.takeIf { it.isJsonPrimitive }?.asString ?: return@mapNotNull null
            val time = runCatching { Instant.parse(text).epochSecond }.getOrNull() ?: return@mapNotNull null
            time to (item.obj("data") ?: JsonObject())
        }
        val start = steps.firstOrNull()?.first ?: return null
        val model = MetNorwayModel.catalog.first()
        val fields = linkedMapOf<String, JsonObject>()
        fun set(type: TypeOfWeather, hour: Long, value: JsonPrimitive) {
            fields.getOrPut(type.name) { JsonObject() }.add(hour.toString(), value)
        }
        for ((time, data) in steps) {
            val hour = (time - start) / 3600
            if (hour < 0) continue
            val details = data.obj("instant")?.obj("details") ?: JsonObject()
            windFields.forEach { (key, type) -> number(details.get(key))?.let { set(type, hour, JsonPrimitive(knots(it))) } }
            doubleFields.forEach { (key, type) -> number(details.get(key))?.let { set(type, hour, JsonPrimitive(it)) } }
            number(details.get("wind_from_direction"))?.let { set(TypeOfWeather.WINDIRNAME, hour, JsonPrimitive(directionName(it))) }
            integerFields.forEach { (key, type) -> number(details.get(key))?.let { set(type, hour, JsonPrimitive(it.roundToInt())) } }
            if (amount(data.get("next_1_hours")) == null) {
                amount(data.get("next_6_hours"))?.let { set(TypeOfWeather.APCP1, hour + 6, JsonPrimitive(it / 6)) }
            }
        }
        for ((time, data) in steps) {
            val hour = (time - start) / 3600
            if (hour < 0) continue
            amount(data.get("next_1_hours"))?.let { set(TypeOfWeather.APCP1, hour + 1, JsonPrimitive(it)) }
        }
        val wind = fields[TypeOfWeather.WINDSPD.name]
        if (wind == null || wind.size() == 0) return null
        val info = JsonObject().apply {
            addProperty("initstamp", start)
            addProperty("model_name", model.name)
            fields.forEach { (key, value) -> add(key, value) }
        }
        val point = forecast.obj("geometry")?.arr("coordinates")
        val lat = latitude ?: point?.takeIf { it.size() > 1 }?.let { number(it[1]) } ?: 0.0
        val lon = longitude ?: point?.takeIf { it.size() > 0 }?.let { number(it[0]) } ?: 0.0
        val alt = point?.takeIf { it.size() > 2 }?.let { number(it[2]) } ?: 0.0
        val zone = timeZone?.let { runCatching { ZoneId.of(it) }.getOrNull() }
        val startInstant = Instant.ofEpochSecond(start)
        val offsetSeconds = zone?.rules?.getOffset(startInstant)?.totalSeconds ?: ((lon / 15).roundToInt() * 3600)
        return JsonObject().apply {
            addProperty("id_spot", spotId)
            addProperty("spotname", name.orEmpty())
            addProperty("country", country.orEmpty())
            addProperty("lat", lat)
            addProperty("lon", lon)
            addProperty("alt", alt.toInt())
            addProperty("gmt_hour_offset", offsetSeconds / 3600)
            add("models", JsonArray().apply { model.id.toIntOrNull()?.let { add(it) } })
            add("forecast", JsonObject().apply { add(model.id, info) })
            if (zone != null) addProperty("tz", timeZone)
            sunTime(true, startInstant, lat, lon, offsetSeconds)?.let { addProperty("sunrise", it) }
            sunTime(false, startInstant, lat, lon, offsetSeconds)?.let { addProperty("sunset", it) }
        }
    }

    fun weatherCode(symbol: String): Int? {
        val base = symbol.substringBefore("_")
        if ("thunder" in base) return 95
        return when (base) {
            "clearsky" -> 0
            "fair" -> 1
            "partlycloudy" -> 2
            "cloudy" -> 3
            "fog" -> 45
            "lightrain" -> 61
            "rain" -> 63
            "heavyrain" -> 65
            "lightsleet", "lightsleetshowers" -> 68
            "sleet", "heavysleet", "sleetshowers", "heavysleetshowers" -> 69
            "lightsnow" -> 71
            "snow" -> 73
            "heavysnow" -> 75
            "lightrainshowers" -> 80
            "rainshowers" -> 81
            "heavyrainshowers" -> 82
            "lightsnowshowers", "snowshowers" -> 85
            "heavysnowshowers" -> 86
            else -> null
        }
    }

    fun symbolCode(data: JsonObject): String? =
        listOf("next_1_hours", "next_6_hours", "next_12_hours").firstNotNullOfOrNull { key ->
            data.obj(key)?.obj("summary")?.get("symbol_code")?.takeIf { it.isJsonPrimitive }?.asString
        }

    internal fun knots(metersPerSecond: Double): Double = (metersPerSecond * KNOTS_PER_METER_PER_SECOND * 10).roundToLong() / 10.0

    internal fun amount(period: JsonElement?): Double? =
        period?.takeIf { it.isJsonObject }?.asJsonObject?.obj("details")?.get("precipitation_amount")?.let(::number)

    internal fun sunTime(rising: Boolean, instant: Instant, latitude: Double, longitude: Double, offsetSeconds: Int): String? {
        val day = instant.atOffset(ZoneOffset.ofTotalSeconds(offsetSeconds)).dayOfYear
        val radians = Math.PI / 180
        val longitudeHour = longitude / 15
        val t = day + ((if (rising) 6 else 18) - longitudeHour) / 24
        val anomaly = 0.9856 * t - 3.289
        var trueLongitude = anomaly + 1.916 * sin(anomaly * radians) + 0.020 * sin(2 * anomaly * radians) + 282.634
        trueLongitude = ((trueLongitude % 360) + 360) % 360
        var ascension = atan(0.91764 * tan(trueLongitude * radians)) / radians
        ascension = ((ascension % 360) + 360) % 360
        ascension += (floor(trueLongitude / 90) - floor(ascension / 90)) * 90
        ascension /= 15
        val sinDeclination = 0.39782 * sin(trueLongitude * radians)
        val cosDeclination = cos(asin(sinDeclination))
        val cosHour = (cos(90.833 * radians) - sinDeclination * sin(latitude * radians)) / (cosDeclination * cos(latitude * radians))
        if (cosHour < -1 || cosHour > 1) return null
        val hourAngle = (if (rising) 360 - acos(cosHour) / radians else acos(cosHour) / radians) / 15
        val local = hourAngle + ascension - 0.06571 * t - 6.622
        val universal = local - longitudeHour
        val minutes = Math.round(universal * 60 + offsetSeconds / 60.0).toInt()
        val wrapped = ((minutes % 1440) + 1440) % 1440
        return String.format(Locale.US, "%02d:%02d", wrapped / 60, wrapped % 60)
    }

    fun directionName(degrees: Double): String {
        val normalized = ((degrees % 360) + 360) % 360
        return compass[(normalized / 22.5).roundToInt() % compass.size]
    }

    fun number(value: JsonElement?): Double? {
        if (value == null || !value.isJsonPrimitive || !value.asJsonPrimitive.isNumber) return null
        return value.asDouble.takeIf { it.isFinite() }
    }

    private fun JsonObject.obj(key: String): JsonObject? = get(key)?.takeIf { it.isJsonObject }?.asJsonObject
    private fun JsonObject.arr(key: String): JsonArray? = get(key)?.takeIf { it.isJsonArray }?.asJsonArray
}
