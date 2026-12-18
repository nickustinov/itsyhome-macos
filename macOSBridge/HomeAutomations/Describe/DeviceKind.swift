//
//  DeviceKind.swift
//  macOSBridge
//
//  What people call devices by, without their names: "all heaters", "the
//  blinds", in the same languages as TimeLexicon
//

import Foundation

struct DeviceKind {

    typealias Device = HomeAutomationData.Device

    enum Name {
        case light, spot, blind, curtain, heater, heating, radiator, airConditioner, thermostat, fan, dehumidifier, humidifier, purifier
        case garage, door, lock, alarm, outlet, `switch`, sprinkler, television, vacuum, camera
    }

    let name: Name
    /// Folded: lower case, without accents. "of" is the rest of a German
    /// compound, as the kitchen in "Küchenlicht".
    let words: SentencePattern
    /// The forms that are always several.
    let many: SentencePattern
    let types: Set<String>
    /// The words in a device's own name that make it one.
    private let names: SentencePattern
    /// Only its name makes it one: a blind may be no curtain.
    let needsName: Bool
    /// A name that has the word goes before the kind: "Kitchen spots".
    let yieldsToNames: Bool
    /// A heater is first of all what is called one.
    let prefersNames: Bool

    private init(_ name: Name, _ types: Set<String>, _ one: String, many: String, names: String? = nil, needsName: Bool = false, yieldsToNames: Bool = false, prefersNames: Bool = false) {
        self.name = name
        self.types = types
        words = SentencePattern([one, many].filter { !$0.isEmpty }.joined(separator: "|"))
        self.many = SentencePattern(many)
        self.names = names.map { SentencePattern($0) } ?? words
        self.needsName = needsName
        self.yieldsToNames = yieldsToNames
        self.prefersNames = prefersNames
    }

    static func of(_ name: Name) -> DeviceKind { all.first { $0.name == name }! }

    // MARK: - Which devices are of a kind

    /// Only the name tells what is plugged into these.
    private static let plain: Set<String> = [ServiceTypes.outlet, ServiceTypes.switch]
    private static let climate: Set<String> = [ServiceTypes.thermostat, ServiceTypes.heaterCooler]
    private static let television = "000000D8-0000-1000-8000-0026BB765291"
    private static let cameraParts: Set<String> = ["00000110", "00000111", "00000112", "00000113", "00000129", "00000204", "0000021A"]

    /// Microphones, recordings and the like, some of which can be switched.
    static func isCameraPart(_ device: Device) -> Bool { cameraParts.contains(String(device.type.prefix(8))) }

    /// What "everything" means: not the alarm, and no thermostat, which is set
    /// and not switched off.
    static let everything: Set<String> = [
        ServiceTypes.lightbulb, ServiceTypes.switch, ServiceTypes.outlet, ServiceTypes.heaterCooler, ServiceTypes.lock, ServiceTypes.windowCovering,
        ServiceTypes.door, ServiceTypes.window, ServiceTypes.fan, ServiceTypes.fanV2, ServiceTypes.garageDoorOpener, ServiceTypes.humidifierDehumidifier,
        ServiceTypes.airPurifier, ServiceTypes.valve, ServiceTypes.faucet, ServiceTypes.slat, television
    ]

    func isNamed(_ device: Device) -> Bool {
        let canBe = types.contains(device.type) || Self.plain.contains(device.type) || Self.climate.contains(device.type) && !types.isDisjoint(with: Self.climate)
        return canBe && !names.isMissing(in: device.name)
    }

    func fits(_ device: Device) -> Bool {
        if isNamed(device) { return true }
        func isNot(_ other: Name) -> Bool { !Self.of(other).isNamed(device) }
        guard types.contains(device.type) else { return false }
        switch name {
        // Some do two things, and the name says which
        case .heater: return isNot(.airConditioner)
        case .airConditioner: return isNot(.heater)
        case .humidifier: return isNot(.dehumidifier)
        case .dehumidifier: return isNot(.humidifier)
        default: return true
        }
    }

    // MARK: - The words

    /// Of two that can mean the same words, the more exact one comes first.
    static let all: [DeviceKind] = [
        .init(.garage, [ServiceTypes.garageDoorOpener],
              "garage(?: door)?|garagentor|puerta del garaje|garaje|porte (?:du|de) garage|porta del garage|portao da garagem|garagem|ガレージ(?:の?(?:ドア|シャッター))?|차고 ?문?|车库门?|車庫門?",
              many: "garage doors|garagentore|puertas del garaje|portes (?:du|de) garage|portoes da garagem"),
        .init(.curtain, [ServiceTypes.windowCovering],
              "curtain|drape|vorhang|gardine|cortina|rideau|tenda|カーテン|커튼",
              many: "curtains|drapes|vorhange|gardinen|cortinas|rideaux|tende", needsName: true),
        .init(.blind, [ServiceTypes.windowCovering],
              "blind|shade|shutter|(?<of>[a-z]{3,}?)?(?:rollos?|rollladen|rolladen|jalousien?)|persiana|estore?|volet|store|tapparella|ブラインド|シャッター|窗帘|窗簾|百叶窗|百葉窗|블라인드",
              many: "blinds|shades|shutters|estores|[a-z]*(?:rollos|jalousien)|persianas|volets|stores|tapparelle"),
        .init(.dehumidifier, [ServiceTypes.humidifierDehumidifier],
              "de-?humidifier|(?:luft)?entfeuchter|deshumidificador|deshumidificateur|deumidificatore|desumidificador|除湿[機机器]|除濕機|제습기",
              many: "de-?humidifiers|deshumidificadores|deshumidificateurs|deumidificatori|desumidificadores", prefersNames: true),
        .init(.humidifier, [ServiceTypes.humidifierDehumidifier],
              "humidifier|(?:luft)?befeuchter|humidificador|umidificador|humidificateur|umidificatore|加湿[機器]|加濕器|가습기",
              many: "humidifiers|humidificadores|umidificadores|humidificateurs|umidificatori", prefersNames: true),
        .init(.purifier, [ServiceTypes.airPurifier],
              "(?:air )?(?:purifier|cleaner)|luftreiniger|purificador(?: de aire| de ar)?|purificateur(?: d'air)?|purificatore(?: d'aria)?|空気清浄機|空气净化器|空氣清淨機|공기 ?청정기",
              many: "(?:air )?(?:purifiers|cleaners)|purificadores|purificateurs|purificatori"),
        .init(.airConditioner, [ServiceTypes.heaterCooler],
              "ac|a/c|air ?con|air ?condition(?:er|ing)|aircon|klima(?:anlage|gerat)?|aire acondicionado|clim(?:atis(?:ation|eur))?|climatizzatore|condizionatore|aria condizionata|ar ?condicionado|エアコン|クーラー|에어컨|空调|空調|冷气|冷氣",
              many: "acs|ac units|air ?cons|air ?conditioners|klima(?:anlagen|gerate)|aires acondicionados|climatiseurs|climatizzatori|condizionatori", prefersNames: true),
        .init(.radiator, [ServiceTypes.thermostat],
              "radiator|heizkorper|radiador|radiatore|termosifone|ラジエーター|라디에이터|散热器|散熱器",
              many: "radiators|radiadores|radiatori|termosifoni", needsName: true),
        .init(.alarm, [ServiceTypes.securitySystem],
              "(?:house |burglar )?alarm(?: system)?|security(?: system)?|alarmanlage|alarma|alarme|allarme|antifurto|警報器?|アラーム|セキュリティ|경보기?|알람|보안|警报器?|安防", many: "alarms|alarmas|alarmes|allarmi"),
        .init(.heater, [ServiceTypes.thermostat, ServiceTypes.heaterCooler],
              "(?:space )?heater|boiler|heiz(?:gerat|lufter|strahler)|calentador|calefactor|estufa|chauffe-?eau|radiateur|poele|stufa|scaldabagno|aquecedor|ヒーター|ストーブ|히터|온풍기|加热器|加熱器|取暖器",
              many: "(?:space )?heaters|boilers|heiz(?:gerate|ungen)|calentadores|calefactores|calefacciones|estufas|chauffages|radiateurs|stufe|riscaldamenti|aquecedores", prefersNames: true),
        // All that heats, whatever it is called
        .init(.heating, [ServiceTypes.thermostat, ServiceTypes.heaterCooler],
              "", many: "(?:central )?heating|heat|heizung|calefaccion|chauffage|riscaldamento|aquecimento|暖房|난방|暖气|暖氣",
              names: "(?<!water )(?:heating|heaters?|radiators?)|heizung(?:en)?|heizkorper|calefaccion|calefactor|chauffages?|radiateur|riscaldamento|stufa|aquecimento|aquecedor|暖房|ヒーター|난방|히터|暖气|暖氣"),
        .init(.thermostat, [ServiceTypes.thermostat],
              "thermostat|termostato|サーモスタット|恒温器|恆溫器|온도 ?조절기", many: "thermostats|thermostate|termostatos|termostati"),
        .init(.fan, [ServiceTypes.fan, ServiceTypes.fanV2],
              "fan|extractor|(?<of>[a-z]{3,}?)?(?:ventilator(?:en)?|lufter)|ventilador|exaustor|ventilateur|ventilatore|aspiratore|扇風機|換気扇|シーリングファン|선풍기|환풍기|风扇|風扇|排气扇|排氣扇",
              many: "fans|extractors|[a-z]*ventilatoren|ventiladores|extractores|exaustores|ventilateurs|ventilatori|aspiratori"),
        .init(.lock, [ServiceTypes.lock],
              "(?:door ?)?lock|(?<of>[a-z]{3,}?)?schloss|cerradura|serrure|serratura|fechadura|門鎖|门锁|도어락|鍵",
              many: "(?:door ?)?locks|schlosser|cerraduras|serrures|serrature|fechaduras"),
        .init(.television, [television],
              "tv|telly|television|tele|fernseher|televisor|televisao|televisione|televiseur|テレビ|텔레비전|티비|电视|電視", many: "tvs|tellies|televisions|televisores|televiseurs|televisori"),
        .init(.vacuum, [],
              "(?:robot )?(?:vacuum|hoover)(?: cleaner)?|roomba|staubsauger|saugroboter|aspiradora|aspirateur|aspirapolvere|aspirador|掃除機|ルンバ|청소기|吸尘器|吸塵器|扫地机器人", many: "(?:robot )?vacuums", needsName: true),
        .init(.sprinkler, [ServiceTypes.valve],
              "sprinkler|irrigation|(?:rasen)?sprenger|bewasserung|riego|aspersor|arrosage|arroseur|irrigazione|irrigador|irrigacao|スプリンクラー|스프링클러|洒水器|灑水器", many: "sprinklers|aspersores|arroseurs|irrigadores"),
        .init(.camera, [],
              "cam(?:era)?|kamera|camara|telecamera|カメラ|카메라|摄像头|攝影機", many: "cam(?:era)?s|kameras|camaras|telecamere", needsName: true),
        .init(.outlet, [ServiceTypes.outlet],
              "(?:smart )?(?:plug|outlet|socket)|steckdose|enchufe|prise|presa|tomada|コンセント|プラグ|콘센트|플러그|插座", many: "(?:smart )?(?:plugs|outlets|sockets)|steckdosen|enchufes|prises|prese|tomadas"),
        // Not in "switch off"
        .init(.switch, [ServiceTypes.switch],
              "(?<=(?:the|an?|my|this|each|every|light|wall) )switch|schalter|interruptor|interrupteur|interruttore|スイッチ|스위치|开关|開關", many: "switches|interruptores|interrupteurs|interruttori"),
        .init(.door, [ServiceTypes.door, ServiceTypes.garageDoorOpener, ServiceTypes.lock],
              "door|tur|puerta|porte|porta|ドア|扉|门|門|(?<![창주질])문(?![자제의화서법장])|도어(?!락)", many: "doors|turen|puertas|portes|portas"),
        .init(.light, [ServiceTypes.lightbulb],
              "light|lamp|lighting|(?<of>[a-z]{3,}?)?(?:lichte?r?n?|lampen?|leuchten?|beleuchtung)|luz|lampara|lumiere|lampe|eclairage|luce|lampada|abajur|luminaria|電気|電灯|照明|ライト|ランプ|明かり|灯|燈|조명|전등|램프|불",
              many: "lights|lamps|[a-z]*(?:lichtern?|lampen|leuchten)|luces|lamparas|lumieres|lampes|luci|lampade|luzes|lampadas|abajures|luminarias",
              names: "[a-z]*(?:lights?|lamps?|lichte?r?n?|lampen?|leuchten?|beleuchtung|lightstrips?)|luz|luces|lamparas?|lumieres?|lampes?|eclairage|luc[ei]|lampad[ae]|luzes|lampadas?|abajur|luminarias?|電気|電灯|照明|ライト|ランプ|明かり|灯|燈|조명|전등|램프|\(bulbs)"),
        .init(.spot, [ServiceTypes.lightbulb],
              "", many: bulbs, needsName: true, yieldsToNames: true)
    ]

    private static let bulbs = "leds?|spots?|spotlights?|bulbs?|pendants?|chandeliers?|lanterns?|sconces?|downlights?|gluhbirnen?|strahler|bombillas?|focos?|ampoules?|lampadin[ae]|farett[oi]"
}
