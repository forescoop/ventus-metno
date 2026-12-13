package org.forescoop.ventus.metno

import java.util.Locale

data class MetNorwayModel(val id: String, val identifier: String, val name: String, val provider: String) {
    val summary: String? get() = summary(id)

    companion object {
        val catalog = listOf(
            MetNorwayModel("9101", "metno", "MET Norway", "MET Norway"),
        )

        val defaultModels = catalog.map { it.id }

        val summaries: Map<String, Map<String, String>> = mapOf(
            "en" to mapOf(
                "9101" to "MET Norway's Locationforecast. 2.5 km MEPS over the Nordic countries, ECMWF worldwide. Up to 10 days.",
            ),
            "es" to mapOf(
                "9101" to "Locationforecast del Instituto Meteorológico de Noruega. 2,5 km (MEPS) sobre los países nórdicos, ECMWF en el resto del mundo. Hasta 10 días.",
            ),
            "de" to mapOf(
                "9101" to "Locationforecast des Norwegischen Meteorologischen Instituts. 2,5 km (MEPS) über Skandinavien, ECMWF weltweit. Bis zu 10 Tage.",
            ),
            "fr" to mapOf(
                "9101" to "Locationforecast de l'Institut météorologique norvégien. 2,5 km (MEPS) sur les pays nordiques, ECMWF dans le monde. Jusqu'à 10 jours.",
            ),
            "pt" to mapOf(
                "9101" to "Locationforecast do Instituto Meteorológico da Noruega. 2,5 km (MEPS) sobre os países nórdicos, ECMWF no resto do mundo. Até 10 dias.",
            ),
        )

        fun summary(id: String, language: String = Locale.getDefault().language): String? =
            summaries[language]?.get(id) ?: summaries["en"]?.get(id)

        fun model(id: String): MetNorwayModel? = catalog.firstOrNull { it.id == id }
    }
}
