package org.forescoop.ventus.metno

import com.google.gson.Gson
import com.google.gson.GsonBuilder
import com.google.gson.JsonObject
import org.forescoop.ventus.data.location.ForecastLocations
import org.forescoop.ventus.data.model.Forecast
import org.forescoop.ventus.data.model.ForecastDeserializer
import org.forescoop.ventus.data.model.SpotForecast
import org.forescoop.ventus.data.model.SpotForecastDeserializer
import org.forescoop.ventus.data.model.TimeWeather
import org.forescoop.ventus.data.model.TimeWeatherDeserializer

class MetNorwayRepository(private val client: MetNorwayClient = MetNorwayClient()) {

    suspend fun forecast(
        latitude: Double,
        longitude: Double,
        name: String? = null,
        country: String? = null,
        spotId: String? = null,
        timeZone: String? = null
    ): SpotForecast {
        val forecast = client.get(MetNorwayTranslator.forecastUrl(latitude, longitude))
        val json = MetNorwayTranslator.spotForecastJson(
            forecast, spotId ?: ForecastLocations.coordinateId(latitude, longitude), name, country, latitude, longitude, timeZone
        ) ?: throw MetNorwayException(null, "No forecast data for this location")
        return spotForecast(json)
    }

    companion object {
        val gson: Gson = GsonBuilder()
            .registerTypeAdapter(TimeWeather::class.java, TimeWeatherDeserializer())
            .registerTypeAdapter(Forecast::class.java, ForecastDeserializer())
            .registerTypeAdapter(SpotForecast::class.java, SpotForecastDeserializer())
            .create()

        fun spotForecast(json: JsonObject): SpotForecast = gson.fromJson(json, SpotForecast::class.java)
    }
}
