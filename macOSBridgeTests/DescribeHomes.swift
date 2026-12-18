//
//  DescribeHomes.swift
//  macOSBridgeTests
//
//  Invented homes to describe automations for: the same one with names in nine
//  languages, and one with the kind of names that people really have
//

import Foundation
@testable import macOSBridge

enum DescribeHomes {

    private typealias Device = HomeAutomationData.Device

    private static func c(_ id: String, _ type: String, _ value: Double? = 0, isWritable: Bool = false) -> HomeAutomationData.Characteristic {
        .init(id: id, type: type, name: "Characteristic", value: value, notifies: true, isWritable: isWritable)
    }

    private static func light(_ id: String, _ name: String, _ room: String, hasColor: Bool = false, isDimmable: Bool = true) -> Device {
        var characteristics = [c("\(id).on", CharacteristicTypes.powerState, isWritable: true)]
        if isDimmable { characteristics.append(c("\(id).bri", CharacteristicTypes.brightness, 100, isWritable: true)) }
        if hasColor { characteristics += [c("\(id).hue", CharacteristicTypes.hue, isWritable: true), c("\(id).sat", CharacteristicTypes.saturation, isWritable: true)] }
        return .init(id: id, name: name, room: room, type: ServiceTypes.lightbulb, characteristics: characteristics)
    }

    private static func sensor(_ id: String, _ name: String, _ room: String?, _ type: String, _ characteristic: String) -> Device {
        .init(id: id, name: name, room: room, type: type, characteristics: [c("\(id).s", characteristic)])
    }

    private static func plug(_ id: String, _ name: String, _ room: String) -> Device {
        .init(id: id, name: name, room: room, type: ServiceTypes.outlet, characteristics: [c("\(id).on", CharacteristicTypes.powerState, isWritable: true)])
    }

    private static func blind(_ id: String, _ name: String, _ room: String) -> Device {
        .init(id: id, name: name, room: room, type: ServiceTypes.windowCovering, characteristics: [
            c("\(id).cur", CharacteristicTypes.currentPosition), c("\(id).pos", CharacteristicTypes.targetPosition, isWritable: true)
        ])
    }

    private static let button = "00000089-0000-1000-8000-0026BB765291"

    /// - Parameters:
    ///   - names: in the order of the devices, then of the scenes.
    ///   - rooms: hall, kitchen, garage, bathroom, bedroom, office, living room, garden.
    private static func home(_ names: [String], rooms: [String]) -> HomeAutomationData {
        let n = names, r = rooms
        return HomeAutomationData(devices: [
            sensor("door", n[0], r[0], ServiceTypes.contactSensor, CharacteristicTypes.contactSensorState),
            sensor("kwin", n[1], r[1], ServiceTypes.contactSensor, CharacteristicTypes.contactSensorState),
            sensor("hmot", n[2], r[0], ServiceTypes.motionSensor, CharacteristicTypes.motionDetected),
            sensor("gmot", n[3], r[2], ServiceTypes.motionSensor, CharacteristicTypes.motionDetected),
            sensor("mic", "Studio Microphone", nil, ServiceTypes.occupancySensor, CharacteristicTypes.occupancyDetected),
            sensor("cam", "Studio Camera", nil, ServiceTypes.occupancySensor, CharacteristicTypes.occupancyDetected),
            sensor("hum", n[4], r[3], ServiceTypes.humiditySensor, CharacteristicTypes.currentRelativeHumidity),
            sensor("temp", n[5], r[4], ServiceTypes.temperatureSensor, CharacteristicTypes.currentTemperature),
            sensor("leak", n[6], r[3], ServiceTypes.leakSensor, CharacteristicTypes.leakDetected),
            light("hall", n[7], r[0]), light("office", n[8], r[5], hasColor: true), light("living", n[9], r[6], hasColor: true),
            light("ceiling", n[10], r[6]), light("kitchen", n[11], r[1]), light("bed", n[12], r[4]),
            light("garden", n[13], r[7]), light("entrance", n[14], r[0]),
            plug("fan", n[15], r[3]), plug("coffee", n[16], r[1]), plug("tv", "TV", r[6]),
            blind("bblind", n[17], r[4]), blind("lblind", n[18], r[6]),
            .init(id: "lock", name: n[19], room: r[0], type: ServiceTypes.lock, characteristics: [
                c("lock.cur", CharacteristicTypes.lockCurrentState, 1), c("lock.tgt", CharacteristicTypes.lockTargetState, 1, isWritable: true)
            ]),
            .init(id: "garage", name: n[20], room: r[2], type: ServiceTypes.garageDoorOpener, characteristics: [
                c("garage.cur", CharacteristicTypes.currentDoorState, 1), c("garage.tgt", CharacteristicTypes.targetDoorState, 1, isWritable: true)
            ]),
            .init(id: "thermo", name: n[21], room: r[6], type: ServiceTypes.thermostat, characteristics: [
                c("thermo.cur", CharacteristicTypes.currentTemperature, 20), c("thermo.tgt", CharacteristicTypes.targetTemperature, 20, isWritable: true),
                c("thermo.mode", CharacteristicTypes.targetHeatingCoolingState, 1, isWritable: true)
            ]),
            .init(id: "alarm", name: n[22], room: r[0], type: ServiceTypes.securitySystem, characteristics: [
                c("alarm.cur", CharacteristicTypes.securitySystemCurrentState, 3), c("alarm.tgt", CharacteristicTypes.securitySystemTargetState, 3, isWritable: true)
            ]),
            .init(id: "button", name: n[23], room: r[4], type: button, characteristics: [c("button.s", AutomationCharacteristicTypes.buttonPress, nil)])
        ], scenes: [.init(id: "movie", name: n[24]), .init(id: "morning", name: n[25]), .init(id: "evening", name: n[26])], canEdit: true, hub: .connected)
    }

    static let english = home([
        "Front door", "Kitchen window", "Hall motion", "Garage motion", "Bathroom sensor", "Bedroom temperature", "Washing machine leak", "Hall light", "Office light", "Living room lamp", "Ceiling light", "Kitchen light", "Bedside lamp", "Garden lights",
        "Entrance light", "Bathroom fan", "Coffee machine", "Bedroom blinds", "Living room blinds", "Front door lock", "Garage door", "Heating", "Alarm", "Button", "Movie night", "Good morning", "Evening"
    ], rooms: ["Hall", "Kitchen", "Garage", "Bathroom", "Bedroom", "Office", "Living room", "Garden"])
    static let german = home([
        "Haustür", "Küchenfenster", "Bewegung Flur", "Bewegung Garage", "Sensor Bad", "Temperatur Schlafzimmer", "Wassermelder Waschmaschine", "Flurlicht", "Bürolicht", "Stehlampe", "Deckenlampe", "Küchenlicht", "Nachttischlampe", "Gartenbeleuchtung",
        "Eingangslicht", "Badlüfter", "Kaffeemaschine", "Rollo Schlafzimmer", "Rollo Wohnzimmer", "Türschloss", "Garagentor", "Heizung", "Alarmanlage", "Taster", "Filmabend", "Guten Morgen", "Abend"
    ], rooms: ["Flur", "Küche", "Garage", "Bad", "Schlafzimmer", "Büro", "Wohnzimmer", "Garten"])
    static let spanish = home([
        "Puerta principal", "Ventana de la cocina", "Movimiento pasillo", "Movimiento garaje", "Sensor del baño", "Temperatura dormitorio", "Fuga lavadora", "Luz del pasillo", "Luz del despacho", "Lámpara del salón", "Luz de techo", "Luz de la cocina", "Lámpara de noche", "Luces del jardín",
        "Luz de la entrada", "Extractor del baño", "Cafetera", "Persianas del dormitorio", "Persianas del salón", "Cerradura", "Puerta del garaje", "Calefacción", "Alarma", "Botón", "Noche de cine", "Buenos días", "Tarde"
    ], rooms: ["Pasillo", "Cocina", "Garaje", "Baño", "Dormitorio", "Despacho", "Salón", "Jardín"])
    static let french = home([
        "Porte d’entrée", "Fenêtre de la cuisine", "Mouvement couloir", "Mouvement garage", "Capteur salle de bain", "Température chambre", "Fuite lave-linge", "Lumière du couloir", "Lumière du bureau", "Lampe du salon", "Plafonnier", "Lumière de la cuisine", "Lampe de chevet", "Éclairage du jardin",
        "Lumière de l’entrée", "Ventilateur salle de bain", "Machine à café", "Volets de la chambre", "Volets du salon", "Serrure", "Porte du garage", "Chauffage", "Alarme", "Bouton", "Soirée film", "Bonjour", "Soirée"
    ], rooms: ["Couloir", "Cuisine", "Garage", "Salle de bain", "Chambre", "Bureau", "Salon", "Jardin"])
    static let italian = home([
        "Porta d’ingresso", "Finestra della cucina", "Movimento corridoio", "Movimento garage", "Sensore del bagno", "Temperatura camera", "Perdita lavatrice", "Luce del corridoio", "Luce dello studio", "Lampada del salotto", "Lampadario", "Luce della cucina", "Abat-jour", "Luci del giardino",
        "Luce dell’ingresso", "Aspiratore del bagno", "Macchina del caffè", "Tapparelle della camera", "Tapparelle del salotto", "Serratura", "Porta del garage", "Riscaldamento", "Allarme", "Pulsante", "Serata film", "Buongiorno", "Sera"
    ], rooms: ["Corridoio", "Cucina", "Garage", "Bagno", "Camera", "Studio", "Salotto", "Giardino"])
    static let portuguese = home([
        "Porta da frente", "Janela da cozinha", "Movimento corredor", "Movimento garagem", "Sensor do banheiro", "Temperatura quarto", "Vazamento lavadora", "Luz do corredor", "Luz do escritório", "Abajur da sala", "Luz do teto", "Luz da cozinha", "Luz de cabeceira", "Luzes do jardim",
        "Luz da entrada", "Exaustor do banheiro", "Cafeteira", "Persianas do quarto", "Persianas da sala", "Fechadura", "Portão da garagem", "Aquecimento", "Alarme", "Botão", "Noite de filme", "Bom dia", "Fim de tarde"
    ], rooms: ["Corredor", "Cozinha", "Garagem", "Banheiro", "Quarto", "Escritório", "Sala", "Jardim"])
    static let japanese = home([
        "玄関ドア", "キッチンの窓", "廊下の人感センサー", "ガレージの人感センサー", "浴室センサー", "寝室の温度", "洗濯機の水漏れ", "廊下の電気", "書斎の電気", "リビングのランプ", "天井照明", "キッチンの電気", "ベッドサイドランプ", "庭の照明",
        "玄関の電気", "換気扇", "コーヒーメーカー", "寝室のブラインド", "リビングのブラインド", "玄関の鍵", "ガレージのドア", "暖房", "警報", "ボタン", "映画の夜", "おはよう", "夕方"
    ], rooms: ["廊下", "キッチン", "ガレージ", "浴室", "寝室", "書斎", "リビング", "庭"])
    static let korean = home([
        "현관문", "주방 창문", "복도 움직임", "차고 움직임", "욕실 센서", "침실 온도", "세탁기 누수", "복도 조명", "서재 조명", "거실 램프", "천장 조명", "주방 조명", "침대 램프", "정원 조명",
        "현관 조명", "환풍기", "커피 머신", "침실 블라인드", "거실 블라인드", "도어락", "차고 문", "난방", "경보기", "버튼", "영화의 밤", "좋은 아침", "저녁"
    ], rooms: ["복도", "주방", "차고", "욕실", "침실", "서재", "거실", "정원"])
    static let chinese = home([
        "前门", "厨房窗户", "走廊人体传感器", "车库人体传感器", "浴室传感器", "卧室温度", "洗衣机漏水", "走廊灯", "书房灯", "客厅台灯", "吸顶灯", "厨房灯", "床头灯", "花园灯",
        "玄关灯", "排气扇", "咖啡机", "卧室窗帘", "客厅窗帘", "门锁", "车库门", "暖气", "警报器", "按钮", "电影之夜", "早安", "傍晚"
    ], rooms: ["走廊", "厨房", "车库", "浴室", "卧室", "书房", "客厅", "花园"])

    /// Names that repeat, with brands, and some that say next to nothing.
    static let messy = HomeAutomationData(devices: [
        sensor("fd", "Front Door", "Entry", ServiceTypes.contactSensor, CharacteristicTypes.contactSensorState),
        .init(id: "fdl", name: "Front Door", room: "Entry", type: ServiceTypes.lock, characteristics: [c("fdl.cur", CharacteristicTypes.lockCurrentState, 1), c("fdl.tgt", CharacteristicTypes.lockTargetState, 1, isWritable: true)]),
        sensor("bd", "Eve Door & Window", "Balcony", ServiceTypes.contactSensor, CharacteristicTypes.contactSensorState),
        sensor("am", "Aqara Motion", "Stairs", ServiceTypes.motionSensor, CharacteristicTypes.motionDetected),
        sensor("bm", "Motion", "Bathroom", ServiceTypes.motionSensor, CharacteristicTypes.motionDetected),
        .init(id: "weather", name: "Eve Weather", room: "Balcony", type: ServiceTypes.temperatureSensor, characteristics: [c("weather.t", CharacteristicTypes.currentTemperature, 12)]),
        .init(id: "weatherh", name: "Eve Weather", room: "Balcony", type: ServiceTypes.humiditySensor, characteristics: [c("weatherh.h", CharacteristicTypes.currentRelativeHumidity, 50)]),
        sensor("smoke", "Smoke Detector", "Kitchen", ServiceTypes.smokeSensor, CharacteristicTypes.smokeDetected),
        sensor("mic", "Studio Microphone", nil, ServiceTypes.occupancySensor, CharacteristicTypes.occupancyDetected),
        light("l1", "Light", "Kitchen"), light("l2", "Light", "Bedroom"), light("l3", "Light", "Bathroom", isDimmable: false),
        light("hl", "Hue Play Left", "Living Room", hasColor: true), light("hr", "Hue Play Right", "Living Room", hasColor: true), light("strip", "LED strip", "Kitchen", hasColor: true),
        plug("plug", "Christmas tree", "Living Room"), plug("heater", "Towel heater", "Bathroom"),
        .init(id: "ac", name: "AC", room: "Bedroom", type: ServiceTypes.heaterCooler, characteristics: [c("ac.on", CharacteristicTypes.active, isWritable: true), c("ac.cur", CharacteristicTypes.currentTemperature, 22), c("ac.mode", CharacteristicTypes.targetHeaterCoolerState, 0, isWritable: true), c("ac.cool", CharacteristicTypes.coolingThresholdTemperature, 24, isWritable: true), c("ac.heat", CharacteristicTypes.heatingThresholdTemperature, 20, isWritable: true)]),
        .init(id: "nest", name: "Nest", room: "Hallway", type: ServiceTypes.thermostat, characteristics: [c("nest.cur", CharacteristicTypes.currentTemperature, 20), c("nest.tgt", CharacteristicTypes.targetTemperature, 20, isWritable: true), c("nest.mode", CharacteristicTypes.targetHeatingCoolingState, 1, isWritable: true)]),
        blind("shade", "Shade", "Bedroom"), blind("curtain", "Curtains", "Living Room"),
        .init(id: "gate", name: "Gate", room: "Driveway", type: ServiceTypes.garageDoorOpener, characteristics: [c("gate.cur", CharacteristicTypes.currentDoorState, 1), c("gate.tgt", CharacteristicTypes.targetDoorState, 1, isWritable: true)]),
        .init(id: "dimmer", name: "Dimmer Switch", room: "Bedroom", type: button, characteristics: [c("dimmer.s", AutomationCharacteristicTypes.buttonPress, nil)]),
    ], scenes: [.init(id: "night", name: "Good Night"), .init(id: "leave", name: "Leaving Home"), .init(id: "dinner", name: "Dinner")], canEdit: true, hub: .connected)

    /// With groups, a name that two rooms share, and a scene called like a room.
    static let grouped = HomeAutomationData(
        devices: [
            light("spots", "Office Spotlights", "Office"), light("left", "Lamp left", "Office"), light("right", "Lamp right", "Office"), light("desk", "Desk lamp", "Office"),
            light("lfloor", "Floor Lamp", "Living room"), light("bfloor", "Floor Lamp", "Bedroom", hasColor: true), light("hall", "Hall light", "Hall"),
            light("s1", "Spot 1", "Kitchen"), light("s2", "Spot 2", "Kitchen"), light("s3", "Spot 3", "Kitchen"),
            light("b1", "Mirror left", "Bathroom"), light("b2", "Mirror right", "Bathroom"), blind("shade", "Shade", "Bedroom")
        ],
        scenes: [.init(id: "office", name: "Office"), .init(id: "night", name: "Good Night")],
        groups: [
            .init(name: "Office floor lamps", room: nil, devices: ["left", "right"]),
            .init(name: "Spots", room: "Kitchen", devices: ["s1", "s2", "s3"]),
            .init(name: "Mirror", room: "Bathroom", devices: ["b1", "b2"])
        ],
        canEdit: true, hub: .connected
    )

    private static func device(_ id: String, _ name: String, _ room: String, _ type: String, _ characteristics: [(id: String, type: String, value: Double, isWritable: Bool)]) -> Device {
        .init(id: id, name: name, room: room, type: type, characteristics: characteristics.map { c("\(id).\($0.id)", $0.type, $0.value, isWritable: $0.isWritable) })
    }

    private static func fan(_ id: String, _ name: String, _ room: String, _ type: String = ServiceTypes.fanV2) -> Device {
        device(id, name, room, type, [("on", type == ServiceTypes.fan ? CharacteristicTypes.powerState : CharacteristicTypes.active, 0, true), ("speed", CharacteristicTypes.rotationSpeed, 0, true)])
    }

    private static func climate(_ id: String, _ name: String, _ room: String, mode: Double = 0) -> Device {
        device(id, name, room, ServiceTypes.heaterCooler, [
            ("on", CharacteristicTypes.active, 0, true), ("cur", CharacteristicTypes.currentTemperature, 21, false), ("mode", CharacteristicTypes.targetHeaterCoolerState, mode, true),
            ("cool", CharacteristicTypes.coolingThresholdTemperature, 24, true), ("heat", CharacteristicTypes.heatingThresholdTemperature, 20, true)
        ])
    }

    private static func lock(_ id: String, _ name: String, _ room: String) -> Device {
        device(id, name, room, ServiceTypes.lock, [("cur", CharacteristicTypes.lockCurrentState, 1, false), ("tgt", CharacteristicTypes.lockTargetState, 1, true)])
    }

    private static func garage(_ id: String, _ name: String, _ room: String) -> Device {
        device(id, name, room, ServiceTypes.garageDoorOpener, [("cur", CharacteristicTypes.currentDoorState, 1, false), ("tgt", CharacteristicTypes.targetDoorState, 1, true)])
    }

    /// The home of the sentences in DescribeHouse.txt.
    static let house = HomeAutomationData(devices: [
        light("hob", "Hob light", "Kitchen"), light("island", "Island pendants", "Kitchen"), light("sofa", "Sofa lamp", "Lounge", hasColor: true), light("corner", "Corner lamp", "Lounge"),
        light("bedl", "Bedside left", "Bedroom"), light("bedr", "Bedside right", "Bedroom"), light("porch", "Porch light", "Outside", isDimmable: false),
        plug("string", "String lights", "Outside"), plug("bheat", "Bathroom heater", "Bathroom"), plug("oheat", "Office heater", "Office"), plug("lheat", "Lounge heater", "Lounge"),
        device("hall", "Hall thermostat", "Hall", ServiceTypes.thermostat, [
            ("cur", CharacteristicTypes.currentTemperature, 20, false), ("tgt", CharacteristicTypes.targetTemperature, 20, true), ("mode", CharacteristicTypes.targetHeatingCoolingState, 1, true)
        ]),
        climate("ac", "Bedroom AC", "Bedroom"), fan("cfan", "Ceiling fan", "Bedroom"), fan("dfan", "Desk fan", "Office"),
        plug("kettle", "Kettle", "Kitchen"), plug("tv", "Telly", "Lounge"), plug("sub", "Subwoofer", "Lounge"),
        device("pump", "Pond pump", "Outside", ServiceTypes.switch, [("on", CharacteristicTypes.powerState, 0, true)]),
        device("purifier", "Air purifier", "Lounge", ServiceTypes.airPurifier, [("on", CharacteristicTypes.active, 0, true), ("speed", CharacteristicTypes.rotationSpeed, 0, true)]),
        blind("lblind", "Lounge blinds", "Lounge"), blind("bblind", "Bedroom blinds", "Bedroom"), lock("flock", "Front door", "Hall"), lock("block", "Back door", "Kitchen"), garage("gar", "Garage", "Outside"),
        device("alarm", "House alarm", "Hall", ServiceTypes.securitySystem, [("cur", CharacteristicTypes.securitySystemCurrentState, 3, false), ("tgt", CharacteristicTypes.securitySystemTargetState, 3, true)]),
        sensor("fds", "Front door sensor", "Hall", ServiceTypes.contactSensor, CharacteristicTypes.contactSensorState), sensor("ws", "Kitchen window", "Kitchen", ServiceTypes.contactSensor, CharacteristicTypes.contactSensorState),
        sensor("mot", "Landing motion", "Landing", ServiceTypes.motionSensor, CharacteristicTypes.motionDetected), sensor("lt", "Lounge temperature", "Lounge", ServiceTypes.temperatureSensor, CharacteristicTypes.currentTemperature),
        sensor("hu", "Bathroom humidity", "Bathroom", ServiceTypes.humiditySensor, CharacteristicTypes.currentRelativeHumidity), sensor("leak", "Boiler leak sensor", "Utility", ServiceTypes.leakSensor, CharacteristicTypes.leakDetected),
        .init(id: "btn", name: "Bedroom button", room: "Bedroom", type: button, characteristics: [c("btn.s", AutomationCharacteristicTypes.buttonPress, nil)])
    ], scenes: [.init(id: "bedtime", name: "Bedtime"), .init(id: "away", name: "Away mode"), .init(id: "film", name: "Film night"), .init(id: "sunday", name: "Lazy Sunday")],
       groups: [.init(name: "Downstairs lights", room: nil, devices: ["hob", "island", "sofa", "corner"])], canEdit: true, hub: .connected)

    /// What a big home looks like: lights that are switches, an air conditioner
    /// in every room that is three devices, cameras, and names that say little.
    static let villa = HomeAutomationData(devices: [
        light("counter", "Counter Lamp", "Kitchen"), light("small", "Small Counter Lamp", "Kitchen"), light("kouter", "Ceiling Outer", "Kitchen", isDimmable: false), light("kinner", "Ceiling Inner", "Kitchen", isDimmable: false),
        light("louter", "Ceiling Outer", "Living Room", isDimmable: false), light("dining", "Ceiling Dining", "Living Room", isDimmable: false), light("side", "Sidetable", "Living Room"), light("arc", "Living Room Arc Lamp", "Living Room", isDimmable: false),
        light("tlamp", "Kitchen Lamp", "Terrace", isDimmable: false), light("strip", "Hue lightstrip outdoor", "Office", hasColor: true), light("spots", "Office Spotlights", "Office", isDimmable: false),
        light("palml", "Palm Left", "Yard"), light("palmr", "Palm Right", "Yard"), light("tree1", "Tree 1", "Yard"), light("tree2", "Tree 2", "Yard"), light("streetl", "Street Left", "Yard", isDimmable: false), light("streetr", "Street Right", "Yard", isDimmable: false),
        device("garden", "Garden Lights", "Yard", ServiceTypes.switch, [("on", CharacteristicTypes.powerState, 0, true)]),
        device("open", "Open", "Gym", ServiceTypes.switch, [("on", CharacteristicTypes.powerState, 0, true)]), device("close", "Close", "Gym", ServiceTypes.switch, [("on", CharacteristicTypes.powerState, 0, true)]),
        device("pump", "Pool Pump", "Gym", ServiceTypes.switch, [("on", CharacteristicTypes.powerState, 0, true)]), device("hpump", "Pool Heatpump", "Gym", ServiceTypes.switch, [("on", CharacteristicTypes.powerState, 0, true)]),
        plug("water", "Acme Water Heater", "Kitchen"), plug("arcade", "Arcade", "Gym"),
        device("bheat", "Bathroom Heater", "Master Bedroom", ServiceTypes.heaterCooler, [("on", CharacteristicTypes.active, 0, true), ("heat", CharacteristicTypes.heatingThresholdTemperature, 20, true)]),
        climate("kac", "Kitchen AC", "Kitchen", mode: 1), climate("oac", "Office AC", "Office", mode: 1), climate("mac", "Master Bedroom AC", "Master Bedroom", mode: 1), climate("gac", "Left AC", "Guest Bedrooms", mode: 1),
        fan("kfan", "Kitchen AC Fan", "Kitchen"), fan("ofan", "Office AC Fan", "Office"), fan("indoor", "Office Indoor Fan", "Office", ServiceTypes.fan),
        device("kdry", "Kitchen Dehumidifier", "Kitchen", ServiceTypes.humidifierDehumidifier, [("on", CharacteristicTypes.active, 0, true)]), device("gdry", "Gym Dehumidifier", "Gym", ServiceTypes.humidifierDehumidifier, [("on", CharacteristicTypes.active, 0, true)]),
        blind("kb1", "Blind 1", "Kitchen"), blind("kb2", "Blind 2", "Kitchen"), blind("kdb", "Door Blind", "Kitchen"), blind("lb1", "Living Room Blind 1", "Living Room"), blind("lb2", "Living Room Blind 2", "Living Room"),
        blind("closet", "Closet Blind", "Master Bedroom"), blind("coverl", "Cover Left", "Terrace"), blind("coverr", "Cover Right", "Terrace"),
        lock("klock", "Kitchen Door", "Kitchen"), lock("olock", "Office Door", "Office"), garage("garage", "Garage", "Gym"), garage("gate", "Gate", "Yard"), garage("igate", "Inner Gate", "Yard"),
        sensor("ktemp", "Kitchen Temperature", "Kitchen", ServiceTypes.temperatureSensor, CharacteristicTypes.currentTemperature), sensor("motion", "Motion", "Hall", ServiceTypes.motionSensor, CharacteristicTypes.motionDetected),
        sensor("leak1", "Right Bedroom Water", "Guest Bedrooms", ServiceTypes.leakSensor, CharacteristicTypes.leakDetected), sensor("leak2", "Left Bathroom Water", "Guest Bedrooms", ServiceTypes.leakSensor, CharacteristicTypes.leakDetected),
        device("cam1", "Front Yard Cam", "Yard", "00000204-0000-1000-8000-0026BB765291", [("on", CharacteristicTypes.active, 1, true)]), device("cam2", "Pool Cam", "Living Room", "00000204-0000-1000-8000-0026BB765291", [("on", CharacteristicTypes.active, 1, true)]),
        .init(id: "bell", name: "Doorbell Cam Button", room: "Yard", type: button, characteristics: [c("bell.s", AutomationCharacteristicTypes.buttonPress, nil)])
    ], scenes: [.init(id: "locked", name: "Office Locked"), .init(id: "gates", name: "Open All Gates"), .init(id: "movie", name: "Movie Time"), .init(id: "indoor", name: "Indoor Evening")], groups: [
        .init(name: "Street Lights", room: "Yard", devices: ["streetl", "streetr"]), .init(name: "Kitchen Blinds", room: "Kitchen", devices: ["kb1", "kb2"]), .init(name: "Blinds", room: "Living Room", devices: ["lb1", "lb2"])
    ], canEdit: true, hub: .connected)

    static let lights = ["hall", "office", "living", "ceiling", "kitchen", "bed", "garden", "entrance"]
    static let plugs = ["fan", "coffee", "tv"]
    static let messyLights = ["l1", "l2", "l3", "hl", "hr", "strip"]
}
