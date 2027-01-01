# AutomationDetect

[English](./README.md) | [简体中文](./README.zh-CN.md) | [繁體中文](./README.zh-TW.md) | [日本語](./README.ja.md) | [한국어](./README.ko.md) | [Español](./README.es.md) | [Français](./README.fr.md) | Deutsch

`AutomationDetect` ist ein quelloffenes, lokal laufendes iOS-Diagnose- und Verifikationswerkzeug für **WebDriverAgent (WDA)** und **XCTest / XCUITest** zur Automatisierungserkennung, Touch-/HID-Verhaltensanalyse und Abwehr gegen das Auslesen des Accessibility-Baums. Die App basiert auf SwiftUI sowie Objective-C/C; sämtliche Prüfungen und Schutzmechanismen laufen ausschließlich lokal auf dem Gerät ohne Remote-Logging oder Netzwerkverkehr.

---

## 1. Schalterfunktionen & Erkennungsmechanik (Tab „Automation“, 1s-Aktualisierung)

### Steuerelement: `XCTest / WDA Snapshot Guard`

Befindet sich oben im Tab **Automation** (`AXTrapConfig.enabled`, **standardmäßig ON**):

- **Wenn ON (Aktiver Schutzmodus)**: Sobald WDA, XCUITest, `testmanagerd` oder ein hochfrequenter `AXUIElement`-Scraper versucht, die View-Hierarchie auszulesen, schaltet die App **AX-Baum-Snapshot-Sonde** auf `ON`, erhöht den Zähler und blockiert den Hauptthread für `30` Sekunden (länger als typische WDA-/XCUITest-Timeouts), sodass der Abruf ohne Knoten in den Timeout läuft.
- **Wenn OFF (Reiner Erkennungsmodus)**: Deaktiviert die Hauptthread-Blockade bei weiterhin aktiver Erkennung und Zählung. **AX-Baum-Snapshot-Sonde** springt bei Zugriffen weiterhin auf `ON`, ohne die Oberfläche einzufrieren — ideal für fortlaufende Touch-Tests im **Touch**-Tab bei aktiver Automatisierungsverbindung.

### Was jeder der 12 Statusschalter bewirkt und wann er auslöst

| Schalter | Technischer Mechanismus | Zweck & genaue Auslösebedingung |
| --- | --- | --- |
| **XAM-Automatisierungsmodus** | Lädt `XAMIsAutomationModeEnabled` dynamisch per `dlopen` / `dlsym` aus `AutomationMode.framework` | **Systemweites `testmanagerd`-Kanal-Flag.** Schaltet automatisch auf **`ON`, sobald ein Treiber (Xcode UI Testing, `xcodebuild` oder WDA) über `testmanagerd` verbunden ist und das System den `Automation`-Status anzeigt bzw. aktiviert** — selbst vor jedem Tipp- oder Baumzugriff. Kehrt nach Trennung von `testmanagerd` auf `OFF` zurück. |
| **AXS-Automatisierung aktiv** | Lädt `_AXSAutomationEnabled` dynamisch aus `libAccessibility.dylib` | **Accessibility-Automatisierungsflag (`testmanagerd` / XCTest / WDA).** Gehört ebenfalls zur `testmanagerd`-Sitzung: Schaltet **`ON`, sobald die Sitzung verbunden ist und das System in den `Automation`-Status geht**. Anders als die Snapshot-Sonde zeigt es dauerhaft die bestehende Sitzungsverbindung an. |
| **AX-Baum-Snapshot-Sonde** | `AXTrapView` überschreibt `UserTesting`-Selektoren (`_accessibilityUserTestingChildrenCount`, `_accessibilityUserTestingElementAttributes`, `_accessibilityUserTestingSnapshotWithOptions:`, `_accessibilityUserTestingChildren` usw.) plus hochfrequente `accessibilityElements`-Aufrufe bei deaktiviertem VoiceOver und Schaltersteuerung | **Erfasst echtes Hierarchie- / Page-Source-Scraping.** Bleibt `OFF`, wenn `testmanagerd` nur verbunden ist, ohne UI-Elemente auszulesen. Schaltet auf **`ON` (60s-Zeitfenster)** und zählt mit, sobald WDA (`/source`, Elementsuche), XCUITest oder `AXUIElement` den Baum durchläuft. |
| **Injizierte Bibliotheken** | Prüft `ProcessInfo.processInfo.environment["DYLD_INSERT_LIBRARIES"]` | **Erkennt Dylib-Injektion.** Schaltet auf `ON`, wenn externe Dylibs, Tweaks oder Hook-Frameworks in den Prozess injiziert wurden (`OFF` bei sauberem Start). |
| **Testsitzung** | Prüft `XCTestConfigurationFilePath`, `XCTestSessionIdentifier`, `XCInjectBundle`, `XCInjectBundleInto` sowie `xctest` / `uitesting` | **Erkennt direkten Start durch einen XCTest-Runner.** Schaltet auf `ON`, wenn die App direkt durch ein XCTest-/UI-Testing-Bundle (`xcodebuild test`) gestartet oder injiziert wird. Bleibt meist `OFF`, wenn ein externer WDA-/`testmanagerd`-Prozess eine regulär gestartete App steuert (dann leuchten `XAM` und `AXS`). |
| **Debugger verbunden** | `sysctl(CTL_KERN, KERN_PROC, KERN_PROC_PID)` prüft `kp_proc.p_flag & P_TRACED` | **Erkennt angehängte Debugger.** `ON` bei angehängtem LLDB, `debugserver` o. ä.; `OFF` beim normalen Start vom Homescreen. |
| **Bildschirmaufnahme** | Liest `UIScreen.main.isCaptured` | **Erkennt aktive Bildschirmaufnahme.** `ON` bei Bildschirmaufnahme, AirPlay-Spiegelung oder laufendem MJPEG-/Videostream (z. B. visuelle WDA-Streams). |
| **Externes Display** | Prüft `UIScreen.screens.count > 1` | **Erkennt Zusatzbildschirme.** `ON` bei angeschlossenem physischem oder virtuellem Zweitdisplay. |
| **Kürzlicher Screenshot** | Beobachtet `UIApplication.userDidTakeScreenshotNotification` (1.5s-Fenster) | **Erkennt System-Screenshots.** Leuchtet nach jedem System-Screenshot `1.5` Sekunden lang `ON`, hilfreich zur Erkennung von bildbasiertem Polling. |
| **Externe Tastatur** | Prüft `GCKeyboard.coalesced != nil` (`GameController`) | **Erkennt physische oder virtuelle HID-Tastaturen.** `ON`, sobald eine Hardware- oder virtuelle HID-Tastatur gekoppelt ist. |
| **Zeigegerät** | Prüft `GCMouse.current != nil` (`GameController`) | **Erkennt physische oder virtuelle HID-Mäuse.** `ON`, sobald Maus, Trackpad oder virtueller HID-Zeiger verbunden ist. |
| **Geführter Zugriff** | Liest `UIAccessibility.isGuidedAccessEnabled` | **Erkennt Einzel-App-Sperrmodus.** `ON` bei aktiviertem Geführtem Zugriff. |

> **Typisches Verhalten**: Beim manuellen Start auf einem regulären Gerät stehen alle 12 Einträge auf `OFF` (`0/12`). Sobald WDA oder XCTest über `testmanagerd` verbindet und das System **Automation** signalisiert, wechseln **XAM-Automatisierungsmodus** und **AXS-Automatisierung aktiv** sofort auf `ON`. Fragt der Controller `/source` ab oder sucht Elemente, geht **AX-Baum-Snapshot-Sonde** auf `ON` (und blockiert 30s lang, sofern **Snapshot Guard** eingeschaltet ist).

---

## 2. Systemintegrität & Hook-Erkennung (Tab „Jailbreak Detection“)

Über den Filter **All / Hits** oben lassen sich alle geprüften Pfade oder nur erkannte Treffer anzeigen; **Refresh** startet einen erneuten Scan:

- **Direkte & indirekte `svc #0x80`-Syscalls** (`JailbreakRawSyscall.c`): Prüft 18 bekannte Pfade sowohl über `libc` (`access`, `stat`) als auch per direktem und indirektem (`x16 = 0`) ARM64-Inline-Syscall `SYS_access` (33) und `SYS_stat64` (338). Ein Pfad gilt nur dann als unauffällig, wenn beide `svc`-Aufrufe `ENOENT` (2) liefern; Abweichungen zwischen `libc` und rohem `svc` werden als möglicher Userland-Hook (z. B. RootHide) markiert.
- **Boot-Argumente & Eltern-PID**: Löst `kern.bootargs` mittels `sysctlnametomib` + `SYS_sysctl` (202) auf, um Boot-Flags (`amfi_get_out_of_my_way`, `cs_enforcement_disable`, `pe_i_can_has_debugger`, `rd=md0`, `wdt=-1`) zu prüfen, kontrolliert `P_TRACED` und vergleicht `libc getppid()` mit `SYS_getppid` (39) zur Bestätigung von `launchd` (PID 1) auf realer Hardware.

---

## 3. Touch-Auswertung & Ansichten (`UITouch` + `IOHIDEvent`, Tab „Touch“)

Gesteuert durch `ADTouchProbe` (`TouchProbe.m`), das beim App-Start `-[UIApplication sendEvent:]` hookt, jeden Fingerkontakt getrennt über den `UITouch`-Zeiger verfolgt, private `_hidEvent`-Digitizer-Felder (Major-/Minor-Radius `20/21`, Druck `10`, Kontakt `9`, Index/Identity `5/6`, `senderID`) sowie `_pressure` ausliest und JSONL-Protokolle unter `Documents/touchprobe.jsonl` speichert.

Mit dem Umschalter **Frames / Verdicts** lässt sich zwischen Live-Frames und Gesten-Bewertungen wechseln; **Copy Path** kopiert den Pfad zur Protokolldatei und **Clear** setzt Daten und Zähler zurück.

Beim Abheben des Fingers (`UITouchPhaseEnded` / `UITouchPhaseCancelled`) wird die Geste anhand folgender Regeln als **Mensch** oder **Automatisierungsverdacht** eingestuft:

1. **Radius-Quantisierung & Stufenwechsel** (normiert über `_pointsPerInch / 25.4`):
   - `UITouchPhaseEnded` muss `majorRadius` auf `0` zurücksetzen; ein Wert ungleich null beim Abheben löst einen Treffer aus.
   - Mehrframe-Gesten (>= 5 Frames) mit einer Radius-Stufenwechselrate > 30%.
2. **Radius-Toleranz (`majorRadiusTolerance`)**:
   - Änderungen der Toleranz innerhalb einer Geste oder Zurücksetzen auf `0` beim Abheben nach einem Wert ungleich null beim Aufsetzen.
3. **Druckkraft & 3D-Touch-Hardwarekonsistenz**:
   - Nicht-null `force` oder `_pressure` auf Geräten ohne 3D-Touch-Hardware.
   - Konstant nicht-null Druckwerte über >= 4 Frames hinweg auf 3D-Touch-Geräten.
4. **Doppelte Zeitstempel**:
   - Aufeinanderfolgende Frames innerhalb desselben Fingerstroms mit `dt <= 0.0001ms`.
5. **Wischgesten-Kinematik (Strecke >= 30pt)**:
   - **Konstante Geschwindigkeit**: Variationskoeffizient `std / mean < 15%` über >= 5 Geschwindigkeitsproben.
   - **Fehlende Beschleunigung**: Mittlere Segmente überschreiten die Geschwindigkeit des Startsegments nicht um Faktor `1.2`.
   - **Linearität**: Maximale seitliche Abweichung `< 0.5%` der Gesamtlänge.
6. **HID-`senderID` & gestenübergreifende Varianz** (kalibriert anhand von 285 realen menschlichen Gesten):
   - **Sender-Wechsel**: Eine Änderung von `IOHIDEventGetSenderID` zwischen aufeinanderfolgenden Gesten deutet auf injizierte virtuelle HID-Ereignisse hin.
   - **Gleitendes Fenster (letzte 30 Gesten)**:
     - Die letzten 20 Gesten beginnen alle mit identischer Radius-Stufe (~0.5% Fehlalarmrate bei echten Händen);
     - >= 25 aktuelle Mehrframe-Gesten (>= 3 Frames) ohne einen einzigen Stufenwechsel;
     - 4 aufeinanderfolgende Mehrframe-Gesten (>= 4 Frames) mit exakt derselben Stufenfolge;
     - Identische Drucksequenzen bei aufeinanderfolgenden Gesten auf 3D-Touch-Geräten.

---

## 4. XCTest-/WDA-Snapshot-Abwehr (`AXTrap` & `AXTrap2`)

Da WebDriverAgent und XCTest zum Auffinden von Elementen auf die Accessibility-Snapshot-Pipeline von UIKit angewiesen sind, enthält das Repository zwei Schutzmechanismen auf App-Ebene ohne Jailbreak:

1. **Schutz 1: `AXTrap` — Snapshot-Hook + Main-Thread-Blockade (In der Root-View aktiv)**
   - **Quelltext**: [`AutomationDetect/AXTrap.swift`](./AutomationDetect/AXTrap.swift), eingebunden als transparente, nicht-interaktive View (`AXTrapView`) hinter [`ContentView.swift`](./AutomationDetect/ContentView.swift).
   - **Mechanismus**: Überschreibt in `AXTrapView` sowohl klassische (`_accessibilityUserTestingChildren`) als auch moderne iOS-17+/27-Snapshot-Selektoren (`_accessibilityUserTestingChildrenCount`, `_accessibilityUserTestingElementAttributes`, `_accessibilityUserTestingSnapshotWithOptions:`, `_accessibilityUserTestingChildrenWithRange:`, `_accessibilityUserTestingSnapshotDescendantsWithAttributes:...`) und überwacht hochfrequente `accessibilityElements`-Aufzählungen bei deaktiviertem VoiceOver und Schaltersteuerung (so werden auch reine `AXUIElement`-Dumps blockiert, ohne normale Nutzung oder Bedienungshilfen zu stören). Der Schalter **XCTest / WDA Snapshot Guard** im ersten Tab steuert die 30s-Blockade live.

2. **Schutz 2: `AXTrap2` — `UITableView`-Erschöpfung mit 1 Million Zeilen (Enthaltene Alternative)**
   - **Quelltext**: [`AutomationDetect/AXTrap2.swift`](./AutomationDetect/AXTrap2.swift) (`AXTrapView2`).
   - **Mechanismus**: Bindet eine bildschirmfüllende, transparente, nicht-interaktive `UITableView` mit `1,000,000` Zeilen und dem Platzhaltertext `"·"` ein. Normale Interaktion und VoiceOver instanziieren Zellen lazy nur für den sichtbaren Bereich ohne spürbare Last, während opake XCUITest-/WDA-Snapshots die Zellen zeilenweise erzeugen und bis zum Sitzungs-Timeout blockieren.

---

## Projektstruktur

```text
AutomationDetect/
├── AutomationDetect/
│   ├── AutomationDetectApp.swift    # Einstiegspunkt; installiert den ADTouchProbe-sendEvent-Hook
│   ├── ContentView.swift            # Root-TabView mit AXTrap und 1s-Aktualisierungs-Timer
│   ├── StatusCatalog.swift          # Katalog der 12 Automatisierungs- und Umgebungsprüfungen
│   ├── StatusCore.swift             # Native/private API-Sonden, Risikomodell & Empfehlungen
│   ├── SystemInfoViews.swift        # Automatisierungsübersicht & AXTrap-Schutzschalter
│   ├── StatusDetailViews.swift      # Listenzeilen und Detailansicht für Prüfsignale
│   ├── JailbreakDetection.swift     # Pfad-, sysctl-, getppid- & Hook-Abgleich-Engine
│   ├── JailbreakRawSyscall.c/.h     # Direkte/indirekte ARM64-svc-#0x80-Sonden
│   ├── JailbreakDetectionView.swift # Oberfläche für Jailbreak-Erkennung
│   ├── TouchProbe.m/.h              # UITouch + IOHIDEvent Frame-Erfassung & Klassifizierung
│   ├── TouchProbeView.swift         # Live-Frame- & Gestenbewertungs-UI
│   ├── AXTrap.swift / AXTrap2.swift # XCTest-/WDA-Snapshot-Erkennung & Anti-Scraping-Abwehr
│   ├── SharedChrome.swift           # Adaptives natives iOS-Farbschema & gemeinsame Komponenten
│   ├── en.lproj/                    # Englische Lokalisierung
│   └── zh-Hans.lproj/               # Vereinfacht-chinesische Lokalisierung
├── AutomationDetect.xcodeproj/
├── LICENSE
├── README.md
├── README.zh-CN.md
├── README.zh-TW.md
├── README.ja.md
├── README.ko.md
├── README.es.md
├── README.fr.md
└── README.de.md
```

## Voraussetzungen & Build

- macOS mit Xcode
- iOS 15.0 oder neuer (für HID-, Syscall- und Automatisierungstests wird ein physisches Gerät empfohlen)

Build über die Befehlszeile:

```bash
xcodebuild -project AutomationDetect.xcodeproj \
  -scheme AutomationDetect \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  build
```

## Datenschutz

Alle Erkennungs-, Touch-Analyse- und Anti-Scraping-Prüfungen laufen ausschließlich lokal auf dem Gerät. Die App enthält weder Remote-Logging noch Analyse-Tracking oder Netzwerkkommunikation.

## Lizenz

Dieses Projekt steht unter der [MIT License](./LICENSE).
