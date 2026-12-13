import Foundation
import Ventus

public struct MetNorwayModel: Sendable, Equatable {
    public let id: String
    public let identifier: String
    public let name: String
    public let provider: String

    public var summary: String? { Self.summary(id: id) }

    public static var currentLanguage: String {
        String((AppLanguageStore.currentLocale.language.languageCode?.identifier ?? "en").prefix(2))
    }

    public static func summary(id: String, language: String = currentLanguage) -> String? {
        summaries[language]?[id] ?? summaries["en"]?[id]
    }

    public static let summaries: [String: [String: String]] = [
        "en": [
            "9101": "MET Norway's Locationforecast. 2.5 km MEPS over the Nordic countries, ECMWF worldwide. Up to 10 days.",
        ],
        "es": [
            "9101": "Locationforecast del Instituto Meteorológico de Noruega. 2,5 km (MEPS) sobre los países nórdicos, ECMWF en el resto del mundo. Hasta 10 días.",
        ],
        "de": [
            "9101": "Locationforecast des Norwegischen Meteorologischen Instituts. 2,5 km (MEPS) über Skandinavien, ECMWF weltweit. Bis zu 10 Tage.",
        ],
        "fr": [
            "9101": "Locationforecast de l'Institut météorologique norvégien. 2,5 km (MEPS) sur les pays nordiques, ECMWF dans le monde. Jusqu'à 10 jours.",
        ],
        "pt": [
            "9101": "Locationforecast do Instituto Meteorológico da Noruega. 2,5 km (MEPS) sobre os países nórdicos, ECMWF no resto do mundo. Até 10 dias.",
        ],
    ]

    public static let catalog: [MetNorwayModel] = [
        MetNorwayModel(id: "9101", identifier: "metno", name: "MET Norway", provider: "MET Norway"),
    ]

    public static let defaultModels = catalog.map(\.id)

    public static func model(id: String) -> MetNorwayModel? {
        catalog.first { $0.id == id }
    }
}
