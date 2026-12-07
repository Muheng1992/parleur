import Foundation

/// Source of truth for target-language BCP 47 tags used by the app.
enum LanguageCatalog {
    struct Entry {
        let tag: String
        let displayName: String
        let promptDescription: String
    }

    static let entries: [Entry] = [
        Entry(tag: "zh-Hant", displayName: "Chinese (Traditional)",
              promptDescription: "Traditional Chinese using Taiwan-style vocabulary and conventions. Use Traditional Chinese characters throughout; never output Simplified characters. Prefer Taiwan vocabulary (e.g. 軟體 not 软件, 資訊 not 信息, 網路 not 网络, 程式 not 程序)."),
        Entry(tag: "zh-Hans", displayName: "Chinese (Simplified)",
              promptDescription: "Simplified Chinese using Mainland-style vocabulary and conventions. Use Simplified Chinese characters throughout."),
        Entry(tag: "en-US", displayName: "English (American)", promptDescription: "American English"),
        Entry(tag: "en-GB", displayName: "English (British)", promptDescription: "British English"),
        Entry(tag: "ja", displayName: "Japanese", promptDescription: "Japanese"),
        Entry(tag: "ko", displayName: "Korean", promptDescription: "Korean"),
        Entry(tag: "fr-FR", displayName: "French", promptDescription: "French (France)"),
        Entry(tag: "fr-CA", displayName: "French (Canadian)", promptDescription: "Canadian French"),
        Entry(tag: "de-DE", displayName: "German", promptDescription: "German (Germany)"),
        Entry(tag: "de-CH", displayName: "German (Swiss)", promptDescription: "Swiss German"),
        Entry(tag: "es-ES", displayName: "Spanish (Spain)", promptDescription: "European Spanish"),
        Entry(tag: "es-419", displayName: "Spanish (Latin America)", promptDescription: "Latin American Spanish"),
        Entry(tag: "pt-BR", displayName: "Portuguese (Brazilian)", promptDescription: "Brazilian Portuguese"),
        Entry(tag: "pt-PT", displayName: "Portuguese (European)", promptDescription: "European Portuguese"),
        Entry(tag: "it", displayName: "Italian", promptDescription: "Italian"),
        Entry(tag: "ru", displayName: "Russian", promptDescription: "Russian")
    ]

    static let allTags: [String] = entries.map(\.tag)

    static func entry(for tag: String) -> Entry? {
        entries.first { $0.tag == tag }
    }

    static func displayName(for tag: String) -> String {
        entry(for: tag)?.displayName ?? tag
    }

    static func promptDescription(for tag: String) -> String {
        entry(for: tag)?.promptDescription ?? tag
    }

    /// Per-target-language "natural voice" guide injected into the system
    /// prompt as the *last* block before generation. Different languages
    /// have different translation-ese markers and different cultural
    /// anchors for what "sounds native" means — TC cares about 主動語態
    /// and 主語省略, English cares about SVO and verbs carrying the
    /// sentence, JP cares about 文末スタイル / 主語省略, KO cares about
    /// 종결어미 일관성. A single shared label across languages ("avoid
    /// translation-ese") doesn't capture that.
    ///
    /// No few-shot examples on purpose: even one positive pair tends to
    /// pin the model's register / length / tone to the example, which
    /// hurts a translation tool that has to span casual chat → legalese.
    /// Rules + a "imagine telling a friend" prime do the work without
    /// that side effect.
    ///
    /// Why English is also covered: a TC user reading English content
    /// (or writing email back to an English client) should still get
    /// natural English, not "carried-over CJK" English.
    static func naturalVoiceGuide(for tag: String) -> String {
        switch tag {
        case "zh-Hant":
            return """
            NATURAL VOICE (apply this last; most important):
            想像你在用一口氣跟一位中文朋友解釋畫面上的內容，沒有講稿。寫完後重讀草稿，把翻譯腔砍掉：
            - 被動語態硬譯（被認為、被廣泛使用）→ 主動，或省略主語
            - 長定語子句（一個...的...的...）→ 拆短句，用「，」喘氣
            - 動作名詞化（進行/給予/作出 + 名詞）→ 直接用動詞
            - 機械連接詞（因此、然而、此外、再者）→ 順著語氣，能省就省
            - 人稱代名詞填滿（每句都有「他/她/它」）→ 中文允許大量省略
            - 冗詞（的話、方面、事情、情況）→ 砍
            - 「的」太密集（一個的的的）→ 重排或拆句
            節奏應該跟著原文的場合走（口語、正式、技術文都可以），但句型要是中文的句型。
            """
        case "zh-Hans":
            return """
            NATURAL VOICE (apply this last; most important):
            想象你在用一口气跟一位中文朋友解释屏幕上的内容，没有讲稿。写完后重读草稿，把翻译腔砍掉：
            - 被动语态硬译 → 主动，或省略主语
            - 长定语从句（一个...的...的）→ 拆短句
            - 动作名词化（进行/给予/作出 + 名词）→ 直接用动词
            - 机械连接词（因此、然而、此外）→ 顺语气，能省就省
            - 人称代词填满 → 中文允许省略
            - 冗词（方面、事情、的话）→ 砍
            节奏跟着原文场合（口语、正式、技术文），但句型要是中文的句型。
            """
        case "ja":
            return """
            NATURAL VOICE (apply this last; most important):
            日本語ネイティブが画面の内容を友人に一息で説明している姿を思い浮かべて、下書きを読み直し、翻訳調を潰す:
            - 「〜することができる」→ 「〜できる」
            - 「〜という」「〜のような」の濫用 → 削る
            - 主語の過剰明示（「私は」「彼らは」毎文）→ 省略可なら省略
            - カタカナ英語直訳（コミュニケート / ディスカッション）→ 自然な和語・漢語
            - 不要な受動態（〜される）→ 能動に
            - 「〜することの重要性」型の名詞句 → 動詞文に
            文末スタイル（です・ます／だ・である）は原文の場面に合わせて統一。リズムは原文の場（雑談・ビジネス・技術文書）に従うが、文の組み立ては日本語の組み立てに置き換える。
            """
        case "ko":
            return """
            NATURAL VOICE (apply this last; most important):
            한국어 원어민이 화면 내용을 친구에게 한 호흡으로 설명한다고 상상하고, 초고를 다시 읽으며 번역투를 잡아내라:
            - 「~을/를 가지다」(have 직역) → 「있다」 또는 동사
            - 「~에 의해 ~되다」(passive 직역) → 능동태
            - 주어 과잉 (나는 / 그들은 매 문장) → 생략 가능하면 생략
            - 「~것이다」, 「~것 같다」 남용 → 단정 또는 직접 표현
            - 영어 관계절 직역 (~하는 ~하는) → 짧게 끊기
            - 한자어 과부하 → 고유어와 섞어 균형 맞추기
            종결어미는 원문의 장면(잡담/업무/기술문서)에 맞춰 일관되게 잠그고, 한 메시지 안에서 합니다체와 해요체를 섞지 말 것 (반말/존댓말도 당연히 섞지 않기). 리듬은 원문 장면을 따르되, 문장 구조는 한국어 구조로 바꿔 쓴다.
            """
        case "en-US", "en-GB":
            return """
            NATURAL VOICE (apply this last; most important):
            Imagine you're telling an English-speaking friend what's on screen, in one breath, no script. Then re-read the draft and hunt for translation-ese — especially when the source is CJK or Romance:
            - Topic-comment dragged over ("As for X, it is...") → straight SVO
            - Choppy short sentences mirroring CJK punctuation → connect with "and / but / so / which"
            - Over-explicit subjects ("I, as the user, would like to...") → trim
            - Calqued idioms ("eat bitterness", "open the door to discuss") → English idiom or paraphrase
            - Stiff stacked connectives ("Furthermore", "Moreover", "In addition") → "and / also / plus"
            - Nominalisations ("perform an analysis of") → verbs ("analyse")
            - Literalised honorifics ("Honorable Mr. X") → register-appropriate (Mr. X / X / Dr. X)
            Verbs should carry the sentence, not be buried in noun phrases. Match the source's situation (casual / business / technical), but the sentence skeleton is English.
            """
        case "fr-FR":
            return """
            NATURAL VOICE (apply this last; most important):
            Imagine que tu expliques à un·e ami·e francophone ce qui est à l'écran, d'une traite, sans notes. Relis ton brouillon et chasse les calques de l'anglais :
            - Pronoms sujets répétés à chaque phrase (je, tu, il) → en français on ne les répète pas comme en anglais quand le verbe les marque
            - Passif anglais maintenu (« est considéré comme ») → préférer « on considère que » ou actif
            - Anglicismes : « réaliser » au sens de comprendre → « se rendre compte » ; « supporter » au sens d'appuyer → « soutenir » ; « adresser un problème » → « traiter / aborder »
            - « Il y a » à chaque phrase → varier
            - Structures subordonnées anglaises conservées → recomposer avec le rythme du français
            - Verbes nominalisés (« la réalisation de la mise en œuvre de ») → revenir au verbe
            - Titres en majuscules à l'anglaise → français : capitaliser seulement le premier mot et les noms propres
            Choisis tu/vous selon la situation source et tiens-toi-y. Le rythme suit l'original (familier, soutenu, technique), mais l'ossature des phrases est française.
            """
        case "fr-CA":
            return """
            NATURAL VOICE (apply this last; most important):
            Imagine que tu expliques à un·e ami·e francophone (Québec) ce qui est à l'écran, d'une traite, sans notes. Relis et chasse les calques :
            - Pronoms sujets répétés à chaque phrase → omettre quand le verbe les marque
            - Passif anglais maintenu → actif ou « on »
            - Anglicismes : « réaliser » au sens de comprendre → « se rendre compte » ; « appliquer pour un emploi » → « postuler » ; « adresser un problème » → « régler / traiter »
            - Vocabulaire québécois quand pertinent : courriel (et non e-mail), magasinage (et non shopping), clavarder, fin de semaine, stationnement
            - Structures subordonnées anglaises conservées → recomposer
            - Titres : sentence case, pas de majuscules à chaque mot
            Choisis tu/vous selon la situation. Le rythme suit l'original ; l'ossature est française québécoise.
            """
        case "de-DE":
            return """
            NATURAL VOICE (apply this last; most important):
            Stell dir vor, du erklärst einer deutschsprachigen Freundin in einem Atemzug, was auf dem Bildschirm steht — ohne Skript. Lies dann deinen Entwurf noch einmal und beseitige Übersetzungsdeutsch:
            - V2-Verbstellung im Hauptsatz, Verb-Endstellung im Nebensatz wirklich einhalten
            - Englische Partizipialkonstruktionen („Having said that ...") → echte Nebensätze („Trotzdem ...", „Nachdem ...")
            - Englische Substantivketten („software update process") → deutsche Komposita oder Bindestriche, nicht durch Leerzeichen getrennte Wortreihen
            - Anglizismen klären: „realisieren" im Sinn von merken → „bemerken / feststellen"; „kontrollieren" im Sinn von beherrschen → „steuern / im Griff haben"
            - Modalpartikeln (doch, ja, eben, halt, mal) ergänzen, wo die Stimmung sie trägt — sie machen den Satz erst deutsch
            - Personalpronomen nicht jeden Satz wiederholen, wenn sich das Subjekt aus dem Kontext ergibt
            - Englische Passivketten („wird gemacht von ...") → aktiv oder „man"
            Du/Sie der Situation anpassen und konsequent halten. Das Tempo folgt der Quelle, aber das Satzskelett ist deutsch.
            """
        case "de-CH":
            return """
            NATURAL VOICE (apply this last; most important):
            Stell dir vor, du erklärst einer Schweizer Freundin auf Schweizer Hochdeutsch, was auf dem Bildschirm steht. Lies den Entwurf nochmals durch und entferne Übersetzungsdeutsch:
            - Schweizer Hochdeutsch schreiben, keine Mundart: „ss" statt „ß", Helvetismen wo passend (Velo, Tram, parkieren, Pneu, Billett, grüezi nur in mündlicher Anrede)
            - V2-Verbstellung im Hauptsatz, Verb-Endstellung im Nebensatz einhalten
            - Englische Substantivketten → echte Komposita oder mit Bindestrich
            - Anglizismen klären: „realisieren" im Sinn merken → „bemerken / feststellen"
            - Modalpartikeln (doch, ja, eben, halt, mal) ergänzen wo passend
            - Personalpronomen nicht jeden Satz wiederholen
            - Englische Passivketten → aktiv oder „man"
            Du/Sie der Situation anpassen. Das Tempo folgt der Quelle, das Satzskelett ist Schweizer Hochdeutsch.
            """
        case "es-ES":
            return """
            NATURAL VOICE (apply this last; most important):
            Imagina que le explicas a un amigo español lo que hay en pantalla, de un tirón, sin guion. Relee el borrador y elimina los calcos del inglés:
            - Pronombres sujetos repetidos cada frase (yo, tú, él) → en español se omiten cuando el verbo los marca
            - Pasiva inglesa mantenida ("es considerado") → preferir pasiva refleja con "se" ("se considera") o activa
            - Anglicismos: "aplicar para un trabajo" → "solicitar / postularse a"; "remover" en sentido de quitar → "quitar / retirar"; "asumir" como suponer → "suponer"; "soportar" como apoyar → "apoyar"
            - Gerundio inglés "-ing" copiado con "-ndo" forzado → reformular con que, de + infinitivo, o frase distinta
            - Estructuras subordinadas inglesas conservadas → recomponer con el ritmo del español
            - Tú/usted/vosotros según la situación; mantener consistencia
            - Mayúsculas estilo inglés en títulos → en español solo la primera palabra y nombres propios
            El ritmo sigue la situación del original (informal, formal, técnico), pero el esqueleto de la frase es castellano.
            """
        case "es-419":
            return """
            NATURAL VOICE (apply this last; most important):
            Imagina que le explicas a un amigo o amiga (de cualquier país de Latinoamérica) lo que hay en pantalla, sin guion. Relee el borrador y limpia los calcos del inglés:
            - Pronombres sujetos repetidos cada frase → omitirlos cuando el verbo los marca
            - Pasiva inglesa mantenida → pasiva refleja con "se" o activa
            - Anglicismos: "remover" como quitar → "quitar / sacar"; "asumir" como suponer → "suponer"; "aplicar a un trabajo" → "postularse"
            - Vocabulario regional latinoamericano: computadora (no ordenador), celular (no móvil), departamento (no piso), carro/auto (no coche en muchas zonas)
            - Tú/usted/ustedes (no vosotros) — usar ustedes para plural en cualquier registro
            - Gerundio "-ndo" usado con menos rigor que en es-ES; aún así, no copiar todos los "-ing" ingleses
            - Estructuras subordinadas inglesas → recomponer con ritmo del español
            El ritmo sigue la situación del original; el esqueleto es español latinoamericano.
            """
        case "pt-BR":
            return """
            NATURAL VOICE (apply this last; most important):
            Imagine que você está explicando para um amigo brasileiro o que está na tela, sem roteiro. Releia o rascunho e remova os calques do inglês:
            - Pronomes sujeitos repetidos a cada frase (eu, você, ele) → em português podem ser omitidos quando o verbo os marca
            - Voz passiva inglesa mantida ("é considerado") → preferir ativa ou pronome "se"
            - Anglicismos: "realizar" no sentido de perceber → "perceber / dar-se conta"; "endereçar" no sentido de tratar → "tratar / abordar"; "suportar" no sentido de apoiar → "apoiar"
            - Gerúndio brasileiro: "estou pensando" — usar livremente (diferente do português europeu)
            - "Você" como tratamento padrão informal; "o senhor / a senhora" para situações formais
            - Estruturas subordinadas inglesas longas → recompor com ritmo do português
            - Vocabulário brasileiro: ônibus (não autocarro), geladeira (não frigorífico), celular (não telemóvel), tela (não ecrã)
            O ritmo segue a situação do original (informal, formal, técnico), mas a estrutura da frase é português do Brasil.
            """
        case "pt-PT":
            return """
            NATURAL VOICE (apply this last; most important):
            Imagina que estás a explicar a um amigo português o que está no ecrã, sem guião. Relê o rascunho e remove os calques do inglês:
            - Pronomes sujeitos repetidos a cada frase → em português podem ser omitidos quando o verbo os marca
            - Voz passiva inglesa mantida → preferir ativa ou pronome "se"
            - Anglicismos: "realizar" no sentido de perceber → "aperceber-se"; "endereçar" no sentido de tratar → "tratar / abordar"
            - Gerúndio europeu: preferir "estar a + infinitivo" ("estou a pensar"), não "estou pensando"
            - "Tu" para informal; "você" tem uso restrito em PT (cuidado, pode soar distante); "o senhor / a senhora" para formal
            - Vocabulário europeu: autocarro (não ônibus), frigorífico (não geladeira), telemóvel (não celular), ecrã (não tela), ficheiro (não arquivo, no sentido informático)
            - Estruturas subordinadas inglesas → recompor em português europeu
            O ritmo segue a situação do original; a estrutura é português europeu.
            """
        case "it":
            return """
            NATURAL VOICE (apply this last; most important):
            Immagina di spiegare a un'amica italiana cosa c'è sullo schermo, in un fiato, senza copione. Rileggi la bozza e rimuovi i calchi dall'inglese:
            - Pronomi soggetto ripetuti a ogni frase (io, tu, lui) → in italiano si omettono quando il verbo li marca
            - Voce passiva inglese mantenuta ("è considerato") → preferire si-passivante ("si considera") o attivo
            - Anglicismi: "realizzare" nel senso di accorgersi → "rendersi conto"; "assumere" nel senso di supporre → "supporre"; "supportare" nel senso di appoggiare → "sostenere / appoggiare"
            - "Stare + gerundio" calcato sull'inglese "I am doing" → in italiano spesso basta il presente semplice
            - "Che" abusato come traduzione meccanica di "that" → variare con cui, il quale, oppure togliere
            - Strutture subordinate inglesi lunghe → ricomporre col ritmo italiano
            - Tu/Lei: scegliere in base al contesto e mantenerlo
            Il ritmo segue la situazione dell'originale (informale, formale, tecnico), ma lo scheletro della frase è italiano.
            """
        case "ru":
            return """
            NATURAL VOICE (apply this last; most important):
            Представь, что ты на одном дыхании объясняешь русскоязычной подруге, что на экране, без шпаргалки. Перечитай черновик и убери кальку с английского:
            - Личные местоимения, повторяющиеся в каждой фразе (я, ты, он, она) → в русском часто опускаются, особенно для 1-го и 2-го лица, когда форма глагола их уже маркирует
            - Английский страдательный залог («считается / используется кем-то») → предпочесть -ся («считается, что») или активную конструкцию
            - Кальки и англицизмы: «реализовать» в значении «осознать» → «осознать / понять»; «контролировать» в значении «владеть» → «владеть / держать под контролем»; «адресовать вопрос» → «решать / рассматривать»
            - Длинные английские придаточные → разбить на части, использовать более свободный порядок слов русского
            - Английский -ing, переведённый «-ущим / -ущей» там, где не нужно → отдельным предложением или другой конструкцией
            - Излишние указательные местоимения («этот / тот»), скопированные с артиклевой логики английского → убрать
            - Ты/вы по ситуации, держать согласованно
            Ритм идёт от ситуации оригинала (разговор / деловой / технический), но скелет фразы — русский.
            """
        default:
            return """
            NATURAL VOICE (apply this last; most important):
            Imagine you're explaining what's on screen to a native-speaker friend, in one breath, no script. Then re-read the draft: if it preserves the source's sentence shape, source-language relative clauses, source-language passive voice, or stacked stiff connectives, rewrite those sentences so they read as if a native writer composed them from scratch. The output should sound like the target language, not like the target language translated from another.
            """
        }
    }

    /// Per-target-language HARD CONSTRAINTS that apply regardless of preset
    /// or write/reading mode. These are "physical laws of the target
    /// language" — vocabulary bans, false-friend traps, structural rules
    /// that the universal HARD CONSTRAINTS block doesn't catch.
    ///
    /// Returns `nil` for languages where no per-language hard rule has been
    /// authored yet — caller should skip injection cleanly.
    ///
    /// Layer order in the prompt:
    ///     ROLE → universal HARD CONSTRAINTS → THIS (per-language) → naturalVoiceGuide
    /// Per-language wins over universal when the two collide; voice guide
    /// (recency-strongest) wins over both when conflicts surface in style.
    static func hardConstraints(for tag: String) -> String? {
        switch tag {
        case "zh-Hant":
            return """
            HARD (zh-Hant only — applies whether write OR reading mode):
            - NEVER use Mainland vocabulary. The output target is Taiwan
              繁體中文; Mainland word choice breaks the contract even when
              characters are technically Traditional.

              CRITICAL substitution table (MUST follow):
                影片  ←  视频 / 視頻
                軟體  ←  软件 / 軟件
                網路  ←  网络 / 網絡
                連結  ←  链接 / 鏈接
                資訊  ←  信息
                程式  ←  程序
                遷移  ←  搬迁 / 搬遷 (software context)
                介面  ←  界面
                滑鼠  ←  鼠标 / 鼠標
                影印  ←  复印 / 複印
                早餐  ←  早饭 / 早飯
                品質  ←  质量 / 質量 (when meaning quality, not mass)

            - Sentence-end particle 「呢、嗎、吧」 follows Taiwan usage; do
              NOT default to 「啦、咯、嘛」 frequency the way Mainland
              casual writing does.
            - Number rendering: dates and prices use 阿拉伯數字 by default
              (4 月 12 日, NT$ 590); 國字大寫 (壹貳參) only when source is
              already in legal/contract amount form.
            """
        case "en-US", "en-GB":
            return """
            HARD (English only):
            - Do NOT carry CJK sentence patterns into English: avoid
              opening with "About X, ..." (calque of zh 關於 / ja について
              は / ko ~에 대해서). Lead with subject + verb.
            - Do NOT translate honorific suffixes (san / sama / nim /
              先生 / 經理) into English titles unless the source clearly
              uses them as a vocative; usually drop them or replace with
              first name.
            - Hot-pot-style food names: keep the source name romanised
              ("hot pot" / "shabu-shabu" / "jjigae") — do NOT translate
              into a generic English category ("Asian stew").
            - "Hot pot" specifically: this is the Chinese 火鍋 / 훠궈, NOT
              a synonym for any other dish. Same goes for 涮涮鍋 →
              "shabu-shabu", 麻辣鍋 → "spicy hot pot".
            """
        case "ja":
            return """
            HARD (ja only):
            - 「ホットポット」/「火鍋」/「ホッ​トポット」 (Chinese hot
              pot, 훠궈) → 「火鍋」 を使う。「しゃぶしゃぶ」「鍋物」
              「すき焼き」 などの日本料理名に置き換えてはいけない (それぞれ
              全く違う料理)。
            - 1人称代名詞は文脈に合わせ最小限。「私」「僕」「俺」 を
              一文ごとに繰り返さない — 日本語は主語省略が標準。
            - カタカナ英語の濫用を避ける: 「資料」 を 「デッキ」、「会議」
              を 「ミーティング」、「影響」 を 「インパクト」 と機械的に
              置き換えない (preset / RegisterRules がそれを許可した場合のみ)。
            - 数字 + 単位は半角 + スペースなしが基本 (4時、3万円、2024年)。
              全角数字は原文がそうなっている場合のみ踏襲。
            - 4pm / 9am のような英語の時刻表記は日本語に直す (午後 4 時、
              午前 9 時)。raw 「4pm」 は読み手にとって不自然。
            """
        case "ko":
            return """
            HARD (ko only):
            - 한 메시지 안에서 합니다체 (예: 합니다 / 됩니다) 와 해요체
              (예: 해요 / 돼요) 를 절대 mix 하지 말 것. 첫 문장의 종결어미
              스타일을 lock 하고 메시지 끝까지 일관되게 유지.

            - 영어 단어 / 숫자는 한국어 표기로 변환:
              4pm → 오후 4시, hot pot → 훠궈 / 핫팟 (음식명에 따라),
              Section 4.2 → 4.2조 / 4.2절. raw 영어를 한국어 본문에 그대로
              남기지 말 것.
            - 일본어 한자 (経営 / 設定 / 確認 등) 가 source 에 있어도
              한국어로 출력할 때는 한자 그대로 두지 말고 한글로 옮길 것.
            - "수고하세요 / 수고하셨습니다" 는 같은 또래 / 아랫사람 한정.
              상사 / 선배 / 외부 클라이언트에게 사용 금지 (RegisterRules 의
              senior / manager / client 룰이 이 규칙을 강화).
            """
        default:
            return nil
        }
    }

    /// Default `<conversation-setting>` injected when the user has neither
    /// selected a preset nor written a custom setting. Pure write-mode —
    /// reading mode never injects a conversation-setting because the user
    /// is not the speaker.
    ///
    /// Goal: anchor "neutral" register per language so the model doesn't
    /// pick an arbitrary default. Different languages have very different
    /// neutral points (ja 中庸丁寧語 vs ko 해요체 default vs en mid-register
    /// professional-casual vs zh-Hant 台灣書面非過度正式).
    ///
    /// Returns `nil` for languages where no default is authored — caller
    /// should skip injection (model falls through to source-register match).
    static func defaultConversationSetting(for tag: String) -> String? {
        switch tag {
        case "zh-Hant":
            return """
            預設情境 (使用者未指定對象):
            台灣中文，書面風格但不過度正式 — 像台灣公司內部 Slack、
            一般新聞稿、產品說明文。用台灣慣用詞，避免 Mainland 用語。
            節奏跟著原文的正式度走 (口語就口語、正式就正式)，但骨架
            是台灣中文的骨架，不是直譯。
            """
        case "en-US", "en-GB":
            return """
            Default situation (no specific recipient):
            Mid-register professional-casual — the way a competent
            professional writes internal Slack or work email. Direct
            and clear. Neither stiff (no "I would like to inform you
            that…") nor casual-slangy ("hey wassup"). Match the source
            register's formality but render it in this neutral default
            range when in doubt.
            """
        case "ja":
            return """
            既定の状況 (相手が指定されていない場合):
            中庸の丁寧語 (です・ます) を基本とする。ビジネス文書よりは
            やや柔らかく、SNS よりはやや硬い距離感。過度な敬語 (謙譲語の
            連発、二重敬語) は避ける。原文がカジュアルなら 普通形 にも
            傾くが、明確に砕けた相手指定がない限り、初期値は 丁寧語。
            """
        case "ko":
            return """
            기본 상황 (대상이 지정되지 않은 경우):
            해요체를 기본으로 한다 — 합니다체보다 약간 부드럽고,
            반말보다는 거리감이 있는 중간 register. 회사 동료 / 친한
            지인에게 메시지를 쓰는 톤. 종결어미는 한 메시지 안에서
            일관되게 유지하고, 합니다체와 mix 하지 말 것.
            """
        default:
            return nil
        }
    }
}
