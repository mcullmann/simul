// Erzeugt aus emojibase-data 18.0.0 (MIT), deutsche Namen aus dem Unicode CLDR.
// Enthält nur, was die mitgelieferte Schrift darstellen kann.
// Je Zeile: Emoji, „+“ wenn es Hauttöne gibt, Name und Suchwörter.
const emojiSource = <(String, String)>[
  (
    'Smileys und Gefühle',
    r'''
😀|grinsendes Gesicht|Smiley froh fröhlich haha lachen lol lustig
😃|grinsendes Gesicht mit großen Augen|Mund Smiley fröhlich glücklich lachen lol lustig lächeln offen
😄|grinsendes Gesicht mit lachenden Augen|Mund Smiley fröhlich geschlossen glücklich lol lustig lächeln offen witzig
😁|strahlendes Gesicht mit lachenden Augen|Smiley Zähne fröhlich grinsen happy lustig lächeln
😆|Grinsegesicht mit zugekniffenen Augen|Mund Smiley geschlossen grinsen haha hehe hihi lachen lol lustig offen witzig zusammengekniffen
😅|grinsendes Gesicht mit Schweißtropfen|Mund Smiley lachen lustig lächeln nervös offen schwitzen
🤣|sich vor Lachen auf dem Boden wälzen|Gesicht Smiley Tränen haha hehe lol lustig muahaha rofl witzig
😂|Gesicht mit Freudentränen|Smiley fröhlich haha happy hehe hihi lachen lol lustig muahaha rofl witzig
🙂|leicht lächelndes Gesicht|Smiley
🙃|umgekehrtes Gesicht|Smiley auf dem Kopf lächeln stehen
🫠|schmelzendes Gesicht|Hitze Sarkasmus Smiley auflösen beschämt flüssig sarkastisch schwitzen verschwinden
😉|zwinkerndes Gesicht|Auge Smiley flirten sexy zudrücken zugedrückt zukneifen zuzwinkern
😊|lächelndes Gesicht mit lachenden Augen|Freude Wangen erröten freundlich glücklich rot
😇|lächelndes Gesicht mit Heiligenschein|Engel Smiley brav glücklich lieb seelig
🥰|lächelndes Gesicht mit Herzen|3 HDGDL HDL Herzchen Liebe Smiley anhimmeln bewundern lieb verknallt verliebt verzückt
😍|lächelndes Gesicht mit herzförmigen Augen|Herzen Liebe Smiley glücklich verliebt
🤩|überwältigt|Augen Gesicht Smiley Star Stern aufgeregt grinsen wow
😘|Kuss zuwerfendes Gesicht|Küsschen Smiley flirten küssen lieb
😗|küssendes Gesicht|HDL Knutsch Kuss Smiley flirten xoxo
☺️|lächelndes Gesicht|Smiley Wangen fröhlich rot
😚|küssendes Gesicht mit geschlossenen Augen|Knutsch Kuss Küsschen Smiley Wangen rot
😙|küssendes Gesicht mit lächelnden Augen|Kuss Smiley flirten knutsch
🥲|lachendes Gesicht mit Träne|Freudenträne Smiley berührt dankbar erleichtert gerührt lächeln stolz
😋|sich die Lippen leckendes Gesicht|Sich die Lippen leckender Smiley Smiley Zunge lecker leckeres Essen lächeln
😛|Gesicht mit herausgestreckter Zunge|Smiley bäh lachen lustig ätsch
😜|zwinkerndes Gesicht mit herausgestreckter Zunge|Auge Smiley herausstrecken zudrücken zugedrückt
🤪|irres Gesicht|Auge Augen Smiley groß klein verrückt
😝|Gesicht mit herausgestreckter Zunge und zusammengekniffenen Augen|Smiley bäh ekel herausstrecken igitt schmeck schrecklich zusammenkneifen
🤑|Gesicht mit Dollarzeichen|Geld Mund Smiley Zunge
🤗|Gesicht mit umarmenden Händen|Smiley Umarmung drücken
🤭|verlegen kicherndes Gesicht|Hand Huch Mund Smiley Wangen haha hihi lachen rot
🫢|Gesicht mit offenen Augen und Hand über dem Mund|Erschrecken Erstaunen Furcht OMG Schock Smiley Unglauben Verlegenheit geschockt Überraschung
🫣|Gesicht mit durch die Finger linsendem Auge|Smiley gebannt hervorlugen schüchtern spähen starren verlegen
🤫|ermahnendes Gesicht|Finger Ruhe Smiley leise psst pst ruhig sch
🤔|nachdenkendes Gesicht|Smiley fragen grübeln hm komisch nachdenklich wundern
🫡|salutierendes Gesicht|Aye Militär Respekt Smiley jawohl jawoll ok zu Befehl
🤐|Gesicht mit Reißverschlussmund|Geheimnis Smiley halten schweigen wahren
🤨|Gesicht mit hochgezogenen Augenbrauen|Smiley Zweifel argwöhnisch misstrauen skeptisch stutzig
😐|neutrales Gesicht|Smiley ausdruckslos kommentarlos todernst unbeeindruckt
😑|ausdrucksloses Gesicht|Smiley kommentarlos selbstgefällig unbeeindruckt unglaublich
😶|Gesicht ohne Mund|Smiley kein sprachlos
🫥|gestricheltes Gesicht|Smiley depressiv deprimiert egal introvertiert traurig unsichtbar verschwinden verstecken
😶‍🌫️|Gesicht in Wolken|Gesicht im Nebel Kopf in Wolken geistesabwesend
😏|süffisant lächelndes Gesicht|Mundwinkel Smiley feixen flirten schief
😒|verstimmtes Gesicht|Smiley langweilig traurig unglücklich unzufrieden
🙄|Augen verdrehendes Gesicht|Smiley genervt meinetwegen nerv ohje rollen verrollen
😬|Grimassen schneidendes Gesicht|Smiley Zähne peinlich verziehen
😮‍💨|Gesicht, das ausatmet|Seufz Smiley ausatmen erleichtert erschöpft husten puh pusten schnaufen seufzen
🤥|lügendes Gesicht|Nase Pinocchio Schwindel
🫨|zitterndes Doppelgesicht|Erdbeben OMG Panik Schock Smiley verrückt vibrieren wow überrascht
🙂‍↔️|Kopfschütteln|nein
🙂‍↕️|Kopfnicken|ja
😌|erleichtertes Gesicht|Augen Smiley Zen entspannt geschlossen zufrieden
😔|nachdenkliches Gesicht|Smiley enttäuscht schrecklich traurig verlieren verloren
😪|schläfriges Gesicht|Nacht Smiley gute müde traurig
🤤|sabberndes Gesicht|Smiley
😴|schlafendes Gesicht|Mittagsschlaf Nickerchen Smiley dösen einschlafen gute Nacht gähnen langweilig müde zzz
🫩|Gesicht mit Augenringen|Smiley erschöpft müde schläfrig übermüdet
😷|Gesicht mit Atemschutzmaske|Arzt Bazillen Krankheit Mund Mundschutz Smiley Viren Virus erkältet krank
🤒|Gesicht mit Fieberthermometer|Smiley krank messen
🤕|Gesicht mit Kopfverband|Schmerzen Smiley Verletzung aua autsch
🤢|würgendes Gesicht|Smiley ekel eklig erbrechen grün igitt widerlich Übelkeit übergeben
🤮|kotzendes Gesicht|Smiley brechen erbrechen krank schlecht speien spucken übel übergeben
🤧|niesendes Gesicht|Erkältung Gesundheit Grippe Nase Smiley Taschentuch erkältet hatschi krank putzen
🥵|schwitzendes Gesicht|Fieber Hitze Hitzschlag Smiley Zunge erhitzt fiebrig heiß herausstrecken rot schnaufen
🥶|frierendes Gesicht|Smiley Zähne Zähneklappern bibbern blau eisig erfrieren frostig frösteln kalt unter Null zittern
🥴|schwindeliges Gesicht|Mund Smiley angeheitert angeschwipst angetrunken benebelt berauscht beschwipst betrunken gewellt schwindlig
😵|benommenes Gesicht|Augen Kreuze Smiley ko krank schwindelig schwindlig
😵‍💫|Gesicht mit Spiralen als Augen|Hypnose Höhenangst Smiley hypnotisiert omg schwindelig schwindlig verwirrt wirr
🤯|explodierender Kopf|Gesicht Schock Smiley entsetzt geschockt schockiert unglaublich überwältigt
🤠|Gesicht mit Cowboyhut|Cowgirl Smiley
🥳|Partygesicht|Feier Fest Geburtstag Glückwunsch Hurra Hut Smiley aufgeregt fröhlich Überraschung
🥸|verkleidet|Brille Gesicht Maske Nase Nasenbrille Person Smiley Verkleidung incognito inkognito spionieren verdeckt
😎|lächelndes Gesicht mit Sonnenbrille|Smiley cool
🤓|Strebergesicht|Brille Nerd Schlaumeier Smiley intelligent klug schlau smart
🧐|Gesicht mit Monokel|Smiley elegant reich
😕|verwundertes Gesicht|Smiley keine Ahnung traurig verwirrt weiß nicht
🫤|Gesicht mit schrägem Mund|Smiley enttäuscht genervt hmpf keine Ahnung langweilig skeptisch unsicher zweifelnd
😟|besorgtes Gesicht|Smiley sorgen traurig
🙁|betrübtes Gesicht|Smiley schade traurig
☹️|düsteres Gesicht|Smiley deprimiert stirnrunzelnd traurig
😮|Gesicht mit offenem Mund|erstaunt omg schockiert unglaublich vergessen wow
😯|verdutztes Gesicht|Smiley erstaunt omg sprachlos
😲|erstauntes Gesicht|Smiley nee omg schockiert verwundert
😳|errötetes Gesicht mit großen Augen|Scham Smiley Wangen erröten peinlich rot schämen verlegen überrascht
🥺|bettelndes Gesicht|Augen Kulleraugen Smiley Welpenaugen anflehen bitte bitten flehend groß traurig
🥹|Gesicht, das Tränen zurückhält|Freude Freudentränen Rührung Smiley aufgebracht dankbar gerührt stolz weinen zurückhalten
😦|entsetztes Gesicht|Mund Smiley offen schockiert verwundert
😧|qualvolles Gesicht|Smiley arm leidend vergessen wow
😨|ängstliches Gesicht|Angst besorgt
😰|besorgtes Gesicht mit Schweißtropfen|Angst Angstschweiß Mund nervös offen ängstlich
😥|trauriges aber erleichtertes Gesicht|Schweiß enttäuscht knapp ängstlich
😢|weinendes Gesicht|Smiley Träne traurig
😭|heulendes Gesicht|Smiley Tränen Tränenfluss flennen schluchzen traurig weinen
😱|vor Angst schreiendes Gesicht|Munch Panik omg ängstlich
😖|verwirrtes Gesicht|Smiley bestürzt frustriert konfus verzweifelt
😣|entschlossenes Gesicht|Fokus Konzentration Kopfschmerzen ausdauernd durchhalten konzentrieren
😞|enttäuschtes Gesicht|Smiley leider schade traurig verloren
😓|bedrücktes Gesicht mit Schweiß|Angstschweiß Augen Kopfschmerzen Smiley geschlossen
😩|erschöpftes Gesicht|Fehlschlag Smiley hungrig müde nein unglücklich
😫|müdes Gesicht|Smiley niesen traurig
🥱|gähnendes Gesicht|Smiley gelangweilt langweilig müde schnarch zzz öde
😤|schnaubendes Gesicht|erleichtert gewonnen
😡|schmollendes Gesicht|Rot angelaufener Smiley rot wütend
😠|verärgertes Gesicht|Smiley Wut böse wütend zornig ärgern
🤬|Gesicht mit Symbolen über dem Mund|Schimpfwort Smiley Wut Zensur fluchen schimpfen verdammt wütend Ärger ärgern
😈|grinsendes Gesicht mit Hörnern|Dämon Dämonin Fantasie Märchen Satan Smiley Teufel böse lila violett
👿|wütendes Gesicht mit Hörnern|Dämon Dämonin Fantasie Fantasy Kobold Märchen Satan Teufel Teufelchen böse lila violett
💀|Totenkopf|Gesicht Knochen Märchen Schädel Tod yolo
☠️|Totenkopf mit gekreuzten Knochen|Gesicht Piratenflagge Schädel Tod
💩|Kothaufen|Mist
🤡|Clown-Gesicht
👹|Ungeheuer|Gesicht Japan Maske Monster Märchen Oger gruselig japanisch
👺|Kobold|Gesicht Japan Maske Monster Märchen Tengu Ungeheuer gemein japanisch wütend
👻|Gespenst|Fantasy Geist Gesicht Halloween Märchen Spuk Zunge buh gruselig
👽|Außerirdischer|Alien All Fantasy Gesicht Monster Märchen UFO Weltraum Wesen
👾|Computerspiel-Monster|Gesicht UFO
🤖|Roboter|Gesicht Monster Robotergesicht Roboterkopf
😺|grinsende Katze|Gesicht Katzengesicht Mund Smiley Tier lachen lol lustig offen
😸|grinsende Katze mit lachenden Augen|Gesicht Katzengesicht Smiley Tier
😹|Katze mit Freudentränen|Gesicht Katzengesicht Smiley Tier lachen
😻|lachende Katze mit Herzen als Augen|Gesicht Herzaugen Katzengesicht Liebe Smiley Tier lächeln verliebt
😼|verwegen lächelnde Katze|Gesicht Katzengesicht Smiley Tier grinsen ironisch lachen
😽|küssende Katze|Augen Gesicht Katzengesicht Kuss Küsschen Smiley Tier Wangen geschlossen rot
🙀|erschöpfte Katze|Angst Gesicht Katzengesicht Panik Schock Schrei Smiley Tier schockiert schreien überrascht
😿|weinende Katze|Gesicht Katzengesicht Smiley Tier Träne traurig
😾|schmollende Katze|Gesicht Katzengesicht Schmollmund Smiley Tier verärgert
🙈|sich die Augen zuhaltendes Affengesicht|Geheimnis Geste Tier böse gemein nein omg sehen verboten vergessen verstecken
🙉|sich die Ohren zuhaltendes Affengesicht|Geheimnis Geste Tier böse gemein hören nein verboten zuhören
🙊|sich den Mund zuhaltendes Affengesicht|Geheimnis Geste Hand Tier böse gemein heimlich leise nein sagen sprechen still ups verboten
💌|Liebesbrief|Herz Post Siegel
💘|Herz mit Pfeil|Liebe
💝|Herz mit Schleife|Hochzeitstag Jahrestag Küsschen Küsse Liebe Valentinstag xoxo
💖|funkelndes Herz|Aufregung Gefühl Liebe Morgen Nacht glitzern rosa xoxo
💗|wachsendes Herz|Aufregung Gefühl Herzschlag Küsschen Küsse Liebe Nervosität Puls nervös xoxo
💓|schlagendes Herz|Gefühl Herzschlag Liebe Puls pulsieren
💞|kreisende Herzen|Emotion Gefühl Hochzeitstag Jahrestag Liebe süß
💕|zwei Herzen|Date Gefühl Hochzeitstag Jahrestag Küsschen Küsse Liebe Rendezvous xoxo
💟|Herzdekoration|Emotion Gefühl Liebe lila violett weiß
❣️|Herz als Ausrufezeichen|Satzzeichen
💔|gebrochenes Herz|Gefühl Herzschmerz Liebeskummer Schmerz Trennung allein traurig zerbrochen
❤️‍🔥|Herz in Flammen|Leidenschaft Liebe brennendes Herz
❤️‍🩹|Herz mit Verband|Besserung genesen
❤️|rotes Herz
🩷|pinkes Herz|Gefühl Liebe gefallen gefällt mag mögen niedlich rosa süß verliebt
🧡|oranges Herz|Liebe
💛|gelbes Herz|Gefühl Liebe herzlich
💚|grünes Herz|Gefühl Liebe romantisch
💙|blaues Herz|Gefühl Liebe romantisch
🩵|hellblaues Herz|Emotion Gefühl Liebe aquamarin gefallen gefällt hdl mag mögen niedlich süß türkis zyan
💜|lila Herz|Gefühl Liebe beste hdl lilafarben violett
🤎|braunes Herz
🖤|schwarzes Herz|böse
🩶|graues Herz|Emotion Liebe hdl schieferfarben silber silberfarben
🤍|weißes Herz
💋|Kussabdruck|Gefühl Knutsch Liebe Lippen Lippenstift küssen romantisch sexy
💯|100 Punkte|Punktestand volle Punktzahl
💢|Ärger|Comic Wut
💥|Zusammenstoß|Bombe Boom Comic Explosion Kollision explodieren kollidieren zusammenstoßen
💫|schwindlig|Benommenheit Comic Komet Stern Sterne Sternschnuppe benommen
💦|Schweißtropfen|Comic Training Wasser feucht nass schwitzen trainieren
💨|Staubwolke|Comic rennen weglaufen
🕳️|Loch|schwarz
💬|Sprechblase mit drei Punkten|Comic Dialog Gespräch Unterhaltung
👁️‍🗨️|Auge in Sprechblase|Dialog Zeuge reden sprechen
🗨️|Sprechblase links|Dialog Unterhaltung reden sprechen
🗯️|Sprechblase für wütende Aussage rechts
💭|Gedankenblase|Comic Nachdenken
💤|Schlafen|Buchstaben Comic Nickerchen Schnarchen ZZZ gähn langweilig müde öde''',
  ),
  (
    'Menschen und Gesten',
    r'''
👋+|winkende Hand|auf Wiedersehen bis später ciao guten Tag hallo hey hi tschüs tschüss
🤚+|erhobene Hand von hinten|erhobener Handrücken
🖐️+|Hand mit gespreizten Fingern|5 fünf
✋+|erhobene Hand|5 Handfläche Stopp halt high five schlag ein warte
🖖+|vulkanischer Gruß|Finger Hand Hände grüßen spreizen
🫱+|nach rechts weisende Hand|Hände Händeschütteln ausgestreckt ausstrecken reichen schütteln
🫲+|nach links weisende Hand|Hände Händeschütteln ausgestreckt ausstrecken reichen schütteln
🫳+|Hand mit Handfläche nach unten|Handgeste abweisen fallen lassen fallenlassen hau ab verscheuchen wegscheuchen wegschicken
🫴+|Hand mit Handfläche nach oben|Angebot Handgeste anbieten darbieten einladen entgegenstrecken kommen locken reichen
🫷+|nach links schiebende Hand|Halt High 5 High five Moment Schluss Stopp drücken nein warte mal warten
🫸+|nach rechts schiebende Hand|Halt High 5 High five Moment Schluss Stopp drücken nein warte mal warten
👌+|OK-Zeichen|Finger Hand exzellent genial in Ordnung natürlich perfekt super
🤌+|zusammengedrückte Finger|Bündelhand Fingerspitzen Geste Hand Handgeste gehts noch italienisch was zusammengelegt
🤏+|Wenig-Geste|Betrag Finger Hand Menge gering klein unbedeutend winzig
✌️+|Victory-Geste|Sieg
🤞+|Hand mit gekreuzten Fingern
🫰+|Hand mit gekreuztem Zeigefinger und Daumen|Fingerherz Geld Handgeste Kosten teuer
🤟+|Ich-liebe-dich-Geste|Finger Hand drei hdl
🤘+|Teufelsgruß|Finger Hand Heavy Hörner Mano cornuta Metal Metalhand Pommesgabel Rock corna yeah
🤙+|Ruf-mich-an-Handzeichen|Anruf Shaka anrufen
👈+|nach links weisender Zeigefinger|Handrückseite zeigen
👉+|nach rechts weisender Zeigefinger|Handrückseite zeigen
👆+|nach oben weisender Zeigefinger von hinten|Handrücken Handrückseite aufwärts hier hinauf melden rauf zeigen
🖕+|Mittelfinger|Hand
👇+|nach unten weisender Zeigefinger|Handrücken Handrückseite abwärts hinab hinunter runter zeigen
☝️+|nach oben weisender Zeigefinger von vorne|Hand Handvorderseite hier melden zeigen
🫵+|auf Betrachter zeigender Zeigefinger|Fingerzeig Hand Handgeste Sie deuten du stupsen
👍+|Daumen hoch|Finger Hand einverstanden gut in Ordnung jawohl klar klasse like nach oben ok super top
👎+|Daumen runter|Hand nach unten schlecht
✊+|erhobene Faust|Hand Kampf Solidarität
👊+|geballte Faust|Bro Hand absolut korrekt zustimmen
🤛+|Faust nach links|Hand
🤜+|Faust nach rechts|Hand
👏+|klatschende Hände|Applaus Beifall Gratulation Hand applaudieren großartig gut toll
🙌+|zwei erhobene Handflächen|Geste Hände feiern hurra
🫶+|Hände, die Herz bilden|<3 Finger Geste Handgeste Handherz Händeherz Liebe hdl
👐+|offene Hände|Jazz Umarmung umarmen
🤲+|Handflächen nach oben|Gebet Hände beten zusammen
🤝+|Handschlag|Hände Händeschütteln Vereinbarung
🙏+|zusammengelegte Handflächen|Gebet beten betend bitten danke danken gefaltet grüßen
✍️+|schreibende Hand|Stift
💅+|Nagellack|Kosmetik Maniküre Nagelpflege
🤳+|Selfie|Smartphone
💪+|angespannter Bizeps|Arm Bodybuilder Bro Fitnessstudio Gewichtheben Muckies Muskeln Training stark
🦾|Armprothese|Barrierefreiheit
🦿|Beinprothese|Barrierefreiheit
🦵+|Bein|Extremität Fuß Gliedmaße Knie Körperglied Körperteil Treten Tritt gebeugtes Knie
🦶+|Fuß|Füße Kick Knöchel Körperteil Tritt stampfen treten
👂+|Ohr|Körperteil hören
🦻+|Ohr mit Hörgerät|Barrierefreiheit Hilfsgerät Hörhilfe gehörlos schwerhörig taub
👃+|Nase|Körperteil riechen
🧠|Gehirn|Intelligenz intelligent klug schlau
🫀|Herz (Organ)|Anatomie Herzschlag Körper Körperteil Mensch Puls schlagen
🫁|Lunge|Atem Körper Körperteil Lungenflügel Mensch Organ atmen ausatmen einatmen
🦷|Zahn|Zahnarzt Zahnärztin Zähne perlweiß weiß
🦴|Knochen|Hund Hundeknochen Kauknochen Skelett
👀|Augen|Gesicht gucken schauen sehen
👁️|Auge|Blick Körper Körperteil schauen sehen
👅|Zunge|Körperteil hmm lecken lecker mmh ätsch
👄|Mund|Kuss Körperteil Lippen Lippenstift
🫦|auf Lippe beißen|Angst Kuss Lippenstift Mund Zähne besorgt flirten flirtend nervös sexy unbehaglich ängstlich
👶+|Baby|Gesicht Kind Kleinkind Locke jung
🧒+|Kind|Enkelkind jung jünger munter strahlend
👦+|Junge|Enkelsohn Gesicht Kind Sohn jünger munter strahlend
👧+|Mädchen|Enkeltochter Gesicht Kind Tochter jung jünger munter strahlend
🧑+|Person|Mensch erwachsen erwachsene Person
👱+|Person: blondes Haar|Gesicht Mensch blondhaarig
👨+|Mann|Gesicht erwachsen
🧔+|Person: Bart|Schnurrbart bärtig
🧔‍♂️+|Mann: Bart|Mann mit Bart
🧔‍♀️+|Frau: Bart|Frau mit Bart
👨‍🦰+|Mann: rotes Haar|Gesicht erwachsen
👨‍🦱+|Mann: lockiges Haar|Gesicht erwachsen
👨‍🦳+|Mann: weißes Haar|Gesicht erwachsen
👨‍🦲+|Mann: Glatze|Gesicht erwachsen
👩+|Frau|Gesicht erwachsen
👩‍🦰+|Frau: rotes Haar|Gesicht erwachsen
🧑‍🦰+|Person: rotes Haar|Mensch erwachsen erwachsene Person
👩‍🦱+|Frau: lockiges Haar|Gesicht erwachsen
🧑‍🦱+|Person: lockiges Haar|Mensch erwachsen erwachsene Person
👩‍🦳+|Frau: weißes Haar|Gesicht erwachsen
🧑‍🦳+|Person: weißes Haar|Mensch erwachsen erwachsene Person
👩‍🦲+|Frau: Glatze|Gesicht erwachsen
🧑‍🦲+|Person: Glatze|Mensch erwachsen erwachsene Person
👱‍♀️+|Frau: blond|Gesicht Haar blonde Frau
👱‍♂️+|Mann: blond|Gesicht Haar blonder Mann
🧓+|ältere Person|Großeltern Mensch alt erwachsen weise
👴+|älterer Mann|Großeltern Großvater Mensch Opa Senior alt erwachsen weise
👵+|ältere Frau|Großeltern Großmutter Mensch Oma Seniorin alt erwachsen weise
🙍+|missmutige Person|Gesicht frustriert runzeln stirnrunzelnd unzufrieden verärgert
🙍‍♂️+|missmutiger Mann|Gesicht frustriert runzeln stirnrunzelnd unzufrieden verärgert
🙍‍♀️+|missmutige Frau|Gesicht frustriert runzeln stirnrunzelnd unzufrieden verärgert
🙎+|schmollende Person|eingeschnappt enttäuscht jammerd jammern verärgert
🙎‍♂️+|schmollender Mann|eingeschnappt enttäuscht jammerd jammern verärgert
🙎‍♀️+|schmollende Frau|eingeschnappt enttäuscht jammerd jammern verärgert
🙅+|Person mit überkreuzten Armen|Gesicht NEIN nicht verbieten verboten
🙅‍♂️+|Mann mit überkreuzten Armen|Gesicht NEIN nicht verbieten verboten
🙅‍♀️+|Frau mit überkreuzten Armen|Gesicht
🙆+|Person mit Händen auf dem Kopf|Geste OK oje omg Übung über Kopf
🙆‍♂️+|Mann mit Händen auf dem Kopf|Geste OK oje omg Übung über Kopf
🙆‍♀️+|Frau mit Händen auf dem Kopf|Geste OK oje omg Übung über Kopf
💁+|Infoschalter-Mitarbeiter(in)|Gerüchte Geste Hand Klatsch Person Sarkasmus Tratsch abgekippt beleidigen klatschen sarkastisch tratschen
💁‍♂️+|Infoschalter-Mitarbeiter|Gerüchte Geste Hand Klatsch Mann Sarkasmus Tratsch abgekippt beleidigen klatschen sarkastisch tratschen
💁‍♀️+|Infoschalter-Mitarbeiterin|Auskunft Frau Informationen
🙋+|Person mit erhobenem Arm|Frage Geste Hand aufzeigen drankommen drannehmen heben hier ich sich melden wissen
🙋‍♂️+|Mann mit erhobenem Arm|Frage Geste Hand aufzeigen drankommen drannehmen heben hier ich sich melden wissen
🙋‍♀️+|Frau mit erhobenem Arm|Frage Geste Hand aufzeigen drankommen drannehmen heben hier ich sich melden wissen
🧏+|gehörlose Person|Barrierefreiheit Ohr hören schwerhörig taub
🧏‍♂️+|gehörloser Mann|taub
🧏‍♀️+|gehörlose Frau|taub
🙇+|sich verbeugende Person|Bedauern Demut Entschuldigung Geste Kniefall Meditation Verzeihung bitten meditieren sorry unterwerfen
🙇‍♂️+|sich verbeugender Mann|Demut
🙇‍♀️+|sich verbeugende Frau|Bedauern Demut Entschuldigung Geste Kniefall Meditation Verzeihung bitten meditieren sorry unterwerfen
🤦+|sich an den Kopf fassende Person|Gesicht OMG frustriert genervt oh nein unfassbar unglaublich verzweifelt
🤦‍♂️+|sich an den Kopf fassender Mann|Gesicht OMG frustriert genervt oh nein unfassbar unglaublich verzweifelt
🤦‍♀️+|sich an den Kopf fassende Frau|Gesicht OMG frustriert genervt oh nein unfassbar unglaublich verzweifelt
🤷+|schulterzuckende Person|Schultern zucken Zweifel egal gleichgültig keine Ahnung weiß nicht
🤷‍♂️+|schulterzuckender Mann|Schultern zucken Zweifel egal gleichgültig keine Ahnung weiß nicht
🤷‍♀️+|schulterzuckende Frau|Schultern zucken Zweifel egal gleichgültig keine Ahnung weiß nicht
🧑‍⚕️+|Arzt/Ärztin|Arztkittel Doktor(in)
👨‍⚕️+|Arzt|Arztkittel Doktor Krankenpfleger Pfleger
👩‍⚕️+|Ärztin|Arztkittel Doktor Krankenschwester Pflegerin
🧑‍🎓+|Student(in)|Absolvent(in) Doktorhut Uni
👨‍🎓+|Student|Absolvent Diplom Doktorhut Uni
👩‍🎓+|Studentin|Abschluss Absolventin Diplom Doktorhut Uni
🧑‍🏫+|Lehrer(in)|Dozent(in) Professor(in)
👨‍🏫+|Lehrer|Dozent Mann Professor Tafel
👩‍🏫+|Lehrerin|Dozentin Frau Professorin
🧑‍⚖️+|Richter(in)|Waage
👨‍⚖️+|Richter|Gerechtigkeit Mann Recht
👩‍⚖️+|Richterin|Frau Gerechtigkeit Recht
🧑‍🌾+|Bauer/Bäuerin|Farmer(in) Gärtner(in) Landwirt(in)
👨‍🌾+|Bauer|Farmer Gärtner Landwirt Rancher Ähre
👩‍🌾+|Bäuerin|Farmerin Gärtnerin Landwirtin Ähre
🧑‍🍳+|Koch/Köchin|Kochen
👨‍🍳+|Koch|Kochen Restaurant
👩‍🍳+|Köchin|kochen
🧑‍🔧+|Mechaniker(in)|Elektriker(in) Klempner(in)
👨‍🔧+|Mechaniker|Elektriker Handwerker Klempner Mann
👩‍🔧+|Mechanikerin|Elektrikerin Frau Handwerkerin Klempnerin
🧑‍🏭+|Fabrikarbeiter(in)|Montage industriell
👨‍🏭+|Fabrikarbeiter|Helm
👩‍🏭+|Fabrikarbeiterin|Frau Helm
🧑‍💼+|Büroangestellte(r)|Architekt(in) Business Manager(in) Schlips und Kragen
👨‍💼+|Büroangestellter|Manager Mann
👩‍💼+|Büroangestellte|Frau Managerin Mangerin
🧑‍🔬+|Wissenschaftler(in)|Forscher(in) Labor
👨‍🔬+|Wissenschaftler|Chemie Forscher Labor
👩‍🔬+|Wissenschaftlerin|Forscherin Frau Labor
🧑‍💻+|IT-Experte/IT-Expertin|Bildschirm Computer Entwickler(in)
👨‍💻+|IT-Experte|Arbeit Bildschirm Büro Computer Entwickler Mann Office
👩‍💻+|IT-Expertin|Arbeit Bildschirm Büro Computer Entwickler Entwicklerin Frau Laptop Office
🧑‍🎤+|Sänger(in)|Entertainer(in) Rock Star
👨‍🎤+|Sänger|Mann Mikrofon Popstar Schauspieler
👩‍🎤+|Sängerin|Frau Mikrofon Popstar Schauspielerin
🧑‍🎨+|Künstler(in)|Farbpalette Maler(in)
👨‍🎨+|Künstler|Farbpalette Maler Mann
👩‍🎨+|Künstlerin|Farbpalette Frau Malerin
🧑‍✈️+|Pilot(in)|Flugzeug
👨‍✈️+|Pilot|Flugzeug Mann
👩‍✈️+|Pilotin|Flieger Flugzeug Frau
🧑‍🚀+|Astronaut(in)|Raumfahrt Weltraum
👨‍🚀+|Astronaut|Mann Raumfahrt Weltraum
👩‍🚀+|Astronautin|Frau Raumfahrt Weltraum
🧑‍🚒+|Feuerwehrmann/-frau|Feuerwehrhelm
👨‍🚒+|Feuerwehrmann|Feuerwehrhelm
👩‍🚒+|Feuerwehrfrau|Feuerwehrhelm
👮+|Polizist(in)|Beruf Gesetzeshüter Gesicht Person Polizei Polizistin Uniform festnehmen verhaften
👮‍♂️+|Polizist|Mann Polizei
👮‍♀️+|Polizistin|Beruf Frau Gesetzeshüterin Person Polizei Uniform festnehmen verhaften
🕵️+|Detektiv(in)|Lupe Sherlock Spion
🕵️‍♂️+|Detektiv|Mann Spion
🕵️‍♀️+|Detektivin|Frau Spionage Spionin
💂+|Wache|Buckingham Palace Bärenfellmütze Gesicht London Wachfrau Wachmann Wachsoldat Wachsoldatin Wächter
💂‍♂️+|Wachsoldat|Buckingham Palace Wache
💂‍♀️+|Wachsoldatin|Buckingham Buckingham Palace Guard Helm London Palast Wache Wächter
🥷+|Ninja|Ausdauer Geheimmission Killer Krieger Kunoichi Kämpfer Mörder Person Shinobi Soldat vermummt
👷+|Bauarbeiter(in)|Bauarbeiterin Beruf Gesicht Helm Person Schutzhelm umbauen
👷‍♂️+|Bauarbeiter|Baustelle Helm
👷‍♀️+|Bauarbeiterin|Baustelle Frau Helm Mann
🫅+|Person mit Krone|Krönung König Königin Monarch Monarchin Prinz Prinzessin adelig königlich königliche Hoheit
🤴+|Prinz|Krone
👸+|Prinzessin|Gesicht Krone Märchen
👳+|Person mit Turban|Bart Dreitagebart
👳‍♂️+|Mann mit Turban|Gesicht
👳‍♀️+|Frau mit Turban|Gesicht
👲+|Mann mit chinesischem Hut|China Gesicht Kappe Mütze Person
🧕+|Frau mit Kopftuch|Hidschab Hijab Mantilla Person Tichel
🤵+|Person im Smoking|Anzug Bräutigam Mann formell vornehm
🤵‍♂️+|Mann im Smoking
🤵‍♀️+|Frau im Smoking
👰+|Person mit Schleier|Braut Braut mit Schleier Gesicht Hochzeit
👰‍♂️+|Mann mit Schleier
👰‍♀️+|Frau mit Schleier
🤰+|schwangere Frau
🫃+|schwangerer Mann|Bauch Person aufgebläht dick zu viel gegessen überfressen
🫄+|schwangere Person|Bauch Schwangerschaft aufgebläht dick dicker Bauch zu viel gegessen überfressen
🤱+|Stillen|Baby Brust Frau Person
👩‍🍼+|Frau, die Baby die Flasche gibt|Eltern Flasche geben Flasche gebende Frau Mama Milch Mutter Neugeborenes Person Säugling füttern
👨‍🍼+|Mann, der Baby die Flasche gibt|Flasche geben Flasche gebender Mann füttern
🧑‍🍼+|Person, die Baby die Flasche gibt|Flasche geben Flasche gebende Person
👼+|Putte|Engel Gesicht Kind Märchen
🎅+|Weihnachtsmann|Weihnachten
🤶+|Weihnachtsfrau|Weihnachten
🧑‍🎄+|Weihnachtsperson|Gesicht Gesicht mit Hut Santa Claus Weihnachten Weihnachtsfrau Weihnachtshut Weihnachtsmann Weihnachtsmütze
🦸+|Superheld(in)|Person Superheldin Superkraft Superkräfte Superman Umhang Übermensch
🦸‍♂️+|Superheld
🦸‍♀️+|Heldin|Superheldin
🦹+|Bösewicht|Bösewichtin Krimineller Person Schurke Schurkin Superkräfte Superschurke Superschurkin Verbrecher
🦹‍♂️+|männlicher Bösewicht
🦹‍♀️+|weiblicher Bösewicht
🧙+|Magier(in)|Hexe Hexenmeister Magiker Person Zauberer Zauberin Zauberspruch Zauberstab zaubern
🧙‍♂️+|Magier|Hexenmeister Zauberer
🧙‍♀️+|Magierin|Hexe Zauberin
🧚+|Märchenfee|Elf Elfe Fantasy Flügel Person Wesen geflügelt mystisch
🧚‍♂️+|männliche Fee|Oberon Puck Zauberer
🧚‍♀️+|Fee|Titania
🧛+|Vampir|Blutsauger Dracula Halloween Person Reißzähne Untoter Zähne untot
🧛‍♂️+|männlicher Vampir|Dracula Untoter
🧛‍♀️+|weiblicher Vampir|Untoter
🧜+|Wassermensch|Meerjungfrau Meermann Märchen Nixe Person Sirene Wasserfrau Wassermann
🧜‍♂️+|Wassermann|Triton
🧜‍♀️+|Meerjungfrau|Nixe Wasserfrau
🧝+|Elf(e)|Elbe Elben Elbin Elfe Fantasy Herr der Ringe Magie Person magisch
🧝‍♂️+|Elf|Alb Elbe magisch
🧝‍♀️+|Elfe|Elbin magisch
🧞|Flaschengeist|Aladdin Aladin Dschinn Lampe Person Wunderlampe Wünsche
🧞‍♂️|männlicher Flaschengeist|Dschinn
🧞‍♀️|weiblicher Flaschengeist|Dschinn
🧟|Zombie|Apokalypse Halloween Horror Person Untoter Walking Dead untot wandelnder Toter
🧟‍♂️|männlicher Zombie|Untoter wandelnder Toter
🧟‍♀️|weiblicher Zombie|Untote wandelnde Tote
🧌|Troll|Fantasy Kobold Monster Märchen Ork Ungeheuer gruslig
💆+|Person, die eine Kopfmassage bekommt|Behandlung Kopfschmerzen Migräne Salon Spa Therapie entspannen
💆‍♂️+|Mann, der eine Kopfmassage bekommt|Kopfschmerzen Salon entspannen
💆‍♀️+|Frau, die eine Kopfmassage bekommt|Behandlung Gesicht Kopfschmerzen Kopfweh Salon Spa Therapie Verspannung entspannen entspannend lindern relaxen
💇+|Person beim Haareschneiden|Friseur Friseurin Friseuse Frisur Frisör Frisörin Haarschnitt Schere
💇‍♂️+|Mann beim Haareschneiden|Friseur Frisur Haarschnitt Salon Schere
💇‍♀️+|Frau beim Haareschneiden|Friseur Haarschnitt Schere
🚶+|Fußgänger(in)|Fußgängerin Person gehen gehend schlendern schlurfen wandern
🚶‍♂️+|Fußgänger|Mann Spaziergang gehen
🚶‍♀️+|Fußgängerin|Frau Gehen Schlendern Spazieren Spaziergang gehen
🚶‍➡️+|Fußgänger(in): nach rechts|Fußgängerin Person gehen gehend schlendern schlurfen wandern
🚶‍♀️‍➡️+|Fußgängerin: nach rechts|Frau Gehen Schlendern Spazieren Spaziergang gehen
🚶‍♂️‍➡️+|Fußgänger: nach rechts|Mann Spaziergang gehen
🧍+|stehende Person|Mensch Stand
🧍‍♂️+|stehender Mann
🧍‍♀️+|stehende Frau
🧎+|kniende Person|Fersensitz Meditation Mensch Seiza Zazen meditieren
🧎‍♂️+|kniender Mann
🧎‍♀️+|kniende Frau
🧎‍➡️+|kniende Person: nach rechts|Fersensitz Meditation Mensch Seiza Zazen meditieren
🧎‍♀️‍➡️+|kniende Frau: nach rechts
🧎‍♂️‍➡️+|kniender Mann: nach rechts
🧑‍🦯+|Person mit Langstock|Barrierefreiheit Person mit Blindenstock blind
🧑‍🦯‍➡️+|Person mit Langstock: nach rechts|Barrierefreiheit Person mit Blindenstock blind
👨‍🦯+|Mann mit Langstock|Barrierefreiheit Behinderung Mann mit Blindenstock Mann mit Gehstock Mensch Person blind sehbehindert
👨‍🦯‍➡️+|Mann mit Langstock: nach rechts|Barrierefreiheit Behinderung Mann mit Blindenstock Mann mit Gehstock Mensch Person blind sehbehindert
👩‍🦯+|Frau mit Langstock|Barrierefreiheit Behinderung Frau mit Blindenstock Frau mit Gehstock Mensch Person blind
👩‍🦯‍➡️+|Frau mit Langstock: nach rechts|Barrierefreiheit Behinderung Frau mit Blindenstock Frau mit Gehstock Mensch Person blind
🧑‍🦼+|Person in elektrischem Rollstuhl|Barrierefreiheit
🧑‍🦼‍➡️+|Person in elektrischem Rollstuhl: nach rechts|Barrierefreiheit
👨‍🦼+|Mann in elektrischem Rollstuhl|Barrierefreiheit Behinderung Mann in Rollstuhl Mensch Person
👨‍🦼‍➡️+|Mann in elektrischem Rollstuhl: nach rechts|Barrierefreiheit Behinderung Mann in Rollstuhl Mensch Person
👩‍🦼+|Frau in elektrischem Rollstuhl|Barrierefreiheit Behinderung Frau in Rollstuhl Mensch Person
👩‍🦼‍➡️+|Frau in elektrischem Rollstuhl: nach rechts|Barrierefreiheit Behinderung Frau in Rollstuhl Mensch Person
🧑‍🦽+|Person in manuellem Rollstuhl|Barrierefreiheit
🧑‍🦽‍➡️+|Person in manuellem Rollstuhl: nach rechts|Barrierefreiheit
👨‍🦽+|Mann in manuellem Rollstuhl|Barrierefreiheit Behinderung Mann in Rollstuhl Mensch Person
👨‍🦽‍➡️+|Mann in manuellem Rollstuhl: nach rechts|Barrierefreiheit Behinderung Mann in Rollstuhl Mensch Person
👩‍🦽+|Frau in manuellem Rollstuhl|Barrierefreiheit Behinderung Frau in Rollstuhl Mensch Person
👩‍🦽‍➡️+|Frau in manuellem Rollstuhl: nach rechts|Barrierefreiheit Behinderung Frau in Rollstuhl Mensch Person
🏃+|laufende Person|Läufer Läuferin Marathon Sport eilig joggen rennen schnell
🏃‍♂️+|laufender Mann|Jogger Marathon joggen
🏃‍♀️+|laufende Frau|Athlet Athletin Joggerin Läufer Läuferin Marathon Renner Rennerin joggen rennen rennt schell
🏃‍➡️+|laufende Person: nach rechts|Läufer Läuferin Marathon Sport eilig joggen rennen schnell
🏃‍♀️‍➡️+|laufende Frau: nach rechts|Athlet Athletin Joggerin Läufer Läuferin Marathon Renner Rennerin joggen rennen rennt schell
🏃‍♂️‍➡️+|laufender Mann: nach rechts|Jogger Marathon joggen
🧑‍🩰+|Balletttänzerin
💃+|tanzende Frau|Flair Flamenco Salsa Schwung Tango Tänzerin elegant festlich
🕺+|tanzender Mann|Flair Flamenco Salsa Schwung Tango Tänzer elegant festlich
🕴️+|schwebender Mann im Anzug|geschäftlich
👯+|Personen mit Hasenohren|Bunny Bunnys Leute Party Tanzen Tänzerinnen Zwillinge doppelt seelenverwandt
👯‍♂️+|Männer mit Hasenohren|Bunnys Party Zwillinge tanzen
👯‍♀️+|Frauen mit Hasenohren|Bunnys Party
🧖+|Person in Dampfsauna|Dampfbad Frau Relaxen Spa abschalten entspannen luxuriös
🧖‍♂️+|Mann in Dampfsauna
🧖‍♀️+|Frau in Dampfsauna
🧗+|Bergsteiger(in)|Fels Kletterer Person Sport klettern
🧗‍♂️+|Bergsteiger
🧗‍♀️+|Bergsteigerin
🤺|Fechter(in)|Schwert Sport fechten
🏇+|Pferderennen|Jockey auf Pferd Sport schnell um die Wette wetten
⛷️|Skifahrer(in)|Schnee Skifahrerin Sport
🏂+|Snowboarder(in)|Snowboarden Snowboarderin Sport
🏌️+|Golfer(in)|Abschlagplatz Golferin Golfspieler Golfspielerin Person Sport Sportler Sportlerin
🏌️‍♂️+|Golfer|Golfspieler Mann golfen
🏌️‍♀️+|Golferin|Frau Golfspielerin golfen
🏄+|Surfer(in)|Person Sport Surfboard Surfbrett Surfen Surferin Wassersport Wellenreiten Wellenreiter Wellenreiterin
🏄‍♂️+|Surfer|Mann Wellenreiten
🏄‍♀️+|Surferin|Frau Sport Strand Surfbrett Wellen Wellenreiten
🚣+|Person im Ruderboot|Angeln Kanu Paddel Rudern Sport
🚣‍♂️+|Mann im Ruderboot|rudern
🚣‍♀️+|Frau im Ruderboot|Bootfahrerin Ruderin Rudern See rudern
🏊+|Schwimmer(in)|Kraulen Person Pool Schwimmbecken Schwimmen Schwimmerin Sport Triathlon Wasser
🏊‍♂️+|Schwimmer|Pool Schwimmbad kraulen schwimmen
🏊‍♀️+|Schwimmerin|Frau Pool Schwimmbad Sport kraulen schwimmen
⛹️+|Person mit Ball|Basketball Basketballer Basketballspieler Basketballspielerin Dribbeln Sport Sportler Sportlerin
⛹️‍♂️+|Mann mit Ball|Ballsport Handball
⛹️‍♀️+|Frau mit Ball|Ballsport Basketball Basketballspieler Handball Sport
🏋️+|Gewichtheber(in)|Gewichtheberin Hantel Muskeln Person Sport Training schwer stark
🏋️‍♂️+|Gewichtheber|Gewicht heben Mann
🏋️‍♀️+|Gewichtheberin|Frau Gewicht heben Gewichte heben Gewichteheberin
🚴+|Radfahrer(in)|Fahrrad Person Radfahren Radfahrerin Sport Tour de France radeln
🚴‍♂️+|Radfahrer|Fahrrad Mann
🚴‍♀️+|Radfahrerin|Fahrrad Fahrradfahrerin Frau Frauen Radeln Radlerin
🚵+|Mountainbiker(in)|Fahrrad Mountainbikerin Mountainbiking Person Rad Radfahren Radfahrer Radfahrerin Sport Tour de France
🚵‍♂️+|Mountainbiker|Fahrrad Mann Rad
🚵‍♀️+|Mountainbikerin|Fahrrad Fahrradfahrerin Frau Mountain Bike Mountain Bikerin Rad Radfahrerin Sport radeln
🤸+|Rad schlagende Person|Akrobatik Bodenturnen Gymnastik Radschlag Sport Turner Turnerin
🤸‍♂️+|Rad schlagender Mann|Akrobatik Bodenturnen Gymnastik Person Radschlag Sport Turner
🤸‍♀️+|Rad schlagende Frau|Akrobatik Bodenturnen Gymnastik Person Radschlag Sport Turnerin
🤼+|Ringer(in)|Catchen Catcher Person Ringkampf Sport Sportler Wrestler Wrestling ringen
🤼‍♂️+|ringende Männer|Catchen Catcher Ringer Ringkampf Sport Wrestler Wrestling
🤼‍♀️+|ringende Frauen|Catcherin Person Ringer Ringerin Ringkampf Sport Wrestlerin Wrestling catchen
🤽+|Wasserballspieler(in)|Person Schwimmsport Sport Sportler Sportlerin Wasserballspielerin Wassersport
🤽‍♂️+|Wasserballspieler|Mann Person Schwimmsport Sport Sportler Wassersport
🤽‍♀️+|Wasserballspielerin|Frau Person Schwimmsport Sport Sportlerin Wassersport
🤾+|Handballspieler(in)|Handballer Handballerin Handballspielerin Person Sport Sportler schleudern werfen
🤾‍♂️+|Handballspieler|Mann Sport
🤾‍♀️+|Handballspielerin|Frau Handballerin Person Sport Sportlerin schleudern werfen
🤹+|Jongleur(in)|Artist Artistin Jongleurin Jongleuse Multitasking Person Zirkus geschickt jonglieren
🤹‍♂️+|Jongleur|Artist Entertainer Jonglieren Mann Multitasking Person Unterhalter Zirkus geschickt jonglieren
🤹‍♀️+|Jongleurin|Frau Jonglieren Multitasking geschickt jonglieren multitasking
🧘+|Person im Lotossitz|Frau Lotussitz Meditation Person in Lotussitz Schneidersitz Yoga Zen burmesischer Sitz
🧘‍♂️+|Mann im Lotossitz|Meditation Yoga
🧘‍♀️+|Frau im Lotossitz|Meditation Yoga
🛀+|badende Person|Badewanne Badezimmer Dusche entspannen
🛌+|im Bett liegende Person|Heia Nachtruhe gute Nacht müde schlaf schön schlafen zzz
🧑‍🤝‍🧑|sich an den Händen haltende Personen|Händchen halten Hände halten Menschen Paar Pärchen
👭+|Händchen haltende Frauen|Paar Pärchen aus Frau und Frau
👫+|Mann und Frau halten Hände|Händchen halten Paar Pärchen aus Frau und Mann
👬+|Händchen haltende Männer|Paar Pärchen aus Mann und Mann Zwillinge
💏+|sich küssendes Paar|Frau Herz Kuss Mann
👩‍❤️‍💋‍👨|sich küssendes Paar: Frau, Mann|Herz Kuss
👨‍❤️‍💋‍👨|sich küssendes Paar: Mann, Mann|Frau Herz Kuss
👩‍❤️‍💋‍👩|sich küssendes Paar: Frau, Frau|Herz Kuss Mann
💑+|Liebespaar|Frau Herz Mann
👩‍❤️‍👨|Liebespaar: Frau, Mann|Herz
👨‍❤️‍👨|Liebespaar: Mann, Mann|Frau Herz
👩‍❤️‍👩|Liebespaar: Frau, Frau|Herz Mann
👨‍👩‍👦|Familie: Mann, Frau und Junge|Kind Mutter Vater
👨‍👩‍👧|Familie: Mann, Frau und Mädchen|Junge Kind Mutter Vater
👨‍👩‍👧‍👦|Familie: Mann, Frau, Mädchen und Junge|Kind Mutter Vater
👨‍👩‍👦‍👦|Familie: Mann, Frau, Junge und Junge|Kind Mutter Vater
👨‍👩‍👧‍👧|Familie: Mann, Frau, Mädchen und Mädchen|Junge Kind Mutter Vater
👨‍👨‍👦|Familie: Mann, Mann und Junge|Kind Mutter Vater
👨‍👨‍👧|Familie: Mann, Mann und Mädchen|Junge Kind Mutter Vater
👨‍👨‍👧‍👦|Familie: Mann, Mann, Mädchen und Junge|Kind Mutter Vater
👨‍👨‍👦‍👦|Familie: Mann, Mann, Junge und Junge|Kind Mutter Vater
👨‍👨‍👧‍👧|Familie: Mann, Mann, Mädchen und Mädchen|Junge Kind Mutter Vater
👩‍👩‍👦|Familie: Frau, Frau und Junge|Kind Mutter Vater
👩‍👩‍👧|Familie: Frau, Frau und Mädchen|Junge Kind Mutter Vater
👩‍👩‍👧‍👦|Familie: Frau, Frau, Mädchen und Junge|Kind Mutter Vater
👩‍👩‍👦‍👦|Familie: Frau, Frau, Junge und Junge|Kind Mutter Vater
👩‍👩‍👧‍👧|Familie: Frau, Frau, Mädchen und Mädchen|Junge Kind Mutter Vater
👨‍👦|Familie: Mann, Junge|Kind Mutter Vater
👨‍👦‍👦|Familie: Mann, Junge und Junge|Kind Mutter Vater
👨‍👧|Familie: Mann, Mädchen|Junge Kind Mutter Vater
👨‍👧‍👦|Familie: Mann, Mädchen und Junge|Kind Mutter Vater
👨‍👧‍👧|Familie: Mann, Mädchen und Mädchen|Junge Kind Mutter Vater
👩‍👦|Familie: Frau, Junge|Kind Mutter Vater
👩‍👦‍👦|Familie: Frau, Junge und Junge|Kind Mutter Vater
👩‍👧|Familie: Frau, Mädchen|Junge Kind Mutter Vater
👩‍👧‍👦|Familie: Frau, Mädchen und Junge|Kind Mutter Vater
👩‍👧‍👧|Familie: Frau, Mädchen und Mädchen|Junge Kind Mutter Vater
🗣️|sprechender Kopf|Gesicht Silhouette Sprechende Person
👤|Silhouette einer Büste|Person
👥|Silhouette mehrerer Büsten|Personen
🫂|sich umarmende Personen|Abschied Danke Drücker Freundschaft Hallo Liebe Tschüss Umarmung drücken
👪|Familie|Junge Kind Mutter Vater
🧑‍🧑‍🧒|Familie: 2 Erwachsene, 1 Kind|Erwachsener
🧑‍🧑‍🧒‍🧒|Familie: 2 Erwachsene, 2 Kinder|Erwachsener
🧑‍🧒|Familie: 1 Erwachsene(r), 1 Kind|Erwachsener
🧑‍🧒‍🧒|Familie: 1 Erwachsene(r), 2 Kinder|Erwachsener
👣|Fußabdrücke|Abdruck Fußabdruck auf dem Weg
🫆|Fingerabdruck|Forensik Identität Sicherheit''',
  ),
  (
    'Tiere und Natur',
    r'''
🐵|Affengesicht|Banane Dschungel Tier Zoo
🐒|Affe|Tier
🦍|Gorilla|Affe Gesicht Tier
🦧|Orang-Utan|Affe Tier
🐶|Hundegesicht|Tier Wau treu wuff
🐕|Hund|Haustier Tier wau wuff
🦮|Blindenhund|Barrierefreiheit Behinderung Tier sehbehindert
🐕‍🦺|Assistenzhund|Barrierefreiheit Behinderung Tier
🐩|Pudel|Hund Tier
🐺|Wolf|Gesicht Tier Wolfsgesicht
🦊|Fuchs|Fuchsgesicht Gesicht Tier
🦝|Waschbär|Tier klug neugierig schlau
🐱|Katzengesicht|Miau Miez Miezekatze Tier
🐈|Katze|Haustier Tier miau
🐈‍⬛|schwarze Katze|Kater Pech Tier Unglück miau schwarzer Kater
🦁|Löwe|Gesicht Löwengesicht Sternzeichen Tier Tierkreis
🐯|Tigergesicht|Raubkatze Tier
🐅|Tiger|Tier
🐆|Leopard|Punkte Raubkatze Raubtier Tier Zoo gepunktet
🐴|Pferdegesicht|Pferdekopf Tier
🫎|Elch|Geweih Säugetier Tier
🫏|Esel|Dickschädel Dummkopf Maultier Säugetier Tier austreten stur störrisch
🐎|Pferd|Rennen Rennpferd Tier
🦄|Einhorn|Einhorngesicht Gesicht
🦓|Zebra|Streifen streifen tier
🦌|Hirsch|Gesicht Tier
🦬|Bison|Büffel Herde Ochse Tier Wisent
🐮|Kuhgesicht|Tier
🐂|Ochse|Kuh Sternzeichen Stier Tier Tierkreis
🐃|Wasserbüffel|Tier
🐄|Kuh|Bauernhof Tier muh
🐷|Schweinegesicht|Tier
🐖|Schwein|Bauernhof Sau Tier
🐗|Wildschwein|Eber Tier
🐽|Schweinerüssel|Nase Tier
🐏|Widder|Schaf Sternzeichen Tierkreis
🐑|Schaf|Bock Tier Widder Wolle mäh
🐐|Ziege|Steinbock Sternzeichen Tier Tierkreis
🐪|Dromedar|Kamel Tier Wüste einhöckrig
🐫|Kamel|Tier Wüste zweihöckrig
🦙|Lama|Alpaca Alpaka Anden Kamel Tier Vicuña Wolle
🦒|Giraffe|Flecken flecken tier
🐘|Elefant|Tier
🦣|Mammut|Aussterben Natur Stoßzahn Tier groß wollig
🦏|Nashorn|Rhinozeros Tier
🦛|Nilpferd|Flusspferd Hippo Tier
🐭|Mäusegesicht|Maus Mausgesicht Nagetier Tier
🐁|Maus|Nage Tier
🐀|Ratte|Nagetier Tier
🐹|Hamster|Gesicht Hamstergesicht Tier
🐰|Hasengesicht|Kaninchen Karnickel Langohr Mümmelmann Nager Nagetier Tier
🐇|Hase|Kaninchen Karnickel Mümmelmann Nagetier Tier
🐿️|Streifenhörnchen|Tier
🦫|Biber|Biberschwanz Biberzahn Damm Natur Otter Tier
🦔|Igel|stachelig stacheln tier
🦇|Fledermaus|Tier Vampir
🐻|Bär|Bärengesicht Gesicht Tier
🐻‍❄️|Eisbär|Arktis Nordpol weiß
🐨|Koala|Koalabär Koalagesicht Tier
🐼|Panda|Gesicht Pandabär Pandagesicht Tier
🦥|Faultier|langsam träge
🦦|Otter|Tier fischen verspielt
🦨|Stinktier|Skunk stinken
🦘|Känguru|Australien Beuteltier Down Under Hüpfen Quokka Skippy Tier Wallaby hüpfen springen
🦡|Dachs|Dachse Frechdachs Honigdachs Ratel Tier
🐾|Tatzenabdrücke|Abdruck Tier
🦃|Truthahn|Geflügel Pute Thanksgiving
🐔|Huhn|Geflügel Henne Tier Tierkopf
🐓|Hahn|Tier
🐣|schlüpfendes Küken|Ei Küken in Eierschale Piep Tier Vogel
🐤|Küken|Kükenkopf Tier
🐥|Küken von vorne|Geflügel Küken in Frontansicht Tier
🐦|Vogel|Papagei Taube Tier Vogelkopf
🐧|Pinguin|Pinguinkopf Tier Vogel
🕊️|Taube|Friede Frieden Friedenstaube Vogel fliegen
🦅|Adler|Tier Vogel
🦆|Ente|Tier Vogel
🦢|Schwan|Tier Vogel hässliches Entlein
🦉|Eule|Raubvogel Tier Uhu Vogel weise
🦤|Dodo|Aussterben Dronte Mauritius Natur Tier Vogel groß
🪶|Feder|Federn Gefieder Vogelfeder federleicht fliegen leicht
🦩|Flamingo|Tier Tropen Vogel bunt farbenfroh rosa tropisch
🦚|Pfau|Tier Vogel bunt stolz stolzieren
🦜|Papagei|Pirat Tier Vogel Wiederholen ausplaudern plappern sprechen
🪽|Flügel|Engel Engelsflügel Federn Flug Mythologie Vogel fliegen himmlisch
🐦‍⬛|schwarzer Vogel|Amsel Krähe Rabe Schnabel Tier krächzen
🪿|Gans|Ganter Geflügel Gänserich Tier Vogel blöd dumm dumme Gans schnattern
🐦‍🔥|Phönix|Asche Fabelwesen Fantasy Feuer Feuervogel Reinkarnation Tier Vogel Wiedergeburt
🐸|Frosch|Froschgesicht Gesicht Tier grün quak
🐊|Krokodil|Reptil Schnappi Tier
🐢|Schildkröte|Tier
🦎|Eidechse|Reptil
🐍|Schlange|Schlangenträger Sternzeichen Tier Tierkreis
🐲|Drachengesicht|Märchen Tier
🐉|Drache|Märchen Tier chinesisch Neujahr
🦕|Sauropode|Brachiosaurus Brontosaurus Dino Dinosaurier Diplodocus Saurier
🦖|T-Rex|Dino Dinosaurier Saurier Tyrannosaurus Rex dinosaurier saurier tree
🐳|blasender Wal|Meer Ozean Tier
🐋|Wal|Ozean Tier
🐬|Delfin|Meer Ozean Strand Tier
🦭|Seehund|Meer Ozean Robbe Seelöwe Tier
🐟|Fisch|Aquarium Fische Meehr Sternzeichen Tier Tierkreis
🐠|Tropenfisch|Tier
🐡|Kugelfisch|Meer Tier kugelrund
🦈|Hai|Fisch Haifisch Meer Tier
🐙|Oktopus|Krake Meer Tier Tintenfisch
🐚|Schneckenhaus|Muschel Strand Tier
🪸|Koralle|Great Barrier Reef Klimawandel Korallenriff Meer Ozean Riff Tier
🪼|Qualle|Gallert Glibber Meer Meeresbewohner Meerestier Nesseltier Ozean Tentakeln autsch brennen
🦀|Krebs|Krabbe Meer Sternzeichen Strand Tierkreis
🦞|Hummer|Lobster Meeresfrucht Meeresfrüchte Meerestier Scheren Tier
🦐|Garnele|Gourmet Krustentier Meeresfrucht Shrimp
🦑|Tintenfisch|Kalmar Tier
🦪|Auster|Meer Muschel Perle Tier tauchen
🐌|Schnecke|Tier langsam
🦋|Schmetterling|Insekt schön
🐛|Raupe|Insekt Tier gefräßig
🐜|Ameise|Insekt Tier
🐝|Biene|Honig Honigbiene Hummel Insekt Maja Natur Summ Tier
🪲|Käfer|Insekt Krabbeltier Minzkäfer Tier Wanze
🐞|Marienkäfer|Glückskäfer Insekt Punkte Tier krabbel
🦗|Grille|Heuschrecke grashüpfer insekt tier zikade
🪳|Kakerlake|Insekt Krabbeltier Käfer Küchenschabe La Cucaracha Schabe Tier krabbeln
🕷️|Spinne|Insekt Tier
🕸️|Spinnennetz
🦂|Skorpion|Horoskop Sternzeichen Tierkreis
🦟|Mücke|Biss Fieber Insekt Insektenbiss Insektenstich Krankheit Malaria Moskito Schnake Stechmücke Stich Tier Virus
🪰|Fliege|Insekt Krankheit Made Mücke Plage Schmeißfliege Tier fliegen verwesen
🪱|Wurm|Insekt Natur Parasit Regenwurm Ringelwurm Tier
🦠|Mikrobe|Amöbe Amöben Bakterie Bakterien Einzeller Medizin Virus Wissenschaft
💐|Blumenstrauß|Bouquet
🌸|Kirschblüte|Blume Kirsche Pflanze
💮|Blumenstempel
🪷|Lotusblüte|Blume Buddhismus Erleuchtung Gleichmut Hinduismus Liebe Lotosblume Pflanze Reinheit Ruhe Schönheit
🏵️|Rosette|Pflanze
🌹|Rose|Blume Blüte Pflanze
🥀|welke Blume|am sterben sterbend verwelkt welkende Blume
🌺|Hibiskus|Blume Blüte Pflanze Rosa
🌻|Sonnenblume|Blüte Pflanze
🌼|gelbe Blüte|Blume Pflanze
🌷|Tulpe|Blume Blüte Pflanze
🪻|Hyazinthe|Blume Blüte Frühling Lavendel Lupine Löwenmaul Pflanze blaue Wiesenlupine blühen lila violett
🌱|Spross|junge Pflanze
🪴|Topfpflanze|Dekor Grünpflanze Haus Zimmerpflanze pflegen wachsen
🌲|Nadelbaum|Pflanze Tannenbaum
🌳|Laubbaum|Blätter Pflanze Wald grün
🌴|Palme|Baum Kokusnuss Oase Pflanze Strand Tropen
🌵|Kaktus|Dürre Natur Pflanze Trockenzeit Wüste
🌾|Reisähre|Pflanze Reispflanze
🌿|Kräuter|Blätter Pflanze
☘️|Kleeblatt|Pflanze grün
🍀|Glücksklee|Blatt Kleeblatt Pflanze Silverster Vierblättriges Kleeblatt vier vierblättrig
🍁|Ahornblatt|Herbst Laub Pflanze
🍂|Laub|Blatt Blätter Fallendes Laub Herbst Pflanze
🍃|Blätter im Wind|Blatt Laub Pflanze
🪹|leeres Nest|Heim Nestbau Vogelnest Zuhause nisten
🪺|Nest mit Eiern|Heim Nest mit blauen Eiern Nestbau Vogelnest Zuhause nisten
🍄|Fliegenpilz|giftig
🪾|kahler Baum|Winter dürr karg trocken''',
  ),
  (
    'Essen und Trinken',
    r'''
🍇|Trauben|Frucht Obst Wein
🍈|Honigmelone|Frucht Obst cantaloupe
🍉|Wassermelone|Frucht Obst
🍊|Mandarine|Apfelsine Frucht Obst Orange Vitamin
🍋|Zitrone|Frucht Obst Zitrusfrucht sauer
🍋‍🟩|Limette|Cocktail Essen Frucht Obst Saft Tequila Zitrusfrucht sauer tropisch
🍌|Banane|Frucht Obst Schale
🍍|Ananas|Frucht Obst
🥭|Mango|Essen Frucht Früchte Obst Shaker tropisch
🍎|roter Apfel|Frucht Obst
🍏|grüner Apfel|Frucht Obst gesund
🍐|Birne|Frucht Obst
🍑|Pfirsich|Frucht Obst
🍒|Kirschen|Frucht Obst
🍓|Erdbeere|Essen Frucht Obst
🫐|Blaubeeren|Essen Frucht Heidelbeere Heidelbeeren Lebensmittel Nahrung Obst
🥝|Kiwi|Frucht Obst
🍅|Tomate|Essen Gemüse Obst
🫒|Olive|Essen Lebensmittel Nahrung Olivenzweig Olivenöl Zweig grün
🥥|Kokosnuss|Colada Essen Frucht Palme Piña
🥑|Avocado|Essen Frucht
🍆|Aubergine|Gemüse
🥔|Kartoffel|Essen Gemüse
🥕|Karotte|Gemüse Mohrrübe Möhre
🌽|Maiskolben|Gemüse
🌶️|Peperoni|Chili Paprika Pfeffer Pflanze scharf
🫑|Paprika|Essen Gemüse Gemüsepaprika Lebensmittel Nahrung Peperoni grün
🥒|Gurke|Essen Gemüse Scheiben
🥬|Blattgemüse|Essen Grünkohl Grünzeug Kohl Kraut Mangold Pak Choi Pok Choi Salat Salatblatt Spinat blattgrün
🥦|Brokkoli|Broccoli Gemüse Gemüsekohl Kohl essen
🧄|Knoblauch|Essen Geschmack Lebensmittel Nahrung Würze Zutat
🧅|Zwiebel|Essen Geschmack Gewürz Lebensmittel Nahrung Würze
🥜|Erdnuss|Essen
🫘|Bohnen|Essen Gemüse Hülsenfrucht Kidney-Bohne Kidneybohne Lebensmittel
🌰|Kastanie|Marone
🫚|Ingwer|Gewürz Ginger Ale Ingwerbier Wurzel gesund scharf würzig
🫛|Erbsenschote|Bohne Edamame Essen Gemüse Hülsenfrucht Hülsenfrüchte
🍄‍🟫|brauner Pilz|Essen Fungus Gemüse Lebensmittel Natur Pflanze Wald
🫜|Wurzelgemüse|Bete Garten Rote Bete Rübe
🍞|Brot|Brotlaib Essen Kohlenhydrate Laib Brot Toast Weizen Weißbrot
🥐|Croissant|Corissant Frühstück Frühstückshörnchen französisch
🥖|Baguette|Brot Frühstück französisch
🫓|Fladenbrot|Arepa Essen Lavasch Lebensmittel Naan Nahrung Pita
🥨|Brezel|brezen brezn essen gedreht oktoberfest
🥯|Bagel|Backwaren Brötchen Bäckerei Essen Frühstück Pausenbrot
🥞|Pfannkuchen|Crepe Eierpfannkuchen Essen
🧇|Waffel|Essen Lebensmittel Nahrung Waffel mit Butter
🧀|Käsestück
🍖|Fleischhachse|Knochen Restaurant
🍗|Hähnchenschenkel|Fleisch Geflügel Hühnerbein Restaurant
🥩|Fleischstück|Kotelett Lammkotelett Schnitzel Schweinekotelett Steak essen rot
🥓|Bacon|Essen Frühstücksspeck Speck Speckstreifen
🍔|Hamburger|Fast Food Restaurant
🍟|Pommes frites|Fritten
🍕|Pizza|Pizzastück Pizzeria
🌭|Hotdog|Essen Frankfurter Hot Dog Wurst Würstchen
🥪|Sandwich|Brot brot essen
🌮|Taco|Essen mexikanisch
🌯|Burrito|essen mexikanisch
🫔|Tamale|Burrito Essen Lebensmittel Streetfood Wrap eingewickelt mexikanisch
🥙|Döner|Döner Kebab Falafel Wrap
🧆|Falafel|Bällchen Essen Fleischbällchen Kichererbsen Lebensmittel Nahrung
🥚|Ei|Frühstück Frühstücksei
🍳|Spiegelei in Bratpfanne|Kochen braten
🥘|Pfannengericht|Essen Paella Reispfanne
🍲|Topf mit Essen|Eintopf Gericht Schüssel Suppe
🫕|Fondue|Essen Käse Schokolade Topf geschmolzen schweizerisch
🥣|Schüssel mit Löffel|Cerealien Frühstück Reisbrei brei essen haferbrei suppe
🥗|Salat|Blattgemüse Essen gesund grün
🍿|Popcorn|Kino Snack
🧈|Butter|Essen Lebensmittel Milchprodukt Nahrung
🧂|Salz|Geschmack Gewürz Salzstreuer Würze Zutat gesalzen salzig
🥫|Konserve|Büchse Dose essen
🍱|Bento-Box|Japanisches essen Sushi
🍘|Reiscracker
🍙|Reisbällchen|Essen japanisch
🍚|Reis in Schüssel|Essen
🍛|Reis mit Curry
🍜|Schüssel und Essstäbchen|Eiernudeln Nudeln Suppe chinesisches Essen dampfend
🍝|Spaghetti|Essse Nudeln mit Tomatensoße Pasta Restaurant
🍠|geröstete Süßkartoffel|Essen Gemüse
🍢|Oden|Restaurant japanisches Gericht
🍣|Sushi|Restaurant japanisches Gericht
🍤|frittierte Garnele|Restaurant tempura
🍥|Fischfrikadelle|Restaurant Spirale
🥮|Mondkuchen|Essen Fest Festival Herbst Mondfest Pinyin Yuebing
🍡|Dango|Mochi-Kugeln auf einem Spieß Restaurant japanisches Gericht
🥟|Teigtasche|Empanada Gyōza Jiaozi Pierogi chinesische Teigtasche dumpling empanada essen kloß potsticker
🥠|Glückskeks|Prophezeiung essen
🥡|Takeaway-Schachtel|Takeaway-Box chinesisches essen essen stäbchen
🍦|Softeis
🍧|Wassereis|Sorbet zerstoßen
🍨|Eiscreme|Eisbecher Eisdiele
🍩|Donut|Doughnut Essen Kuchen süß
🍪|Keks|Cookie Plätchen
🎂|Geburtstagskuchen|Essen Feier Geburtstagstorte Lebensmittel Torte feier happy birthday kerzen
🍰|Torte|Kuchen Kuchenstück Stück Torte Tortenstück
🧁|Cupcake|Bäckerei Dessert Essen Gebäck Kalorienbombe Konditorei Muffin Nachspeise Streusel Zucker süß
🥧|Kuchen|Essen Füllung Gebäck Pastete Torte
🍫|Schokoladentafel|Essen Süßigkeit
🍬|Bonbon|Süßigkeit süß
🍭|Lutscher|Lolli Süßigkeit
🍮|Pudding|Dessert Flan Nachspeise Nachtisch Schokolade Soße
🍯|Honigtopf|süß
🍼|Babyflasche|Fläschchen Kind Milch trinken
🥛|Glas Milch|Getränk trinken
☕|Heißgetränk|Cafe Kaffee Tasse Tee dampfend trinken
🫖|Teekanne|Getränk Lebensmittel Tee brühen Teekrug trinken
🍵|Teetasse ohne Henkel|Getränk Oolong Schale grüner Tee
🍶|Sake-Flasche mit Tasse|Getränk Sake-Flasche und -tasse trinken
🍾|Flasche mit knallendem Korken|Champagner Getränk Sekt trinken
🍷|Weinglas|Alkohol Bar
🍸|Cocktailglas|Bar Drink martini
🍹|Cocktail|Bar exotisches Getränk
🍺|Bierkrug|Bar Oktoberfest Weizenbier prost
🍻|Bierkrüge|Oktoberfest Weizen anstoßen prosit prost
🥂|Sektgläser|Feier Getränk anstoßen feiern prost
🥃|Trinkglas|Bar Schnaps Whiskey
🫗|Flüssigkeit ausgießen|Getränk Glas Missgeschick ausleeren leer tropfende Flüssigkeit verschütten
🥤|Becher mit Strohhalm|Saft Selters brause erfrischung soda trinken trinkhalm wasser
🧋|Bubble Tea|Blase Essen Getränk Lebensmittel Milch Perle Taiwan Tee
🧃|Trinkpäckchen|Fruchtsaft Getränk Obstsaft Saft Saftpackung
🧉|Mate-Tee|Getränk
🧊|Eiswürfel|Eisberg gefroren kalt kühlen
🥢|Essstäbchen|Hashi chinesisches essen essen japanisches essen
🍽️|Teller mit Messer und Gabel|Geschirr kochen
🍴|Messer und Gabel|Abendessen Besteck Essen Frühstück Gabel und Messer Geschirr Hunger Mittagessen Restaurant lecker
🥄|Löffel|Besteck
🔪|Küchenmesser|schneiden
🫙|Einmachglas|Einweckglas Essen Gewürzglas Marmeladeglas Schraubglas leer leerer Behälter leeres Einweckglas leeres Glas
🏺|Amphore|Gefäß Krug Sternzeichen Tierkreis Vase Wassermann kochen trinken''',
  ),
  (
    'Reisen und Orte',
    r'''
🌍|Globus mit Europa und Afrika|Erde Weltkugel
🌎|Globus mit Amerika|Erde Nordamerika Südamerika Weltkugel
🌏|Globus mit Asien und Australien|Erde Weltkugel
🌐|Globus mit Meridianen|Breitengrad Längengrad
🗺️|Weltkarte|Landkarte reisen
🗾|Umriss von Japan|Karte
🧭|Kompass|Himmelsrichtung Navigation Orientierung Richtung Windrose magnetisch
🏔️|schneebedeckter Berg|Gebirge kalt
⛰️|Berg|Gebirge
🌋|Vulkan|Ausbruch Berg Lava Vulkanausbruch Wetter
🗻|Fuji|Berg Vulkan
🏕️|Camping|Zelt campen zelten
🏖️|Strand mit Sonnenschirm|Meer
🏜️|Wüste|heiß
🏝️|einsame Insel|Meer Palme Strand verlassen
🏞️|Nationalpark|Berg Fluss Natur Schutzgebiet
🏟️|Stadion|Arena
🏛️|antikes Gebäude|klassizistisch
🏗️|Kran|Bau bauen
🧱|Ziegelstein|Grenze Klinker Mauer Mauerwerk Mörtel Wand Ziegelsteine bauen zugemauert
🪨|Felsen|Natur Stein felsig hart schwer steinig
🪵|Holz|Baumstamm Feuerholz Holzscheite Lagerfeuer holzig
🛖|Hütte|Behausung Gebäude Haus Jurte Objekt Rundhaus Schutz
🏘️|Wohnhäuser|Dorf Gebäude Haus Wohnhaus Wohnsiedlung
🏚️|verfallenes Haus|Gebäude Verlassenes Haus heruntergekommen verlassen
🏠|Haus|Gebäude Zuhause
🏡|Haus mit Garten|Baum Haus mit Baum
🏢|Bürogebäude|Hochhaus
🏣|japanisches Postgebäude
🏤|Postgebäude|Europa Europäisches Postgebäude
🏥|Krankenhaus|Ambulanz Arzt Gebäude Medizin Notaufnahme
🏦|Bank|Gebäude Geld
🏨|Hotel|Gebäude Unterkunft übernachten
🏩|Stundenhotel|Gebäude Liebe Unterkunft
🏪|Minimarkt|Gebäude Geschäft Lebensmittel einkaufen
🏫|Schule|Gebäude Schulgebäude
🏬|Kaufhaus|Gebäude Geschäft einkaufen shoppen
🏭|Fabrik|Fabrikgebäude Gebäude
🏯|japanisches Schloss|Bauwerk Gebäude
🏰|Schloss|Bauwerk Burg Europa Gebäude Märchen Märchenschloss europäisch
💒|Hochzeit|Herz Kirche
🗼|Tokyo Tower|Fernsehturm Tokio
🗽|Freiheitsstatue|Amerika
⛪|Kirche|Christ Christentum Gebäude Kreuz Religion christlich
🕌|Moschee|Islam Moslem Muslim Religion
🛕|Hindutempel|Gebäude
🕍|Synagoge|Jude Religion Tempel jüdisch
⛩️|Shinto-Schrein|Religion
🕋|Kaaba|Hajj Islam Moslem Muslim Religion
⛲|Springbrunnen|Garten Park
⛺|Zelt|Camping Campingurlaub Zeltplatz
🌁|neblig|Nebel Wetter
🌃|Sternenhimmel|City Hochhäuser Nacht Skyline Stadt
🏙️|Skyline|Gebäude Großstadt Hochhäuser Häuser Stadt Wolkenkratzer
🌄|Sonnenaufgang über Bergen
🌅|Sonnenaufgang über dem Meer
🌆|Abendstimmung in der Stadt|Hochhäuser New York Skyline Sonnenaufgang Sonnenuntergang Wolkenkratzer
🌇|Sonnenuntergang in der Stadt|Großstadt Hochhäuser Morgenrot Sonnenaufgang Wolkenkratzer
🌉|Brücke vor Nachthimmel|Golden Gate nachts
♨️|heiße Quellen|Dampf dampfend
🎠|Karussellpferd|reiten
🛝|Spielplatzrutsche|Rutschbahn Vergnügungspark spielen
🎡|Riesenrad|Freizeitpark Volksfest
🎢|Achterbahn|Freizeitpark Volksfest
💈|Barbershop-Säule|Friseur Herrenfriseur
🎪|Zirkuszelt|Unterhaltung
🚂|Dampflokomotive|Bahn Fahrzeug Schiene Zug
🚃|Eisenbahnwagen|Fahrzeug Straßenbahn Straßenbahnwagen Tram Waggon Wagon Zug
🚄|Hochgeschwindigkeitszug mit spitzer Nase|ICE Shinkansen TGV
🚅|Hochgeschwindigkeitszug|Bahn Japan Shinkansen
🚆|Zug|Bahn Eisenbahn ICE
🚇|U-Bahn|Metro
🚈|S-Bahn|ICE Monorail Zug
🚉|Bahnhof|Zug
🚊|Straßenbahn|Tram Verkehrsmittel
🚝|Einschienenbahn|Magnetschwebebahn Monorail
🚞|Bergbahn|Bimmelbahn Zug
🚋|Straßenbahnwagen|Tram Tramwagen Transport Verkehrsmittel Waggon
🚌|Bus|Fahrzeug Schulbus
🚍|Bus von vorne|Verkehrsmittel Vorderansicht Bus
🚎|Oberleitungsbus|Straßenbahn Trolleybus
🚐|Kleinbus|Fahrzeug
🚑|Krankenwagen|Ambulanz Notfall
🚒|Feuerwehrauto|Brand Löschfahrzeug
🚓|Polizeiwagen|Streifenwagen
🚔|Polizeiwagen von vorne|Streifenwagen Vorderansicht Polizeiwagen
🚕|Taxi|Auto Fahrzeug
🚖|Taxi von vorne|Auto Vorderansicht Taxi fahren gelb
🚗|Auto|Fahrzeug Verkehr fahren rot
🚘|Auto von vorne|Automobil Fahrzeug Vorderansicht Auto rot
🚙|Wohnmobil|Auto blau fahren verreisen
🛻|Pick-up|Auto Fahrzeug LKW Laster Lastwagen Lieferwagen Transport fahren
🚚|Lieferwagen|LKW Lastwagen
🚛|Sattelzug|LKW Lastwagen umziehen ziehen um
🚜|Traktor|Bauernhof Landwirtschaft Trecker
🏎️|Rennauto|Autorennen
🏍️|Motorrad|Moped Motorrennen
🛵|Motorroller|Motoroller Vespa
🦽|manueller Rollstuhl|Barrierefreiheit Behinderung
🦼|elektrischer Rollstuhl|Barrierefreiheit Behinderung
🛺|Autorikscha|Fahrzeug Tuk-Tuk
🚲|Fahrrad|BMX Radeln Radler Spinning
🛴|Tretroller
🛹|Skateboard|Brett Räder Skateboard fahren Skater skaten
🛼|Rollschuh|Rollen Rollerskate Rollschuh laufen Sport
🚏|Bushaltestelle
🛣️|Autobahn|Schnellstraße
🛤️|Bahngleis|Gleise Schienen
🛢️|Ölfass
⛽|Tanksäule|Benzin Tanke Tankstelle tanken
🛞|Autorad|Autoreifen Reifen Reifen mit Felgen drehen rotieren
🚨|Polizeilicht|Sirene
🚥|horizontale Verkehrsampel|vertikal
🚦|vertikale Verkehrsampel|horizontal
🛑|Stoppschild|achteckig
🚧|Baustellenabsperrung|Baustellenschild Schild
⚓|Anker|Hafen Meer
🛟|Rettungsring|Leben retten Lebensretter Schwimmring Sicherheit retten
⛵|Segelboot
🛶|Kanu|Boot Wassersport
🚤|Schnellboot|Luxus See Sommer Wasser Yacht
🛳️|Passagierschiff|Aida Rundreise Seereise Traumschiff
⛴️|Fähre|Schiff
🛥️|Motorboot|Schiff
🚢|Schiff|Dampfer Kreuzfahrtschiff Traumschiff
✈️|Flugzeug|Flieger
🛩️|kleines Flugzeug|Privatjet
🛫|Abflug|Flughafen Flugzeug Start Start eines Flugzeugs fliegen
🛬|Landung eines Flugzeugs|Ankunft Flieger Flughafen landen
🪂|Fallschirm|Fallschirmspringen Paragliding Skydiving Sport
💺|Sitzplatz|Bus Flugzeug Zug
🚁|Hubschrauber|Helikopter fliegen reisen
🚟|Schwebebahn|Hängebahn
🚠|Bergschwebebahn
🚡|Bergseilbahn|Gondel
🛰️|Satellit|Sputnik Weltraum
🚀|Rakete|All Weltraum
🛸|fliegende Untertasse|Alien Außerirdisch UFO
🛎️|Rezeptionsklingel
🧳|Gepäck|Ballast Hartschalenkoffer Koffer Reise Trolley-Tasche
⌛|Sanduhr|Prozess Vorgang läuft Zeit
⏳|laufende Sanduhr|Prozess Vorgang läuft
⌚|Armbanduhr|Zeit
⏰|Wecker|Uhr Uhrzeit Zeit
⏱️|Stoppuhr|Zeit
⏲️|Zeitschaltuhr|Timer
🕰️|Kaminuhr|tick tack
🕛|Ziffernblatt 12:00 Uhr|Mittag Mitternacht Ziffernblatt 12.00 Uhr zwölf Uhr
🕧|12:30 Uhr|00:30 Zeit Ziffernblatt 12.30 Uhr Ziffernblatt 12:30 Uhr halb eins
🕐|1:00 Uhr|01:00 13:00 Punkt eins Zeit Ziffernblatt 1.00 Uhr Ziffernblatt 1:00 Uhr
🕜|1:30 Uhr|1 Uhr 30 Ziffernblatt 1.30 Uhr Ziffernblatt 1:30 Uhr halb zwei
🕑|2:00 Uhr|Zeit Ziffernblatt 2.00 Uhr Ziffernblatt 2:00 Uhr
🕝|2:30 Uhr|Zeit Ziffernblatt 2.30 Uhr Ziffernblatt 2:30 Uhr halb drei
🕒|3:00 Uhr|Zeit Ziffernblatt 3.00 Uhr Ziffernblatt 3:00 Uhr
🕞|3:30 Uhr|Ziffernblatt 3.30 Uhr Ziffernblatt 3:30 Uhr halb vier
🕓|4:00 Uhr|Zeit Ziffernblatt 4.00 Uhr Ziffernblatt 4:00 Uhr
🕟|4:30 Uhr|04:30 16:30 Zeit Ziffernblatt 4.30 Uhr Ziffernblatt 4:30 Uhr halb fünf
🕔|5:00 Uhr|05:00 17:00 Punkt fünf Zeit Ziffernblatt 5.00 Uhr Ziffernblatt 5:00 Uhr
🕠|5:30 Uhr|05:30 17:30 Ziffernblatt 5.30 Uhr Ziffernblatt 5:30 Uhr halb sechs
🕕|6:00 Uhr|Zeit Ziffernblatt 6.00 Uhr Ziffernblatt 6:00 Uhr
🕡|6:30 Uhr|Ziffernblatt 6.30 Uhr halb sieben
🕖|7:00 Uhr|Ziffernblatt 7.00 Uhr Ziffernblatt 7:00 Uhr
🕢|7:30 Uhr|Zeit Ziffernblatt 7.30 Uhr Ziffernblatt 7:30 Uhr halb acht
🕗|8:00 Uhr|Zeit Ziffernblatt 8.00 Uhr Ziffernblatt 8:00 Uhr um 8
🕣|8:30 Uhr|Ziffernblatt 8.30 Uhr Ziffernblatt 8:30 Uhr halb neun
🕘|9:00 Uhr|Zeit Ziffernblatt 9.00 Uhr Ziffernblatt 9:00 Uhr
🕤|9:30 Uhr|Zeit Ziffernblatt 9.30 Uhr Ziffernblatt 9:30 Uhr halb zehn
🕙|10:00 Uhr|Zeit Ziffernblatt 10.00 Uhr Ziffernblatt 10:00 Uhr
🕥|10:30 Uhr|Ziffernblatt 10.30 Uhr Ziffernblatt 10:30 Uhr halb elf
🕚|11:00 Uhr|Zeit Ziffernblatt 11.00 Uhr Ziffernblatt 11:00 Uhr
🕦|11:30 Uhr|Zeit Ziffernblatt 11.30 Uhr Ziffernblatt 11:30 Uhr halb zwölf
🌑|Neumond
🌒|erstes Mondviertel|zunehmend
🌓|zunehmender Halbmond
🌔|zweites Mondviertel|zunehmend
🌕|Vollmond
🌖|drittes Mondviertel|abnehmend
🌗|abnehmender Halbmond
🌘|letztes Mondviertel|Nacht abnehmend
🌙|Mondsichel|Nacht
🌚|Neumond mit Gesicht|Mondgesicht
🌛|Mondsichel mit Gesicht links|Weltall
🌜|Mondsichel mit Gesicht rechts|Nacht
🌡️|Thermometer|Temperatur Wetter
☀️|Sonne|Sonnenstrahlen Strahlen Wetter sonnig
🌝|Vollmond mit Gesicht
🌞|Sonne mit Gesicht|Sonnengesicht Sonnenschein
🪐|Ringplanet|Gasplanet Himmelskörper Saturn
⭐|weißer mittelgroßer Stern|Himmel astronomie gelber Stern
🌟|funkelnder Stern|glitzern
🌠|Sternschnuppe|Himmel
🌌|Milchstraße|Galaxie Universum
☁️|Wolke|Wetter wolkig
⛅|Sonne hinter Wolke|wolkig
⛈️|Wolke mit Blitz und Regen|Gewitter Wetter wolkig
🌤️|Sonne hinter kleiner Wolke|Wetter bewölkt kleine Wolke
🌥️|Sonne hinter großer Wolke|Wetter bewölkt große Wolke
🌦️|Sonne hinter Regenwolke|Wetter
🌧️|Wolke mit Regen|Regenwolke Wetter
🌨️|Wolke mit Schnee|Wetter kalt
🌩️|Wolke mit Blitz|Gewitter Wetter
🌪️|Wirbelsturm|Tornado Wetter
🌫️|Nebel|Wetter neblig
🌬️|Wind|Wetter windig
🌀|Wirbel|Spirale Wirbelsturm
🌈|Regenbogen|Wetter
🌂|geschlossener Regenschirm
☂️|Regenschirm|Bekleidung Wetter
☔|Regenschirm im Regen
⛱️|aufgestellter Sonnenschirm|Strand
⚡|Hochspannung|Blitz Elektrizität Gefahr Gewitter Hochspannungszeichen Strom
❄️|Schneeflocke|Wetter Winter kalt schneien
☃️|Schneemann im Schnee
⛄|Schneemann ohne Schneeflocken|Winter kalt
☄️|Komet|Weltall
🔥|Feuer|Flamme brennen heiß
💧|Tropfen|Schweiß Träne Wasser Wassertropfen
🌊|Welle|Meer''',
  ),
  (
    'Aktivitäten',
    r'''
🎃|Halloweenkürbis|Herbst Kürbislaterne
🎄|Weihnachtsbaum|Tanne Weihnachten
🎆|Feuerwerk|Silvester
🎇|Wunderkerze|Feiern Feuerwerk Party
🧨|Feuerwerkskörper|Dynamit Explosion Funken Knall Knaller Kracher Silvester Sprengstoff Zündstoff explosiv knallen sprengen
✨|funkelnde Sterne|*
🎈|Luftballon|Feier Geburtstag
🎉|Konfettibombe|Böller Feier Knaller Party juhu super yay
🎊|Konfettiball|Feier Party
🎋|Tanabata-Baum|Fest Japan Sternenfest Zettel
🎍|Piniendekoration|Japan Neujahrsfest
🎎|japanische Puppen|Puppenfest Japan
🎏|traditionelle japanische Windsäcke|Feier Karpfen
🎐|japanisches Windspiel|Bimmel Feier Glocke
🎑|traditionelles Mondfest|Japan
🧧|roter Umschlag|Geld Geschenk Glück Hong Bao Hongbao
🎀|pinke Schleife|Feier Geschenk rosa
🎁|Geschenk|Feier Geburtstag Schachtel Schleife Weihnachten verpackt Überraschung
🎗️|Gedenkschleife
🎟️|Eintrittskarten|Billet Ticket
🎫|Ticket|Konzert Unterhaltung
🎖️|Militärorden
🏆|Pokal|Bundesliga Champion Preis Sieger Sport Trophäe gewinnen
🏅|Sportmedaille|Gewinn Goldmedaille
🥇|Goldmedaille|Erster Gewinn Medaille 1. Platz
🥈|Silbermedaille|Medaille 2. Platz Zweiter
🥉|Bronzemedaille|Dritter Medaille 3. Platz
⚽|Fußball|Bundesliga Messi
⚾|Baseball
🥎|Softball|Baseball Handschuh Sport Unterarm werfen
🏀|Basketball|Korb Sport
🏐|Volleyball|Sport
🏈|Football|American Football Amerika Sport Super Bowl
🏉|Rugbyball|Sport
🎾|Tennisball|Sport
🥏|Frisbee|Disc Disk Scheibe Ultimate fliegende Untertasse
🎳|Bowling|Bowlingkugel Kugel Spiel
🏏|Kricket|Ball Cricket Schläger
🏑|Feldhockey|Schläger
🏒|Eishockey|Eishockey-Schläger und Puck Puck Schläger
🥍|Lacrosse|Ball Schläger Sport Stick Stock Tor
🏓|Tischtennis|Ball Ping Pong Schläger Spiel Sport
🏸|Badminton|Federball Schläger
🥊|Boxhandschuh|Boxen Sport
🥋|Kampfsportanzug|Judo Kampfkunst Karate Taekwondo
🥅|Tor|Fußball Netz Sport
⛳|Golffahne|Golfplatz
⛸️|Schlittschuh|Eislauf
🎣|Angel mit Fisch|Angeln Entspannung
🤿|Tauchmaske|Sport Sporttauchen schnorcheln schwimmen tauchen
🎽|Laufshirt|Laufen Laufshirt mit Schärpe Schärpe Sport
🎿|Ski|Ski und Stöcke
🛷|Schlitten|Rodel Rodeln Schnee
🥌|Curlingstein|Spiel Sport
🎯|Darts|Pfeil Spiel Volltreffer Zielscheibe
🪀|Jo-Jo|Spielzeug Yo-Yo
🪁|Drachen|Wind fliegen hochfliegen steigen
🔫|Wasserpistole|Revolver Waffe
🎱|Billardkugel|8-Ball Spiel schwarz
🔮|Kristallkugel|Wahrsager Zukunft
🪄|Zauberstab|Abrakadabra Hexe Hexer Magie Wunder Zauberei Zauberer Zauberin magisch zaubern
🎮|Gamepad|Gaming Unterhaltung Videospiel
🕹️|Joystick|Gaming Videospiel
🎰|Spielautomat|Glücksspiel
🎲|Spielwürfel|Casino Unterhaltung Zufall würfeln
🧩|Puzzleteil|Bestandteile Hinweise Hobby Puzzlestück Puzzleteile Spiel Teile passen puzzeln zusammenpassen zusammensetzen
🧸|Teddybär|Kuscheltier Plüschteddy Plüschtier Spielwaren Spielzeug Stoffbär Stofftier
🪅|Piñata|Feier Hau drauf Mexiko Objekt Party Pinada Pinata Süßigkeiten mexikanisch süß
🪩|Discokugel|Lichtreflexe Party Spiegel Spiegelkugel Tanz tanzen
🪆|Matroschka|Babuschka Matrioschka Matrjoschka Puppe Russland Spielzeug
♠️|Pik|Karten Kartenspiel
♥️|Herz|Kartenspiel
♦️|Karo|Kartenspiel
♣️|Kreuz|Kartenspiel
♟️|Bauer Schach
🃏|Jokerkarte|Spielkarte
🀄|Mahjong-Stein|Spiel roter Drache
🎴|japanische Blumenkarte|Hanafuda
🎭|Masken|Kunst Theater Unterhaltung
🖼️|gerahmtes Bild|Gemälde Kunst Rahmen Zeichnung malen zeichnen
🎨|Mischpalette|Farben Kunst Künstler
🧵|Faden|Nadel Nähen Nähfaden Nähgarn Rolle Spule Zwirn nähen
🪡|Nähnadel|Faden Nadel und Faden Nähte Stiche einfädeln nähen schneidern sticken
🧶|Wollknäuel|Ball Garn Häkeln Stricken Wolle Zwirn häkeln spinnen stricken
🪢|Knoten|Achterknoten Schnur Schnürsenkel Seemansknoten Segelboot Seil binden segeln verknoten zusammendrehen''',
  ),
  (
    'Gegenstände',
    r'''
👓|Brille|Accessoire
🕶️|Sonnenbrille|Augen dunkel
🥽|Schutzbrille|Augenschutz Schweißen Schweißerbrille Schwimmen Taucherbrille schweißen schwimmen tauchen
🥼|Laborkittel|Arzt Arztkittel Doc Doktor Experiment Kleidung Kleidungsstück Labormantel Wissenschaftler weiße Jacke weißer Mantel
🦺|Sicherheitsweste|Kleidung Notfall
👔|Hemd mit Krawatte|Kleidung Kragen Schlips
👕|T-Shirt|Kleidung
👖|Jeans|Hose Kleidung
🧣|Schal|Hals Kleidung kalt warm anziehen
🧤|Handschuhe
🧥|Mantel|Jacke Kleidung brr kalt warm anziehen
🧦|Socken|Strümpfe strumpf strümpfe
👗|Kleid|Kleidung
👘|Kimono|Kleid Kleidung japanisch
🥻|Sari|Kleid Kleidung
🩱|einteiliger Badeanzug|Kleidung
🩲|Slip|Badeanzug Einteiler Kleidung Unterwäsche
🩳|Shorts|Badebekleidung Badehose Boxershorts Kleidung Schwimmshorts
👙|Bikini|Badeanzug Kleidung
👚|Bluse|Damenmode Kleidung Oberbekleidung Shirt
🪭|Faltfächer|Abkühlung Luft zufächeln Tanz flirten heiß kühlen schüchtern spanisch warm
👛|Geldbörse|Accessoire Brieftasche Münzen Portemonnaie
👜|Handtasche|Accessoire einkaufen
👝|Clutch|Accessoire Beutel Handtasche Kulturbeutel Tasche Waschtasche
🛍️|Einkaufstüten|Einkaufen Shopping Tasche einkaufen shoppen
🎒|Schulranzen|Rucksack Schule Tornister
🩴|Zehensandale|Badelatschen Flipflops Latschen Sandalen Schuh Strandschuh Zehensandalen
👞|Herrenschuh|gehen
👟|Sportschuh|Sneaker Turnschuh laufen rennen sportlich
🥾|Wanderstiefel|Camping Kleidungsstück Outdoor Rucksacktour Schuh Wandern Wanderung brauner Schuh campen
🥿|flacher Schuh|Ballerina Ballet-Pumps Frauenschuh Kleidungsstück Slipper bequem
👠|Stöckelschuh|Absatz Absatzschuh Damen High Heel Highheels Pumps elegant rot vornehm
👡|Damensandale|Schuh
🩰|Ballettschuhe|Kleidung Tanz
👢|Damenstiefel|Schuh
🪮|Haarkamm|Afro Afro Pick Haare afro kämmen
👑|Krone|Kopfbedeckung König Königin Majestät
👒|Damenhut|Damenhut mit Schleife Kleidung Kopfbedeckung Schleife
🎩|Zylinder|Hut Kopfbedeckung Unterhaltung Zauberer Zylinderhut
🎓|Doktorhut|Abschlussfeier Diplom
🧢|Baseballmütze|Baseball-Kappe Baseball-mütze Baseballkappe Schirmkappe
🪖|Militärhelm|Armee Heer Krieg Kämpfer Kämpferin Schutzhelm Soldat Soldatin
⛑️|Rettungshelm|Helm mit weißem Kreuz Hilfe Kreuz Sanitäter bergen erste Hilfe retten roter Helm
📿|Gebetskette|Religion Rosenkranz beten
💄|Lippenstift|Kosmetik Make-up Rot Schminke makeup
💍|Ring|Diamantring Edelstein Schmuck Verlobung
💎|Edelstein|Diamant
🔇|durchgestrichener Lautsprecher|leise psst stumm stummgeschaltet
🔈|Lautsprecher mit geringer Lautstärke|Ton an eingeschaltet
🔉|Lautsprecher mit mittlerer Lautstärke|Lautsprecher mit einer Schallwelle Ton leise mittellaut
🔊|Lautsprecher mit hoher Lautstärke|Dezibel Lautsprecher mit drei Schallwellen Musik Schallwellen
📢|Lautsprecher|Megafon Schallendes Megafon
📣|Megafon|Jubel Lautsprecher
📯|Posthorn|Brief E-Mail
🔔|Glocke|Klingeling Ton eingeschaltet ding dong
🔕|durchgestrichene Glocke|Ton ausgeschaltet kein ton leise
🎼|Notenschlüssel|Musik Partitur Violinschlüssel
🎵|Musiknote|Lied Melodie
🎶|Musiknoten
🎙️|Studiomikrofon
🎚️|Schieberegler|Musik
🎛️|Drehregler|Bedienknöpfe Knöpfe Stellknöpfe
🎤|Mikrofon|Karaoke Singen Unterhaltung
🎧|Kopfhörer|Musik Unterhaltung
📻|Radio|Musik
🎷|Saxofon|Instrument Musik Musikinstrument
🎺|Trompete|Instrument Musik Musikinstrument
🪗|Akkordeon|Akkordeons Concertina Harmonika Instrument Musik Musikinstrument Quetschkommode Quetschkommoden Schifferklavier Ziehharmonika Ziehharmonikas spielen
🎸|Gitarre|Instrument Musik Musikinstrument
🎹|Klaviatur|Instrument Klavier Musik Musikinstrument Piano Tastatur Tasten
🎻|Geige|Instrument Musik Musikinstrument Violine
🪕|Banjo|Instrument Musik Saiteninstrument Zupfinstrument
🥁|Trommel|Drumsticks Instrument Musik Schlägel Sticks Trommelstöcke
🪘|afrikanische Trommel|Conga Handtrommel Instrument Musikinstrument Rhythmus trommeln
🪇|Maracas|Cha-Cha-Cha Instrument Musik Musikinstrument Party Percussion Rassel Tanz musizieren rasseln tanzen
🪈|Flöte|Band Blaskapelle Holzblasinstrument Instrument Musik Musikinstrument Orchester Spielmannszug musizieren
🪉|Harfe|Amor Cupido Instrument Liebe Musik Orchester
📱|Mobiltelefon|Handy Smartphone iPhone telefonieren
📲|Mobiltelefon mit Pfeil|Anruf Anrufen Handy Kommunikation WhatsApp iPhone
☎️|Telefon|Anruf Festnetz anrufen
📞|Telefonhörer|Kommunikation anrufen
📟|Pager|Kommunikation Piepser
📠|Faxgerät|Kommunikation
🔋|Batterie|Akku
🪫|schwache Batterie|Akku Akku fast leer Akku leer Batterie fast leer Batterie leer Elektronik Ladestand aufladen niedriger Akkustand schwacher Akku
🔌|Netzstecker|Stromstecker
💻|Laptop|Bildschirm Computer Computermonitor Monitor Notebook PC
🖥️|Desktopcomputer|Bildschirm Monitor iMac
🖨️|Drucker|Computer
⌨️|Tastatur|Computer Keyboard
🖱️|Computermaus
🖲️|Trackball|Computer
💽|Minidisc|MD Minidisk
💾|Diskette|Datenträger
💿|CD|Blu-Ray DVD
📀|DVD|CD blu-ray computer
🧮|Abakus|Abaki Abakusse Berechnung Kalkulation Mathe Mathematik Rechenhilfe Rechenrahmen Rechenschieber Rechnen Zählrahmen zählen
🎥|Filmkamera|Kino Unterhaltung
🎞️|Filmstreifen|Filmband Kino
📽️|Filmprojektor|Kino Unterhaltung
🎬|Filmklappe|Unterhaltung
📺|Fernseher|Fernsehen Film TV
📷|Fotoapparat|Fotos Kamera
📸|Fotoapparat mit Blitz
📹|Videokamera|Videos filmen
📼|Videokassette|vhs
🔍|Lupe nach links|Suche Vergrößerungsglas
🔎|Lupe nach rechts|Suche Vergrößerungsglas
🕯️|Kerze|Licht
💡|Glühbirne|Idee Lampe Licht hell
🔦|Taschenlampe|Licht
🏮|rote Papierlaterne|Izakaya Japanische Laterne japanisches Lokal
🪔|Öllampe|Diya
📔|Notizbuch mit dekorativem Einband
📕|geschlossenes Buch
📖|offenes Buch|Bibliothek Seite blättern geöffnet lernen lesen
📗|grünes Buch|lesen
📘|blaues Buch
📙|orangefarbenes Buch
📚|Bücherstapel|Fantasie Roman lesen
📓|Notizbuch|Notizen
📒|Spiralblock|Notizblock
📃|teilweise eingerolltes Blatt|Dokument Papier Seite
📜|Schriftrolle|Papier
📄|Vorderseite eines Blattes|Dokument Papier
📰|Zeitung|Medien Nachrichten Presse
🗞️|zusammengerollte Zeitung
📑|Pagemarker|Notizen
🔖|Lesezeichen|Etikett Lesen
🏷️|Etikett|Label Marke
🪙|Münze|Dollar Euro Geld Gold Goldesel Metall Schatz Silber bezahlen reich sparen
💰|Geldsack|Moneten reich
💴|Yen-Banknote|Geld Geldschein
💵|Dollar-Banknote|Geld Geldschein Währung
💶|Euro-Banknote|Euroschein Geld Geldschein
💷|Pfund-Banknote|Geld Geldschein
💸|Geldschein mit Flügeln|Bank Euro Knete Moneten
💳|Kreditkarte|Bankkarte EC-Karte Geldkarte Guthaben
🧾|Beleg|Abrechnung Aufstellung Blatt Buchhalter Buchhaltung Quittung Rechnung Rechnungswesen Schriftstück
💹|steigende Kurve mit Yen-Zeichen|Diagramm Markt Steigender Trend mit Yen-Zeichen
✉️|Briefumschlag|E-Mail
📧|E-Mail|Brief E-Mail-Symbol Post
📨|eingehender Briefumschlag|E-Mail empfangen
📩|Umschlag mit Pfeil|E-Mail gesendet
📤|Postausgang|Ablage E-Mail
📥|Posteingang|Ablage E-Mail
📦|Paket|Päckchen
📫|geschlossener Briefkasten mit Post|E-Mail
📪|geschlossener Briefkasten ohne Post|keine E-Mail keine Post
📬|offener Briefkasten mit Post|E-Mail
📭|offener Briefkasten ohne Post|keine E-Mail keine Post
📮|Briefkasten|Post
🗳️|Urne mit Wahlzettel|Wahlen
✏️|Bleistift
✒️|schwarzer Federhalter|Füller Stift
🖋️|Füllhalter|Füller Füllfedehalter Füllfederhalter Stift schreiben
🖊️|Kugelschreiber|Stift
🖌️|Pinsel|Kunst malen
🖍️|Wachsmalstift|Buntstift Filzstift
📝|Papier und Bleistift|Kurzmitteilung Nachricht Notiz Schreibblock schreiben
💼|Aktentasche
📁|Ordner|Akten Büro Dokument geschlossen
📂|geöffneter Ordner|Dokument offen
🗂️|Karteireiter|Akten Büro Büroausstattung Büromaterial Karteibahnen Karteikarten
📅|Kalender|Datum Kalenderblatt
📆|Abreißkalender|Datum Termin
🗒️|Notizblock|Papier
🗓️|Spiralkalender
📇|Rotationskartei|Visitenkarten
📈|Aufwärtstrend|Diagramm Kurve steigend
📉|Abwärtstrend|Diagramm Kurve fallend
📊|Balkendiagramm
📋|Klemmbrett|Clipboard Clpboard Zwischenablage
📌|Reißzwecke|anpinnen
📍|Stecknadel|Reißzwecke anpinnen rund runde Reißzwecke
📎|Büroklammer
🖇️|verhakte Büroklammern
📏|Lineal
📐|dreieckiges Lineal|Geodreieck
✂️|Schere|schneiden schnipp
🗃️|Karteikasten|Büroausstattung Büromaterial
🗄️|Aktenschrank|Ablage Archiv Schublade
🗑️|Papierkorb|Abfalleimer
🔒|geschlossenes Schloss|Datenschutz Sicherheit
🔓|offenes Schloss|nicht gesichert
🔏|Schloss mit Füller|Datenschutz Sicherheit privat
🔐|Schloss mit Schlüssel|Datenschutz Sicherheit privat
🔑|Schlüssel|Passwort schließen
🗝️|alter Schlüssel|Schloss
🔨|Hammer|Werkzeug
🪓|Axt|Beil Holz Werkzeug hacken spalten
⛏️|Pickel|Werkzeug
⚒️|Hammer und Pickel|Arbeiter Werkzeug
🛠️|Hammer und Schraubenschlüssel|Werkzeug
🗡️|Dolch|Schwert Waffe
⚔️|gekreuzte Schwerter|Waffe
💣|Bombe|Comic Dynamit Explodieren
🪃|Bumerang|Aborigines Australien Boomerang Schleuder Waffe werfen
🏹|Pfeil und Bogen
🛡️|Schutzschild
🪚|Handsäge|Holz Tischler Werkzeug sägen trimmen
🔧|Schraubenschlüssel|Werkzeug
🪛|Schraubenzieher|Schraubendreher Werkzeug
🔩|Mutter und Schraube
⚙️|Zahnrad|Werkzeug
🗜️|Schraubzwinge|Werkzeug
⚖️|Waage|Gerechtigkeit Gewicht Werkzeug wiegen
🦯|Blindenstock|Barrierefreiheit Behinderung Gehstock
🔗|Linksymbol|Kettenglieder Verknüpfung Verknüpfungssymbol verknüpfen zwei Ringe
⛓️‍💥|gebrochene Kette|Freiheit Handschellen brechen zerbrechen
⛓️|Ketten|Eisen
🪝|Haken|Angelhaken Metallhaken aufhaken aufhängen einhaken hängen
🧰|Werkzeugkasten|Box Handkasten Kiste Mechaniker Werkzeugkiste Werkzeugkoffer rote Kiste
🧲|Magnet|Anziehung Anziehungskraft Hufeisen Pole U-Form magnetisch positiv negativ
🪜|Leiter|Holzleiter Sprosse Stufe hochsteigen klettern
🪏|Schaufel|Loch Schippe Spaten graben
⚗️|Destillierapparat|Werkzeug
🧪|Reagenzglas|Chemie Chemikalie Chemiker Experiment Labor Substanz Versuche Wissenschaft
🧫|Petrischale|Bakterien Bakterienkultur Biologe Biologie Biologin Kultur Labor Pipette Probe
🧬|DNA|Biologe Biologie Biologin DNS Evolution Gen Genetik Genmanipulation Leben
🔬|Mikroskop|Labor Wissenschaft untersuchen
🔭|Teleskop|Himmel
📡|Satellitenschüssel|Antenne Sat-Schüssel Satschüssel
💉|Spritze|Arzt Impfung Injektion Kanüle Nadel impfen
🩸|Blutstropfen|Blutspende Flüssigkeit Medizin Menstruation
💊|Kapsel|Arznei Arzt Medizin Pille Tabletten
🩹|Heftpflaster|Wunde verletzt
🩼|Krücke|Behinderung Beinverletzung Fußverletzung Gehhilfe Gehstütze Hilfe Schmerzen Stock Verletzung verletzt
🩺|Stethoskop|Arzt Doktor Herz Herzschlag Medizin Untersuchung abhören
🩻|Röntgenbild|Knochen Medizin Radiologie Rippen Röntgenstrahlen Skelett durchleuchten
🚪|Tür|Eingang geschlossen
🛗|Fahrstuhl|Aufzug Haus Lift Symbol Transport
🪞|Spiegel|Holzspiegel Reflexion Spiegelbild Wandspiegel
🪟|Fenster|Aussicht Fensterrahmen Glas Haus Rahmen durchsichtig frische Luft lüften Öffnung
🛏️|Bett|Hotel schlafen Übernachtung
🛋️|Sofa und Lampe|Couch
🪑|Stuhl|Holzstuhl Möbel sitzen
🚽|Toilette|Klo WC
🪠|Saugglocke|Abfluss Gummiglocke Klempner Klo Pömpel Pümpel Sanitär Saugglocken Toilette WC Werkzeug verstopft
🚿|Dusche|Duschkopf
🛁|Badewanne|Badezimmer Dusche
🪤|Mausefalle|Käse Mäusefalle anlocken
🪒|Rasierer|Klinge Rasiermesser rasieren scharf
🧴|Creme|Feuchtigkeitscreme Feuchtigkeitsmilch Haarwaschmittel Körpercreme Lotion Nachtcreme Shampoo Sonnencreme
🧷|Sicherheitsnadel|Punk Windel
🧹|Besen|Fegen Hexe Hexenbesen Kehren fegen kehren reinigen sauber machen säubern
🧺|Korb|Bauernhof Landwirtschaft Picknick Tragekorb Wäsche Wäschekorb
🧻|Küchenrolle|Hygiene Klopapier Papierrolle Papiertücher Toilette Toilettenpapier WC WC-Papier
🪣|Eimer|Behälter Bottich Kübel Wassereimer
🧼|Seife|Baden Riegel Schaum Seifenschale Seifenstück baden putzen reinigen sauber sauber machen schäumen säubern
🫧|Blasen|Perlen Schaum Seife Seifenblasen Wasserblasen reinigen schweben unter Wasser
🪥|Zahnbürste|Badezimmer Körperpflege Mundhygiene Zahnhygiene Zähne putzen sauber
🧽|Schwamm|Putzmittel Schaum absorbieren aufsaugen löchrig porös putzen reinigen sauber machen schäumen
🧯|Feuerlöscher|löschen
🛒|Einkaufswagen|einkaufen
🚬|Zigarette|Kippe Rauchen Rauchersymbol
⚰️|Sarg|Beerdigung Tod Vampir tot
🪦|Grabstein|Friedhof RIP tot
⚱️|Urne|Beerdigung Tod tot
🧿|Nazar-Amulett|Glasperle Glücksbringer Kügelchen Perle Talisman blau böser Blick
🪬|Hamsa|Amulett Auge in offener Hand Fatima Glückssymbol Hand Maria Schutz jüdisch muslimisch
🗿|Statue|Gesicht Maske Osterinsel
🪧|Protestschild|Ankündigung Bekanntmachung Demonstration Hinweis Mahnwache Plakat
🪪|Ausweis|Dokument Führerschein Karte Pass Personalausweis Plakette Reisepass''',
  ),
  (
    'Symbole',
    r'''
🏧|Symbol „Geldautomat“|ATM
🚮|Symbol „Papierkorb“|Abfall Müll Mülleimer Sauberkeit wegschmeißen wegwerfen
🚰|Trinkwasser|Wasserhahn
♿|Symbol „Rollstuhl“|barrierefrei behindertengerecht
🚹|Herren|Herrentoilette WC
🚺|Damen|Damentoilette WC
🚻|Toiletten|WC
🚼|Symbol „Baby“|Wickelraum
🚾|WC|Toilette
🛂|Passkontrolle
🛃|Zollkontrolle
🛄|Gepäckausgabe
🛅|Gepäckaufbewahrung|Schließfach
⚠️|Warnung|Achtung Dreieck Vorsicht Warnschild
🚸|Kinder überqueren die Straße|Kinder-queren-die-Straße-Schild Straßenschild Vorsicht
⛔|Zutritt verboten|Einbahnstrasse Zutritt-verboten-Schild kein Zutritt keine Durchfahrt
🚫|Verboten|Kein-Zutritt-Zeichen Verbotszeichen kein zutritt
🚳|Fahrräder verboten|Fahhrad Fahrrad-verboten-Schild Radfahren verboten
🚭|Rauchverbot|Rauchen verboten Zigarette
🚯|Abfall verboten|Müll Müll-verboten-Zeichen
🚱|Kein Trinkwasser|verboten verschmutzt
🚷|Fußgänger verboten|Fußgänger-verboten-Schild
📵|Mobiltelefone verboten|Handy
🔞|Minderjährige verboten|Erwachsene Mindestalter Zeichen mit durchgestrichener 18 nicht jugendfrei
☢️|Radioaktiv
☣️|Biogefährdung|Zeichen
⬆️|Pfeil nach oben|Aufwärtspfeil Norden aufwärts
↗️|Pfeil nach rechts oben|Nordosten
➡️|Pfeil nach rechts|Osten Rechtspfeil
↘️|Pfeil nach rechts unten|Südosten
⬇️|Pfeil nach unten|Abwärtspfeil Süden abwärts
↙️|Pfeil nach links unten
⬅️|Pfeil nach links|Linkspfeil Westen
↖️|Pfeil nach links oben|Nordwesten
↕️|Pfeil nach oben und unten|entgegengesetzt
↔️|Pfeil nach links und rechts|entgegengesetzt
↩️|geschwungener Pfeil nach links
↪️|geschwungener Pfeil nach rechts|umdrehen
⤴️|geschwungener Pfeil nach oben
⤵️|geschwungener Pfeil nach unten
🔃|kreisförmige Pfeile im Uhrzeigersinn
🔄|Pfeile gegen den Uhrzeigersinn|Kreisförmige Pfeile gegen den Uhrzeigersinn kreisförmige Pfeile gegen den Uhrzeigersinn
🔙|BACK-Pfeil|links zurück
🔚|END-Pfeil|Ende-Zeichen links
🔛|ON!-Pfeil|Ein-Zeichen anschalten einschaltem rechts und links
🔜|SOON-Pfeil|Bald-Zeichen rechts
🔝|TOP-Pfeil|Pfeil nach oben Top-Zeichen
🛐|religiöse Stätte|Kultstätte Religion
⚛️|Atomzeichen|Atheist
🕉️|om|Hinduismus Religion
✡️|Davidstern|Religion jüdisch
☸️|Dharma-Rad|Buddhismus
☯️|Yin und Yang|Daoismus Religion
✝️|lateinisches Kreuz|Christentum Religion römisch
☦️|orthodoxes Kreuz|Christentum Religion
☪️|Hilal und Stern|Islam Muslim Religion
☮️|Friedenszeichen|Friedensbewegung Friedenssymbol
🕎|Menora|Leuchter Religion
🔯|Hexagramm mit Punkt|Wahrsager
🪯|Khanda|Deg Tegh Fateh Glaube Khalsa Khanda-Emblem Religion Schwert Sikh Sikhismus
♈|Widder (Sternzeichen)
♉|Stier (Sternzeichen)|Horoskop
♊|Zwillinge (Sternzeichen)|Horoskop
♋|Krebs (Sternzeichen)
♌|Löwe (Sternzeichen)|Horoskop
♍|Jungfrau (Sternzeichen)|Horoskop
♎|Waage (Sternzeichen)|Horoskop
♏|Skorpion (Sternzeichen)|Horoskop
♐|Schütze (Sternzeichen)
♑|Steinbock (Sternzeichen)
♒|Wassermann (Sternzeichen)
♓|Fische (Sternzeichen)|Horoskop
⛎|Schlangenträger|Schlagenträger Sternbild
🔀|Zufallsmodus|Pfeile Richtung Verschlungene Pfeile nach rechts gekreuzt verschlungene Pfeile nach rechts
🔁|Wiederholen|Pfeile im Uhrzeigersinn keycap tastenkappe
🔂|Titel wiederholen|Pfeile dasselbe wiederholen einmal im Uhrzeigersinn noch einmal
▶️|Wiedergabe|Dreieck Pfeil abspielen rechts
⏩|Doppelpfeile nach rechts|vorwärts weiter überspringen
⏭️|Nächster Titel|Doppelpfeil Dreieck vorwärts weiter
⏯️|Wiedergabe oder Pause|Dreieck Pfeil rechts
◀️|Pfeil zurück|Dreieck links
⏪|Zurückspulen|Doppelpfeil Doppelpfeile nach links Dreieck Pfeil vorheriger Titel
⏮️|Vorheriger Titel|Doppelpfeil Dreieck Pfeil zurück
🔼|Aufwärts-Schaltfläche|Pfeil nach oben
⏫|Doppelpfeile nach oben|aufwärts doppelt
🔽|Abwärts-Schaltfläche|Pfeil nach unten
⏬|Doppelpfeile nach unten|doppelt abwärts
⏸️|Pause|Streifen Tastenkappe keycap vertikal
⏹️|Stopp|Aufnahme stoppen Quadrat Tastenkappe keycap
⏺️|Aufnehmen|Aufnahme Kreis Tastenkappe keycap
⏏️|Auswerfen|Auswurf Auswurftaste Medien
🎦|Kinosymbol|Film Filmkamera Filmkamera in blauem Quadrat Unterhaltung
🔅|Taste Dimmen|Helligkeit Schwache Helligkeit gedimmt schwache Helligkeit
🔆|Heller-Taste|Helligkeit Starke Helligkeit starke Helligkeit
📶|balkenförmige Signalstärkenanzeige|Empfang Mobilfunksignal Mobiltelefon
🛜|WLAN|Computer Hotspot Internet Netzwerk Router Verbindung Wi-Fi drahtlos kabellos
📳|Vibrationsmodus|Handy Kommunikation Mobiltelefon Symbol für Vibrationsalarm vibrieren
📴|Mobiltelefon aus|Handy aus ausschalten
♀️|Frauensymbol|Zeichen weiblich
♂️|Männersymbol|Mann Zeichen
⚧️|Transgender-Symbol|Symbol für Transgender
✖️|mal|Multiplikation Multiplikationszeichen abbrechen multiplizieren x ×
➕|plus|+ Pluszeichen addieren mathe
➖|minus|- Mathe Minuszeichen −
➗|geteilt durch|Division Divisionszeichen Geteiltzeichen Mathe ÷
🟰|Gleichheitszeichen extrafett|Mathematik Vergleichszeichen ist gleich
♾️|Unendlichkeit|ewig grenzenlos
‼️|doppeltes Ausrufezeichen|Satzzeichen muss rot
⁉️|Ausrufe- und Fragezeichen|Ausrufezeichen Satzzeichen rot
❓|rotes Fragezeichen|Satzzeichen warum wieso
❔|weißes Fragezeichen|Satzzeichen warum
❕|weißes Ausrufezeichen|Satzzeichen muss
❗|rotes Ausrufezeichen|! Satzzeichen
〰️|Wellenlinie|gewellt
💱|Geldwechsel|Währung
💲|Dollarzeichen extrafett|Dollar-Zeichen Geld Knete Moneten USD Währung bezahlen teuer
⚕️|Äskulapstab|Apotheke Arznei Asklepiosstab Medizin
♻️|Recycling-Symbol|grüne Punkt grüner Punkt
⚜️|Lilie|Fleur-de-Lis
🔱|Dreizack|Anker Poseidon Triton
📛|Namensschild
🔰|japanisches Anfänger-Zeichen|japanisches Symbol
⭕|hohler roter Kreis|Großer Kreis großer Kreis
✅|weißes Häkchen|abgehakt erledigt
☑️|abgehaktes Kästchen|Abstimmungsfeld Abstimmungsfeld mit Häkchen Feld Häkchen Kästchen mit Häkchen Wahlurne ankreuz ✓
✔️|kräftiges Häkchen|Haken abhaken erledigt fertig
❌|Kreuzzeichen|Multiplikation Rotes Kreuz abbrechen durchgestrichen mal multiplizieren x
❎|angekreuztes Kästchen|Feld Kreuzsymbol im Quadrat Quadrat X angekreuztes Feld
➰|Schleife
➿|Doppelschleife|Rechteck blau
〽️|Teilalternationszeichen|Zeichensetzung japanisch
✳️|achtzackiger Stern|* Quadrat grün
✴️|achtstrahliger Stern|*
❇️|Funkeln|* Quadrat grün
©️|Copyright
®️|Registered-Trademark|Markenzeichen
™️|Markenzeichen|TM Trademark
🫟|Spritzer|Farbe Fleck Holi Klecks Tinte
#️⃣|Taste: #
*️⃣|Taste: *
0️⃣|Taste: 0|null
1️⃣|Taste: 1|eins
2️⃣|Taste: 2|zwei
3️⃣|Taste: 3|drei
4️⃣|Taste: 4|vier
5️⃣|Taste: 5|fünf
6️⃣|Taste: 6|sechs
7️⃣|Taste: 7|sieben
8️⃣|Taste: 8|acht
9️⃣|Taste: 9|neun
🔟|Taste: 10
🔠|Eingabesymbol lateinische Großbuchstaben|abcd großschreiben
🔡|Eingabesymbol lateinische Kleinbuchstaben
🔢|Eingabesymbol Zahlen|1234 Ziffern
🔣|Eingabesymbol Sonderzeichen|% & Tastenkappe keycap ♪ 〒
🔤|Eingabesymbol lateinische Buchstaben|Alphabet abc
🅰️|Großbuchstabe A in rotem Quadrat|Blut Blutgruppe negativ positiv
🆎|Großbuchstaben AB in rotem Quadrat|Blut Blutgruppe negativ positiv
🅱️|Großbuchstabe B in rotem Quadrat|Blut Blutgruppe negativ positiv
🆑|Großbuchstaben CL in rotem Quadrat
🆒|Wort „Cool“ in blauem Quadrat
🆓|Wort „Free“ in blauem Quadrat
ℹ️|Buchstabe „i“ in blauem Quadrat|Information
🆔|Großbuchstaben ID in lila Quadrat
Ⓜ️|Buchstabe „M“ in Kreis|Großbuchstabe eingekreist
🆕|Wort „New“ in blauem Quadrat|Neu
🆖|Großbuchstaben NG in blauem Quadrat
🅾️|Großbuchstabe O in rotem Quadrat|0 Blut Blutgruppe negativ positiv
🆗|Großbuchstaben OK in blauem Quadrat|Taste Tastenkappe keycap okay
🅿️|Großbuchstabe P in blauem Quadrat|Parkplatz Taste parken
🆘|SOS-Zeichen|Hilfe
🆙|Schriftzug „UP!“ im blauen Quadrat|Keycap Taste Tastenkappe
🆚|Schriftzug VS in orangem Quadrat|Taste gegen versus
🈁|Schriftzeichen „koko“|japanisches Schriftzeichen
🈂️|Schriftzeichen „sa“|japanisches Schriftzeichen
🈷️|Schriftzeichen für „Monatsbetrag“|Mond Taste japanisch monatlich
🈶|Schriftzeichen für „nicht gratis“|Taste berechnen existieren japanisch
🈯|Schriftzeichen für „reserviert“|Finger Schriftzeichen für „Finger“ japanisches Schriftzeichen
🉐|Schriftzeichen für „Schnäppchen“|Schriftzeichen für „Vorteil“ Vorteil japanisches Schriftzeichen
🈹|Schriftzeichen für „Rabatt“|Schriftzeichen für „teilen“ japanisches Schriftzeichen teilen
🈚|Schriftzeichen für „gratis“|Schriftzeichen für „Verhandlung“ Verhandlung japanisches Schriftzeichen
🈲|Schriftzeichen für „verbieten“|Kanji japanisches Schriftzeichen
🉑|Schriftzeichen für „akzeptieren“|japanisch
🈸|Schriftzeichen für „anwenden“|chinesisches Schriftzeichen japanisches Schriftzeichen
🈴|Schriftzeichen für „Note zum Bestehen“|Schriftzeichen für „zusammen“ bestanden chinesisches Schriftzeichen japanisches Schriftzeichen zusammen
🈳|Schriftzeichen für „Zimmer frei“|Schriftzeichen für „leer“ chinesisches Schriftzeichen japanisches Schriftzeichen leer
㊗️|Schriftzeichen für „Gratulation“|chinesisches Schriftzeichen japanisches Schriftzeichen
㊙️|Schriftzeichen für „Geheimnis“|Japanisches Schriftzeichen chinesisches Schriftzeichen japanisches Schriftzeichen
🈺|Schriftzeichen für „Geöffnet“|Betrieb Schriftzeichen für „Betrieb“ chinesisches Schriftzeichen japanisches Schriftzeichen
🈵|Schriftzeichen für „Kein Zimmer frei“|Fülle Kanji Schriftzeichen für „Fülle“ belegt besetzt chinesisches Schriftzeichen japanisches Schriftzeichen
🔴|roter Punkt|Ball
🟠|oranger Punkt|Form Kreis orange Scheibe oranger Kreis
🟡|gelber Punkt|Form Kreis Scheibe gelbe Scheibe gelber Kreis
🟢|grüner Punkt|Form Kreis grüne Scheibe grüner Kreis
🔵|blauer Punkt|Ball Großer blauer Kreis Kreis
🟣|lila Punkt|Form Kreis Scheibe violett
🟤|brauner Punkt|Form Kreis braune Scheibe brauner Kreis
⚫|schwarzer Punkt|Ball Großer schwarzer Kreis Kreis rund
⚪|weißer Punkt|Ball Großer weißer Kreis Kreis
🟥|rotes Quadrat|Form Viereck rotes Viereck
🟧|oranges Quadrat|Form Viereck oranges Viereck
🟨|gelbes Quadrat|Form Viereck gelbes Viereck
🟩|grünes Quadrat|Form Viereck grünes Viereck
🟦|blaues Quadrat|Form Viereck blaues Viereck
🟪|lila Quadrat|Form Viereck violett
🟫|braunes Quadrat|Form Viereck braunes Viereck
⬛|großes schwarzes Quadrat
⬜|großes weißes Quadrat
◼️|mittelgroßes schwarzes Quadrat
◻️|mittelgroßes weißes Quadrat
◾|mittelkleines schwarzes Quadrat
◽|mittelkleines weißes Quadrat|geometrisch
▪️|kleines schwarzes Quadrat|Punkt
▫️|kleines weißes Quadrat
🔶|große orangefarbene Raute
🔷|große blaue Raute
🔸|kleine orangefarbene Raute
🔹|kleine blaue Raute
🔺|rotes Dreieck mit der Spitze nach oben|Rotes Dreieck mit Spitze oben aufwärts
🔻|rotes Dreieck mit der Spitze nach unten|abwärts
💠|Rautenform mit Punkt|Diamant
🔘|Optionsfeld|Schaltfläche
🔳|weiße quadratische Schaltfläche
🔲|schwarze quadratische Schaltfläche''',
  ),
  (
    'Flaggen',
    r'''
🏁|Zielflagge|Rennen Sport formel 1 karierte Flagge nascar
🚩|Wimpel|Dreiecksflagge Flagge Standortflagge rot
🎌|überkreuzte Flaggen|Japan japanische Flaggen
🏴|schwarze Flagge|Fahne Wehende schwarze Fahne schwarze Fahne wehen
🏳️|weiße Flagge|Fahne Wehende weiße Fahne wehen weiße Fahne
🏳️‍🌈|Regenbogenflagge|Fahne Pride bisexuell bunt lesbisch lgbt lgbtq queer schwul trans
🏳️‍⚧️|Transgender-Flagge
🏴‍☠️|Piratenflagge|Jolly Roger Piratenfahne Schatz
🇦🇨|Flagge: Ascension|AC
🇦🇩|Flagge: Andorra|AD
🇦🇪|Flagge: Vereinigte Arabische Emirate|AE
🇦🇫|Flagge: Afghanistan
🇦🇬|Flagge: Antigua und Barbuda
🇦🇮|Flagge: Anguilla|AI
🇦🇱|Flagge: Albanien
🇦🇲|Flagge: Armenien|AM
🇦🇴|Flagge: Angola|AO
🇦🇶|Flagge: Antarktis|AQ
🇦🇷|Flagge: Argentinien
🇦🇸|Flagge: Amerikanisch-Samoa|AS
🇦🇹|Flagge: Österreich|AT
🇦🇺|Flagge: Australien
🇦🇼|Flagge: Aruba|AW
🇦🇽|Flagge: Ålandinseln|AX
🇦🇿|Flagge: Aserbaidschan|AZ
🇧🇦|Flagge: Bosnien und Herzegowina|BA
🇧🇧|Flagge: Barbados|BB
🇧🇩|Flagge: Bangladesch|BD
🇧🇪|Flagge: Belgien
🇧🇫|Flagge: Burkina Faso|BF
🇧🇬|Flagge: Bulgarien|BG
🇧🇭|Flagge: Bahrain|BH
🇧🇮|Flagge: Burundi|BI
🇧🇯|Flagge: Benin|BJ
🇧🇱|Flagge: St. Barthélemy|BL
🇧🇲|Flagge: Bermuda|BM
🇧🇳|Flagge: Brunei Darussalam|BN
🇧🇴|Flagge: Bolivien
🇧🇶|Flagge: Karibische Niederlande|BQ
🇧🇷|Flagge: Brasilien
🇧🇸|Flagge: Bahamas|BS
🇧🇹|Flagge: Bhutan|BT
🇧🇻|Flagge: Bouvetinsel|BV
🇧🇼|Flagge: Botsuana|BW
🇧🇾|Flagge: Belarus|BY
🇧🇿|Flagge: Belize|BZ
🇨🇦|Flagge: Kanada|CA
🇨🇨|Flagge: Kokosinseln|CC
🇨🇩|Flagge: Kongo-Kinshasa|CD
🇨🇫|Flagge: Zentralafrikanische Republik|CF
🇨🇬|Flagge: Kongo-Brazzaville|CG
🇨🇭|Flagge: Schweiz
🇨🇮|Flagge: Côte d’Ivoire|CI
🇨🇰|Flagge: Cookinseln|CK
🇨🇱|Flagge: Chile|CL
🇨🇲|Flagge: Kamerun|CM
🇨🇳|Flagge: China|CN
🇨🇴|Flagge: Kolumbien|CO
🇨🇵|Flagge: Clipperton-Insel|CP
🇨🇶|Flagge: Sark|CQ
🇨🇷|Flagge: Costa Rica|CR
🇨🇺|Flagge: Kuba|CU
🇨🇻|Flagge: Cabo Verde|CV
🇨🇼|Flagge: Curaçao|CW
🇨🇽|Flagge: Weihnachtsinsel|CX
🇨🇾|Flagge: Zypern|CY
🇨🇿|Flagge: Tschechien|CZ
🇩🇪|Flagge: Deutschland
🇩🇬|Flagge: Diego Garcia|DG
🇩🇯|Flagge: Dschibuti|DJ
🇩🇰|Flagge: Dänemark|DK
🇩🇲|Flagge: Dominica|DM
🇩🇴|Flagge: Dominikanische Republik
🇩🇿|Flagge: Algerien|DZ
🇪🇦|Flagge: Ceuta und Melilla|EA
🇪🇨|Flagge: Ecuador
🇪🇪|Flagge: Estland|EE
🇪🇬|Flagge: Ägypten|EG
🇪🇭|Flagge: Westsahara|EH
🇪🇷|Flagge: Eritrea
🇪🇸|Flagge: Spanien|ES
🇪🇹|Flagge: Äthiopien|ET
🇪🇺|Flagge: Europäische Union
🇫🇮|Flagge: Finnland
🇫🇯|Flagge: Fidschi|FJ
🇫🇰|Flagge: Falklandinseln|FK
🇫🇲|Flagge: Mikronesien|FM
🇫🇴|Flagge: Färöer|FO
🇫🇷|Flagge: Frankreich
🇬🇦|Flagge: Gabun
🇬🇧|Flagge: Vereinigtes Königreich|GB
🇬🇩|Flagge: Grenada|GD
🇬🇪|Flagge: Georgien
🇬🇫|Flagge: Französisch-Guayana|GF
🇬🇬|Flagge: Guernsey
🇬🇭|Flagge: Ghana
🇬🇮|Flagge: Gibraltar
🇬🇱|Flagge: Grönland|GL
🇬🇲|Flagge: Gambia|GM
🇬🇳|Flagge: Guinea|GN
🇬🇵|Flagge: Guadeloupe|GP
🇬🇶|Flagge: Äquatorialguinea|GQ
🇬🇷|Flagge: Griechenland
🇬🇸|Flagge: Südgeorgien und die Südlichen Sandwichinseln|GS
🇬🇹|Flagge: Guatemala|GT
🇬🇺|Flagge: Guam
🇬🇼|Flagge: Guinea-Bissau|GW
🇬🇾|Flagge: Guyana|GY
🇭🇰|Flagge: Sonderverwaltungsregion Hongkong|HK
🇭🇲|Flagge: Heard und McDonaldinseln|HM
🇭🇳|Flagge: Honduras|HN
🇭🇷|Flagge: Kroatien|HR
🇭🇹|Flagge: Haiti|HT
🇭🇺|Flagge: Ungarn|HU
🇮🇨|Flagge: Kanarische Inseln|IC
🇮🇩|Flagge: Indonesien|ID
🇮🇪|Flagge: Irland|IE
🇮🇱|Flagge: Israel|IL
🇮🇲|Flagge: Isle of Man|IM
🇮🇳|Flagge: Indien
🇮🇴|Flagge: Britisches Territorium im Indischen Ozean|IO
🇮🇶|Flagge: Irak|IQ
🇮🇷|Flagge: Iran
🇮🇸|Flagge: Island
🇮🇹|Flagge: Italien
🇯🇪|Flagge: Jersey
🇯🇲|Flagge: Jamaika|JM
🇯🇴|Flagge: Jordanien
🇯🇵|Flagge: Japan|JP
🇰🇪|Flagge: Kenia
🇰🇬|Flagge: Kirgisistan|KG
🇰🇭|Flagge: Kambodscha|KH
🇰🇮|Flagge: Kiribati
🇰🇲|Flagge: Komoren|KM
🇰🇳|Flagge: St. Kitts und Nevis|KN
🇰🇵|Flagge: Nordkorea|KP
🇰🇷|Flagge: Südkorea|KR
🇰🇼|Flagge: Kuwait|KW
🇰🇾|Flagge: Kaimaninseln|KY
🇰🇿|Flagge: Kasachstan|KZ
🇱🇦|Flagge: Laos
🇱🇧|Flagge: Libanon|LB
🇱🇨|Flagge: St. Lucia|LC
🇱🇮|Flagge: Liechtenstein
🇱🇰|Flagge: Sri Lanka|LK
🇱🇷|Flagge: Liberia|LR
🇱🇸|Flagge: Lesotho|LS
🇱🇹|Flagge: Litauen|LT
🇱🇺|Flagge: Luxemburg
🇱🇻|Flagge: Lettland|LV
🇱🇾|Flagge: Libyen|LY
🇲🇦|Flagge: Marokko
🇲🇨|Flagge: Monaco|MC
🇲🇩|Flagge: Republik Moldau|MD
🇲🇪|Flagge: Montenegro|ME
🇲🇫|Flagge: St. Martin|MF
🇲🇬|Flagge: Madagaskar|MG
🇲🇭|Flagge: Marshallinseln|MH
🇲🇰|Flagge: Nordmazedonien|MK
🇲🇱|Flagge: Mali|ML
🇲🇲|Flagge: Myanmar|MM
🇲🇳|Flagge: Mongolei|MN
🇲🇴|Flagge: Sonderverwaltungsregion Macau|MO
🇲🇵|Flagge: Nördliche Marianen|MP
🇲🇶|Flagge: Martinique|MQ
🇲🇷|Flagge: Mauretanien|MR
🇲🇸|Flagge: Montserrat|MS
🇲🇹|Flagge: Malta|MT
🇲🇺|Flagge: Mauritius|MU
🇲🇻|Flagge: Malediven|MV
🇲🇼|Flagge: Malawi|MW
🇲🇽|Flagge: Mexiko|MX
🇲🇾|Flagge: Malaysia|MY
🇲🇿|Flagge: Mosambik|MZ
🇳🇦|Flagge: Namibia
🇳🇨|Flagge: Neukaledonien|NC
🇳🇪|Flagge: Niger|NE
🇳🇫|Flagge: Norfolkinsel|NF
🇳🇬|Flagge: Nigeria|NG
🇳🇮|Flagge: Nicaragua
🇳🇱|Flagge: Niederlande|NL
🇳🇴|Flagge: Norwegen
🇳🇵|Flagge: Nepal|NP
🇳🇷|Flagge: Nauru|NR
🇳🇺|Flagge: Niue|NU
🇳🇿|Flagge: Neuseeland|NZ
🇴🇲|Flagge: Oman
🇵🇦|Flagge: Panama
🇵🇪|Flagge: Peru
🇵🇫|Flagge: Französisch-Polynesien|PF
🇵🇬|Flagge: Papua-Neuguinea|PG
🇵🇭|Flagge: Philippinen
🇵🇰|Flagge: Pakistan|PK
🇵🇱|Flagge: Polen|PL
🇵🇲|Flagge: St. Pierre und Miquelon|PM
🇵🇳|Flagge: Pitcairninseln|PN
🇵🇷|Flagge: Puerto Rico|PR
🇵🇸|Flagge: Palästinensische Autonomiegebiete|PS
🇵🇹|Flagge: Portugal|PT
🇵🇼|Flagge: Palau|PW
🇵🇾|Flagge: Paraguay|PY
🇶🇦|Flagge: Katar|QA
🇷🇪|Flagge: Réunion|RE
🇷🇴|Flagge: Rumänien|RO
🇷🇸|Flagge: Serbien|RS
🇷🇺|Flagge: Russland
🇷🇼|Flagge: Ruanda|RW
🇸🇦|Flagge: Saudi-Arabien
🇸🇧|Flagge: Salomonen|SB
🇸🇨|Flagge: Seychellen|SC
🇸🇩|Flagge: Sudan|SD
🇸🇪|Flagge: Schweden|SE
🇸🇬|Flagge: Singapur|SG
🇸🇭|Flagge: St. Helena|SH
🇸🇮|Flagge: Slowenien|SI
🇸🇯|Flagge: Spitzbergen und Jan Mayen|SJ
🇸🇰|Flagge: Slowakei|SK
🇸🇱|Flagge: Sierra Leone|SL
🇸🇲|Flagge: San Marino|SM
🇸🇳|Flagge: Senegal|SN
🇸🇴|Flagge: Somalia
🇸🇷|Flagge: Suriname|SR
🇸🇸|Flagge: Südsudan|SS
🇸🇹|Flagge: São Tomé und Príncipe|ST
🇸🇻|Flagge: El Salvador|SV
🇸🇽|Flagge: Sint Maarten|SX
🇸🇾|Flagge: Syrien
🇸🇿|Flagge: Eswatini|SZ
🇹🇦|Flagge: Tristan da Cunha
🇹🇨|Flagge: Turks- und Caicosinseln|TC
🇹🇩|Flagge: Tschad|TD
🇹🇫|Flagge: Französische Süd- und Antarktisgebiete|TF
🇹🇬|Flagge: Togo|TG
🇹🇭|Flagge: Thailand
🇹🇯|Flagge: Tadschikistan|TJ
🇹🇰|Flagge: Tokelau|TK
🇹🇱|Flagge: Timor-Leste|TL
🇹🇲|Flagge: Turkmenistan|TM
🇹🇳|Flagge: Tunesien|TN
🇹🇴|Flagge: Tonga
🇹🇷|Flagge: Türkei|TR
🇹🇹|Flagge: Trinidad und Tobago|TT
🇹🇻|Flagge: Tuvalu|TV
🇹🇼|Flagge: Taiwan|TW
🇹🇿|Flagge: Tansania|TZ
🇺🇦|Flagge: Ukraine|UA
🇺🇬|Flagge: Uganda
🇺🇲|Flagge: Amerikanische Überseeinseln|UM
🇺🇳|Flagge: Vereinte Nationen|UN
🇺🇸|Flagge: Vereinigte Staaten|US
🇺🇾|Flagge: Uruguay|UY
🇺🇿|Flagge: Usbekistan|UZ
🇻🇦|Flagge: Vatikanstadt
🇻🇨|Flagge: St. Vincent und die Grenadinen|VC
🇻🇪|Flagge: Venezuela
🇻🇬|Flagge: Britische Jungferninseln|VG
🇻🇮|Flagge: Amerikanische Jungferninseln|VI
🇻🇳|Flagge: Vietnam|VN
🇻🇺|Flagge: Vanuatu|VU
🇼🇫|Flagge: Wallis und Futuna|WF
🇼🇸|Flagge: Samoa|WS
🇽🇰|Flagge: Kosovo|XK
🇾🇪|Flagge: Jemen|YE
🇾🇹|Flagge: Mayotte|YT
🇿🇦|Flagge: Südafrika|ZA
🇿🇲|Flagge: Sambia|ZM
🇿🇼|Flagge: Simbabwe|ZW
🏴󠁧󠁢󠁥󠁮󠁧󠁿|Flagge: England|gbeng
🏴󠁧󠁢󠁳󠁣󠁴󠁿|Flagge: Schottland|gbsct
🏴󠁧󠁢󠁷󠁬󠁳󠁿|Flagge: Wales|gbwls''',
  ),
];
