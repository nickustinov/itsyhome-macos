//
//  PeopleLexicon.swift
//  macOSBridge
//
//  Who comes, goes or is home, in the same languages as TimeLexicon
//

import Foundation

/// Folded: lower case, without accents.
enum PeopleLexicon {

    enum Meaning: Equatable {
        case movement(HomeAutomation.Movement)
        case presence(HomeAutomation.Presence)
    }

    private static let arrives = SentencePattern("(?:arrives?|arriving|returns?|gets? (?:back|home|in)|got home|com(?:e|es|ing) (?:back|home)|(?:am|is|are|'m|'re|'s) back)|(?:nach hause|heim|zuruck) ?(?:komm\\w*|kehr\\w*)|(?:komm\\w*|kehr\\w*)(?: \\w+){0,3} (?:nach hause|heim|zuruck)|heimkomm\\w*|ankomm\\w*|lleg\\w*|vuelv\\w*|regres\\w*|rentr\\w*|arriv\\w*|revien\\w*|torn(?:o|a|i|ano|iamo|are)|rientr\\w*|cheg\\w*|volt(?:o|a|ar|amos|arem|am)|帰宅\\w*|帰っ\\w*|帰る\\w*|回家\\w*|回来\\w*|回來\\w*|到家\\w*|进门\\w*|進門\\w*|도착\\w*|귀가\\w*|집에 오\\w*|돌아오\\w*")
    private static let leaves = SentencePattern("leaves?|leaving|left|goes? out|going out|(?:is|has|have|are) gone|geh(?:e|t|en|st)?|gegangen|weg(?:geh|fahr)\\w*|verlass\\w*|salg\\w*|salir\\w*|sal(?:e|en|imos)|se va\\w*|me voy|me vaya|se (?:han|hayan|habian) ido|se fue\\w*|par(?:s|t|tir|tent|tons|ti|tis|tie)|quitt\\w*|esc(?:e|o|ono|ano|a)|usc\\w*|va via|vanno via|sai(?:o|r|u|a|am|rem)?|saem|embora|外出し\\w*|出かけ\\w*|出掛け\\w*|家を出\\w*|离开\\w*|離開\\w*|离家\\w*|離家\\w*|出门\\w*|出門\\w*|出去\\w*|走了|외출하\\w*|나가\\w*|떠나\\w*")
    /// Italian "a casa" only after a verb: in Portuguese it's "the house".
    private static let atHome = SentencePattern("(?:(?:is|am|are|be)|'s|'m|'re) (?:at |still |not )*(?:home|here)|at home|zu ?hause|daheim|en casa|(?:a|est a) la maison|chez (?:moi|nous)|in casa|(?:sono|siamo|sei|e|sta|stai|stanno|resto|rimango|essere|stare) a casa|em casa|在宅\\w*|家にい\\w*|家に居\\w*|在家\\w*|집에 있\\w*|집에 아무도\\w*|家里有\\w*|家裡有\\w*|家里没\\w*|家裡沒\\w*")
    /// Wins over atHome, which "not at home" also matches.
    private static let away = SentencePattern("(?:(?:am|is|are)|'m|'s|'re) (?:away|out|not home|not at home|not back)|nicht (?:zu ?hause|daheim)|(?:bin|ist|sind) weg|weg (?:bin|ist|sind)|fuera(?: de casa)?|no (?:estoy|esta|estamos|estan|este|estemos|esten) en casa|absent\\w*|pas (?:a la maison|chez (?:moi|nous))|fuori(?: casa)?|non (?:(?:sono|e|siamo|sia|siano) )?(?:a|in) casa|sono via|fora(?: de casa)?|nao (?:estou|esta|estamos|estao|estiver|estivermos|estiverem) em casa|留守\\w*|外出中\\w*|家にいな\\w*|家に居な\\w*|在宅していな\\w*|不在\\w*|不在家\\w*|외출 ?중\\w*|집에 없\\w*")

    /// French "personne" is "nobody" only with "ne": "la première personne" is someone.
    private static let nobody = SentencePattern("nobody|no one|no-one|none of us|niemand\\w*|keine[rn]?|nadie|personne n(?:e|')|y a personne|nessuno|ninguem|誰も\\w*|没有?人|沒有?人|无人|無人|아무도")
    private static let last = SentencePattern("last|everyone|everybody|all|we|both|letzten?|alle|wir|ultim[oa]|todos|todo el mundo|derni\\w+|tous|tout le monde|nous|on|tutti|ultimas?|todo mundo|a gente|最後\\w*|みんな\\w*|全員\\w*|所有人|最后\\w*|大家|我们|我們|都|全家\\w*|每个人|每個人|마지막\\w*|모두|다들|우리\\w*")
    private static let first = SentencePattern("first|erste[rn]?|primer[oa]?|premi\\w+|prim[oa]|primeir[oa]|最初\\w*|第一\\w*|最先\\w*|첫\\w*")
    private static let someone = SentencePattern("somebody|someone|anyone|anybody|people|jemand\\w*|alguien|quelqu'un|qualcuno|alguem|誰か\\w*|有人|任何人|谁|누군가\\w*|누가")
    /// In Spanish, Italian and Portuguese the verb says it.
    private static let me = SentencePattern("i|i'm|i've|im|ich|je|j|yo|llego|vuelvo|regreso|salgo|me voy|me vaya|estoy|io|torno|arrivo|esco|rientro|eu|chego|volto|saio")
    /// Forms that are "I" as often as "she": "cuando llegue", "quando minha esposa chegar".
    /// Taken for "I", but asked.
    private static let maybeMe = SentencePattern("llegue|llegar|vuelva|regrese|salga|torni|arrivi|esca|rientri|chegar|chegue|voltar|sair|saia")
    /// In Japanese, Korean and Chinese one leaves oneself out.
    private static let particular = SentencePattern("\\w*(?:家族|家人|室友|妻|夫|旦那|子供|息子|娘|母|父|老婆|老公|妻子|丈夫|孩子|儿子|女儿|妈|媽|爸|哥|姐|弟|妹|아내|남편|아이|엄마|아빠|가족)\\w*|\\w+さん\\w*")

    static func isKnown(_ word: String) -> Bool {
        [arrives, leaves, atHome, away, nobody, last, first, someone, me, maybeMe, particular].contains { !$0.isMissing(in: word) }
    }

    /// - Returns: nil when the words don't say it plainly. Not exact for one
    ///   particular person, whom HomeKit doesn't tell from the others.
    static func meaning(of words: String) -> (meaning: Meaning, isExact: Bool)? {
        let text = SentenceText(words)
        func says(_ pattern: SentencePattern) -> Bool { !text.matches(pattern).isEmpty }
        let isNobody = says(nobody), isAll = says(last), isFirst = says(first), isSomeone = says(someone)
        let hasNoSpaces = words.unicodeScalars.contains { $0.value >= 0x2E80 }
        let isMe = hasNoSpaces ? !says(particular) : says(me)
        let isMaybeMe = !hasNoSpaces && says(maybeMe)
        /// "I" when said, a guess at "I" when the verb could be anyone's, else someone.
        func person(me: Meaning, someone: Meaning) -> (meaning: Meaning, isExact: Bool) {
            isSomeone ? (someone, true) : isMe ? (me, true) : isMaybeMe ? (me, false) : (someone, false)
        }

        switch (says(arrives), says(leaves), says(atHome), says(away)) {
        case (true, false, _, _) where !isNobody:
            if isFirst || isAll { return (.movement(.firstArrives), isFirst) }
            return person(me: .movement(.iArrive), someone: .movement(.anyoneArrives))
        case (false, true, _, _) where !isNobody:
            if isAll { return (.movement(.lastLeaves), true) }
            return person(me: .movement(.iLeave), someone: .movement(.anyoneLeaves))
        case (false, false, _, true):
            if isNobody { return nil }
            if isAll { return (.presence(.nobodyHome), true) }
            return isMe ? (.presence(.iAmAway), true) : isMaybeMe ? (.presence(.iAmAway), false) : nil
        case (false, false, true, false):
            if isNobody { return (.presence(.nobodyHome), true) }
            // "Everyone is home" isn't something HomeKit can wait for
            if isAll { return (.presence(.someoneHome), false) }
            return person(me: .presence(.iAmHome), someone: .presence(.someoneHome))
        default:
            return nil
        }
    }
}
