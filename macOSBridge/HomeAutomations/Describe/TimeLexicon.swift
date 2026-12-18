//
//  TimeLexicon.swift
//  macOSBridge
//
//  How people say times in the languages that Apple's on-device model knows:
//  English, German, Spanish, French, Italian, Portuguese, Japanese, Korean and
//  both kinds of Chinese
//

import Foundation

/// Folded: lower case, without accents. All languages at once, so the language
/// of a sentence doesn't have to be guessed.
enum TimeLexicon {

    // MARK: - Numbers

    /// "seven", "fünfundvierzig", "二十五"
    static let numbers: [String: Int] = {
        var numbers: [String: Int] = [:]
        for language in ["en", "de", "es", "fr", "it", "pt-BR", "ja", "ko"] {
            let formatter = NumberFormatter()
            formatter.locale = Locale(identifier: language)
            formatter.numberStyle = .spellOut
            for number in 1...59 {
                guard let word = formatter.string(from: number as NSNumber) else { continue }
                numbers[SentenceText.fold(word.replacingOccurrences(of: "\u{AD}", with: ""))] = number
            }
        }
        let more = ["两": 2, "兩": 2, "한": 1, "두": 2, "세": 3, "네": 4, "다섯": 5, "여섯": 6, "일곱": 7, "여덟": 8, "아홉": 9, "열": 10, "열한": 11, "열두": 12, "dreissig": 30, "zwo": 2, "fuenf": 5, "zwoelf": 12, "duas": 2]
        return numbers.merging(more) { $1 }
    }()

    /// "eleven" in Spanish is an English word too, so it needs its article.
    private static func words(_ isIncluded: (String) -> Bool) -> String {
        numbers.keys.filter(isIncluded)
            .sorted { $0.count > $1.count }
            .map { $0 == "once" ? "(?<=las )once" : $0.replacingOccurrences(of: "[ -]", with: "[ -]?", options: .regularExpression) }
            .joined(separator: "|")
    }

    private static let digits = "\\d{1,4}(?:[.,]\\d{1,2})?"
    static let number = "(?:\(digits)|\(words { _ in true }))"
    static let latinNumber = "(?:\(digits)|\(words { $0.utf8.count == $0.count && !["one", "un", "uno", "um", "once"].contains($0) }))"
    private static func number(_ name: String) -> String { "(?<\(name)>\(number))" }

    static func value(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".")) ?? (numbers[text] ?? numbers[text.replacingOccurrences(of: " ", with: "-")]).map(Double.init)
    }

    // MARK: - Lengths of time

    static let units: [(seconds: Int, words: String)] = [
        (1, "seconds?|secs?|sekunden?|segundos?|secondes?|second[oi]|秒(?:間|钟|鐘)?|초"),
        (60, "minutes?|mins?|minuten?|minutos?|minut[oi]|分(?:間|钟|鐘)?|분"),
        (3600, "hours?|hrs?|stunden?|std|horas?|heures?|or[ae]|時間|(?:个|個)?小[时時]|시간"),
        (86400, "days?|tage?n?|dias?|jours?|giorn[oi]|日間|天|일(?= ?(?:동안|간|후|뒤))")
    ]

    /// Whole phrases, the longer ones first.
    static let lengths: [(seconds: Int, pattern: SentencePattern)] = [
        (5400, .init("(?:an?|one|1) hour and a half|anderthalb stunden|eineinhalb stunden|(?:una|1) hora y media|(?:une|1) heure et demie|un'? ?ora e mezz[ao]|(?:uma|1) hora e meia|[1一]時間半|[1一](?:个|個)半小[时時]|한 ?시간 ?반")),
        (1800, .init("half an? hour|half-hour|(?:eine )?halben? stunde|media hora|(?:une )?demi-?heure|mezz'?ora|meia hora|半時間|半(?:个|個)?小[时時]|반 ?시간")),
        (900, .init("(?:a )?quarter of an hour|(?:eine )?viertelstunde|(?:un )?cuarto de hora|(?:un )?quart d'heure|(?:un )?quarto d'ora|(?:um )?quarto de hora"))
    ]

    static let length = SentencePattern(
        "(?:\(number("n"))|(?<one>an?|eine[rn]?|ein|un[ae']?|uma?)) ?(?:"
            + units.enumerated().map { "(?<u\($0.offset)>\($0.element.words))" }.joined(separator: "|") + ")"
    )
    static let halfMore = SentencePattern(after: "and a half|y media|et demie?|e mezz[ao]|e meia|半|반")
    static let and = SentencePattern(after: "(?:and|und|y|et|e|,) ")

    static let beforeLength = SentencePattern(before: "for|during|fur|lang|durante|por|pendant|pour|per|within")
    static let afterLength = SentencePattern(after: "lang|long|だけ|間|동안|간")
    /// Until something happens, and not for how long: "in an hour".
    static let beforeDelay = SentencePattern(before: "after|in|nach|despues de|en|dentro de|apres|au bout de|dans|dopo|tra|fra|depois de|em|daqui a")
    static let afterDelay = SentencePattern(after: "[后後]に?|之[后後]|뒤에?|후에?|later|from now|spater|despues|plus tard|mas tarde|dopo|depois")
    /// "for more than": how long something has been so.
    static let atLeast = SentencePattern(before: "(?:for )?(?:more than|longer than|at least|over)|(?:fur )?(?:mehr als|langer als|mindestens)|(?:durante )?(?:mas de|al menos)|(?:pendant )?(?:plus de|au moins)|(?:per )?(?:piu di|almeno)|(?:por )?(?:mais de|pelo menos)|超过|超過|至少")

    // MARK: - The sun

    static let sunrise = SentencePattern("해 ?(?:가 )?뜨기|(?:it )?(?:gets|becomes) light|(?:es )?hell wird|clarear|明るくな\\w{2}|天亮|밝아지면|(?:the )?sunrise|(?:the )?sun ?(?:rises|comes up|is up)|dawn|sonnenaufgang|(?:die )?sonne aufgeht|amanecer|amanezca|salida del sol|(?:le )?lever d[ue] soleil|soleil se leve|aube|alba|sorgere del sole|sorge il sole|nascer do sol|amanhecer|日の出|夜明け|日出|일출|해 ?뜰 ?때|해가 뜨면|해 ?(?:가 )?(?:뜬|뜨고)(?![가-힣])")
    static let sunset = SentencePattern("해 ?(?:가 )?지기|(?:it )?(?:gets|becomes|is getting) dark|(?:es )?dunkel wird|oscurezca|oscurece|fa buio|escurecer|暗くな\\w{2}|天黑(?:时|時)|어두워지면|(?:the )?sunset|(?:the )?sun ?(?:sets|goes down|is down)|sundown|dusk|sonnenuntergang|(?:die )?sonne untergeht|atardecer|anochecer|anochezca|puesta de(?:l)? sol|(?:le )?coucher d[ue] soleil|soleil se couche|tramonto|tramonta il sole|por do sol|anoitecer|日没|日の入り|日暮れ|日落|일몰|해 ?질 ?때|해가 지면|해 ?(?:가 )?(?:진|지고)(?![가-힣])")

    /// Between a length and the sun: "30 minutes before sunset".
    static let beforeGap = SentencePattern("\\s*(?:before|vor|antes d[aeo](?:l| la)?|avant|prima d(?:el|ella|ell'|i))(?: the| dem| der| le?| la| il)?\\s*", isWhole: false)
    static let afterGap = SentencePattern("\\s*(?:after|past|nach|despues d[aeo](?:l| la)?|apres|dopo|depois d[aeo])(?: the| dem| der| le?| la| il?| l')?\\s*", isWhole: false)
    /// Between the sun and a length in Chinese and Korean: "日落前半小时".
    static let beforeMiddle = SentencePattern("\\s*(?:前|之前|전)\\s*", isWhole: false)
    static let afterMiddle = SentencePattern("\\s*(?:后|後|之后|之後|후)\\s*", isWhole: false)
    /// Between the sun and a length, and after it: "日没の30分前".
    static let ofGap = SentencePattern("\\s*の?\\s*", isWhole: false)
    static let earlier = SentencePattern(after: "前に?|전에?")
    static let later = SentencePattern(after: "[后後]に?|过后|후에?|뒤에?")

    // MARK: - Clock times

    static let noon = SentencePattern("noon|midday|mittags?|mediodia|(?<!apres[- ])midi|mezzogiorno|meio-?dia|正午|정오|中午(?![0-9一二三十两兩])")
    static let midnight = SentencePattern("midnight|mitternacht|medianoche|minuit|mezzanotte|meia-?noite|真夜中|자정|午夜|半夜(?![0-9一二三十两兩])")

    private static let hour = number("h"), minute = number("m")
    /// Dictation writes "a m" too.
    private static let half = "(?<half>a\\.? ?m\\b\\.?|p\\.? ?m\\b\\.?)"
    private static let dayHalf = "(?:\\s*\(half))?"
    /// "forty five", not the 6 of "5 to 6".
    private static let minutes = "(?<m>[0-5]\\d|\(words { (10...59).contains(numbers[$0] ?? 0) && $0.utf8.count == $0.count }))"
    private static let notAUnit = "(?! ?(?:%|°|percent|per cent|prozent|por ciento|pour cent|per cento|por cento|degrees?|grad|grados?|degres?|gradi|graus?|k\\b|[.,:]?\\d|\(units.map(\.words).joined(separator: "|"))))"

    /// How a time can be written; the first that fits a place wins.
    static let clocks: [SentencePattern] = [
        .init("(?:(?<![毎每])(?<part>午前|午後|朝|夜|夕方|深夜|上午|下午|早上|晚上|凌晨|中午|半夜|오전|오후|아침|저녁|밤|새벽)(?:の|에)? ?)?\(hour) ?(?:時|时|點|点|시)(?!間|间|간)(?:(?<thirty> ?(?:半|반))|(?<quarter>一刻)|(?<threeQuarters>三刻)| ?\(minute)(?: ?(?:分|분)(?!間|钟|鐘|간)|(?![0-9十] ?|\\s?(?:分|분|秒|초|个|個|度|도|%|％|時|时|시|天|日|小))))?"),        // "half past midnight"
        .init("half past (?:(?<midnight>midnight)|(?<noon>noon|midday))(?<thirty>)"),
        .init("(?:a )?quarter past (?:(?<midnight>midnight)|(?<noon>noon|midday))(?<quarter>)"),
        .init("(?:a )?quarter to (?:(?<midnight>midnight)|(?<noon>noon|midday))(?<toQuarter>)"),
        .init("(?:(?<midnight>medianoche|minuit|mezzanotte|meia-?noite)|(?<noon>mediodia|midi|mezzogiorno|meio-?dia)) (?:y|et|e) (?:(?<thirty>media|demie?|mezz[ao]|meia)|(?<quarter>cuarto|(?:un )?quart|un quarto))"),
        // "at ten to seven", "20 minutes past 8", but not "from 5 to 6"
        .init("(?<=\\b(?:at|around|about|by|um|gegen|kurz) )(?<n>\(number)) (?:(?<to>to|before|vor)|past|after|nach) \(hour)(?:\\s*o'? ?clock| uhr|\(dayHalf))\(notAUnit)"),
        .init("(?<n>\(number)) (?:minutes?|mins?|minuten) (?:(?<to>to|before|vor)|past|after|nach) \(hour)(?:\\s*o'? ?clock| uhr|\(dayHalf))\(notAUnit)"),
        .init("(?<=\\b(?:a las|las|as|alle|ore) )\(hour) (?<to>menos|meno) (?<n>\(number))\(notAUnit)"),
        .init("\(hour) heures? (?<to>moins) (?<n>\(number))\(notAUnit)"),
        .init("(?<h>\\d{1,2}) (?<m>[0-5]\\d)\\s*\(half)"),
        .init("\(hour) \(minutes)\\s*\(half)"),
        .init("(?<h>[01]\\d|2[0-3])(?<m>[0-5]\\d)(?: ?(?:hours|hrs|uhr|h))?\(notAUnit)(?! ?lux)"),
        .init("(?<h>\\d{1,2}):(?<m>\\d{2})\(dayHalf)(?: uhr)?"),
        .init("(?<h>\\d{1,2})\\.(?<m>\\d{2})(?: uhr|\\s*(?<half>[ap]\\.?m\\b\\.?))"),
        .init("(?<h>\\d{1,2}) ?h ?(?<m>\\d{2})?"),
        .init("\(hour)\\s*\(half)"),
        .init("\(hour) ?o'? ?clock"),
        // "half six" is half past six
        .init("half (?:past )?\(hour)(?<thirty>)\(dayHalf)\(notAUnit)"),
        .init("(?:a )?quarter past \(hour)(?<quarter>)\(dayHalf)"),
        .init("(?:a )?quarter to \(hour)(?<toQuarter>)\(dayHalf)"),
        .init("halb \(hour)(?<toThirty>)(?: uhr)?"),
        .init("viertel nach \(hour)(?<quarter>)(?: uhr)?"),
        .init("viertel vor \(hour)(?<toQuarter>)(?: uhr)?"),
        .init("\(hour) uhr(?: \(minute)\(notAUnit))?"),
        .init("(?<=\\blas? )\(hour)(?:(?<thirty> y media)|(?<quarter> y cuarto)|(?<toQuarter> menos cuarto)| y \(minute))?(?: horas)?\(notAUnit)"),
        .init("(?<=\\b(?:as|das|pelas) )\(hour)(?:(?<thirty> e meia)|(?<quarter> e quinze)| e \(minute))?(?: horas)?\(notAUnit)"),
        .init("(?<=\\b(?:a|vers|des|avant|entre|et|jusqu'a) )\(hour) heures?(?:(?<thirty> et demie)|(?<quarter> et quart)|(?<toQuarter> moins le quart)| \(minute))?\(notAUnit)"),
        .init("(?<=\\bapres )(?<h>1[3-9]|2[0-4]) heures?(?: \(minute))?"),
        .init("(?<=\\b(?:alle|dopo le|prima delle|dalle|all'|dall'|ore|tra le|fra le|e le) ?)\(hour)(?:(?<thirty> e mezz[ao])|(?<quarter> e un quarto)|(?<toQuarter> meno un quarto)| e \(minute))?\(notAUnit)"),
        .init("(?<=\\b(?:at|by|um|gegen)(?: (?:uh|uhm|um|er|erm|ah|like|about|around|say|exactly|ungefahr|circa|etwa))? )\(hour)(?: \(minutes)\(notAUnit))?\(notAUnit)"),
        // "10 in the morning", not "under 17 at night"
        .init("(?<!under |over |below |above |than )\(hour)(?<twelve>)(?= (?:in the (?:morning|afternoon|evening)|at night|tonight))"),
        .init("(?<=\\b(?:before|after|until|till|til) )\(hour)\(dayHalf)\(notAUnit)")
    ]

    /// "at seven no eight": what comes after is meant.
    static let correction = "(?:no,? wait|wait,? no|no|sorry|i mean|i meant|actually|make that|or rather|rather|scratch that|nein|quatsch|ich meine|perdon|digo|mejor dicho|non|pardon|je veux dire|anzi|cioe|scusa|nao|quer dizer|desculpa)"
    static let corrected = SentencePattern(after: "[,.]?\\s*\(correction)(?:[, ]+(?:sorry|i mean|actually|make (?:it|that)|wait))*[, ]+(?:at |um |a las |a |alle |as )?")
    static let anyHour = SentencePattern("\(hour)(?:[: ]\(minutes))?(?:\\s*\(half))?\(notAUnit)")
    /// Said of things, not of times.
    static let correctsThings = SentencePattern("(?:sorry|no wait|i mean|i meant|scratch that|not that|quatsch|ich meine|mejor dicho|je veux dire|anzi|cioe|quer dizer)")

    private static let hourWord = "(?: ?(?:h|uhr|o'? ?clock|heures?|horas?|ore))"
    /// "between 9 and 17", where only the last number may say it's a time.
    static let bareWindow = SentencePattern(
        "(?:(?<between>between|zwischen|entre|tra|fra)|from|von|de|dalle|das)(?: (?:las?|le|as|the))? (?<a>\(number))\(hourWord)? (?:and|to|until|till?|und|bis|y|et|e|a|alle)(?: (?:las?|le|as))? (?<b>\(number))(?:(?<says>\(hourWord))|\(dayHalf))\(notAUnit)"
    )

    static let evening = SentencePattern("evenings?|tonight|(?:go(?:es)?|going) to bed|bed ?time|dinner|supper|ins bett|abends?|(?:la|cada|esta) tarde|soir(?:ee)?|ser[ae]|a tarde|夜|夕方|晩|晚上|傍晚|저녁|밤")
    static let afternoon = SentencePattern("afternoons?|nachmittags?|tardes?|apres-?midi|pomeriggio|午後|下午|오후")
    static let night = SentencePattern("nights?|nachts?|noches?|nuit|notte|noites?|深夜|夜里")
    static let morning = SentencePattern("mornings?|morgens?|fruh|manana|matin|mattin[ao]|manha|午前|朝|早上|上午|오전|아침|凌晨|새벽")

    /// Taken away with a time, right before and after it.
    static let dayPart = SentencePattern(after: "(?:in the |at |am |in der |de la |por la |du |de l'|de |di |del |della |d[ao] |a )?(?:morning|evening|afternoon|night|morgens?|abends?|nachmittags?|nachts?|nacht|fruh|manana|tarde|noche|matin|soir|apres-?midi|nuit|mattin[ao]|sera|notte|pomeriggio|manha|noite)(?![a-z])")

    // MARK: - Around a moment

    private static let article = "(?: ?(?:the|dem|den|der|das|die|las?|el|il|lo|le|l'|o|a|os|as))?"

    static let at = SentencePattern(before: "(?:at|around|about|um|gegen|bei|zum|beim|a|au|al|alle|all'|as|ao|pelas|vers|alla|ore|when|wenn|cuando|quand|quando|if)\(article)")
    static let atRight = SentencePattern(after: "になったら|になると|ちょうど|ごろ|頃|に|の時|[时時](?![间間候])|时候|的时候|的時候|整|가 되면|이 되면|에")
    static let after = SentencePattern(before: "(?:after|past|since|from|nach|ab|seit|despues de|a partir de|desde|apres|des|a partir d[aeo]s?|dopo|dalle|dal|depois d[aeo]s?)\(article)")
    static let afterRight = SentencePattern(after: "以降に?|以[后後]に?|之[后後]|[后後]に?|を過ぎたら|から|이후에?|후에?|지나서|지나면|부터|나서|나면")
    /// "until 11" ends something, "by 11" it has to be done.
    static let until = SentencePattern("until|till?|bis|hasta|jusqu'\\w*|fino|ate|まで\\w*|까지")
    static let by = SentencePattern("by|spatestens")
    static let before = SentencePattern(before: "(?:before|until|till?|by|vor|bis|antes d[aeo]s?|antes del|hasta|avant|jusqu'au?|prima d(?:el|elle|ella|ell'|i)|fino a(?:l|lle)?|ate)\(article)")
    static let beforeRight = SentencePattern(after: "までに?|以前に?|之前|前に?|より前に?|전에?|까지|이전에?")
    static let from = SentencePattern(before: "(?:between|from|zwischen|von|entre|de|desde|tra|fra|dalle|dal|das?|从|從)\(article)")
    static let to = SentencePattern("\\s*(?:and|und|y|et|e|to|till?|until|bis|a|ao?s?|alle?|al|jusqu'au?|hasta|ate|-|–|—|~|〜|から|到|至|부터|에서)\(article)\\s*", isWhole: false)
    /// Right of the second: "23時まで", "到6点之间".
    static let toRight = SentencePattern(after: "までの?間?に?|の間に?|之[间間]|[间間]|까지|사이에?")

    // MARK: - Parts of the day

    static let dark = SentencePattern("(?:only )?(?:at |during the |in the |over)night|after dark|in the dark|(?:(?:when|while|if|and) )?(?:it's|it is|its) dark|nachts|in der nacht|(?:wenn |und )?es (?:schon |bereits |draussen ){0,2}dunkel ist|(?:de|por la|en la) noche|(?:cuando |y )?(?:ya )?est[ae] oscuro|(?:pendant )?la nuit|(?:quand |et qu')?il fait (?:nuit|sombre)|(?:di|durante la) notte|(?:quando )?(?:e|fa) buio|(?:a|de|durante a) noite|(?:quando )?(?:esta|estiver|estiver) escuro|夜間|夜に?(?:は|だけ)?|(?:外が)?暗い(?:とき|時|間)?に?(?:は|だけ)?|暗かったら|夜[间里]|(?:在)?晚上|天黑(?:时|時|后|後)?|밤에(?:만)?|어두울 ?때(?:만)?|어두우면")
    static let light = SentencePattern("(?:during|in) the day(?:time)?|by day|(?:(?:when|while|if|and) )?(?:it's|it is|its) light(?: outside)?|tagsuber|am tag|(?:wenn )?es hell ist|(?:de|durante el|por el) dia|(?:pendant|dans) la journee|en journee|(?:quand )?il fait jour|di giorno|durante il giorno|(?:de|durante o) dia|昼間に?(?:は|だけ)?|日中に?(?:は|だけ)?|白天|낮에(?:만)?")

    /// What can only mean that it's dark, as the night may also be a time.
    static let darkness = SentencePattern("dark|dunkel|oscuro|sombre|buio|escuro|暗\\w*|天黑|어두\\w*", isWhole: false)

    /// When something is to be done, without a time.
    enum VagueTime: CaseIterable {
        case morning, noon, afternoon, work, dinner, bedtime, evening, night
    }

    /// Only with the small words around them: "Good morning" is a scene.
    static let vague: [(time: VagueTime, pattern: SentencePattern)] = [
        (.work, .init("(?:before|after) work|nach (?:der arbeit|feierabend)|vor der arbeit|(?:despues del|antes del) trabajo|(?:apres|avant) le travail|(?:dopo|prima del) (?:il )?lavoro|(?:depois|antes) do trabalho|仕事の?後に?|下班后?|퇴근 ?후에?")),
        (.dinner, .init("(?:at|around|after|before|during) (?:dinner|supper|tea)(?: ?time)?|(?:at |around )?dinner ?time|(?:zum|nach dem|vor dem) abendessen|(?:a la hora de la|durante la|despues de la|antes de la) cena|(?:au|apres le|avant le) (?:diner|souper)|(?:a|dopo|prima di) cena|(?:no|depois do|antes do) jantar|夕食\\w*|晚饭\\w*|晚餐\\w*|저녁 ?식사\\w*")),
        (.noon, .init("(?:at|around|after|before|during) lunch(?: ?time)?|(?:at |around )?lunch ?time|(?:zum|nach dem|vor dem) mittagessen|(?:a la hora de comer|despues de comer)|(?:au|apres le|avant le) dejeuner|(?:a|dopo|prima di) pranzo|(?:no|depois do|antes do) almoco|昼食\\w*|午饭\\w*|午餐\\w*|점심\\w*")),
        (.bedtime, .init("(?:at |around |before |after )?bed ?time|before (?:i go to )?bed|when (?:i|we) go to (?:bed|sleep)|vor dem (?:schlafengehen|zubettgehen|schlafen)|beim schlafengehen|wenn (?:ich|wir) (?:ins bett|schlafen) gehe?n?|(?:antes de|al|cuando me voy a) (?:dormir|acostar(?:me|se|nos)?)|(?:avant de dormir|au coucher(?! d)|avant d'aller au lit)|(?:prima di (?:dormire|andare a letto)|quando vado a (?:letto|dormire))|(?:antes de dormir|na hora de dormir|quando (?:eu )?for dormir)|寝る前に?|寝るとき|睡觉(?:前|时|的时候)|睡覺(?:前|時|的時候)|잠?자기 전에?|잠?잘 ?때")),
        (.morning, .init("(?:in|during) the (?:early )?mornings?|(?:every|each|this|tomorrow|early(?: in the)?) morning|mornings|first thing|(?:am|jeden|heute|fruh am) (?:morgen|vormittag)|morgens|vormittags|(?:por|de|en) la manana|(?:cada|todas las|esta) mananas?|por las mananas|(?:le|chaque|tous les|ce|demain) matins?|(?:di|la|ogni|tutte le|questa|domani|di prima) mattin[ae]|al mattino|(?:de|pela|toda|todas as|esta|amanha de) manhas?|毎朝|今朝|明日の朝|朝に?(?:は|だけ)?|每天早上|每个早上|每早|明天早上|早上|清晨|(?:매일|내일) ?아침|아침(?:에|마다)")),
        (.afternoon, .init("(?:in|during) the afternoons?|(?:every|each|this|tomorrow) afternoon|afternoons|(?:am|jeden|heute) nachmittag|nachmittags|(?:por|en) la tarde|(?:cada|todas las|esta) tardes?|(?:l'|chaque |cet |dans l'|tous les )apres-?midis?|(?:di|nel|ogni|questo) pomeriggio|(?:a|de|toda|todas as|esta) tardes?|午後に?(?:は)?|每天下午|下午|(?:매일 )?오후에")),
        (.evening, .init("(?:in|during) the evenings?|(?:every|each|this|tomorrow) evening|evenings|tonight|(?:am|jeden|heute) abend|abends|(?:le|chaque|tous les|ce|demain) soirs?|(?:di|la|ogni|tutte le|questa|domani) ser[ae]|stasera|毎晩|今晩|今夜|夕方に?|傍晚|每天晚上|每晚|今晚|明天晚上|(?:매일|오늘|내일) ?저녁|저녁(?:에|마다)|오늘 ?밤")),
        (.night, .init("(?:every|each) night|at night|nightly|jede nacht|nachts|in der nacht|de noche|(?:por|de|en) la noche|(?:cada|todas las|esta) noches?|(?:la|chaque|toutes les|cette) nuits?|(?:di|la|ogni|tutte le|questa) nott[ei]|stanotte|(?:a|de|toda|todas as|hoje a) noites?|夜に?(?:は|だけ)?|夜间|夜里|晚上|매일 ?밤|밤(?:에|마다)"))
    ]

    /// How often, which HomeKit only knows by weekday.
    static let interval = SentencePattern(
        "(?:every|each) (?:(?:single|other|second|few) )?(?:hours?|minutes?)|every (?:other|second) (?:day|night|morning|evening|week)|(?:every|alle|cada|toutes les|tous les|ogni|a cada) \(number) (?:\(units.dropFirst().map(\.words).joined(separator: "|"))|weeks?|wochen|semanas?|semaines?|settimane)|hourly|(?:once|twice|\(number) times) (?:an?|per|every) (?:day|hour|week)"
            + "|jede (?:halbe )?stunde|stundlich|(?:zweimal|dreimal|\(number) ?mal) (?:am|pro) tag|jeden zweiten tag|cada hora|(?:dos|tres|\(number)) veces (?:al|por) dia|toutes les heures|(?:deux|trois|\(number)) fois par jour|ogni ora|(?:due|tre|\(number)) volte al giorno|a giorni alterni|de hora em hora|a cada hora|(?:duas|tres|\(number)) vezes (?:ao|por) dia"
            + "|毎時|\(number) ?(?:時間|分|日)(?:ごと|おき)に?|(?:1|一)日に?\(number)回|一日おきに?|每(?:个|個)?小[时時]|每\(number)(?:个|個)?(?:小[时時]|分[钟鐘]|天)|每天(?:\(number)|两|兩)次|隔天|매시간|\(number) ?(?:시간|분|일)마다|하루에? ?\(number) ?번|이틀마다"
    )

    // MARK: - Days

    /// From Sunday, as in Calendar.
    private static let weekdayNames = [
        "sundays?|sonntags?|domingos?|dimanches?|domenic[ah]e?|日曜日?|(?:周|週|星期|礼拜|禮拜)[日天]|일요일",
        "mondays?|montags?|lunes|lundis?|lunedi|segundas?(?:-feiras?)?|月曜日?|(?:周|週|星期|礼拜|禮拜)一|월요일",
        "tuesdays?|dienstags?|martes|mardis?|martedi|tercas?(?:-feiras?)?|火曜日?|(?:周|週|星期|礼拜|禮拜)二|화요일",
        "wednesdays?|mittwochs?|miercoles|mercredis?|mercoledi|quartas?(?:-feiras?)|水曜日?|(?:周|週|星期|礼拜|禮拜)三|수요일",
        "thursdays?|donnerstags?|jueves|jeudis?|giovedi|quintas?(?:-feiras?)|木曜日?|(?:周|週|星期|礼拜|禮拜)四|목요일",
        "fridays?|freitags?|viernes|vendredis?|venerdi|sextas?(?:-feiras?)?|金曜日?|(?:周|週|星期|礼拜|禮拜)五|금요일",
        "saturdays?|samstags?|sonnabends?|sabados?|samedis?|sabat[oi]|土曜日?|(?:周|週|星期|礼拜|禮拜)六|토요일"
    ]
    static let weekday = SentencePattern(weekdayNames.enumerated().map { "(?<d\($0.offset + 1)>\($0.element))" }.joined(separator: "|"))

    /// Of any day that was said: "on friday, just this once".
    static let once = SentencePattern("just (?:this )?once|just this time|(?:only )?one time only|only once|nur (?:dieses|ein)mal|solo (?:una|esta) vez|une seule fois|juste une fois|una volta sola|solo (?:una|questa) volta|so (?:uma|desta) vez|一度だけ|一回だけ|只一次|就一次|한 ?번만")
    static let weekdays = SentencePattern("mon(?:day)?s? ?(?:-|–|to|through|thru|till?) ?fri(?:day)?s?|mo ?(?:-|–|bis) ?fr|(?:lun|seg)\\w* ?(?:-|–) ?(?:vie|ven|sex)\\w*|during the week|on school days|(?:on )?weeknights?|(?:every )?weekdays?(?: (?:morning|evening|night)s?)?|(?:every )?work(?:ing)? ?days?|(?:jeden )?werktags?|an werktagen|wochentags|unter der woche|(?:los )?dias (?:laborables|de semana)|entre semana|(?:les )?jours (?:ouvres|de semaine)|en semaine|(?:nei )?giorni feriali|(?:nos )?dias (?:uteis|de semana)|平日に?(?:は|だけ)?|工作日|평일(?:에|에만|마다)?|주중에?")
    static let weekend = SentencePattern("(?:on )?sat(?:s|urdays?)? ?(?:-|–|/|&|\\+|and|to) ?sun(?:s|days?)?|sa ?(?:/|-|und|&) ?so|(?:(?:at|on|during|every) )?(?:the )?weekends?|(?:am |an |jedes )?wochenende[ns]?|(?:los |el |cada )?fin(?:es)? de semana|(?:le |les |chaque )?week-?ends?|(?:nel |nei |ogni )?fine settimana|(?:nos |no )?(?:fins|fim) de semana|週末に?(?:は|だけ)?|土日に?(?:は|だけ)?|周末|주말(?:에|에만|마다)?")
    static let daily = SentencePattern("every ?day|daily|every (?:single )?(?:night|evening|morning|afternoon)|each (?:day|night|evening|morning)|jeden (?:tag|abend|morgen|nachmittag)|jede nacht|taglich|todos los dias|cada (?:dia|noche|tarde|manana)|todas las (?:noches|tardes|mananas)|tous les (?:jours|soirs|matins)|toutes les nuits|chaque (?:jour|soir|matin|nuit)|ogni (?:giorno|sera|mattina|notte|pomeriggio)|tutti i giorni|tutte le (?:sere|mattine|notti)|todos os dias|tod[ao]s? (?:as? )?(?:noites?|manhas?|tardes?|dia)|毎(?:日|朝|晩|夜)|每(?:天|晚|日|早)(?:早上|晚上)?|매일 ?(?:아침|저녁|밤)?")
    static let today = SentencePattern("today|tonight|this (?:evening|afternoon|morning)|just once|only once|heute(?: abend| nacht| morgen)?|nur einmal|hoy|esta (?:noche|tarde)|solo una vez|aujourd'hui|ce soir|cette nuit|une seule fois|oggi|stasera|stanotte|una volta sola|solo una volta|hoje(?: a noite)?|so uma vez|今日|今夜|今晩|一度だけ|今天|今晚|只一次|오늘(?: ?밤| ?저녁)?|한 번만")
    static let tomorrow = SentencePattern("tomorrow(?: morning| evening| night| afternoon)?|morgen(?= (?:um|fruh|abend|nachmittag))(?: fruh| abend| nachmittag)?|manana(?: por la (?:manana|tarde|noche))?(?= a las?)|demain(?: matin| soir)?|domani(?: mattina| sera)?|amanha|明日|あした|明天(?:早上|晚上)?|내일(?: ?아침| ?저녁)?")

    /// "but not at weekends"
    static let notDays = SentencePattern(before: "(?:(?:but|and|aber|pero|mais|ma|mas|,) )?(?:not|never|except(?: on)?|nicht|ausser|no|excepto|menos|salvo|pas|sauf|non|tranne|eccetto|nao|exceto)(?: (?:at|on|am|an|los|el|le|les|il|la|di|nos?|nas?|aos?))?")
    static let notDaysRight = SentencePattern(after: "以外|を除く|を除いて|除外|제외|빼고")
    static let daysBefore = SentencePattern(before: "(?:(?:but |and )?only )?(?:on|from|von|de|du|da|dal|every|each|am|an|jeden|immer|nur(?: am)?|los|el|cada|todos los|le|les|chaque|tous les|il|la|di|ogni|nas?|nos?|aos?|toda|todo|todas as|todos os)")
    static let daysRight = SentencePattern(after: "に(?:は|だけ)?|の|에(?:만)?|마다")
    static let dayList = SentencePattern("\\s*(?:,|、|，|/|&|\\+|and|und|y|et|e|と|和|跟|하고|과|와|·)*\\s*(?:on|am|le|el|los|il|la|a|the|na)?\\s*", isWhole: false)
    static let dayRange = SentencePattern("\\s*(?:to|through|thru|until|till|bis|a|al|au|ate|-|–|~|〜|から|到|至|부터|에서)\\s*", isWhole: false)
    static let dayRangeRight = SentencePattern(after: "まで|까지")
}
