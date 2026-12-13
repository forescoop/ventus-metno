package org.forescoop.ventus.metno

import org.forescoop.ventus.data.model.SpotForecast
import org.forescoop.ventus.data.provider.ForecastLocation
import org.forescoop.ventus.data.provider.ForecastModelInfo
import org.forescoop.ventus.data.provider.ForecastProvider

class MetNorwayForecastProvider(private val repository: MetNorwayRepository = MetNorwayRepository()) : ForecastProvider {
    override val id = ID
    override val name = "MET Norway"
    override val shortName = "MET"
    override val models = MetNorwayModel.catalog.map { ForecastModelInfo(it.id, it.name, it.provider, it.summary) }
    override val defaultModelIds = MetNorwayModel.defaultModels

    override suspend fun forecast(location: ForecastLocation, modelIds: List<String>): SpotForecast =
        repository.forecast(location.latitude, location.longitude, location.name, location.country, location.spotId, location.timeZone)

    override suspend fun searchPlaces(query: String, languageCode: String): List<ForecastLocation> =
        throw MetNorwayException(null, "MET Norway has no place search")

    companion object {
        const val ID = "metno"
        const val ATTRIBUTION = "Data from MET Norway"
        const val ATTRIBUTION_URL = "https://creativecommons.org/licenses/by/4.0/"

        fun withAppVersion(appVersion: String): MetNorwayForecastProvider =
            MetNorwayForecastProvider(MetNorwayRepository(MetNorwayClient(MetNorwayClient.userAgent(appVersion))))
    }
}
