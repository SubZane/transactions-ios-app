# Designriktning

Inspiration och koncept, ingen exakt design. Bilden visar känslan vi siktar på. Skärmarna anpassas efter vad appen faktiskt gör (se [PLAN.md](PLAN.md), kapitel 7).

![Designkoncept](design/koncept.png)

Senast uppdaterad: 2026-11-26

---

## 1. Känsla

- **Lugn, trygg, "bank".** Djupgrön som bärande färg, mycket luft och vita kort på ljusgrå bakgrund.
- **En stor siffra i fokus.** Varje huvudskärm har *en* viktig siffra högst upp i den gröna headern (i konceptet saldot "4056.56 $", hos oss skillnaden mellan er).
- **Mjuka former:** rundade kort, kapselformade staplar och pill-knappar, och en mjuk våg där den gröna headern möter innehållet.
- **Tydlig hierarki i listor:** rubrik i fetstil, datum litet och grått under, belopp högerställt och fett.

## 2. Designtokens (utgångsvärden)

Färgerna är uppmätta ungefärligt ur konceptbilden och justeras när de provas i appen. De ska ligga i `DesignSystem/Theme`, med varianter för mörkt läge.

| Token | Ljust | Användning |
| --- | --- | --- |
| `brand` | `#178A51` | Primär grön: header (överkant), valda tillstånd, knappar, aktiv flik |
| `brandDeep` | `#1A462B` | Headerns gradient (nederkant), vågform |
| `brandChart` | `#146238` | Staplar och ringar i diagram |
| `background` | `#F1F5F8` | Skärmbakgrund under headern |
| `surface` | `#FFFFFF` | Kort och listor |
| `track` | `#E9EAEA` | Diagrammens bakgrundsspår, avdelare |
| `textPrimary` | systemets `.primary` | Rubriker, belopp |
| `textSecondary` | systemets `.secondary` | Datum, hjälptext |
| `expense` / `withdrawal` | röd / grön (systemets) | Beloppsfärg, som efter webbappens senaste byte |
| `memberA` / `memberB` | amber `#f2a600` / aqua `#00b894` (mörkt: `#d28e05` / `#00a888`) | Personfärger i stapel, kort och diagram. Webbappens `#FBBF24`/`#2DD4BF` var för ljusa för diagram och byttes (validerat med dataviz-metoden 2026-11-26). |

- **Mörkt läge:** headern behåller den gröna gradienten (något mörkare), `background` blir systemets grupperade bakgrund och korten `secondarySystemGroupedBackground`.
- **Typografi:** systemtypsnittet (SF Pro) med Dynamic Type. Stora siffror i `.largeTitle`/`.system(size:weight: .bold, design: .rounded)` med `monospacedDigit()` så att de inte hoppar när de ändras.
- **Hörnradie:** kort 16, listrader i kort 12, pill-knappar kapsel. Ikoner i listor ligger i en rundad ruta på 32×32.
- **Spacing:** 4-punktsskala (4, 8, 12, 16, 24, 32).

## 3. Från koncept till våra skärmar

| Konceptskärm | Hos oss | Anpassning |
| --- | --- | --- |
| **Login** (grön helskärm) | **Välkommen / Gå med i hushåll** | Inget lösenord, för iCloud sköter identiteten. Samma gröna helskärm med logotyp, kort förklaring och en vit knapp ("Kom igång" / "Gå med i Andreas hushåll"). Används också för iCloud saknas. |
| **Home** (saldo + Last transactions) | **Översikt** | Den stora siffran är *skillnaden* ("1 250 kr") med text under ("Andreas ligger före" / "Ni är jämna"). Pill-knappen "+ Lägg till" i headern. Under vågen: `BalanceBar` och sedan "Senaste transaktioner" med "Filter" till höger, som i konceptet. |
| **Cards** (kortkarusell + lista) | **Personkort** överst i Översikt eller i Mina | Karusell med ett kort per person (`memberA`/`memberB`-färg) som visar netto, utgifter och uttag. Sidindikator med prickar. Webbappens två `UserBalanceCard` blir alltså svepbara kort. "Delete"-pillen används inte; borttagning sker med svep i listan. |
| **Statistics** (staplar + ringar) | **Statistik** | Swift Charts: grupperade staplar per månad och person, och liggande staplar per kategori i stället för ringar (lättare att jämföra storlekar). Nyckeltal överst som i konceptet. |
| **Search** (dagremsa + kortlista) | Sök via `.searchable` och dagremsa i **Mina** | Veckoremsan med vald dag i grön ruta används som snabbfilter per dag/vecka i transaktionslistan. Ingen egen sökflik: sök ligger i listan. |

### Listrad (transaktion)

```text
┌──────────────────────────────────────────────┐
│ [🛒]  Groceries · ICA Maxi            −254 kr │
│       12 nov · Andreas                        │
└──────────────────────────────────────────────┘
```

- Ikon: kategorins SF Symbol i en rundad ruta tonad i kategorifärgen. Uttag får en egen symbol (t.ex. `banknote`).
- Rad 1: kategori + beskrivning. Rad 2: datum och person (prick i personens färg).
- Belopp högerställt, fetstil, med `expense`/`withdrawal`-färg.

### Flikar

Konceptet har en platt flikrad med grön markering. På iOS 26+ använder vi **systemets `TabView`** (Liquid Glass) med `brand` som tint, istället för en egenbyggd flikrad. Den ser rätt ut med systemet, får tillgänglighet gratis och följer framtida iOS-ändringar. Flikar: **Översikt · Mina · Statistik · Inställningar**. "Lägg till" ligger som pill i headern och som knapp i verktygsfältet.

### Header med våg

- Grön `LinearGradient` (`brand` → `brandDeep`) bakom headern, som sträcker sig in under statusraden (`ignoresSafeArea(edges: .top)`).
- Övergången till innehållet är en `Shape` med mjuk kurva, likt konceptets diagonala våg.
- När man scrollar krymper headern och siffran flyttar upp i navigationsfältet, så att `BalanceBar` och filtret kan ligga kvar fästa (webbappens sticky-sektion).

## 4. Principer

- **Systemkomponenter först**: `List`, `Form`, `TabView`, `.searchable`, `.sheet`, `DatePicker`. Egna komponenter bara där konceptet tillför något: header, personkort, listrad och diagram.
- **Tillgänglighet:** belopp läses upp som "minus 254 kronor, utgift". Färg är aldrig enda bäraren av information (utgift/uttag har också tecken eller ikon). Kontrasten mellan vit text och `brand` ska klara WCAG AA (mät med verkliga värden).
- **Komponenter att bygga** (`DesignSystem/`): `BrandHeader`, `WaveShape`, `MemberBalanceCard`, `BalanceBar`, `TransactionRow`, `CategoryIcon`, `PillButton`, `DayStrip`, `SectionHeader` (titel + åtgärd till höger, som "Filter" och "2/3").
- Alla komponenter får `#Preview` i ljust och mörkt läge, och med stor textstorlek.
