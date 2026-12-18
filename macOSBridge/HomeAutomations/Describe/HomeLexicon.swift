//
//  HomeLexicon.swift
//  macOSBridge
//
//  Small words that change what a sentence means, and words that back up a
//  choice of the model, in the same languages as TimeLexicon
//

import Foundation

/// Folded: lower case, without accents.
enum HomeLexicon {

    /// Turns a limit into its opposite.
    static let unless = SentencePattern("unless|except (?:when|if)|(?:but )?not (?:if|when|while)|aber nicht wenn|pero no si|mais pas (?:si|quand)|ma non se|mas nao se|ausser wenn|es sei denn|a menos que|a no ser que|salvo (?:si|que)|sauf (?:si|quand)|a moins que|a meno che|tranne (?:se|quando)|a menos que|exceto se|でない限り|以外のとき|除非|않으면|아니면")
    /// Marks a limit, not what starts the automation.
    static let limit = SentencePattern("only|unless|while|as long as|provided|nur|solange|wahrend|ausser wenn|es sei denn|solo|solamente|mientras|siempre que|a menos que|seulement|uniquement|tant que|pendant que|sauf|soltanto|mentre|finche|a meno che|so se|somente|apenas|enquanto|だけ|のみ|限り|只有|仅|僅|只在|除非|때만|동안에?만")
    /// Begins one more, in the middle of what happens.
    static let also = SentencePattern("while|whilst|as long as|only (?:if|when)|unless|solange|wahrend|nur wenn|mientras|solo si|tant que|pendant que|seulement si|mentre|solo se|enquanto|so se")
    static let or = SentencePattern("or|oder|o|u|ou|または|もしくは|か、|或者?|또는|거나|이나")
    static let and = SentencePattern("and|und|y|e|et|そして|和|并|並|그리고|하고")
    static let but = SentencePattern("but|aber|pero|mais|ma|mas|ただし|しかし|但是?|可是|하지만|다만|단(?=,| )")
    // MARK: - Changing an automation

    /// Takes something out of it.
    static let remove = SentencePattern("remove|delete|drop|without|no longer|not any ?more|don't|do not|no more|forget|leave out|skip|entfern\\w*|losch\\w*|ohne|nicht mehr|weglassen|lass|quita\\w*|elimina\\w*|borra\\w*|sin|ya no|enlev\\w*|supprim\\w*|retir\\w*|sans|ne plus|togli\\w*|rimuov\\w*|cancella\\w*|senza|non piu|remov\\w*|tir[ae]|apagar a condicao|sem|nao mais|削除\\w*|外し\\w*|なしで?|やめ\\w*|取り除\\w*|删除|刪除|去掉|不要|移除|삭제\\w*|제거\\w*|빼\\w*|없이")
    /// "use the office light instead of the hall light": what comes after goes.
    static let insteadOf = SentencePattern("instead of|rather than|statt|anstatt|anstelle|en (?:lugar|vez) de(?:l)?|au lieu d[eu]|a la place d[eu]|invece (?:di|del|della|delle|dei)|al posto (?:di|del|della)|em vez d[aeo]|no lugar d[aeo]|而不是|代替")
    /// The same where it comes before.
    static let insteadOfThat = SentencePattern("の?代わりに|の?かわりに|じゃなくて|ではなくて?|대신에?")
    static let condition = SentencePattern("conditions?|only if|bedingung(?:en)?|condicion(?:es)?|condizion[ei]|condicao|condicoes|条件\\w*|조건\\w*")
    static let days = SentencePattern("days|weekdays|wochentage?|tage|dias|jours|giorni|曜日\\w*|日期|요일\\w*")
    /// "don't turn it off again"
    static let again = SentencePattern("off again|timer|wieder aus\\w*|(?:a|apagar) automaticamente|se eteindre|eteindre ensuite|rispegn\\w*|desligar depois|自動\\w*オフ|消さない\\w*|再关|再關|다시 꺼\\w*")

    /// Begins what happens or is so, for a sentence the model won't cut.
    static let when = SentencePattern("when(?:ever)?|(?:each|every|any) ?time|the moment|if|while|whilst|as soon as|as(?= (?:i|we|he|she|they|someone|somebody|everyone|the) )|jedes mal wenn|cada vez que|chaque fois que|ogni volta che|toda vez que|每次|每当|每當|wenn|falls|sobald|solange|cuando|si|en cuanto|mientras|quand|lorsque|des que|tant que|quando|se|appena|mentre|assim que|enquanto|如果|当|當")
    /// Who does something, right before a verb that is not a command.
    static let subject = SentencePattern(before: "i|we|you|he|she|they|it|someone|somebody|anyone|everyone|nobody|ich|wir|er|sie|jemand|niemand|je|j'|tu|il|elle|on|nous|quelqu'un|io|qualcuno|eu|alguem|alguien")
    /// Ends it, where that comes last.
    static let whenEnds = SentencePattern("たら|とき|時に|場合|(?:的)?时候?|(?:的)?時候?|면|(?<=[가-힣]) ?때(?:에|마다)?(?!문)", isWhole: false)
    /// Begins what to do.
    static let verb = SentencePattern("turn|switch|set|open|close|shut|lock|unlock|dim|run|start|stop|play|make|activate|pop|flick|flip|stick|knock|kill|crank|boost|blast|whack|bung|keep|leave|let|ensure|check|fire|bring|lower|raise|drop|pull|arm|disarm|poe|ponha|bota|suba|baixe|leve|schalte?|mach|stelle?|offne|schliesse?|dimme?|starte|fahre?|enciende|apaga|pon|abre|cierra|baja|sube|activa|allume|eteins|mets|ouvre|ferme|baisse|monte|active|lance|allumer|allumez|eteindre|eteignez|mettre|mettez|ouvrir|ouvrez|fermer|fermez|accendi|spegni|metti|imposta|apri|chiudi|abbassa|alza|attiva|lig[au]e?|deslig[au]e?|acend[ae]|apag[au]e?|abr[ae]|fech[ae]|coloque|mud[ae]|ative|就")

    static let not = SentencePattern("not|n't|isn't|aren't|hasn't|haven't|nobody|no one|nicht|niemand|no|nadie|ne|pas|personne|non|nessuno|nao|ninguem|ない|いない|안|없\\w*|没|沒|不")
    /// Of motion and the like: there is none any more.
    static let stops = SentencePattern("stop(?:s|ped)?|no (?:more |longer )?(?:motion|movement|one)|no more|no longer|clears?|ends?|nobody|not|hasn't|isn't|aufhort|kein\\w*|nicht mehr|niemand|no hay|sin|deja|nadie|aucun\\w*|plus de|pas de|personne|cesse|non c'e|nessun\\w*|smette|finisce|nao ha|sem|parar?|ninguem|なくな\\w*|止ま\\w*|いなく\\w*|ない|없\\w*|멈추\\w*|사라지\\w*|没有?|沒有?|停止|无人|無人|不再")
    /// "is open", not "opens".
    static let isSo = SentencePattern("is|are|'s|has been|have been|stays?|ist|sind|steht|stehen|bleibt|est[ae]n?|sigue|est|sont|reste|(?:e|sono) (?:apert|chius|acces|spent|bloccat)\\w*|resta|estiver\\w*|estao|fica|\\w*ている\\w*|\\w*でいる\\w*|着|著|있\\w*")

    /// Makes a person coming or going the first or the last.
    static let last = SentencePattern("last|everyone|everybody|all|we|letzte\\w*|alle|wir|ultim[oa]|todos|todo el mundo|derni\\w+|tous|tout le monde|on|tutti|ultimas?|最後|みんな|全員|所有人|最后|大家|都|마지막|모두|다")
    static let first = SentencePattern("first|erste\\w*|primer[oa]?|premi\\w+|prim[oa]|primeir[oa]|最初|第一|첫")
    /// All but some.
    static let except = SentencePattern("except(?: for)?|apart from|(?:but )?not(?= the| my| in)|but not|other than|besides|aber nicht|pero no|mais pas|ma non|mas nao|ausser|bis auf|excepto|menos|salvo|sauf|a part|tranne|eccetto|a parte|exceto|以外|を除く|除了|제외|빼고")
    /// "the rest of the lights": all but the ones that were said before.
    static let rest = SentencePattern("(?:the )?(?:rest|remaining)(?: of)?|(?:all )?(?:the )?others?|everything else|(?:alle )?(?:ubrigen|anderen|restlichen)|(?:todos |todas )?(?:los demas|las demas|el resto|otr[oa]s)|(?:tous |toutes )?les autres|le reste|(?:tutt[ei] )?(?:gli altri|le altre|il resto)|(?:todos |todas )?(?:os outros|as outras|o resto)|他の\\w*|その他\\w*|残り\\w*|其他的?|其余的?|나머지\\w*|다른")
    static let everything = SentencePattern("everything|(?:all|every) (?:the )?(?:\\w+ ){0,2}(?:devices?|appliances?|gadgets?|electronics|things?)|(?:the |my )?(?:whole|entire) (?:house|home|place|flat|apartment)|alles|alle gerate|todo|todos los (?:dispositivos|aparatos)|tout(?! l[ea]| les)|tous les appareils|tutto|tutti i dispositivi|tudo|todos os (?:dispositivos|aparelhos)|全部|ぜんぶ|すべて|全て|所有|一切|모두|전부|다 (?:꺼|끄)")

    static let perCent = SentencePattern("%|％|per ?cent|prozent|por ?ciento|pour ?cent|per ?cento|por ?cento|パーセント|百分之\\w*|퍼센트|humid\\w*|feucht\\w*|humed\\w*|umid\\w*|湿度\\w*|濕度\\w*|습도\\w*", isWhole: false)
    /// From how it is now, which no automation knows: "20% less", "warmer by 2
    /// degrees", "a bit brighter".
    static let more = SentencePattern("(?:up|down)(?= (?:a (?:bit|little|touch|notch)|\\d+ ?(?:%|percent|degrees?|°)|(?:one|two|three|five|ten|twenty) (?:percent|degrees?)))|(?:a (?:bit|little|touch|lot|tad)|slightly|much) \\w+|more|less|brighter|dimmer|warmer|cooler|hotter|colder|higher|louder|by(?= \\d| one| two| three| five| ten| half| a )|um(?= \\d+ ?(?:%|prozent|grad))|etwas|heller|dunkler|warmer|kalter|(?:un poco )?(?:mas|menos) \\w+|(?:un peu )?(?:plus|moins)(?! de| tard)|(?:un po' )?(?:piu|meno)|(?:um pouco )?mais (?:claro|escuro|quente|frio)|もう少し|もっと|少し|一点|一點|조금|더(?= )")
    /// The most there is.
    static let full = SentencePattern("full(?:y)?|max(?:imum)?|all the way|highest|brightest|voll(?:e|er|standig)?|maximal|ganz|al maximo|a tope|completamente|a fond|au maximum|completement|al massimo|completamente|no maximo|totalmente|全開|最大|全开|全開|최대|완전히|끝까지")
    /// Not "a quarter past".
    static let quarter = SentencePattern("(?:a |one )?quarter(?= ?(?:brightness|power|speed|open|of the way))|ein viertel|un cuarto|un quart|un quarto|um quarto")
    static let threeQuarters = SentencePattern("three[ -]quarters|drei ?viertel|tres cuartos|trois quarts|tre quarti|tres quartos")
    static let button = SentencePattern("buttons?|taster|knopf|boton|bouton|pulsante|botao|ボタン|버튼|按钮|按鈕")
    /// Up to its name, in English. The other languages say "when".
    static let pressesButton = SentencePattern("(?:a )?(?:(?:long|double|single|short)[ -]?)?(?:press|push|tap|click|hold)\\w*(?: (?:on|of|down))?(?: \\w+){0,4}? button")
    static let sensor = SentencePattern("(?:sensor|detector)s?|(?:bewegungs)?melder|sensor(?:en|es|i|e)|capteurs?|detecteurs?|rilevator[ei]|センサー|센서|传感器|感應器|感应器")
    /// Why, and not what: "because it gets cold", "in case I fall asleep".
    static let reason = SentencePattern("(?:because|cause|so that|in case|i've got|i have (?:an?|to)|i (?:always|often|usually|keep)|it's my|as i|weil|damit|falls ich vergesse|porque|para que|por si|parce que|pour que|au cas ou|perche|cosi che|nel caso|caso eu)[^,.;]*", isWhole: false)
    /// How a button is pressed.
    static let presses: [(value: Double, pattern: SentencePattern)] = [
        (2, .init("hold|holds|held|long[ -]?(?:press\\w*|tap|click)|lang\\w*|gedruckt halt\\w*|mantener|mantengo|mantenga|larga|larg[oa]|long(?:uement)?|maintien\\w*|lung[oa]|tieni premuto|segurar|長押し\\w*|长按|長按|길게\\w*")),
        (1, .init("double|twice|two times|doppel\\w*|zweimal|doble|dos veces|deux fois|doppi[oa]|due volte|dupl[oa]|duas vezes|ダブル\\w*|2回|二回|双击|雙擊|两次|兩次|두 ?번|더블\\w*")),
        (0, .init("press\\w*|push\\w*|tap\\w*|click\\w*|druck\\w*|gedruckt|puls\\w*|presion\\w*|apriet\\w*|appui\\w*|appuy\\w*|prem\\w*|apert\\w*|押し\\w*|押す|按\\w*|单击|누르\\w*|누르면"))
    ]
    /// Half open, half as bright.
    static let half = SentencePattern("half(?:way)?|halb|halber|zur halfte|(?:a la |por la )?mitad|a medias|(?:a )?moitie|(?:a )?meta|metade|meio|半分|半開|一半|절반|반만")

    /// Only lights can do it.
    static let dim = SentencePattern("dim|dims|dimmed|brighten|brighter|brightness|bright|dimme?n?|heller|dunkler|helligkeit|atenu\\w*|brillo|tamis\\w*|luminosite|attenu\\w*|affievol\\w*|luminosita|diminu\\w* a luz|brilho|暗く\\w*|明るく\\w*|明るさ|调暗|調暗|调亮|調亮|亮度|어둡게|밝게|밝기")
    /// To get warm: needs something that heats, and turns it on.
    static let warmUp = SentencePattern("(?:pre-?)?heat(?:s|ed)?|warm(?:s|ed)?(?! ?(?:white|light|weiss))|(?:auf|vor)?heizen|heize?|(?:auf)?warmen|calienta\\w*|calentar|chauffe[rz]?|rechauffe\\w*|riscald(?:a|are)|scalda\\w*|aquec(?:a|er|e)|esquent\\w*|暖め\\w*|温め\\w*|加热|加熱|데워\\w*|따뜻하게")
    static let coolDown = SentencePattern("cool(?:s|ed)?(?! ?(?:white|light))|chill|(?:ab|runter)?kuhlen?|enfria\\w*|refresca\\w*|rafraichi\\w*|refroidi\\w*|raffredd\\w*|rinfresc\\w*|refriger\\w*|resfri\\w*|esfri\\w*|冷や\\w*|制冷|降温|降溫|시원하게|식혀\\w*")
    static let degrees = SentencePattern("°c?f?|degrees?|grad|grados?|degres?|gradi|graus?|度|도(?= ?(?:로|까지|이상|이하))|temperatur\\w*|温度|溫度|온도", isWhole: false)
    /// Not a part of it that is called House.
    static let wholeHome = SentencePattern("(?:(?:in|of|around|throughout|across) )?(?:the )?(?:whole|entire) (?:house|home|place|flat|apartment)|(?:in|of|around|throughout) (?:the |my |our )?(?:house|home|flat|apartment)|(?:im|in der|in meinem) (?:ganzen? )?(?:haus|wohnung)|(?:de |en )(?:toda )?la casa|(?:de |dans )(?:toute )?la maison|(?:della|in tutta la|nella) casa|(?:da|em toda a|na) casa|家中の?|家じゅうの?|家の|家里(?:所有的?)?|全屋|집 ?안의?|집 ?전체의?")
    static let comma = SentencePattern("[,、，;]|&", isWhole: false)
    static let beforeTimes = SentencePattern(before: "(?:at|in the|every|each|on|before|after|around|this|until|till?|am|im|jeden|nach|vor|por la|cada|antes de|le|chaque|avant|la|ogni|prima di|de|toda|todo|毎|每)")

    /// "both", "every light"
    static let all = SentencePattern("all|every|both|alle[rns]?|jede[rns]?|beide[rn]?|samtliche|todos|todas|ambos|ambas|cada|tou(?:s|tes)|chaque|les deux|tutt[ei]|ogni|entramb[ei]|todos os|todas as|os dois|as duas|全部の?|すべての?|全ての?|両方の?|所有的?|全部|两个|兩個|都(?=关|關|开|開|打|锁|鎖)|모든|모두|전부|전체|둘 다|다(?= ?(?:꺼|켜|닫|열|내|올|잠|끄))")
    /// "the bedside ones"
    static let ones = SentencePattern("ones|those|these|diejenigen|los de|las de|ceux|celles|quelli|quelle|那些|这些|這些")
    /// "any window": whichever of them.
    static let any = SentencePattern("any(?: of)?|one of|either|every|all|irgendein\\w*|eine[rs]? der|jede[rns]?|alle|cualquier\\w*|alguna?|todas?|todos|n'importe quel\\w*|une? des|chaque|toutes?|tous|qualsiasi|una? (?:delle|dei|degli)|ogni|qualquer|alguma?|どれか\\w*|いずれか\\w*|任何\\w*|任意\\w*|아무\\w*|어느\\w*")
    /// Names that say only what something is, not which one.
    private static let sort = SentencePattern("sensors?|doors?|windows?|buttons?|sensor(?:en)?|tur(?:en)?|fenster|taster|sensor(?:es)?|puertas?|ventanas?|boton|capteurs?|portes?|fenetres?|boutons?|sensor[ei]|port[ae]|finestr[ae]|pulsant[ei]|janelas?|ドア|窓|センサー|ボタン|门|門|窗|窗户|传感器|感應器|按钮|문|창문|센서|버튼")

    /// "light", "motion", "door", and not "Flurlicht"
    static func isGeneric(_ word: String) -> Bool {
        let text = SentenceText(word)
        func isAll(_ match: SentenceText.Match) -> Bool { match.place == text.all }
        return ([sort] + kinds.map(\.pattern)).contains { text.matches($0).contains(where: isAll) }
            || DeviceKind.all.contains { kind in !kind.yieldsToNames && text.matches(kind.words).contains { isAll($0) && $0["of"] == nil } }
    }

    /// Says what to do or how much, and not with what: "open", "red", "half".
    static func isCommand(_ word: String) -> Bool {
        let patterns = [verb, setting, smallTalk, dim, warmUp, coolDown, degrees, perCent, half, all, any, except, rest, everything, limit, unless, when, whenEnds, and, or, remove, again]
            + Polarity.allCases.map(\.pattern) + colors.map(\.pattern)
        return patterns.contains { !$0.isMissing(in: word) } || TimeLexicon.value(word) != nil
    }

    /// Says neither on nor off by itself: "turn the TV" of "turn the TV and the
    /// lamp off".
    static let turn = SentencePattern("turn|switch|put|mach|schalte?|stelle?|pon|mets|metti|coloque")
    /// Says nothing without other words: "make", "please", "instead", "yeah".
    static func isFiller(_ word: String) -> Bool {
        [filler, setting, smallTalk].contains { !$0.isMissing(in: word) }
    }
    /// What people say before they say it. Not the Spanish and Italian "sì",
    /// which is also "if".
    private static let smallTalk = SentencePattern("siri|alexa|google|itsyhome|right then|alright|listen|look|basically|really|exactly|yeah|yes|yep|yup|ok|okay|well|so|u[hm]+|h?mm+|er+|oh|hey|hi|hello|thanks?|thank|you|actually|maybe|perhaps|can|me|us|ja|gut|ah+m?|aeh+m?|halt|mal|danke|kannst|kannst du|du|mir|vale|bueno|claro|eh+|ehm|pues|gracias|puedes|oui|ouais|euh|bon|merci|peux|tu|moi|va|bene|beh|grazie|puoi|mi|sim|ta|bom|certo|obrigad[oa]|pode|por|はい|うん|ええと|えっと|あの|じゃあ|ありがとう\\w*|네|예|응|음|그럼|저기|고마워\\w*|감사\\w*|好的|嗯|那个|那個|谢谢|謝謝|麻烦|麻煩|是的")
    private static let setting = SentencePattern("make|set|put|change|give|turn|it|them|mach\\w*|stell\\w*|setz\\w*|ander\\w*|pon\\w*|haz\\w*|cambia\\w*|mets|mettez|fais|change\\w*|regle\\w*|metti\\w*|fai|imposta\\w*|coloque|mud[ae]\\w*|defin\\w*|faca|にして|変え\\w*|设为|設為|改成|改为|改為|调到|調到|[调調变變设設换換]成|바꿔\\w*|맞춰\\w*|설정\\w*")

    static func isKnown(_ word: String) -> Bool {
        let patterns = [filler, more, full, isSo, sort, people, home, thisMac, TimeLexicon.morning, TimeLexicon.afternoon, TimeLexicon.evening, TimeLexicon.night]
            + kinds.map(\.pattern) + DeviceKind.all.map(\.words) + impossible.map(\.pattern) + alarmModes.map(\.pattern) + presses.map(\.pattern)
        return isCommand(word) || patterns.contains { !$0.isMissing(in: word) }
    }

    /// Says nothing about the automation by itself.
    static let filler = SentencePattern("keys?|schlussel|llave|cle|chiave|chave|whole|entire|main|actual|same|damn|bloody|stupid|speed|power|level|strength|setting|volume|amount|thing|one|ones|stuff|way|bit|time|geschwindigkeit|stufe|velocidad|vitesse|velocita|velocidade|nivel|niveau|livello|forza|potencia|puissance|strom|leistung|풍속|세기|風量|风速|風速|person|people|presse?[sd]?|tap|click|water|heat|cool|but|aber|pero|mais|mas|ma|soon|once|whatever|ただし|しかし|但是?|可是|하지만|please|kindly|then|also|just|always|automatically|again|want|would|like|could|should|need|have|going|goes|make|sure|scene|mode|right|there(?:'s)?|somewhere|instead|bitte|dann|auch|immer|automatisch|wieder|mochte|soll(?:en)?|szene|modus|wird|werden|wurde|favor|entonces|tambien|siempre|quiero|escena|modo|plait|veuillez|alors|aussi|toujours|veux|voudrais|scene|favore|allora|anche|sempre|vorrei|voglio|scena|entao|tambem|quero|gostaria|cena|ください|下さい|お願い\\w*|して\\w*|ほしい|請|请|帮我|幫我|주세요|줘|해줘|해 ?주\\w*")

    /// Several words that mean one thing, and name nothing.
    static let phrases = [perCent, degrees, rest, except, everything, half, quarter, threeQuarters, full, wholeHome, backAgain]
    /// Not a part of "Back door".
    private static let backAgain = SentencePattern("back(?= (?:up|on|off|down|to|in)(?![a-z]))|(?<=(?:up|on|off|down) )back")

    static let lockUp = SentencePattern("lock up|lock everything(?: up)?|alles abschliessen|cierra todo con llave|chiudi tutto a chiave")

    // MARK: - The alarm

    /// How HomeKit counts its modes.
    static let alarmModes: [(value: Double, pattern: SentencePattern)] = [
        (3, .init("disarm\\w*|off|unscharf\\w*|entscharf\\w*|aus|desarm\\w*|desactiv\\w*|apag\\w*|disinser\\w*|disattiv\\w*|deslig\\w*|desativ\\w*|解除\\w*|オフ|해제\\w*|꺼\\w*|撤防|关闭|關閉")),
        (2, .init("night|nacht\\w*|noche|nuit|notte|noite|夜\\w*|야간|밤|취침")),
        (1, .init("away|abwesen\\w*|ausente|absen\\w*|fuori|assente|外出\\w*|留守\\w*|외출\\w*|离家|離家")),
        (0, .init("stay|home|at home|zu ?hause|anwesen\\w*|en casa|presen\\w*|a la maison|in casa|em casa|在宅\\w*|재실|在家"))
    ]

    // MARK: - Opposites

    /// What a device becomes or is, where the words say it plainly.
    enum Polarity: CaseIterable {
        case on, off, open, closed, locked, unlocked, above, below

        var opposite: Polarity {
            switch self {
            case .on: return .off
            case .off: return .on
            case .open: return .closed
            case .closed: return .open
            case .locked: return .unlocked
            case .unlocked: return .locked
            case .above: return .below
            case .below: return .above
            }
        }

        fileprivate var pattern: SentencePattern {
            switch self {
            case .on: return HomeLexicon.on
            case .off: return HomeLexicon.off
            case .open: return HomeLexicon.open
            case .closed: return HomeLexicon.closed
            case .locked: return HomeLexicon.locked
            case .unlocked: return HomeLexicon.unlocked
            case .above: return HomeLexicon.above
            case .below: return HomeLexicon.below
            }
        }
    }

    /// Nil when nothing says it, or both do.
    static func polarity(of text: String, among polarities: [Polarity]) -> Polarity? {
        let text = SentenceText(text)
        let said = polarities.filter { !text.matches($0.pattern).isEmpty }
        return said.count == 1 ? said[0] : nil
    }

    /// What to do, or how something is. Can be two: 打开 is "on" for a light
    /// and "open" for a blind.
    /// - Parameter names: what is inside of these places is a name. "玄关灯" is
    ///   a light in the hall, and has "lights off" in it.
    static func states(in text: String, names: [SentenceText.Place] = []) -> Set<Polarity> {
        let sentence = SentenceText(text)
        var states = Set(Polarity.allCases.filter { polarity in
            polarity != .above && polarity != .below && sentence.matches(polarity.pattern).contains { match in !names.contains { $0.contains(match.place.lowerBound) && $0.upperBound >= match.place.upperBound } }
        })
        // Both say nothing
        for state in states where states.contains(state.opposite) { states.subtract([state, state.opposite]) }
        // "cierra con llave", "chiudi a chiave": to lock, and not only to close
        if states.contains(.locked) { states.remove(.closed) }
        if states.contains(.unlocked) { states.remove(.open) }
        // "make sure none of them is on"
        return none.isMissing(in: text) ? states : Set(states.map(\.opposite))
    }

    private static let none = SentencePattern("none of|(?:nothing|no \\w+) (?:is|are|stays?)(?: left)?|(?:isn't|aren't|is not|are not)(?: left)?|not left|kein\\w* (?:\\w+ ){0,3}(?:an|offen)|nicht mehr an")
    /// What English puts before "on" and "off".
    private static let puts = "(?:turn(?:s|ed)?|switch(?:e[sd])?|go(?:es)?|is|are|put|pop|flick|flip|stick|knock|shut|power|have|get|leave|left|keep|bring|come|comes)"

    private static let on = SentencePattern("\(puts)(?: [\\w']+){0,8} on|fire up|light up|boost|runs?|(?<![离離打解公分])[开開](?![关關始会會心门門窗])|(?:lights?|lamps?|fan|heater|tv) on|on$|use|activate|start|starte|launch|lance|demarre|avvia|inicia\\w*|arranca\\w*|(?:ein|an)$|(?:ein|an)(?:schalt|mach|geh)\\w*|angeht|eingeschaltet|encender|enciend\\w*|encendid[oa]s?|prend[ea]\\w*|allum\\w*|actif|activ(?:e|ee|es|ees)|accend\\w*|acces[oaie]|lig(?:a|ue|ar|ado|ada|uem)|acend\\w*|aces[oa]s?|つけ\\w*|点け\\w*|点灯|オン|ついた|ついて|켜\\w*|켜진|打开|開啟|开启|开灯|開燈")
    private static let off = SentencePattern("\(puts)(?: [\\w']+){0,8} off|(?:turn|switch) of(?= the| all| my| every)|(?:lights?|lamps?) out|go(?:es)? dark|put out|cut(?: the)?|shut down|(?:lights?|lamps?|fan|heater|tv) off|off$|kill|deactivate|stop|stoppe|arrete|ferma|pare|aus$|aus(?:schalt|mach|geh)\\w*|ausgeht|ausgeschaltet|apag\\w*|etein\\w*|eteign\\w*|desactiv\\w*|spegn\\w*|spent[oaie]|deslig\\w*|desat\\w*|消し\\w*|消す|消え\\w*|消灯|オフ|꺼\\w*|끄\\w*|关闭|關閉|关掉|關掉|关灯|關燈")
    private static let open = SentencePattern("open(?:s|ed|ing)?|raise|pull up|alza\\w*|monte[rz]?|leve[rz]?|sob[ea]|suba|up|auf$|auf(?:geh|mach|fahr)\\w*|hoch(?:fahr\\w*)?|offne\\w*|geoffnet|offen|abr[aei]\\w*|abiert[oa]s?|sub[ea]\\w*|ouvr\\w*|ouvert\\w*|apr[eai]\\w*|apert[oaie]|abert[oa]s?|開い\\w*|開け\\w*|開く|열\\w*|열리\\w*|올려\\w*|올리\\w*|上げ\\w*|打开|打開|拉开|升起")
    private static let closed = SentencePattern("clos(?:e|es|ed|ing)|shut|lower|drop|abbassa\\w*|baisse[rz]?|baix[ea]\\w*|down|zu$|zu(?:geh|mach|fahr)\\w*|runter(?:fahr\\w*)?|schliess\\w*|geschlossen|cierr\\w*|cerrad[oa]s?|cerrar|baj[ae]\\w*|ferm\\w*|chiu\\w*|fech\\w*|閉\\w*|닫\\w*|내려\\w*|내리\\w*|下げ\\w*|下ろ\\w*|关上|關上|关闭|關閉|拉上|放下")
    private static let locked = SentencePattern("lock(?:s|ed)?|sperr\\w*(?: \\w+){0,4} ab|(?:ab|zu)sperr\\w*|schliess\\w*(?: \\w+){0,4} ab|(?:cierr\\w*|cerrar)(?: \\w+){0,5} con llave|(?:chiu\\w*)(?: \\w+){0,5} a chiave|ferme\\w*(?: \\w+){0,5} a cle|fech\\w*(?: \\w+){0,5} (?:a|com) chave|abschliess\\w*|abgeschlossen|verriegel\\w*|bloque\\w*|verrouill\\w*|blocc\\w*|tranc\\w*|tranqu\\w*|施錠\\w*|鍵を(?:全部|すべて|全て|ぜんぶ)?かけ\\w*|잠\\w*|锁上|鎖上|上锁|锁门")
    private static let unlocked = SentencePattern("unlock(?:s|ed)?|aufschliess\\w*|aufgeschlossen|entriegel\\w*|desbloque\\w*|deverrouill\\w*|sblocc\\w*|destranc\\w*|destranqu\\w*|解錠\\w*|鍵を開け\\w*|잠금 ?해제\\w*|解锁|解鎖|开锁|開鎖")
    private static let above = SentencePattern("above|over|more than|higher|exceeds?|hotter|warmer|rises?|more humid|uber|mehr als|hoher|steigt|warmer|por encima|mas de|mas alt[oa]|sub[ea]|super[ae]|plus de|plus chaud|au-dessus|depass\\w*|monte|sopra|piu di|piu cald[oa]|sal[eg]a?|acima|mais de|mais quente|pass(?:ar|a|e) de|ultrapass\\w*|超え\\w*|以上|上回\\w*|高于|高於|超过|超過|넘\\w*|이상|높\\w*")
    private static let below = SentencePattern("below|under|less than|lower than|colder|cooler|drops?|falls?|unter|weniger als|kalter|sinkt|fallt|debajo|menos de|mas fri[oa]|baj[ae]|sous|moins de|plus froid|descend\\w*|au-dessous|sotto|meno di|piu fredd[oa]|scend\\w*|abaixo|mais fri[oa]|cair|cai|下回\\w*|以下|下が\\w*|低于|低於|떨어\\w*|이하|낮\\w*|미만")

    // MARK: - Colours

    static let colors: [(color: NamedColor, pattern: SentencePattern)] = [
        (.warmWhite, .init("warm(?:er|es)? ?(?:white|weiss\\w*|light)|warmweiss|warme?s? licht|blanco calido|blanc chaud|bianco caldo|branco quente|luz (?:calida|quente)|lumiere chaude|luce calda|電球色|暖色|暖かい白|温かい白|暖白\\w*|暖[黃黄]?光|[黃黄]光|燈泡色|灯泡色|전구색|따뜻한")),
        (.coldWhite, .init("white|(?:cold|cool) light|(?:kalt)?weiss\\w*|kalte?s? licht|blanc[oa]?|blanche|bianc[oa]|branc[oa]|luz fria|lumiere froide|luce fredda|白(?!天)\\w*|冷白?光|흰\\w*|하얀\\w*|하얗\\w*|백색|주광색|주백색")),
        (.red, .init("red|rot\\w{0,2}|roj[oa]|rouge|ross[oa]|vermelh[oa]|レッド|赤\\w*|(?<![粉桃])[红紅]\\w*|빨간\\w*|빨강\\w*|빨갛\\w*|레드")),
        (.orange, .init("orange\\w*|naranja|arancio\\w*|laranja|オレンジ\\w*|橙\\w*|橘\\w*|주황\\w*|오렌지")),
        (.yellow, .init("yellow|gelb\\w*|amarill[oa]|jaune|giall[oa]|amarel[oa]|イエロー|黄\\w*|黃\\w*|노란\\w*|노랑|노랗\\w*|옐로\\w*")),
        (.green, .init("green|grun\\w*|verde|vert|グリーン|(?<![藍蓝青水])[緑绿綠](?!松石)\\w*|초록\\w*|녹색|연두\\w*|그린")),
        (.turquoise, .init("turquoise|cyan|cian[oa]?|turkis\\w*|turquesa|turchese|ターコイズ|シアン|水色|青緑|青色|[藍蓝青][綠绿]\\w*|[绿綠]松石\\w*|湖水[綠绿藍蓝]|土耳其[藍蓝]|청록\\w*|하늘색|시안|민트")),
        (.blue, .init("blue|blau\\w*|azul|bleue?|blu|azzurr[oa]|ブルー|青\\w*|蓝\\w*|藍\\w*|파란\\w*|파랑|파랗\\w*|블루|남색")),
        (.purple, .init("purple|violet\\w*|lila|lilla|lilas|purpura|morad[oa]|viola|rox[oa]|パープル|紫\\w*|보라\\w*|퍼플|바이올렛|자주\\w*")),
        (.pink, .init("pink\\w*|rosa|rose|fucsia|ピンク\\w*|粉\\w*|桃[红紅]\\w*|분홍\\w*|핑크"))
    ]

    static func color(in text: String) -> NamedColor? {
        // 青色 is blue in Japanese, which is written with kana, and cyan in Chinese
        if text.contains("青色"), text.unicodeScalars.contains(where: { (0x3040...0x30FF).contains($0.value) }) {
            return .blue
        }
        let text = SentenceText(text)
        return colors.first { !text.matches($0.pattern).isEmpty }?.color
    }

    // MARK: - What HomeKit doesn't know or do

    static let impossible: [(topic: ImpossibleTopic, pattern: SentencePattern)] = [
        (.weather, .init("rain\\w*|snow\\w*|wind|windy|storm\\w*|weather|forecast|sunny|cloudy|regnet|regen|schnei\\w*|sturm\\w*|wetter|sonnig|lluev\\w*|lluvia|llov\\w*|niev\\w*|viento|tormenta|soleado|pleut|pleuv\\w*|pluie|neige\\w*|vent|orage|meteo|piov\\w*|pioggia|nevic\\w*|vento|temporale|chov\\w*|chuva|neva\\w*|tempestade|天気|雨\\w*|雪\\w*|風が\\w*|天气|天氣|下雨|下雪|刮风|刮風|날씨|비가|비 오\\w*|눈이 오\\w*|바람\\w*")),
        (.doorbell, .init("doorbell|(?:door ?)?bell rings?|someone rings|rings? the bell|klingel\\w*|es lautet|timbre|llaman a la puerta|sonne\\w* a la porte|sonnette|campanello|suona\\w* alla porta|campainha|呼び鈴\\w*|インターホン\\w*|チャイム\\w*|门铃\\w*|門鈴\\w*|초인종\\w*")),
        (.phone, .init("phone|calls? me|text message|handy|telefon\\w*|anruf\\w*|llam(?:a|an|ada)|telefono|telephone|appelle|chiama\\w*|telefone|電話\\w*|电话\\w*|전화\\w*")),
        (.sleep, .init("asleep|sleep\\w*|awake|wakes?|woke|go(?:es)? to bed|schlaf(?!zimmer)\\w*|einschlaf\\w*|aufwach\\w*|wach|ins bett|duerm\\w*|dormi(?!torio)\\w*|despiert\\w*|acost\\w*|dort|dorm\\w*|reveill\\w*|couch(?:e|er|es)(?! d)|svegli\\w*|acord\\w*|寝たら|眠\\w*|起きたら|睡\\w*|醒\\w*|자면|잠들\\w*|일어나\\w*")),
        (.entertainment, .init("music|songs?|jazz|playlist|podcasts?|spotify|netflix|youtube|say|announce|speak|musik|lied|lieder|spotify|musica|cancion\\w*|musique|chansons?|canzon[ei]|musicas?|cancao|音楽\\w*|曲を\\w*|音乐\\w*|音樂\\w*|播放\\w*|음악\\w*|노래\\w*")),
        (.message, .init("notif\\w*|messages?|text me|tell me|remind\\w*|e-?mail|sms|whatsapp|benachrichtig\\w*|nachricht\\w*|sag mir|erinner\\w*|avisa\\w*|mensajes?|recuerda\\w*|previens\\w*|envoie\\w*|rappelle\\w*|avvis\\w*|messaggi\\w*|ricorda\\w*|avise\\w*|mensage\\w*|lembr\\w*|通知\\w*|メッセージ\\w*|知らせ\\w*|提醒\\w*|消息|알림\\w*|알려\\w*|메시지\\w*")),
        (.shopping, .init("order(?: me)?|buy|pizza|bestell\\w*|kauf\\w*|pide|pideme|compra\\w*|commande\\w*|achet\\w*|ordina\\w*|peca|encomend\\w*|注文\\w*|買っ\\w*|购买|購買|订购|주문\\w*"))
    ]

    static func impossible(in text: String, among topics: [ImpossibleTopic]) -> ImpossibleTopic? {
        let text = SentenceText(text)
        return impossible.first { topics.contains($0.topic) && !text.matches($0.pattern).isEmpty }?.topic
    }

    // MARK: - Kinds of devices

    /// For devices that are named without what they are: "Bathroom sensor".
    static let kinds: [(types: [String], pattern: SentencePattern)] = [
        ([CharacteristicTypes.smokeDetected], .init("smoke|rauch\\w*|humo|fumee|fumo|fumaca|煙\\w*|火災\\w*|烟雾\\w*|煙霧\\w*|연기\\w*|화재\\w*")),
        ([CharacteristicTypes.leakDetected], .init("leaks?|leaking|water leak|flood\\w*|wasser\\w*|leck|fugas?|inund\\w*|fuites?|perdit[ae]|allagament\\w*|vazament\\w*|水漏れ\\w*|漏水\\w*|누수\\w*")),
        ([CharacteristicTypes.carbonDioxideLevel, CharacteristicTypes.carbonDioxideDetected], .init("co2|co₂|carbon dioxide|kohlendioxid|dioxido de carbono|dioxyde de carbone|anidride carbonica|二酸化炭素|二氧化碳|이산화탄소")),
        ([CharacteristicTypes.currentRelativeHumidity], .init("humid\\w*|feucht\\w*|luftfeucht\\w*|humedad|humed\\w*|humidite|umid\\w*|湿度\\w*|濕度\\w*|습도\\w*")),
        ([CharacteristicTypes.targetTemperature, CharacteristicTypes.targetHeatingCoolingState, CharacteristicTypes.heatingThresholdTemperature], .init("thermostat\\w*|heat|heating|heater|heiz\\w*|calefaccion|termostat\\w*|chauffag\\w*|chauffer|riscaldament\\w*|aqueciment\\w*|aquecedor|暖房\\w*|サーモスタット|暖气|暖氣|恒温器|恆溫器|난방\\w*|온도 조절기")),
        ([CharacteristicTypes.motionDetected], .init("motion|movement|move[sd]?|moving|walks?|walking|beweg\\w*|movimient\\w*|mouvement\\w*|bouge\\w*|moviment\\w*|muov\\w*|mexe\\w*|動き\\w*|人感\\w*|动静|有人经过|移动\\w*|움직임\\w*|움직이\\w*")),
        ([CharacteristicTypes.currentTemperature], .init("temperatur\\w*|degrees|cold\\w*|warm\\w*|hot\\w*|cool\\w*|grad|kalt\\w*|kalter|warmer|heiss\\w*|grados|fri[oa]|calor|caliente|degres|froid|chaud|gradi|fredd[oa]|cald[oa]|graus|quente|気温\\w*|温度\\w*|寒\\w*|暑\\w*|冷|热|熱|온도\\w*|추\\w*|더\\w*"))
    ]

    // MARK: - Evidence

    /// What backs up that a person comes, goes or is home.
    static let people = SentencePattern("home|house|leaves?|leaving|left|arrives?|arriving|comes?|coming|came|away|out|gone|go(?:es)?|here|nobody|no one|no-one|somebody|someone|anyone|everyone|everybody|we|haus|hause|daheim|komm\\w*|geh\\w*|gegangen|weg|verlass\\w*|ankomm\\w*|niemand|jemand|alle|letzte\\w*|erste\\w*|casa|lleg\\w*|salg\\w*|sale\\w*|va\\w*|vuelv\\w*|nadie|alguien|todos|fuera|maison|rentr\\w*|arriv\\w*|par[st]\\w*|quitt\\w*|personne|quelqu'un|absent\\w*|torn\\w*|esc\\w*|nessuno|qualcuno|tutti|via|cheg\\w*|sai\\w*|volt\\w*|embora|ninguem|alguem|fora|.*(?:家|帰|留守|外出|出かけ|誰|在宅|回家|回来|回來|离开|離開|出门|出門|出去|走了|进门|進門|没人|沒人|有人|到家|집|외출|귀가|도착|나가|아무도|누군가).*")
    /// Words that can only be about who is home.
    static let home = SentencePattern("home|(?:i'm|i am|we're|we are|is|get|gets|got|come|comes|coming)(?: not)? back|zu ?hause|nach hause|daheim|(?:a|en|de) casa|(?:a|de) la maison|chez (?:moi|nous)|em casa|帰宅\\w*|在宅\\w*|外出\\w*|留守\\w*|家に\\w*|家を\\w*|回家\\w*|到家\\w*|在家\\w*|离家\\w*|離家\\w*|집에\\w*|집을\\w*|귀가\\w*|외출\\w*")
    /// What backs up one of this Mac's own sensors.
    static let thisMac = SentencePattern("mac\\w*|computer|laptop|desk|mic\\w*|mik\\w*|camera\\w*|kamera|webcam|call|calls|meeting|meetings|video\\w*|zoom|teams|facetime|anruf|telefonie\\w*|besprechung|konferenz|rechner|ordenador|microfono|camara|llamada|reunion|micro\\w*|appel|reunion|ordinateur|visio\\w*|chiamata|riunione|computador|microfone|chamada|reuniao|.*(?:マイク|カメラ|通話|会議|パソコン|麦克风|麥克風|摄像头|攝影機|通话|通話|会议|會議|电脑|電腦|마이크|카메라|통화|회의|컴퓨터).*")
}
