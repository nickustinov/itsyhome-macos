//
//  DescribeSentences.swift
//  macOSBridgeTests
//
//  What people may say, and what should come of it
//

import Foundation
@testable import macOSBridge

/// The parts of an automation in short:
/// - T: what starts it, C: only if, A: what to do, D: weekdays (1 is Sunday),
///   x: only once, O: off after so many seconds
/// - ?: a doubt, alone or after the part it's about
enum DescribedCode {

    static func of(_ parts: [DescribedPart]) -> [String] {
        parts.flatMap(of).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private static func of(_ part: DescribedPart) -> [String] {
        let doubt = part.doubt.map { doubt -> String in
            if case .impossible(let topic) = doubt { return "?\(topic)" }
            return "?\(doubt)"
        } ?? ""
        switch part.content {
        case .trigger(let trigger)?: return ["T:\(of(trigger))\(doubt)"]
        case .condition(let condition)?: return ["C:\(of(condition))\(doubt)"]
        case .actions(let actions)?:
            return actions.map { action in
                switch action {
                case .scene(let id): return "A:scene.\(id)\(doubt)"
                case .set(let characteristic, let value): return "A:\(characteristic)=\(value.formatted())\(doubt)"
                }
            }
        case .days(let days, let once)?: return ["D:" + days.map(String.init).joined() + (once ? "x" : "")]
        case .turnOffAfter(let seconds)?: return ["O:\(seconds)"]
        case .removal?: return ["removal"]
        case nil: return [doubt]
        }
    }

    private static func of(_ trigger: HomeAutomation.Trigger) -> String {
        switch trigger {
        case .time(let time): return of(HomeAutomation.Moment.clock(time))
        case .sun(let event, let offset): return of(HomeAutomation.Moment.sun(event, offset: offset))
        case .people(let movement): return movement.rawValue
        case .device(let id, .becomes(let value)): return "\(id)=\(value.formatted())"
        case .device(let id, .within(let min, let max)): return id + (min.map { ">\($0.formatted())" } ?? "") + (max.map { "<\($0.formatted())" } ?? "")
        case .device(let id, .any): return id
        case .kept: return "kept"
        }
    }

    private static func of(_ moment: HomeAutomation.Moment) -> String {
        switch moment {
        case .clock(let time): return String(format: "%d:%02d", time.hour, time.minute)
        case .sun(let event, let offset): return event.rawValue + (offset == 0 ? "" : String(format: "%+d", offset))
        }
    }

    private static func of(_ condition: HomeAutomation.Condition) -> String {
        switch condition {
        case .all(let parts): return "(" + parts.map(of).joined(separator: "&") + ")"
        case .any(let parts): return "(" + parts.map(of).joined(separator: "|") + ")"
        case .time(let after, let before): return (after.map(of) ?? "") + ".." + (before.map(of) ?? "")
        case .people(let presence): return presence.rawValue
        case .device(let id, let comparison, let value):
            let signs: [HomeAutomation.Comparison: String] = [.equal: "=", .notEqual: "≠", .above: ">", .below: "<", .atLeast: "≥", .atMost: "≤"]
            return "\(id)\(signs[comparison] ?? "")\(value.formatted())"
        case .kept: return "kept"
        }
    }
}

enum DescribeSentences {

    typealias Group = (home: HomeAutomationData, sentences: [(sentence: String, code: String)])

    private static func all(_ devices: [String], _ setting: String) -> String {
        devices.map { "A:\($0).\(setting)" }.joined(separator: " ")
    }

    private static let lights = DescribeHomes.lights, plugs = DescribeHomes.plugs, messyLights = DescribeHomes.messyLights

    static let english: Group = (DescribeHomes.english, [
        ("When the front door opens after sunset, turn on the hall light for 5 minutes", "T:door.s=1 C:sunset.. A:hall.on=1 O:300"),
        ("When my Mac's microphone is on, turn the office light red", "T:mic.s=1 A:office.on=1 A:office.hue=0 A:office.sat=100"),
        ("Every weekday at 7, open the bedroom blinds if it's not raining", "T:7:00 D:23456 A:bblind.pos=100 ?weather"),
        ("If the bathroom humidity goes above 65%, turn on the fan and turn it off again after 20 minutes", "T:hum.s>65 A:fan.on=1 O:1200"),
        ("half an hour before sunset turn on the garden lights, but only if someone is home", "T:sunset-30 C:someoneHome A:garden.on=1"),
        ("When the last person leaves, turn everything off and lock the front door", "T:lastLeaves \(all(lights + plugs, "on=0")) A:lock.tgt=1"),
        ("When I get home between 6pm and 11pm set the living room lamp to 40% and the heating to 21 degrees", "T:iArrive C:18:00..23:00 A:living.on=1 A:living.bri=40 A:thermo.tgt=21"),
        ("When the front door or the kitchen window opens while nobody is home, turn on all lights", "T:door.s=1 T:kwin.s=1 C:nobodyHome \(all(lights, "on=1"))"),
        ("turn off the tv at midnight on sundays", "T:0:00 D:1 A:tv.on=0"),
        ("lock the door every night at 23:30", "T:23:30 A:lock.tgt=1"),
        ("when I'm on a call make the office light red and close the living room blinds", "T:mic.s=1 A:office.on=1 A:office.hue=0 A:office.sat=100 A:lblind.pos=0"),
        ("if there's a leak under the washing machine turn the entrance light blue", "T:leak.s=1 A:entrance.on=1?unsupported"),
        ("at sunrise on weekdays start the coffee machine, unless I'm away", "T:sunrise D:23456 C:iAmHome A:coffee.on=1"),
        ("double press of the button: movie night", "T:button.s=1 A:scene.movie"),
        ("when it gets colder than 18 in the bedroom, heat to 21", "T:temp.s<18 A:thermo.tgt=21"),
        ("when the garage door has been open for 10 minutes turn the hall light on", "T:garage.cur=0 A:hall.on=1 ?waiting"),
        ("at 10 in the evening close all blinds and dim the living room to 20 percent", "T:22:00 A:bblind.pos=0 A:lblind.pos=0 A:living.on=1 A:living.bri=20 A:ceiling.on=1 A:ceiling.bri=20"),
        ("turn on the hall light when there's movement in the hall and it's dark", "T:hmot.s=1 C:sunset..sunrise A:hall.on=1"),
        ("play some jazz when I come home", "T:iArrive ?entertainment"),
        ("order me a pizza when the doorbell rings", "?doorbell ?shopping"),
        ("turn off the bathroom fan 15 minutes after sunrise at weekends", "T:sunrise+15 D:17 A:fan.on=0"),
        ("set the heating to 17 when everybody has left", "T:lastLeaves A:thermo.tgt=17"),
        ("run good morning at 6:45 on monday, wednesday and friday", "T:6:45 D:246 A:scene.morning"),
        ("if the kitchen window is open and the bedroom temperature drops below 16, turn off the heating", "T:temp.s<16 C:kwin.s=1 A:thermo.mode=0"),
        ("turn the garden lights on at sunset and off at 11pm", "T:sunset A:garden.on=1 ?separate"),
        ("when the kids leave turn off the bedside lamp", "T:anyoneLeaves?guess A:bed.on=0"),
        ("switch on the coffee machine tomorrow at 6:30", "T:6:30 D:6x A:coffee.on=1"),
        ("if someone opens the garage at night, turn on the garden lights and the entrance light", "T:garage.cur=0 C:sunset..sunrise A:garden.on=1 A:entrance.on=1"),
        ("close the bedroom blinds when it's hotter than 26 in the bedroom", "T:temp.s>26 A:bblind.pos=0"),
        ("when the tv turns on, dim the ceiling light to 10%", "T:tv.on=1 A:ceiling.on=1 A:ceiling.bri=10"),
        ("every day at noon open the living room blinds halfway", "T:12:00 A:lblind.pos=50"),
        ("when motion stops in the hall, turn off the hall light", "T:hmot.s=0 A:hall.on=0"),
        ("unlock the front door when I arrive", "T:iArrive A:lock.tgt=0"),
        ("arm the alarm when everyone has left and disarm it when I come back", "T:lastLeaves ? ?"),
        ("when the alarm goes off turn on all the lights", "T:alarm.cur=4 \(all(lights, "on=1"))"),
        ("on saturdays and sundays at 9 am run good morning only if I'm home", "T:9:00 D:17 C:iAmHome A:scene.morning"),
        ("set the office light to warm white at 8 in the morning", "T:8:00 A:office.on=1 A:office.hue=30 A:office.sat=40"),
        ("turn off all lights except the hall light at 23:00", "T:23:00 \(all(lights.filter { $0 != "hall" }, "on=0"))"),
        ("when the front door is unlocked between 22:00 and 6:00 turn on the entrance light for 2 minutes", "T:lock.cur=0 C:22:00..6:00 A:entrance.on=1 O:120"),
        ("if it's dark and the front door opens, turn on the entrance light for half an hour", "T:door.s=1 C:sunset..sunrise A:entrance.on=1 O:1800"),
        ("Monday to Thursday at half past six in the evening turn on the kitchen light", "T:18:30 D:2345 A:kitchen.on=1"),
        ("send me a notification when the washing machine leaks", "T:leak.s=1 ?message"),
        ("turn on the fan if the bathroom is more humid than 70 percent and the window is closed", "T:hum.s>70 C:kwin.s=0 A:fan.on=1"),
        ("when the camera on my mac is in use, turn on the office light at 80%", "T:cam.s=1 A:office.on=1 A:office.bri=80"),
        ("movie night", "A:scene.movie"),
        ("turn on the kitchen light", "A:kitchen.on=1"),
        ("at 7", "T:7:00"),
        ("make the house cosy", "?"),
        ("what's the weather tomorrow", "D:6x ?"),
        ("unlock the front door for 5 minutes when I get home", "T:iArrive A:lock.tgt=0 ?waiting"),
        ("when the hall is empty for 10 minutes turn off the hall light", "? A:hall.on=0 ?waiting"),
        ("lights on in the hall when someone comes in through the front door", "T:door.s=1 A:hall.on=1"),
        ("i want the coffee machine to start at 6am on weekdays", "T:6:00 D:23456 A:coffee.on=1"),
        ("as soon as it gets dark switch on the garden lights", "T:sunset A:garden.on=1"),
        ("could you please turn off the heating whenever the kitchen window is open", "T:kwin.s=1 A:thermo.mode=0"),
        ("bathroom fan on for 15 min if humidity over 70", "T:hum.s>70 A:fan.on=1 O:900"),
        ("10 minutes before sunrise raise the bedroom blinds to 30%", "T:sunrise-10 A:bblind.pos=30"),
        ("when i start a video call turn on the office light and set it to 60%", "T:mic.s=1 A:office.on=1 A:office.bri=60"),
        ("if nobody's home after 11pm lock the front door", "T:lastLeaves C:23:00.. A:lock.tgt=1"),
        ("set the thermostat to 19 degrees at 10:30 pm", "T:22:30 A:thermo.tgt=19"),
        ("when the garage door closes turn off the garden lights", "T:garage.cur=1 A:garden.on=0"),
        ("turn on movie night every friday at 8pm", "T:20:00 D:6 A:scene.movie"),
        ("close everything and arm the alarm to away when the last person leaves", "T:lastLeaves A:garage.tgt=1 A:bblind.pos=0 A:lblind.pos=0 A:alarm.tgt=1"),
        ("when my wife gets home turn on the entrance light", "T:anyoneArrives?guess A:entrance.on=1"),
        ("water leak -> all lights red", "T:leak.s=1 \(all(lights, "on=1?unsupported")) A:office.hue=0?unsupported A:office.sat=100?unsupported A:living.hue=0?unsupported A:living.sat=100?unsupported"),
        ("turn the bedside lamp on at 6:50 but not at weekends", "T:6:50 D:23456 A:bed.on=1"),
        ("if the bedroom drops under 17 at night put the heating to 20", "T:temp.s<17 C:sunset..sunrise A:thermo.tgt=20"),
        ("when the tv is switched off at night turn off the living room lamp", "T:tv.on=0 C:sunset..sunrise A:living.on=0"),
        ("long press on the button turns all lights off", "T:button.s=2 \(all(lights, "on=0"))"),
        ("open the garage door when I arrive", "T:iArrive A:garage.tgt=0"),
        ("between sunset and 11pm turn on the hall light when the front door opens", "T:door.s=1 C:sunset..23:00 A:hall.on=1"),
        ("turn the living room lamp blue when the washing machine leaks", "T:leak.s=1 A:living.on=1 A:living.hue=240 A:living.sat=100"),
        ("every other day water the plants", "?"),
        ("set an alarm for 7", "?"),
        ("unlock the front door when the smoke alarm goes off", "? A:lock.tgt=0"),
        ("blinds down at noon if it is hotter than 25 in the bedroom", "T:12:00 C:temp.s>25 A:bblind.pos=0 A:lblind.pos=0"),
        ("Whenever I leave the house, turn off the coffee machine and lock up", "T:iLeave A:coffee.on=0 A:lock.tgt=1"),
        ("At a quarter past eight every weekday, turn off the kitchen light", "T:8:15 D:23456 A:kitchen.on=0"),
        ("If the washing machine starts leaking turn on the hall light and the kitchen light", "T:leak.s=1 A:hall.on=1 A:kitchen.on=1"),
        ("Bedside lamp off at midnight", "T:0:00 A:bed.on=0"),
        ("when someone opens the kitchen window turn the heating off", "T:kwin.s=1 A:thermo.mode=0"),
        ("Turn on the office light to 70% when I sit down at my Mac", "T:mic.s=1 A:office.on=1 A:office.bri=70"),
        ("when the bedroom gets warmer than 25 degrees after 10am close the bedroom blinds", "T:temp.s>25 C:10:00.. A:bblind.pos=0"),
        ("if the garage door is still open at 11pm, close it", "T:23:00 C:garage.cur=0 A:garage.tgt=1"),
        ("garden lights: sunset to midnight", "T:sunset?separate A:garden.on=1"),
        ("turn off the bathroom fan when the humidity drops below 50%", "T:hum.s<50 A:fan.on=0"),
        ("play evening scene at sunset only if somebody's home", "T:sunset C:someoneHome A:scene.evening"),
        ("switch the living room lamp to green when the front door is unlocked", "T:lock.cur=0 A:living.on=1 A:living.hue=120 A:living.sat=100")
    ])

    static let messy: Group = (DescribeHomes.messy, [
        ("turn on the kitchen light when the front door opens", "T:fd.s=1 A:l1.on=1"),
        ("when the front door unlocks turn on both hue play lights", "T:fdl.cur=0 A:hl.on=1 A:hr.on=1"),
        ("christmas tree on from sunset until 23:00", "T:sunset?separate A:plug.on=1"),
        ("turn on the christmas tree at sunset and turn it off after 6 hours", "T:sunset A:plug.on=1 O:21600"),
        ("if there's motion on the stairs at night turn on the led strip at 10% for one minute", "T:am.s=1 C:sunset..sunrise A:strip.on=1 A:strip.bri=10 O:60"),
        ("good night at 22:30 on school nights", "T:22:30 A:scene.night ?"),
        ("good night at 22:30 from sunday to thursday", "T:22:30 D:12345 A:scene.night"),
        ("lock the front door when I run good night", "? A:fdl.tgt=1"),
        ("if the smoke detector goes off turn on every light and unlock the front door", "T:smoke.s=1 \(all(messyLights, "on=1")) A:fdl.tgt=0"),
        ("AC to 22 when it's over 26 in the bedroom", "T:ac.cur>26 A:ac.cool=22"),
        ("turn the ac off when I leave", "T:iLeave A:ac.on=0"),
        ("turn off the ac if the balcony door is open", "T:bd.s=1 A:ac.on=0"),
        ("Towel heater on at 6:15 for 45 minutes, weekdays only", "T:6:15 D:23456 A:heater.on=1 O:2700"),
        ("open the gate when I get home", "T:iArrive A:gate.tgt=0"),
        ("when the gate opens after dark, kitchen light on", "T:gate.cur=0 C:sunset..sunrise A:l1.on=1"),
        ("dimmer switch long press → good night", "T:dimmer.s=2 A:scene.night"),
        ("shade up at sunrise, but not on saturday and sunday", "T:sunrise D:23456 A:shade.pos=100"),
        ("close the curtains and set hue play left to purple when the sun goes down", "T:sunset A:curtain.pos=0 A:hl.on=1 A:hl.hue=275 A:hl.sat=100"),
        ("nest to 17 at 11 pm", "T:23:00 A:nest.tgt=17"),
        ("when humidity on the balcony is above 80 percent close the shade", "T:weatherh.h>80 A:shade.pos=0"),
        ("if it drops below zero outside turn the nest to 21", "? A:nest.tgt=21"),
        ("bathroom light on when there is motion in the bathroom", "T:bm.s=1 A:l3.on=1"),
        ("bathroom light off when there's no more motion in the bathroom", "T:bm.s=0 A:l3.on=0"),
        ("everything off at 1am", "T:1:00 \(all(messyLights + ["plug", "heater", "ac"], "on=0"))"),
        ("dinner scene every day at 7:15pm", "T:19:15 A:scene.dinner"),
        ("turn the light on", "?ambiguous"),
        ("run leaving home when we all leave", "T:lastLeaves A:scene.leave"),
        ("when I'm in a meeting turn the led strip red", "T:mic.s=1 A:strip.on=1 A:strip.hue=0 A:strip.sat=100"),
        ("bedroom light to half at 9 in the evening", "T:21:00 A:l2.on=1 A:l2.bri=50"),
        ("the light in the bedroom should go on at 06:45 except on sundays", "T:6:45 D:234567 A:l2.on=1"),
        ("remind me to take out the trash on tuesday at 8", "T:8:00 D:3 ?message"),
        ("when the front door is left open for 5 minutes flash the lights", "T:fd.s=1 ?waiting ?")
    ])

    static let grouped: Group = (DescribeHomes.grouped, [
        ("when i turn off spotlights in the office, turn on office floor lamps", "T:spots.on=0 A:left.on=1 A:right.on=1"),
        ("turn off the kitchen spots at 23:00", "T:23:00 A:s1.on=0 A:s2.on=0 A:s3.on=0"),
        ("dim the office floor lamps to 30% at 10 pm", "T:22:00 A:left.on=1 A:left.bri=30 A:right.on=1 A:right.bri=30"),
        ("when the office floor lamps turn off, turn on the hall light", "T:left.on=0 T:right.on=0 A:hall.on=1"),
        ("at 11 pm, if the kitchen spots are on, turn on the hall light", "T:23:00 C:s1.on=1 C:s2.on=1 C:s3.on=1 A:hall.on=1"),
        ("at sunset turn on the hall light and the office floor lamps", "T:sunset A:hall.on=1 A:left.on=1 A:right.on=1"),
        ("turn the bathroom mirror on at 7", "T:7:00 A:b1.on=1 A:b2.on=1"),
        ("at 7 turn on the floor lamp in the bedroom", "T:7:00 A:bfloor.on=1"),
        ("at 7 turn on the floor lamp", "T:7:00 ?ambiguous"),
        ("at 7 turn on the floor lamps", "T:7:00 A:lfloor.on=1 A:bfloor.on=1"),
        ("at sunset turn on the hall floor lamps", "T:sunset A:lfloor.on=1?guess A:bfloor.on=1?guess"),
        ("at sunset turn on the desk lamp in the office", "T:sunset A:desk.on=1"),
        ("run office at 8", "T:8:00 A:scene.office")
    ])

    static let german: Group = (DescribeHomes.german, [
        ("Wenn das Mikrofon an meinem Mac an ist, schalte das Bürolicht auf Rot", "T:mic.s=1 A:office.on=1 A:office.hue=0 A:office.sat=100"),
        ("Wenn die Haustür oder das Küchenfenster nachts aufgeht, mach das Flurlicht für 10 Minuten an", "T:door.s=1 T:kwin.s=1 C:sunset..sunrise A:hall.on=1 O:600"),
        ("Montag bis Freitag um halb sieben Rollo im Schlafzimmer hochfahren", "T:6:30 D:23456 A:bblind.pos=100"),
        ("Wenn der letzte geht, alles aus und abschließen", "T:lastLeaves \(all(lights + plugs, "on=0")) A:lock.tgt=1"),
        ("Schalte die Gartenbeleuchtung bei Sonnenuntergang ein, aber nur wenn jemand zu Hause ist", "T:sunset C:someoneHome A:garden.on=1"),
        ("Wenn es im Schlafzimmer kälter als 17 Grad wird, stell die Heizung auf 20", "T:temp.s<17 A:thermo.tgt=20"),
        ("Um 23 Uhr alle Lichter aus", "T:23:00 \(all(lights, "on=0"))"),
        ("Sobald ich nach Hause komme, öffne das Garagentor", "T:iArrive A:garage.tgt=0"),
        ("Jeden Abend um zehn die Haustür abschließen", "T:22:00 A:lock.tgt=1"),
        ("Wenn ich telefoniere, Bürolicht rot", "T:mic.s=1 A:office.on=1 A:office.hue=0 A:office.sat=100"),
        ("Kaffeemaschine werktags um 6:15 einschalten", "T:6:15 D:23456 A:coffee.on=1"),
        ("Bei Bewegung in der Garage das Flurlicht für zwei Minuten anmachen", "T:gmot.s=1 A:hall.on=1 O:120"),
        ("Wenn niemand zu Hause ist und das Küchenfenster geöffnet wird, alle Lichter an", "T:kwin.s=1 C:nobodyHome \(all(lights, "on=1"))"),
        ("Eine Stunde nach Sonnenuntergang Rollo im Wohnzimmer runter", "T:sunset+60 A:lblind.pos=0"),
        ("Wenn ich das Haus verlasse, schalte die Kaffeemaschine aus", "T:iLeave A:coffee.on=0"),
        ("Mach das Küchenlicht um Viertel nach sieben an", "T:7:15 A:kitchen.on=1"),
        ("Wenn die Luftfeuchtigkeit im Bad über 70 Prozent steigt, Badlüfter für 20 Minuten an", "T:hum.s>70 A:fan.on=1 O:1200"),
        ("Samstags und sonntags um neun das Rollo im Wohnzimmer hoch", "T:9:00 D:17 A:lblind.pos=100")
    ])

    static let spanish: Group = (DescribeHomes.spanish, [
        ("Cuando se abra la puerta del garaje y no haya nadie en casa, enciende la luz de la entrada", "T:garage.cur=0 C:nobodyHome A:entrance.on=1"),
        ("A las diez de la noche baja las persianas del salón", "T:22:00 A:lblind.pos=0"),
        ("Enciende las luces del jardín media hora después del atardecer los fines de semana", "T:sunset+30 D:17 A:garden.on=1"),
        ("Si hay movimiento en el pasillo por la noche, enciende la luz del pasillo durante 3 minutos", "T:hmot.s=1 C:sunset..sunrise A:hall.on=1 O:180"),
        ("Apaga la calefacción cuando se abra la ventana de la cocina", "T:kwin.s=1 A:thermo.mode=0"),
        ("Cierra la puerta del garaje a las 11 de la noche", "T:23:00 A:garage.tgt=1"),
        ("Cuando llegue a casa pon la calefacción a 21 grados", "T:iArrive A:thermo.tgt=21"),
        ("De lunes a viernes a las siete y media enciende la cafetera", "T:7:30 D:23456 A:coffee.on=1"),
        ("Si la humedad del baño supera el 65% enciende el extractor", "T:hum.s>65 A:fan.on=1"),
        ("Cuando salga de casa apaga todas las luces", "T:iLeave \(all(lights, "on=0"))"),
        ("Enciende la luz del despacho al 50% a las 8 de la mañana", "T:8:00 A:office.on=1 A:office.bri=50"),
        ("Si se abre la ventana de la cocina de noche, enciende la luz del pasillo", "T:kwin.s=1 C:sunset..sunrise A:hall.on=1")
    ])

    static let french: Group = (DescribeHomes.french, [
        ("Si la température de la chambre descend sous 18 degrés, mets le chauffage à 21", "T:temp.s<18 A:thermo.tgt=21"),
        ("Éteins toutes les lumières quand tout le monde est parti", "T:lastLeaves \(all(lights, "on=0"))"),
        ("Tous les jours à 7h30 ouvre les volets de la chambre", "T:7:30 A:bblind.pos=100"),
        ("Quand la porte d’entrée s’ouvre après 22 heures, allume la lumière du couloir pendant 5 minutes", "T:door.s=1 C:22:00.. A:hall.on=1 O:300"),
        ("Verrouille la serrure à minuit", "T:0:00 A:lock.tgt=1"),
        ("Quand je pars, éteins tout", "T:iLeave \(all(lights+plugs, "on=0"))"),
        ("Ferme les volets du salon une heure après le coucher du soleil", "T:sunset+60 A:lblind.pos=0"),
        ("Si ça bouge dans le garage la nuit, allume l’éclairage du jardin", "T:gmot.s=1 C:sunset..sunrise A:garden.on=1"),
        ("En semaine à 6h45 lance la machine à café", "T:6:45 D:23456 A:coffee.on=1"),
        ("Quand j’arrive à la maison, allume la lumière de l’entrée", "T:iArrive A:entrance.on=1"),
        ("Allume la lampe du salon en rouge à 20h", "T:20:00 A:living.on=1 A:living.hue=0 A:living.sat=100"),
        ("Le week-end, ouvre les volets du salon à 9 heures et demie", "T:9:30 D:17 A:lblind.pos=100")
    ])

    static let italian: Group = (DescribeHomes.italian, [
        ("Quando esce l’ultima persona, spegni tutte le luci", "T:lastLeaves \(all(lights, "on=0"))"),
        ("Alle sette e mezza di mattina apri le tapparelle della camera", "T:7:30 A:bblind.pos=100"),
        ("Se la porta d’ingresso si apre di notte, accendi la luce del corridoio per 5 minuti", "T:door.s=1 C:sunset..sunrise A:hall.on=1 O:300"),
        ("Accendi la macchina del caffè nei giorni feriali alle 6:45", "T:6:45 D:23456 A:coffee.on=1"),
        ("Quando torno a casa accendi la luce dell’ingresso", "T:iArrive A:entrance.on=1"),
        ("Ogni sera alle 23 spegni tutte le luci", "T:23:00 \(all(lights, "on=0"))"),
        ("Se la temperatura in camera scende sotto i 18 gradi metti il riscaldamento a 21", "T:temp.s<18 A:thermo.tgt=21"),
        ("Quando esco di casa spegni tutto", "T:iLeave \(all(lights+plugs, "on=0"))"),
        ("Accendi la luce della cucina all’alba", "T:sunrise A:kitchen.on=1"),
        ("Se si apre la finestra della cucina spegni il riscaldamento", "T:kwin.s=1 A:thermo.mode=0")
    ])

    static let portuguese: Group = (DescribeHomes.portuguese, [
        ("Quando eu chegar em casa, acenda a luz da entrada", "T:iArrive A:entrance.on=1"),
        ("Às 22h feche as persianas da sala", "T:22:00 A:lblind.pos=0"),
        ("Se a umidade do banheiro passar de 70%, ligue o exaustor do banheiro por 15 minutos", "T:hum.s>70 A:fan.on=1 O:900"),
        ("Acenda as luzes do jardim ao pôr do sol se não houver ninguém em casa", "T:sunset C:nobodyHome A:garden.on=1"),
        ("Todo dia às 6h30 ligue a cafeteira", "T:6:30 A:coffee.on=1"),
        ("Quando a porta da frente abrir à noite, acenda a luz do corredor por 2 minutos", "T:door.s=1 C:sunset..sunrise A:hall.on=1 O:120"),
        ("Desligue tudo quando todos saírem", "T:lastLeaves \(all(lights+plugs, "on=0"))"),
        ("Quando eu sair de casa, apague todas as luzes", "T:iLeave \(all(lights, "on=0"))"),
        ("Abra as persianas do quarto às 8 da manhã nos fins de semana", "T:8:00 D:17 A:bblind.pos=100")
    ])

    static let japanese: Group = (DescribeHomes.japanese, [
        ("毎朝7時に寝室のブラインドを開けて", "T:7:00 A:bblind.pos=100"),
        ("玄関ドアが開いたら廊下の電気を5分間つけて", "T:door.s=1 A:hall.on=1 O:300"),
        ("日没の30分前に庭の照明をつけて、ただし誰か家にいるときだけ", "T:sunset-30 C:someoneHome A:garden.on=1"),
        ("全員が出かけたら全部の電気を消して", "T:lastLeaves \(all(lights, "on=0"))"),
        ("平日の午後10時半にリビングのランプを20%にして", "T:22:30 D:23456 A:living.on=1 A:living.bri=20"),
        ("帰宅したら玄関の電気をつけて", "T:iArrive A:entrance.on=1"),
        ("浴室の湿度が70%を超えたら換気扇を20分つけて", "T:hum.s>70 A:fan.on=1 O:1200"),
        ("夜11時に玄関の鍵をかけて", "T:23:00 A:lock.tgt=1"),
        ("土日は朝9時にリビングのブラインドを開けて", "T:9:00 D:17 A:lblind.pos=100"),
        ("外出したら全部の電気を消して", "T:iLeave \(all(lights, "on=0"))"),
        ("寝室の温度が18度を下回ったら暖房を21度にして", "T:temp.s<18 A:thermo.tgt=21"),
        ("日の出の10分後に寝室のブラインドを開けて", "T:sunrise+10 A:bblind.pos=100")
    ])

    static let korean: Group = (DescribeHomes.korean, [
        ("현관문이 열리면 복도 조명을 5분 동안 켜 줘", "T:door.s=1 A:hall.on=1 O:300"),
        ("매일 아침 7시에 침실 블라인드를 열어 줘", "T:7:00 A:bblind.pos=100"),
        ("밤 11시에 모든 조명을 꺼 줘", "T:23:00 \(all(lights, "on=0"))"),
        ("일몰 30분 전에 정원 조명을 켜 줘", "T:sunset-30 A:garden.on=1"),
        ("집에 도착하면 현관 조명을 켜 줘", "T:iArrive A:entrance.on=1"),
        ("욕실 습도가 70%를 넘으면 환풍기를 켜 줘", "T:hum.s>70 A:fan.on=1"),
        ("평일 오전 6시 반에 커피 머신을 켜 줘", "T:6:30 D:23456 A:coffee.on=1"),
        ("내가 외출하면 모든 조명을 꺼 줘", "T:iLeave \(all(lights, "on=0"))"),
        ("침실 온도가 18도 아래로 떨어지면 난방을 21도로 맞춰 줘", "T:temp.s<18 A:thermo.tgt=21")
    ])

    static let chinese: Group = (DescribeHomes.chinese, [
        ("前门打开时，把走廊灯打开5分钟", "T:door.s=1 A:hall.on=1 O:300"),
        ("工作日早上7点打开卧室窗帘", "T:7:00 D:23456 A:bblind.pos=100"),
        ("晚上11点关闭所有灯", "T:23:00 \(all(lights, "on=0"))"),
        ("所有人离开后锁上门锁", "T:lastLeaves A:lock.tgt=1"),
        ("卧室温度低于18度时把暖气调到21度", "T:temp.s<18 A:thermo.tgt=21"),
        ("我回家时打开玄关灯", "T:iArrive A:entrance.on=1"),
        ("浴室湿度超过70%时打开排气扇15分钟", "T:hum.s>70 A:fan.on=1 O:900"),
        ("日落前半小时打开花园灯", "T:sunset-30 A:garden.on=1"),
        ("周末早上9点打开客厅窗帘", "T:9:00 D:17 A:lblind.pos=100"),
        ("我离开家时关闭所有灯", "T:iLeave \(all(lights, "on=0"))"),
        ("厨房窗户打开时关闭暖气", "T:kwin.s=1 A:thermo.mode=0"),
        ("每天晚上10点锁上门锁", "T:22:00 A:lock.tgt=1")
    ])

    static let all = [english, messy, grouped, german, spanish, french, italian, portuguese, japanese, korean, chinese]
}
