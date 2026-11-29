# Analys av Housebalance – buggar, UI/UX, prestanda och arkitektur

*Genomgång av hela kodbasen 2026-11-27 (main efter `ee290cf` plus ocommittade ändringar), cirka 5 500 rader appkod och 1 700 rader tester.*

**Status 2026-11-29:** ✅ löst, ⏸ kräver ditt beslut, ➖ ingen åtgärd. 31 punkter är lösta, 3 väntar på beslut, 1 är pausad och 4 behöver ingen åtgärd. Se [sammanställningen sist](#status).

Rapporten är sorterad efter allvar inom varje område. Varje punkt har en plats i koden, vad som händer och ett förslag. CloudKit-synk mellan två riktiga telefoner har inte gått att testa i den här genomgången. De punkterna bygger på läsning av koden, inte på körningar.

## Sammanfattning

Grunden är stabil. Lagren är tydliga (domän → repositories → synk-dekoratorer → stores → vyer), domänlogiken är ren och vältestad (106 enhetstester och 5 UI-tester), och synken hanterar de svåra fallen: konflikter, zon som raderats, ägarens regler för kategorier och ett hushåll som slutat delas.

De största riskerna är:

1. **Saldot slutar fungera när hushållet får fler än två personer.** Det händer till exempel efter en webbimport innan partnern har kopplat sin platshållare, eller när en ny partner ersätter en gammal. Det är den enda bugg som garanterat drabbar er vid lanseringen. Se B1.
2. **Statistiken kan krascha eller visa fel när två personer har samma namn.** Se B2.
3. **All synk och all SwiftData-åtkomst går på huvudtråden.** Det märks först med stora datamängder, till exempel webbappens hela historik. Se P1.

| Område | Hög | Medel | Låg |
|---|---|---|---|
| Buggar | 3 | 5 | 4 |
| UI/UX | 1 | 6 | 5 |
| Prestanda | 1 | 3 | 2 |
| Arkitektur | – | 4 | 4 |

---

## 1. Buggar

### Hög

**B1. Saldot kräver exakt två personer, och en tredje person går inte att ta bort**
[BalanceCalculator.swift:28](../Transactions/Transactions/Domain/BalanceCalculator.swift#L28)

✅ **Löst:** saldot jämför de två som senast loggade något när hushållet har fler än två personer (`HouseholdBalance.compared`). Ägaren kan slå ihop personer under Inställningar → Personer, och transaktionerna flyttas med. `claim` använder samma sammanslagning.

`HouseholdBalance.pair` är `nil` om `members.count != 2`. Då visar Översikt "Netto" för den första personen i stället för skillnaden, ingen balansstapel och undertexten "Bjud in din partner…" även om partnern är med. Det finns tre vanliga vägar dit:

- **Efter webbimporten:** ägaren importerar, partnern går med och får en egen ny person. Hushållet har nu ägaren, platshållaren "Kim" och partnerns nya "Kim", alltså tre personer, tills partnern trycker "Ja, det är jag".
- **Om partnern svarar "Nej"** på frågan om platshållaren finns tre personer kvar för alltid.
- **Vid byte av partner:** den gamla partnerns person finns kvar när en ny går med.

Det finns ingen vy för att ta bort eller slå ihop personer.

*Förslag:* Räkna paret som ägaren och den senast aktiva icke-platshållaren, eller räkna med alla personer men visa de två med transaktioner. Lägg till en ägarfunktion för att slå ihop eller ta bort personer. Det kan återanvända logiken från `claim` och `deduplicateMembers`.

**B2. Statistikens färgskala bygger på visningsnamn**
[StatisticsView.swift:78](../Transactions/Transactions/Features/Statistics/StatisticsView.swift#L78), [StatisticsView.swift:94](../Transactions/Transactions/Features/Statistics/StatisticsView.swift#L94)

✅ **Löst:** diagrammet använder personens id som nyckel och har en egen förklaring med namn och färg.

`chartForegroundStyleScale(domain: names, range: colors)` och `.foregroundStyle(by: .value("Person", name))` använder visningsnamnet som nyckel. Två personer med samma namn ger en domän med dubbletter. Det händer med "Kim" och platshållaren "Kim" i B1, eller med två som båda heter "Jag" innan välkomstskärmen. Swift Charts slår då ihop staplarna eller ger fel färg, och dubbletter i en domän kan krascha i vissa versioner.

*Förslag:* Använd personens id som värde (`member.id.uuidString`) och visa namnet i legend och axel med en egen etikett.

**B3. Radering och samtidig ändring kan väcka liv i en raderad transaktion, eller tappa en ändring**
[CloudLocalStore.swift:162](../Transactions/Transactions/Data/CloudSync/CloudLocalStore.swift#L162), [CloudSyncEngine.swift](../Transactions/Transactions/Data/CloudSync/CloudSyncEngine.swift) (`case .unknownItem`)

✅ **Löst:** radering vinner. En sparning som får `unknownItem` raderar raden lokalt i stället för att skicka den som ny, så en borttagen transaktion kommer aldrig tillbaka. Ägarens kategorier och inställningar skickas fortfarande igen. Utan gravstenar förlorar en samtidig ändring mot en radering, och det är avsiktligt.

Det finns inga gravstenar (tombstones) för raderade poster. Två scenarier:

- **A raderar medan B redigerar samma transaktion offline.** B:s sparning får `unknownItem` och skickas som en ny post, så transaktionen kommer tillbaka.
- **A redigerar offline medan B raderar.** När A hämtar ändringar raderas raden lokalt utan jämförelse, och A:s ändring försvinner tyst.

För pengar är det första värst, eftersom en "borttagen" utgift dyker upp igen och påverkar saldot.

*Förslag:* Spara raderingar som en mjuk flagga (`isDeleted` och `modifiedAt`) och låt "senaste ändring vinner" gälla även raderingar. Rensa raderade poster efter till exempel 30 dagar.

### Medel

**B4. Konflikter avgörs av telefonens klocka**
[CloudLocalStore.swift:233](../Transactions/Transactions/Data/CloudSync/CloudLocalStore.swift#L233)

✅ **Beslutat, ingen ändring:** konflikter avgörs även i fortsättningen av datum och tid (`modifiedAt`).

`modifiedAt` sätts med `.now` på enheten. Om ena telefonens klocka går fel vinner den alltid, eller förlorar alltid. Risken är liten med automatisk tid men verklig, till exempel för den som ställt klockan manuellt.

*Förslag:* Använd serverns `modificationDate` som skiljedomare när skillnaden är liten, eller lägg till en versionsräknare per post.

**B5. När ett nytt iCloud-konto loggar in skickas hela det egna hushållet till det kontot**
[CloudSyncEngine.swift:208](../Transactions/Transactions/Data/CloudSync/CloudSyncEngine.swift#L208)

➖ **Ingen åtgärd (beslut):** att byta iCloud-konto på en telefon utan att återställa den händer i praktiken inte. Dagens beteende behålls: inget kan försvinna.

Vid `.switchAccounts` laddas all lokal data upp till det nya kontot. Det är avsiktligt (kommentaren säger det), men om telefonen byter ägare eller någon annan loggar in hamnar ekonomin i fel persons iCloud.

*Förslag:* Fråga användaren först ("Det finns data från ett annat iCloud-konto. Behåll den?"), eller rensa lokalt vid kontobyte.

**B6. Att avsluta delningen av det egna hushållet kan misslyckas tyst**
[AppSession.swift:104](../Transactions/Transactions/App/Household/AppSession.swift#L104)

✅ **Löst:** misslyckas avslutningen sparas en flagga, och den försöks igen vid varje start. Flaggan tas bort om användaren delar det egna hushållet på nytt.

När användaren går med i ett annat hushåll körs `try? await sharing.stopSharingOwn()`. Om det misslyckas, till exempel vid dålig uppkoppling, har den tidigare partnern kvar åtkomst till det egna hushållet, trots att anslutningsskärmen sa att den tas bort.

*Förslag:* Försök igen senare (spara en flagga och kör vid nästa start), eller visa ett fel.

**B7. Gå med kan fastna halvvägs**
[AppSession.swift](../Transactions/Transactions/App/Household/AppSession.swift) (`join`)

✅ **Löst:** användarens id hämtas före `accept`. Misslyckas det har inget accepterats, och inbjudan kan öppnas igen.

Om `accept` lyckas men `userRecordName()` misslyckas har användaren accepterat delningen i iCloud, men appen byter aldrig hushåll. Inbjudan är redan stängd, så det finns inget sätt att försöka igen utom att öppna länken på nytt.

*Förslag:* Hämta `userRecordName` före `accept`, eller behåll inbjudan vid fel.

**B8. Stapeln visar fel andel när någon har negativt netto**
[BalanceCalculator.swift:46](../Transactions/Transactions/Domain/BalanceCalculator.swift#L46)

✅ **Löst (beslut: dragkamp):** `TugOfWarBar`. Mitten är jämnt, och en stapel i ledarens färg växer från mitten mot den som ligger före. Utslaget är `HouseholdBalance.tilt` = skillnaden / (|netto A| + |netto B|), visat med kvadratroten så att små skillnader syns. Stapeln pekar alltid mot den som ligger före, även med negativt netto.

Andelarna räknas på `abs(net)`. Med A på −1 000 kr och B på +1 000 kr visar stapeln 50/50, trots att skillnaden är 2 000 kr och B ligger klart före. Logiken är portad från webbappen men vilseleder.

*Förslag:* Basera stapeln på skillnaden, eller visa nettot på en skala som tål negativa värden (till exempel med mitten som noll).

### Låg

- **B9. "Jag" jämförs som lokaliserad text.** [RootView.swift:82](../Transactions/Transactions/App/RootView.swift#L82), [HouseholdView.swift:25](../Transactions/Transactions/Features/Settings/HouseholdView.swift#L25), [JoinHouseholdView.swift:92](../Transactions/Transactions/App/Household/JoinHouseholdView.swift#L92). Namnet sparas som "Jag" på svenska men jämförs med `String(localized: "Jag")`, som blir "Me" på engelska. Byter man språk visas välkomstskärmen inte, och "Jag" räknas som ett riktigt namn så att inbjudan släpps igenom. *Förslag:* en flagga `hasChosenName` på personen, eller ett tomt namn som standard. ✅ **Löst:** `Member.hasDefaultName` känner igen "Jag" och "Me" oavsett språk.
- **B10. Framtida datum är tillåtna.** [TransactionEditor.swift:85](../Transactions/Transactions/Features/Editor/TransactionEditor.swift#L85). `DatePicker` har ingen övre gräns. En transaktion i framtiden räknas i saldot men syns inte i statistiken, eftersom månaderna slutar i dag. *Förslag:* `in: ...Date.now`. ✅ **Löst:** datumväljaren slutar på dagens datum.
- **B11. Namnfältet i Inställningar uppdateras inte.** [SettingsView.swift:115](../Transactions/Transactions/Features/Settings/SettingsView.swift#L115). `name` sätts bara i `onAppear`. Om namnet ändras från en annan enhet, eller om personerna laddas efter att fliken visats, står det gamla namnet kvar, och nästa fokusbyte skriver tillbaka det. *Förslag:* `onChange(of: memberStore.me?.displayName)` när fältet inte har fokus. ✅ **Löst:** fältet följer namnet när det inte har fokus.
- **B12. Ett för stort belopp ger fel felmeddelande.** `Int("99999999999999999999")` blir `nil`, och användaren får "Beloppet ska vara hela kronor". *Förslag:* ett maxbelopp med eget meddelande. ✅ **Löst:** maxbelopp 10 000 000 kr med eget meddelande, också för för många siffror.

- **B13. Sökfältet kunde tappa tangentbordet efter första bokstaven.** Upptäckt i UI-testet efter rapporten: ibland stannade bara "P" kvar av "Pizza". Loggar visade att scrollvyn hoppade medan man skrev. Två orsaker: SwiftUI:s tangentbordsanpassning flyttade scrollvyn för att hålla fältet ovanför tangentbordet, och i testet höll felsökningsflaggans ankare (`-scrolledToEnd`) kvar botten. Hoppet byggde om den fastnålade raden och tog fokus. ✅ **Löst:** scrollvyn ignorerar tangentbordet (`.ignoresSafeArea(.keyboard)`), eftersom fältet alltid sitter högst upp. Listan är minst en skärm hög, så ett krympande sökresultat aldrig flyttar scrollen, och tangentbordet stängs bara när man drar (`.interactively`). Testet för fastnålat läge scrollar nu med fingret i stället för med flaggan, och gick igenom sex av sex gånger i rad.

---

## 2. UI/UX

### Hög

**U1. Ingen ångra vid radering**
[TransactionFeed.swift:171](../Transactions/Transactions/Features/Transactions/TransactionFeed.swift#L171), [TransactionFeed.swift:185](../Transactions/Transactions/Features/Transactions/TransactionFeed.swift#L185)

✅ **Löst:** radering från listan visar "Borttagen: 254 kr · Ångra" i 5 sekunder. Under tiden räknas transaktionen inte i saldot. Raderingen genomförs efter 5 sekunder, vid nästa radering eller när fliken lämnas.

Swipe → "Ta bort" och "Ta bort" i kontextmenyn raderar direkt och permanent, och raderingen synkas till partnern på några sekunder. Det gäller också transaktioner som partnern har lagt in. Editorn frågar först, men listan gör det inte.

*Förslag:* En "Ångra"-toast i 5 sekunder innan raderingen skickas, eller en bekräftelse när det gäller partnerns transaktion.

### Medel

- **U2. Krysset i editorn kastar ändringar utan att fråga.** [TransactionEditor.swift:123](../Transactions/Transactions/Features/Editor/TransactionEditor.swift#L123). Att svepa ned är spärrat när utkastet har ändrats, men krysset stänger direkt. *Förslag:* ett "Släng ändringarna?"-val när `draft != initialDraft`. ✅ **Löst:** krysset frågar "Släng ändringarna?" när något har ändrats.
- **U3. Vem som helst kan redigera och radera partnerns transaktioner.** Det kan vara avsiktligt, men det syns inte i gränssnittet. *Förslag:* visa "Lades till av Kim" i editorn och bekräfta radering av någon annans transaktion. ✅ **Löst (beslut: nej):** bara den som lagt in en transaktion kan ändra eller radera den (`AppDependencies.canEdit`). Andras transaktioner öppnas skrivskyddade med "Lades till av Kim. Bara Kim kan ändra den.", går inte att svepa bort och saknar kontextmeny. Ägaren får ändra importerade transaktioner som ingen har kopplat. Regeln gäller i appen, som kategorierna.
- **U4. Platshållarbannern sitter i det fastnålade fältet.** [OverviewView.swift:26](../Transactions/Transactions/Features/Overview/OverviewView.swift#L26). "Är du Kim från webbappen?" följer med när man scrollar och tar mycket av skärmen. *Förslag:* lägg den i headern, eller som ett blad som visas en gång. ✅ **Löst:** bannern ligger i headern och scrollar bort.
- **U5. Dagremsan räcker bara 56 dagar bakåt.** [DayStrip.swift:11](../Transactions/Transactions/DesignSystem/DayStrip.swift#L11). Äldre dagar går inte att välja. *Förslag:* en månadsväljare, eller fler dagar som laddas när man scrollar. ✅ **Löst:** dagremsan når den äldsta transaktionen, minst åtta veckor och högst två år bakåt.
- **U6. Felmeddelandena är tekniska.** `AppErrorCenter` visar `localizedDescription` från CloudKit, till exempel "Couldn't communicate with a helper application". *Förslag:* översätt vanliga `CKError`-koder (nätverk, kvot, inte inloggad) till vänlig text. ✅ **Löst:** vanliga CloudKit- och nätverksfel får vanlig text (`AppErrorCenter.explanation`).
- **U7. Det syns inte när synken senast gick.** Inställningar visar "Synkar" så fort kontot finns, även om inget har skickats på länge. *Förslag:* "Senast synkad 10:42" och en markering när ändringar väntar. ✅ **Löst:** Inställningar → Synk visar "Senast synkad" och en markering när ändringar väntar.

### Låg

- **U8.** `HouseholdSettings.currencyCode` sparas och synkas men används aldrig, eftersom `Formatters.kronor` alltid använder SEK. Ta bort fältet eller använd det. ✅ **Löst (beslut: en valuta):** valutan väljs på välkomstskärmen (föreslås från telefonen) och kan ändras av ägaren i Inställningar → Hushåll. Ingen omräkning. Deltagaren ser ägarens val. Alla belopp formateras med `Formatters.amount`, och editorn visar valutans symbol.
- **U9.** Sökningen hittar beloppet "1254" men inte "1 254" som det visas. Mellanslaget delar upp sökningen i två ord som båda måste matcha. Ta bort mellanslag i siffror innan sökningen. ✅ **Löst:** siffror med mellanslag mellan behandlas som ett tal.
- **U10.** Statistiken saknar en tabellvy. Den valda månadens siffror finns som text, vilket är bra, men kategorierna har ingen tillgänglig sammanställning med procent. ✅ **Löst:** kategorierna visar andel i procent vid beloppet, även för VoiceOver.
- **U11.** Dokumentationen har inte hängt med. [DESIGN.md](DESIGN.md) beskriver fortfarande "en vit knapp" på välkomstskärmen och "vita kort på ljusgrå bakgrund". ✅ **Löst:** DESIGN.md är uppdaterad.
- **U12.** Listan har ingen tom-vy för en enskild månad, och ingen snabbväg till dagens transaktioner. Det är inget fel, men det vore värt att överväga en widget eller genvägar som "Lägg till utgift" från hemskärmen. ⏸ **Pausad:** enligt beslut.

---

## 3. Prestanda

### Hög

**P1. All synk och all SwiftData-åtkomst går på huvudtråden**
[CloudSyncEngine.swift](../Transactions/Transactions/Data/CloudSync/CloudSyncEngine.swift), [CloudLocalStore.swift:104](../Transactions/Transactions/Data/CloudSync/CloudLocalStore.swift#L104)

✅ **Löst:** `CloudLocalStore` är en egen `ModelActor` med en egen `ModelContext`, så synken läser och skriver utanför huvudtråden. Entiteterna är `nonisolated`, och huvudkontexten ser aktörens sparningar. Posterna hämtas en gång per datatyp och batch (högst 350 poster), både när de skickas och när de tas emot. Repositories för gränssnittet använder fortfarande huvudkontexten, eftersom de bara skriver enstaka rader.

`SWIFT_DEFAULT_ACTOR_ISOLATION=MainActor` och en enda `mainContext` gör att `nextRecordZoneChangeBatch`, `apply(records)` och `allChanges()` körs på huvudtråden. `record(for:)` gör upp till fyra hämtningar per post (inställningar → transaktion → person → kategori). Vid första synken efter en webbimport med flera tusen transaktioner blir det tusentals hämtningar och tusentals poster som skrivs, vilket kan frysa gränssnittet i flera sekunder. Det gäller också när partnern går med och hämtar hela historiken.

*Förslag:* Lägg `CloudLocalStore` på en egen `@ModelActor` med en egen kontext. Skicka med posttypen i `CloudChange` (eller använd ett prefix i postnamnet) så att `record(for:)` gör en enda hämtning, och hämta posterna i en omgång per batch.

### Medel

- **P2. CSV-filen byggs varje gång Inställningar ritas om.** [SettingsView.swift:66](../Transactions/Transactions/Features/Settings/SettingsView.swift#L66). `CSVFile(data: CSVExport.data(...))` räknas ut i `body`, alltså vid varje tangenttryck i namnfältet. *Förslag:* bygg datan först när användaren delar, med `DataRepresentation` som läser från stores. ✅ **Löst:** filen byggs först när användaren delar den.
- **P3. Saldo, filter och månadsgruppering räknas om vid varje ritning.** [OverviewView.swift:12](../Transactions/Transactions/Features/Overview/OverviewView.swift#L12), [TransactionFeed.swift:41](../Transactions/Transactions/Features/Transactions/TransactionFeed.swift#L41). Varje tangenttryck i sökningen, varje swipe och varje ändring av `isPinned` räknar om `BalanceCalculator.balance`, `query.apply`, `Month.sections` och `totals`, som dessutom räknas två gånger per månad. Det går snabbt i dag men växer med datan. *Förslag:* cacha saldot i `TransactionStore` när transaktionerna ändras, och räkna filtret i en `@State` som uppdateras vid `onChange(of: query)`. ✅ **Löst:** saldo, filtrerad och grupperad lista, månadssummor och Minas sammanställning (summor och transaktioner per dag) räknas en gång per ändring av transaktionerna och cachas i `TransactionStore` (`balance`, `feed`, `summary`). En ritning utan ny data, till exempel av en swipe, en ändrad fastnålning eller ett tangenttryck med samma resultat, räknar inget om.
- **P4. Hela listan läses om efter varje sparning.** `TransactionStore.save` gör `fetchAll()` och konverterar varje rad till en domäntyp, och `didReceiveRemoteChanges` gör samma sak för varje fjärrändring. *Förslag:* uppdatera listan i minnet för de poster som sparades, eller använd `@Query` direkt i vyerna. ✅ **Löst:** listan uppdateras i minnet efter en sparning.

### Låg

- **P5.** Varje månadskort är en vanlig `VStack` inne i en `LazyVStack`, så en månad med många transaktioner byggs i sin helhet. Det är oftast okej, men lägg raderna direkt i den lata stacken om månaderna blir stora. ➖ **Ingen åtgärd:** märks inte med hushållens storlek.
- **P6.** `StatusBarStyleController` lägger ett extra `UIWindow` över appen. Det är billigt, men varje stilbyte animerar `setNeedsStatusBarAppearanceUpdate`. Det är inget problem i dag. ➖ **Ingen åtgärd:** inget problem.

---

## 4. Arkitektur

### Det som fungerar bra

- **Tydliga lager med dekoratorer.** Synken är en dekorator runt repositories (`Syncing…Repository`), så domän och lagring vet inget om CloudKit.
- **Ren, testbar domänlogik.** Konfliktlösningen och ägarreglerna är isolerade och testade.
- **En databasfil per hushåll.** Det egna hushållet påverkas aldrig av ett annat, och det går att lämna utan att data blandas ihop.
- **Testskydd mot riktig data.** `AppSession` skyddar mot riktig data i tester, och debugverktygen finns bara i DEBUG och STAGING.

### Medel

- **A1. `AppDependencies` gör för mycket.** Den är kompositionsrot och sköter också uppstart, import, platshållare (`claim`), sammanslagning av dubbletter och ägarens användarnamn. *Förslag:* flytta import och platshållare till en `HouseholdService` och dubbletthanteringen till synklagret. ⏸ **Kräver ditt beslut:** ren omstrukturering utan synlig effekt. Den görs lämpligen tillsammans med P1.
- **A2. `async` i repositories utan verklig asynkronitet.** Allt är synkron SwiftData på huvudtråden, så `async` ger bara intrycket av samtidighet. Det blir lättare att lösa P1 om repositories verkligen körs på en egen aktör. ⏸ **Kräver ditt beslut:** samma som A1.
- **A3. Schemat finns på två ställen.** [RecordMapping.swift](../Transactions/Transactions/Data/CloudSync/RecordMapping.swift) och [cloudkit/schema.ckdb](../cloudkit/schema.ckdb) kan glida isär. *Förslag:* ett enhetstest som läser `schema.ckdb` och kontrollerar att varje `CloudField` och `CloudRecordType` finns med rätt typ. ✅ **Löst:** `CloudKitSchemaTests` bygger en post av varje typ med `RecordMapping` och kontrollerar varje fält och typ mot `schema.ckdb`.
- **A4. Ägarreglerna upprätthålls bara i appen.** En deltagare med `readWrite` kan tekniskt sett skriva kategorier. Ägarens enheter avvisar och skriver tillbaka, men en ändrad klient kan skapa ständiga konflikter. Det är acceptabelt för ett par, men det bör stå i PLAN.md som en känd begränsning. ✅ **Löst:** står i PLAN.md 3.5 som en känd begränsning.

### Låg

- **A5.** `AppSession.shared` är en singleton som skapar databasen redan första gången den används. Det gör den svår att testa, eftersom testerna går runt den med en miljövariabel. Ett protokoll och injicering vore renare. ⏸ **Kräver ditt beslut:** samma som A1.
- **A6.** Debug-argumenten (`-exampleData`, `-initialTab`, `-scrolledToEnd`, `-openEditor`) läses på flera ställen via `UserDefaults`. Samla dem i en `LaunchOptions`-typ. ✅ **Löst:** `LaunchOptions` samlar dem, med dokumentation.
- **A7.** UI-testerna ligger nu i Transactions-schemat och förlänger varje testkörning med cirka 60 sekunder. Överväg ett eget testschema eller en testplan med två konfigurationer. ✅ **Löst:** UI-testerna har ett eget schema, "Transactions UI Tests", och det vanliga schemat kör bara enhetstesterna.
- **A8.** Nya rader får `modifiedAt = .distantPast` vid skapande, även transaktioner som användaren just har skrivit in. Det fungerar, eftersom id:t är nytt, men det gör `modifiedAt` missvisande, till exempel för en framtida "senast ändrad"-visning. Sätt `.now` för rader som skapas av användaren och behåll `.distantPast` för förifyllda. ➖ **Ingen åtgärd:** behålls medvetet. `.distantPast` för nya rader är en testad regel ("en ny rad vinner aldrig över iCloud"), och att ändra den för transaktioner ger inget användaren märker.

---

## Rekommenderad ordning

1. **Före lansering:** B1 (personer och saldo), B2 (diagramnyckel), U1 (ångra vid radering) och B10 (framtida datum).
2. **Före importen av webbappens historik:** P1 (synken bort från huvudtråden). Testa annars importen med verklig datamängd på en telefon och mät.
3. **Strax efter:** B3 (gravstenar för raderingar), U2, B6 och B7.
4. **Löpande:** P2–P4, A1–A3 och de låga punkterna.

## Status

| Status | Punkter |
|---|---|
| ✅ Löst | B1, B2, B3, B4, B6, B7, B8, B9, B10, B11, B12, B13, U1, U2, U3, U4, U5, U6, U7, U8, U9, U10, U11, P1, P2, P3, P4, A3, A4, A6, A7 |
| ⏸ Kräver ditt beslut | A1, A2, A5 |
| ⏸ Pausad | U12 |
| ➖ Ingen åtgärd | B5, P5, P6, A8 |

Varje lösning har tester i `ReviewFixesTests` och `CloudKitSchemaTests` (125 enhetstester och 6 UI-tester, alla gröna). UI-testerna körs med schemat "Transactions UI Tests".
