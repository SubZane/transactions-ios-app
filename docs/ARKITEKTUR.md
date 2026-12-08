# Arkitekturanalys av Housebalance (iOS)

*Genomgång 2026-12-07 av `main` efter `fb4f49f` ("Synken utanför huvudtråden…"). Cirka 6 600 rader appkod och 1 800 rader tester i 13 testfiler.*

Den här rapporten handlar om **strukturen**: lager, beroenden, ansvar, samtidighet, dataflöde och hur lösningen klarar att växa. Buggar, UI och prestanda finns i [ANALYS.md](ANALYS.md). Där den rapporten redan har en punkt hänvisas till den (A1, P1 …) i stället för att upprepa den.

Allt bygger på läsning av koden. Synk mellan två riktiga enheter har inte körts.

---

## Sammanfattning

Arkitekturen är **sund och väl avvägd för uppgiften**: en lokal-först-app för två personer, utan egen backend. Lagren är tydliga, domänen är ren och synken är isolerad bakom dekoratorer och en aktör. De svåra delarna (konflikter, ägarregler, delning, kontobyte och förlorad zon) är genomtänkta, dokumenterade i koden och till stor del testade.

Svagheterna ligger inte i grundmönstret utan i **kanterna**:

1. **`AppDependencies` har blivit appens servicelager.** Den är kompositionsrot och innehåller samtidigt affärslogik (import, sammanslagning, dubbletter, behörighet och platshållare). Vyerna når in i den. Se 3.1.
2. **Behörighetsreglerna finns på fyra ställen**: i stores, i dekoratorerna, i `CloudLocalStore` och i `AppDependencies.canEdit`. De stämmer överens i dag, men inget tvingar dem att fortsätta göra det. Se 3.2.
3. **Samtidigheten kontrolleras inte av kompilatorn.** Projektet kör Swift 5-läge med MainActor som standard, `nonisolated(unsafe)` på global state och två `ModelContext` mot samma databas. Se 3.3 och 3.4. ✅ Löst 2026-12-07: Swift 6-läge och tester för två kontexter.
4. **Globalt, muterbart tillstånd** (`Formatters.currencyCode`, `AppSession.shared`, `UserDefaults` direkt i logik och vyer) gör beroenden osynliga. Se 3.5.

Inget av det här kräver en omskrivning. Rekommendationerna i kapitel 5 är små, stegvisa refaktoreringar. De flesta kan göras utan synlig skillnad för användaren.

| Område | Bedömning |
|---|---|
| Lagerindelning | ✅ Stark |
| Domänmodell | ✅ Stark |
| Synk och delning | ✅ Stark, med några risker att verifiera |
| Komposition och ansvarsfördelning | ⚠️ Behöver städas |
| Samtidighet | ✅ Swift 6-läge sedan 2026-12-07 (3.3) |
| Testbarhet | ✅ God för domän och synklogik, ⚠️ svagare för session och motor |
| Drift och konfiguration | ✅ God, med en skör CI-kontroll |
| Skalbarhet (datamängd) | ⚠️ Räcker länge, men varje fjärrändring läser om allt |

---

## 1. Översikt

### 1.1 Lager och beroenden

```text
┌──────────────────────────────────────────────────────────────────────────────┐
│ TransactionsApp ── AppSession.shared (singleton: vilket hushåll, byte, inbjudan)│
│                        │ bygger                                                │
│                        ▼                                                       │
│                  AppDependencies (kompositionsrot + bootstrap + tjänster)      │
│                        │ lägger i environment                                  │
│        ┌───────────────┼───────────────────────────────┐                      │
│        ▼               ▼                               ▼                      │
│   Features/*  ──▶  @Observable stores  ──▶  Repository-protokoll (async)       │
│   (SwiftUI)        Transaction/Category/        │                              │
│        │           Member/Settings              ▼                              │
│        │                              Syncing…Repository (dekoratör)           │
│        │                                  │            │ enqueue               │
│        │                                  ▼            ▼                       │
│        │                     SwiftData…Repository   CloudSyncEngine ── CKSyncEngine
│        │                     (mainContext)              │                       │
│        │                                  │             ▼                       │
│        │                                  │      CloudLocalStore (actor,        │
│        │                                  │      egen ModelContext)             │
│        │                                  ▼             ▼                       │
│        │                          SwiftData-fil per hushåll (ModelContainer)    │
│        └──▶ Domain (rena structs, Sendable): Transaction, Member, Balance …      │
└──────────────────────────────────────────────────────────────────────────────┘
```

### 1.2 Mappar och storlek

| Mapp | Ansvar | Rader (ca) |
|---|---|---|
| `Domain/` | Värdetyper, saldo, statistik, frågor, validering, CSV | 680 |
| `Data/SwiftData/` | `@Model`-entiteter, versionerat schema, repositories | 360 |
| `Data/CloudSync/` | Synkmotor, lokal synklagring, mappning, delning, medlemskap | 1 310 |
| `App/` | Session, kompositionsrot, stores, uppstart | 1 440 |
| `Features/` | Skärmarna | 1 750 |
| `DesignSystem/` | Tema och återanvändbara komponenter | 810 |
| `Import/` | Import från webbappen | 210 |

### 1.3 Dataflöden

- **Användaren sparar:** vy → `TransactionStore.save` → `SyncingTransactionRepository` läser `modifiedAt` före och efter → `SwiftDataTransactionRepository` sparar i huvudkontexten → ändrade poster köas i `CloudSyncEngine` → `sendChanges()`. Storen uppdaterar sin lista i minnet utan att läsa om (P4).
- **Ändring från iCloud:** `CKSyncEngine` → `CloudSyncEngine.handle` → `CloudLocalStore.apply` (aktör, egen kontext, konfliktlösning per post) → `onRemoteChange(Set<CloudRecordType>)` → `AppDependencies.didReceiveRemoteChanges` → berörda stores läser om **allt** från repositoryt.
- **Byte av hushåll:** `AppSession` stänger den gamla motorn, bygger nya `AppDependencies` med en egen databasfil och roten får nytt `.id`, så att hela vyträdet byggs om.

---

## 2. Det som fungerar bra

**2.1 Ren domän utan beroenden.** `Domain/` är `nonisolated`, `Sendable` och utan import av SwiftData, CloudKit eller SwiftUI. Saldo, statistik, frågor och validering är rena funktioner och lätta att testa. `Day` som `yyyy-MM-dd` undviker tidszonsfel. Det är den viktigaste egenskapen i hela lösningen, och den är konsekvent genomförd.

**2.2 Synk som dekoratör.** Stores och vyer vet inte att CloudKit finns. Tester och previews kör samma stores utan motor (`AppDependencies.inMemory`). Att dekoratorerna läser `modifiedAt` före och efter, så att bara verkliga ändringar köas, är en elegant lösning som undviker ekon och onödig trafik.

**2.3 Inkommande ändringar går förbi dekoratorerna.** `CloudLocalStore` skriver direkt, så inget skickas tillbaka. Det är rätt mönster för `CKSyncEngine`, och det är tydligt kommenterat.

**2.4 En databasfil och en motor per hushåll.** Det egna hushållet påverkas aldrig av ett anslutet. Att lämna ett hushåll är att byta fil, inte att städa data. Det gör också flera hushåll möjliga senare utan modelländring.

**2.5 Konfliktlösning som går att testa.** `ConflictResolution` är ren, och författaren injiceras (`authorOf`), så att ägarregeln kan testas utan nät. `CloudLocalStoreTests` täcker de viktiga fallen.

**2.6 Schemadisciplin.** Versionerat SwiftData-schema från V1, additivt CloudKit-schema, tolerant avkodning och `schema.ckdb` i repot med ett test som kontrollerar mappningen mot den (A3). Fältnamn och posttyper har stabila råvärden med varningar i koden.

**2.7 Fel samlas på ett ställe.** `AppErrorCenter` översätter CloudKit-fel till begripliga meningar, och metoder som användaren väntar på returnerar `Bool`, så att editorn inte stängs vid fel.

**2.8 Drift.** Staging och produktion har egna containrar, entitlements och bundle-id. Det finns en CI-spärr mot fel konfiguration i Xcode Cloud, debugverktygen finns bara i `DEBUG`/`STAGING`, och UI-testerna har ett eget schema. Se [STAGING.md](STAGING.md).

**2.9 Dokumentation i koden.** Kommentarerna förklarar *varför* (till exempel varför `sendNow` är `Task.detached`). Det gör synklagret möjligt att underhålla, trots att det är den svåraste koden i appen.

---

## 3. Svagheter och risker

### 3.1 `AppDependencies` är kompositionsrot och servicelager på samma gång (Medel)

[AppDependencies.swift](../Transactions/Transactions/App/AppDependencies.swift), [AppDependencies+Import.swift](../Transactions/Transactions/App/AppDependencies+Import.swift)

Utöver att bygga grafen innehåller den:

- uppstart och seedning (`bootstrap`, rad 125)
- dirigering av fjärrändringar till stores (`didReceiveRemoteChanges`, rad 171)
- sammanslagning av dubbletter (`deduplicateMembers`, rad 184)
- behörighet per transaktion (`canEdit`, rad 159)
- import från webbappen med avstämning (`importFromWebApp`, rad 26 i +Import)
- platshållare, inklusive `UserDefaults` för avvisade förslag (rad 84)
- sammanslagning av personer (`merge`, rad 115 i +Import)

Följden är att vyer som `OverviewView`, `MembersView`, `TransactionFeed`, `TransactionEditor` och `WebAppImportView` hämtar `AppDependencies` ur environment för att anropa affärslogik. `SettingsView` och `JoinHouseholdView` når till och med `repositories` och `cloudSyncEngine` direkt. Kompositionsroten har blivit ett beroende för halva gränssnittet, och "vad gör den här vyn" kräver att man läser den.

Det här är ANALYS.md A1, som fortfarande väntar på beslut. Bedömningen nu är att den bör göras **före** nästa större funktion (budgetar, återkommande transaktioner), eftersom varje ny funktion annars hamnar i samma fil.

✅ **Löst 2026-12-07:** `AppDependencies` bygger bara grafen och ligger inte längre i environment. Logiken finns i `App/Services/`: `HouseholdLoader` (seed, exempeldata, laddning, hämtning från iCloud), `MemberService` (platshållare, sammanslagning, dubbletter och tills vidare `canEdit`), `WebAppImportService` och `RemoteChangeRouter`. Vyerna läser roll och medlemskap som environment-värden (`householdRole`, `householdMembership`) och synkstatus via `SyncStatus.isEnabled`. Avvisade platshållare är nu observerat tillstånd i `MemberService`, så bannern försvinner utan att `MemberStore` läses om.

### 3.2 Behörighetsregler på fyra ställen (Medel)

Regeln "bara ägaren ändrar kategorier och inställningar" upprätthålls i:

1. `CategoryStore.save` och `HouseholdSettingsStore.setCurrency` (`guard canManage`)
2. `SyncingCategoryRepository` och `SyncingHouseholdSettingsRepository` (`if local.role == .owner`)
3. `CloudLocalStore.sends(_:)` och `ownerManagedTypes`
4. `ConflictResolution.acceptsCategoryChange`

"Bara den som skapat en transaktion får ändra den" finns i sin tur bara i `AppDependencies.canEdit` och upprätthålls bara av vyerna. Storen och repositoryt släpper igenom allt.

Flera skyddslager är i sig bra, eftersom servern inte kan hjälpa till (PLAN.md 3.5). Problemet är att **reglerna inte finns som ett begrepp**. `HouseholdRole.canManageCategories` finns, men den används inte konsekvent (inställningar jämför `role == .owner` direkt). En ny posttyp som bara ägaren ska skriva kräver ändringar i fyra filer, och missas en blir det tyst fel.

✅ **Löst 2026-12-07:** `Domain/HouseholdPolicy.swift` samlar alla regler: vem som skriver vilket slag av data (`HouseholdData`), `canEdit` för transaktioner, sammanslagning, import, platshållare och hur data från iCloud tas emot (`acceptsChange`, `serverAlwaysWins`, `undoesDeletion`). Stores, dekoratorer, `CloudLocalStore`, seedningen och tjänsterna frågar policyn. Synklagret översätter `CloudRecordType` till `HouseholdData`, och ett test kontrollerar att varje posttyp har sitt slag. `TransactionStore` upprätthåller nu själv att man bara ändrar och tar bort sina egna transaktioner, och den lagrade versionen avgör, så en transaktion kan inte tas över genom att man byter person. Genomgången hittade också att `merge` saknade ägarkontroll. Nu kräver den det, medan `claim` fortfarande fungerar för deltagaren. I Inställningar har Personer, Kategorier och Import var sin regel i stället för att dela kategoriernas.

### 3.3 Swift 5-läge med MainActor som standard (Medel)

Projektet har `SWIFT_VERSION = 5.0`, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` och `SWIFT_APPROACHABLE_CONCURRENCY = YES`. Det ger rätt standardbeteende, men i Swift 5-läge är datakapplöpningar varningar, inte fel. Konkret:

- `nonisolated(unsafe) static var currencyCode` i [Formatters.swift:7](../Transactions/Transactions/DesignSystem/Formatters.swift#L7) skrivs på huvudaktören och läses från `nonisolated`-kod.
- `Formatters`, `Domain` och entiteterna är märkta `nonisolated` för hand. Ett glömt märke ger i dag bara en varning.
- Repository-protokollen är `AnyObject` utan `Sendable` och implicit MainActor. `async` på dem betyder "kanske suspenderar", inte "körs någon annanstans" (A2).

Steget till Swift 6-läge är förmodligen litet, eftersom koden redan är skriven med isolering i åtanke. Det är det billigaste sättet att få garantier för synklagret.

✅ **Löst 2026-12-07:** alla mål kör Swift 6. Kompilatorn hittade ett verkligt isoleringsfel: `ModelContext.saveOrRollback()` var isolerad till huvudaktören men anropades från `CloudLocalStore` på dess egen aktör. Hjälpfunktionen är nu `nonisolated`. Dessutom är `WaveShape` `nonisolated`, `TransactionFeed` fångar `safeTop` i stället för hela vyn, och sändloopen i `CloudSyncEngine` har flyttat till en egen metod (`sendUntilDone`), eftersom kompilatorn inte kunde kontrollera den gamla `Task.detached { @MainActor … }`-formen. `nonisolated(unsafe) currencyCode` togs bort med rekommendation 5.

### 3.4 Två `ModelContext` mot samma databas (Medel, att verifiera)

[AppDependencies.swift:46](../Transactions/Transactions/App/AppDependencies.swift#L46), [CloudLocalStore.swift:44](../Transactions/Transactions/Data/CloudSync/CloudLocalStore.swift#L44)

Sedan P1 skriver användaren via `mainContext` och synken via aktörens egen kontext. Det är rätt för att hålla huvudtråden fri, men det inför två risker som testerna inte täcker:

- **Inaktuella objekt i huvudkontexten.** När aktören sparar en post som huvudkontexten redan har registrerat, beror det på SwiftDatas sammanslagning mellan kontexter om nästa `fetchAll` ser det nya värdet. Testerna i `CloudLocalStoreTests` läser via huvudkontexten efter `apply`, men i samma körning utan tidigare registrerade objekt.
- **Samtidig skrivning av samma rad.** Om användaren sparar en transaktion medan aktören skriver en inkommande version av den, avgör kontexternas merge policy vad som händer: ett fel, att den ena vinner per egenskap eller att den ena vinner helt. Utfallet är inte dokumenterat i koden.

Båda är sällsynta för två personer, men de är exakt den sortens fel som är svåra att återskapa. Lägg till ett test som (1) läser en transaktion via huvudkontexten, (2) skriver en nyare version via `CloudLocalStore.apply` och (3) läser igen och förväntar sig det nya värdet. Lägg också till ett test för samtidig skrivning.

✅ **Verifierat 2026-12-07:** `TwoContextTests` kör mot en riktig databasfil. Huvudkontexten ser synkens skrivningar och raderingar även när den redan har raden registrerad. En användarändring efter en synkskrivning sparas utan konflikt. 50 samtidiga skrivningar av samma rad ger alltid en hel version, aldrig en blandning. Någon ändring av merge policy behövdes inte. Det är inte säkert hur ofta skrivningarna i det sista testet faktiskt överlappar, så det visar att inget går sönder, inte att alla tänkbara ordningar är prövade.

### 3.5 Globalt och dolt tillstånd (Låg–Medel)

- **`Formatters.currencyCode`** sätts som sidoeffekt i `HouseholdSettingsStore.load` ([rad 27](../Transactions/Transactions/App/Stores/HouseholdSettingsStore.swift#L27)). Eftersom inga vyer observerar den, ger `RootView` hela `TabView` ett nytt `.id` när valutan byts ([RootView.swift:46](../Transactions/Transactions/App/RootView.swift#L46)). Det fungerar, men det är en dold koppling mellan tre filer, och den återställer navigering och scrollposition. En `EnvironmentValue` eller ett argument till `Formatters.amount` från storen vore explicit.

  ✅ **Löst 2026-12-07:** valutan är environment-värdet `currencyCode`, som `RootView` sätter från `HouseholdSettingsStore`. `Formatters.amount` och `currencySymbol` kräver valutan som argument, så kompilatorn hittar varje anrop, och valideringsmeddelandena tar den som parameter. Den globala variabeln och `.id(currencyCode)` på `TabView` är borta, så ett valutabyte ritar om beloppen utan att navigering och scrollposition nollställs. Det finns inget `nonisolated(unsafe)` kvar i appen.
- **`AppSession.shared`** skapar databasen vid första åtkomst och upptäcker tester via `XCTestConfigurationFilePath` i produktionskod ([AppSession.swift:47](../Transactions/Transactions/App/Household/AppSession.swift#L47)). Det är ANALYS.md A5. Singletonen behövs för `SceneDelegate`, men den kan skapas i `TransactionsApp` och nås därifrån.
- **`UserDefaults.standard`** används direkt i `AppDependencies+Import`, `SyncStatus`, `HouseholdSharing`, `SettingsView` och `WelcomeView`. Det är ofarligt i sig, men det gör testerna beroende av global state och sprider nycklarna.

### 3.6 Hela listan läses om vid varje fjärrändring (Låg i dag)

[AppDependencies.swift:171](../Transactions/Transactions/App/AppDependencies.swift#L171)

`CloudLocalStore.apply` vet exakt vilka poster som ändrades, men skickar bara vidare *typerna*. En ändrad transaktion från partnern leder till att `TransactionStore.load()` hämtar och mappar **alla** transaktioner i huvudkontexten och kastar alla cachade härledda värden. En ändrad `Member` gör samma sak, plus `deduplicateMembers`, som också läser alla transaktioner.

Med webbappens historik (några tusen rader) märks det knappt. Det skalar linjärt med historiken och sker på huvudtråden. När det behövs: låt `Outcome` bära ändrade och raderade id:n per typ, och låt storen uppdatera i minnet som `save` redan gör.

### 3.7 Sista skrivningen vinner, enligt enhetens klocka (Låg, medvetet)

[RecordMapping.swift:241](../Transactions/Transactions/Data/CloudSync/RecordMapping.swift#L241)

Konflikter avgörs per post med `modifiedAt` från enhetens klocka. En telefon med fel tid kan vinna eller förlora orättvist, och hela posten vinner, inte enskilda fält. Det är ett rimligt val för domänen och står i PLAN.md. Det är ändå värt att nämna, eftersom det är den enda punkt där korrekthet beror på något utanför appen. Raderingar saknar gravstenar (B3 löst med "radering vinner"), så en radering som korsar en offline-redigering kan tillfälligt få raden att dyka upp igen tills nästa hämtning.

### 3.8 Svaga typgränser i synklagret (Låg)

- `CloudLocalStore.apply` har fyra nästan identiska grenar med `as!` ([rad 240](../Transactions/Transactions/Data/CloudSync/CloudLocalStore.swift#L240) och framåt). Ett protokoll som `CloudSyncedEntity` med `associatedtype Domain` och `init(domain:)`/`overwrite(with:)` skulle göra varje ny posttyp till en rad i stället för fyra ställen att uppdatera (`Row`, `RowCache`, `modifiedDates`, `apply`).
- `CloudChange` är en `String` utan typ, och kategorinamn och UUID delar namnrymd. Det fungerar eftersom de inte kan krocka, men `row(named:type: nil)` måste därför prova alla tabeller.

### 3.9 Motor och session saknar testsöm (Låg)

`CloudSyncEngine` och `AppSession` är konkreta klasser som skapar `CKSyncEngine`, `CKContainer` och filer själva. Logiken *i* dem (felhantering i `handleSent`, kontobyte, byte av hushåll, `pendingStopSharing`) är därför bara testad indirekt eller inte alls. `CloudChangeQueue` är redan en söm för utgående ändringar. En liknande söm för motorhändelserna, med en funktion som tar en `CKSyncEngine.Event`-liknande värdetyp, skulle göra `handleSent` testbar utan CloudKit.

### 3.10 CI-spärren greppar källkod (Låg)

`ci_scripts/ci_pre_xcodebuild.sh` läser numera byggställningarna med `xcodebuild -showBuildSettings` och kontrollerar båda apparna, men söker fortfarande efter en exakt sträng i `CloudSyncEngine.swift`. En ofarlig omformatering eller flytt av `containerIdentifier` får bygget att fallera. Det är ett bättre fel än det omvända, men containern kan läsas från entitlements eller `Info.plist` vid körning, så att det bara finns en källa.

---

## 4. Testbarhet och kvalitet

| Del | Täckning | Kommentar |
|---|---|---|
| Domän (saldo, statistik, frågor, validering, CSV, `Day`) | God | Rena funktioner, Swift Testing |
| Repositories (SwiftData) | God | I minnet |
| Mappning och schema | God | Inklusive kontroll mot `schema.ckdb` |
| `CloudLocalStore` (konflikter, ägarregler, dekoratorer) | God | Författaren injiceras |
| Import | God | Med avstämning |
| `CloudSyncEngine` (felkoder, kontobyte, zon borta) | Saknas | Ingen söm (3.9) |
| `AppSession` (gå med, lämna, förlorat hushåll) | Svag | Singleton, nätberoende |
| Två kontexter samtidigt | God | `TwoContextTests`, 3.4 |
| UI | 6 tester | Gester och sökfält, eget schema |

Testerna läser som specifikationer (`ownerRejectsSomeoneElsesCategoryChange`, `undoPutsItBackAndNothingIsDeleted`). Det är en styrka.

---

## 5. Rekommendationer

Sorterade efter nytta per insats. Ingen kräver ändringar i datamodellen eller CloudKit-schemat.

### Nu (liten insats, stor nytta)

1. ✅ **Två tester för två kontexter** (3.4). Läs, skriv via aktören och läs igen. Skriv också samma rad samtidigt. Om något fallerar, sätt en uttrycklig merge policy eller låt huvudkontexten göra `rollback`/hämta om efter fjärrändringar.
2. ✅ **Byt till Swift 6-läge** (3.3). Åtgärda det kompilatorn hittar.

### Före nästa större funktion

3. ✅ **Bryt ut tjänster ur `AppDependencies`** (3.1, A1). Gjort med `HouseholdLoader` i stället för `HouseholdBootstrapper`, eftersom den också uppdaterar:

   ```text
   AppDependencies          bygger grafen, inget mer
   HouseholdLoader          seed, exempeldata, laddning, hämtning
   MemberService            claim, merge, deduplicate, platshållare
   WebAppImportService      import och avstämning
   RemoteChangeRouter       Outcome → vilka stores som laddas om
   ```

   Vyerna får tjänsterna via environment, som stores i dag. `AppDependencies` slutar vara ett environment-objekt för vyer.
4. ✅ **En `HouseholdPolicy`** (3.2): en ren värdetyp med `canManageCategories`, `canManageSettings`, `canEdit(_ transaction:, me:)` och `ownerManagedTypes`. Stores, dekoratorer och `CloudLocalStore` frågar den i stället för att jämföra `role` själva. Flytta också `canEdit`-kontrollen in i `TransactionStore.save/delete`, så att den gäller oavsett vy.
5. ✅ **Valutan explicit** (3.5): en `EnvironmentValue` för valutan, eller formattering via `HouseholdSettingsStore`. Ta bort `.id(currencyCode)` på `TabView`.

### När behovet uppstår

6. **Inkrementella fjärrändringar** (3.6): id:n i `Outcome` och uppdatering i minnet. Gör det när historiken eller antalet hushåll växer, eller om profilering visar häng vid synk.
7. **Generisk entitetsmappning** (3.8) innan en femte posttyp läggs till (till exempel budget eller återkommande transaktion).
8. **Testsöm för motorhändelser** (3.9) innan felhanteringen i `handleSent` ändras nästa gång.
9. **`AppSession` utan singleton** (3.5, A5): skapa den i `TransactionsApp`, låt `SceneDelegate` nå den via en svag referens och flytta testdetekteringen till testmålet.

---

## 6. Inför framtida funktioner (PLAN.md kapitel 10)

| Funktion | Hur arkitekturen klarar den |
|---|---|
| **Fler hushåll per användare** | Bra grund: fil och motor per hushåll finns redan. `AppSession` behöver hålla flera `AppDependencies` eller växla snabbare. `HouseholdMembership` blir en lista. |
| **Budgetar** | Ny posttyp → fyra ställen i synklagret i dag (3.8). Ägarregel → fyra ställen (3.2). Gör punkt 4 och 7 först. |
| **Återkommande transaktioner** | Kräver något som skapar poster utan användaren, till exempel vid start. Det hör hemma i en tjänst, inte i `AppDependencies` (punkt 3). Två enheter får inte skapa samma förekomst: använd deterministiska id:n, som de inbyggda kategorierna. |
| **Notiser vid partnerns transaktion** | `RemoteChangeRouter` (punkt 3) med id:n (punkt 6) ger rätt ställe att avgöra vad som är nytt. |
| **Widget eller Watch** | Domänen och SwiftData-lagret kan delas via en app group. Synken bör stanna i appen. Kräver att databasens sökväg inte är SwiftDatas standard för det egna hushållet. |

---

## 7. Slutsats

Lösningen är byggd av någon som har förstått de svåra delarna av lokal-först-synk med CloudKit-delning, och den har gjort medvetna, dokumenterade avvägningar. Kärnan (domän, lager och synkmönster) behöver inte ändras.

Det som behöver göras är hygien: flytta ut affärslogiken ur kompositionsroten, samla behörighetsreglerna i en typ och låt kompilatorn kontrollera samtidigheten. Om det görs innan nästa större funktion, håller strukturen för både fler funktioner och fler hushåll.
