# Rebind - Magyar útmutató (Moly.hu támogatás)

A **Rebind** egy KOReader bővítmény, amely közvetlenül az EPUB fájlba menti vissza a könyvek metaadatait (nem csak a KOReader sidecar fájljába), így a frissített adatok Calibre-ben és más olvasókon is megmaradnak.

Ez a fork natív **[Moly.hu](https://moly.hu)** metaadat-szolgáltatóval bővíti a bővítményt, kifejezetten magyar könyvekre optimalizálva, a többi szolgáltató (Hardcover, Open Library, Inventaire) és minden meglévő Rebind funkció teljes megőrzése mellett.

## Telepítés (Kobo Libra Colour / KOReader)

1. Töltsd le a `rebind.koplugin.zip` csomagot.
2. Csomagold ki a KOReader bővítmények mappájába úgy, hogy a `rebind.koplugin` mappa közvetlenül benne legyen:

   | Eszköz | Bővítmények mappa |
   |--------|-------------------|
   | Kobo (pl. Kobo Libra Colour) | `/mnt/onboard/.adds/koreader/plugins/` |
   | Kindle | `/mnt/us/koreader/plugins/` |
   | Android | `<koreader-dir>/plugins/` |
   | Asztali | `~/.config/koreader/plugins/` |

3. Indítsd újra a KOReadert, majd engedélyezd a **Rebind** bővítményt a *Plugin management* menüben.

## A Moly.hu engedélyezése és beállítása

A Moly.hu nem igényel fiókot vagy API-kulcsot, de alapértelmezés szerint ki van kapcsolva a nemzetközi alapbeállítások megőrzése érdekében.

1. Nyisd meg az **Eszközök (Tools) → Rebind → Lookup providers** menüt.
2. Pipáld ki a **Moly.hu** lehetőséget.
3. Ha magyar könyvtárat használsz, koppints a **Change order** (Sorrend módosítása) gombra, és húzd a **Moly.hu**-t az első helyre.

A Rebind a bekapcsolt szolgáltatókat sorrendben próbálja végig, és az első találatot használja. Egy adott könyvnél a *Source* képernyőn a *Provider* sorra koppintva közvetlenül egyetlen szolgáltatóban (pl. csak a Moly.hu-n) is kereshetsz módosított címmel, szerzővel vagy ISBN-nel.

## Támogatott funkciók a Moly.hu szolgáltatóban

- **Keresési módok:** ISBN-13, ISBN-10, cím + szerző, illetve csak cím alapú keresés (ISBN nélküli könyvekhez is).
- **Magyar ékezetek és névsorrend:** Teljes UTF-8 kezelés (`á, é, í, ó, ö, ő, ú, ü, ű`) és magyar/nyugati névsorrend felismerése (pl. *Szabó Magda* és *Magda Szabó* egyaránt talál).
- **Magyar kiadások előnyben részesítése:** Külföldi szerzők műveinél (pl. *Frank Herbert - Dűne*) a magyar kiadások automatikusan előre kerülnek az angol kiadások elé; szükség esetén a cím alapú tartalék keresés is lefut.
- **Letöltött metaadatok:**
  - Cím (`dc:title`)
  - Szerző(k) (`dc:creator` - több szerzőt `-` és `–` elválasztóval is bont)
  - Borítókép (HTTPS, automatikus méret- és arányellenőrzéssel)
  - Magyar leírás (`dc:description`)
  - Kiadó (`dc:publisher`)
  - Megjelenés éve (`dc:date`)
  - ISBN (ISBN-10 automatikusan ISBN-13-ra normalizálva)
  - Sorozat és sorszám (`calibre:series`, `calibre:series_index`, EPUB 3 `belongs-to-collection`)
  - Címkék / műfajok (`dc:subject` - a technikai címkék, pl. *magyar nyelvű*, *ekönyv*, *sorozat része* kiszűrésével)
  - Nyelv (`dc:language`)
- **Több kiadás kezelése:** A Moly.hu válaszában szereplő összes kiadás extra hálózati kérés nélkül böngészhető (*Editions ▸*), és automatikusan a legfrissebb, borítóval és ISBN-nel rendelkező kiadás kerül kiválasztásra.
- **Gyorsítótárazás és kíméletes kérések:**
  - Munkamenet-szintű memóriás gyorsítótár (legfeljebb 100 lekérdezés, 10 perces élettartam).
  - Beépített kéréskorlátozás (minimum 0,5 mp két kérés között) a tömeges frissítésekhez.
  - HTTP 429 esetén automatikus várakozás és újrapróbálás, hálózati vagy formátumhiba esetén biztonságos továbbugrás a következő szolgáltatóra.

## Támogatott formátumok és beépített frissítő

- **EPUB és KEPUB (`.epub`, `.kepub.epub`, `.kepub`):** a metaadatok és a borító közvetlenül a könyvfájlba íródnak.
- **További KOReader formátumok (`.pdf`, `.mobi`, `.azw`, `.azw3`, `.fb2`, `.fb2.zip`, `.cbz`, `.cbr`, `.djvu`, `.rtf`, `.chm`, `.pdb`, `.xps`, `.html`, `.txt`):** a metaadatok a KOReader `.sdr` sidecar fájljába kerülnek, a könyvek pedig ugyanúgy átnevezhetők és mappákba rendezhetők.
- **Beépített frissítés:** az **Eszközök (Tools) → Rebind → Check for updates** menüpont ellenőrzi a legújabb GitHub kiadást, letölti és ellenőrzi a `rebind.koplugin.zip` csomagot, majd telepíti az eszközön.

## Ismert korlátok

- **Nem EPUB/KEPUB formátumok:** PDF, MOBI, AZW3, FB2, CBZ és hasonló fájloknál a Rebind a KOReader sidecar (`.sdr`) metaadatait frissíti, nem módosítja magát a bináris fájlt.
- **Moly.hu végpont:** A szolgáltató a Moly.hu nyilvános `/api/calibre` JSON végpontját használja (amelyet a [calibre-molyhu](https://github.com/crash5/calibre-molyhu) bővítmény is használ). Ha a Moly.hu a jövőben megváltoztatja ezt a végpontot, a szolgáltatót frissíteni kell.
- **Találati limit:** A Moly.hu végpont lekérdezésenként legfeljebb 5 művet ad vissza.
- **Kiadások nyelve:** A Moly.hu API a nyelvet műszinten adja meg, nem külön-külön minden kiadáshoz.
- **Értékelések:** A Moly.hu értékelési pontszámot is visszaad, de a Rebind jelenlegi mezőkészlete nem ír értékelést az EPUB fájlba.
