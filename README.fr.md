# AutomationDetect

[English](./README.md) | [简体中文](./README.zh-CN.md) | [繁體中文](./README.zh-TW.md) | [日本語](./README.ja.md) | [한국어](./README.ko.md) | [Español](./README.es.md) | Français | [Deutsch](./README.de.md)

`AutomationDetect` est un utilitaire iOS local et open source dédié au diagnostic et à la vérification de la détection d'automatisation (**WebDriverAgent / WDA** et **XCTest / XCUITest**), à l'analyse comportementale tactile/HID ainsi qu'à la protection contre l'extraction de l'arbre d'accessibilité. Conçu avec SwiftUI et Objective-C/C, l'ensemble des sondes et défenses s'exécute exclusivement en local sur l'appareil, sans télémétrie ni trafic réseau.

---

## 1. Rôle de chaque interrupteur et détection (Onglet « Automation », rafraîchissement 1s)

### Interrupteur de contrôle : `XCTest / WDA Snapshot Guard`

Situé en haut de l'onglet **Automation** (`AXTrapConfig.enabled`, **activé par défaut**) :

- **Activé (Mode blocage actif)** : Dès que WDA, XCUITest, `testmanagerd` ou un lecteur intensif d'`AXUIElement` tente d'extraire la hiérarchie de vues, l'application passe **AX Tree Snapshot Probe** à `ON`, incrémente le compteur de captures et bloque le thread principal pendant `30` secondes (dépassant les délais d'expiration WDA/XCUITest) afin que le demandeur expire sans recevoir aucun nœud.
- **Désactivé (Mode détection seule)** : Désactive le blocage du thread principal tout en conservant la détection et le comptage. **AX Tree Snapshot Probe** passe toujours à `ON` lors des extractions sans figer l'interface, ce qui permet d'effectuer des tests tactiles continus dans l'onglet **Touch** pendant que l'automatisation reste connectée.

### Rôle et déclenchement exact de chacun des 12 interrupteurs d'état

| Interrupteur | Mécanisme sous-jacent | Rôle et condition précise d'activation |
| --- | --- | --- |
| **XAM Automation Mode** | Résout dynamiquement `XAMIsAutomationModeEnabled` depuis `AutomationMode.framework` (`dlopen` / `dlsym`) | **Indicateur système du canal `testmanagerd`.** Passe **`ON` automatiquement dès qu'un pilote (Xcode UI Testing, `xcodebuild` ou WDA) se connecte via `testmanagerd` et que le système affiche ou active l'état `Automation`**, avant même toute interaction tactile ou lecture de l'arbre. Revient à `OFF` après déconnexion de `testmanagerd` et sortie du mode Automation. |
| **AXS Automation Enabled** | Résout dynamiquement `_AXSAutomationEnabled` depuis `libAccessibility.dylib` | **Indicateur d'automatisation d'accessibilité (`testmanagerd` / XCTest / WDA).** Également lié à `testmanagerd` : passe à **`ON` dès que la session est connectée et que l'appareil entre en état `Automation`**, restant actif pendant toute la session (contrairement à **AX Tree Snapshot Probe**, qui signale uniquement une extraction ponctuelle de l'arbre). |
| **AX Tree Snapshot Probe** | `AXTrapView` intercepte les sélecteurs `UserTesting` (`_accessibilityUserTestingChildrenCount`, `_accessibilityUserTestingElementAttributes`, `_accessibilityUserTestingSnapshotWithOptions:`, `_accessibilityUserTestingChildren`, etc.) + les lectures en rafale de `accessibilityElements` lorsque VoiceOver et Contrôle de sélection sont désactivés | **Capture l'extraction réelle de l'arbre UI / Page Source.** Reste `OFF` si `testmanagerd` est simplement connecté sans inspecter l'interface. Passe à **`ON` (fenêtre de 60s)** et incrémente le compteur dès que WDA (`/source`, recherche d'élément), XCUITest ou `AXUIElement` parcourt la hiérarchie. |
| **Injected Libraries** | Inspecte `ProcessInfo.processInfo.environment["DYLD_INSERT_LIBRARIES"]` | **Détecte l'injection de bibliothèques dynamiques.** Passe à `ON` si des dylibs externes, tweaks ou frameworks de hook ont été injectés dans le processus (`OFF` sur un lancement standard). |
| **Test Session** | Vérifie `XCTestConfigurationFilePath`, `XCTestSessionIdentifier`, `XCInjectBundle`, `XCInjectBundleInto` et les arguments `xctest` / `uitesting` | **Détecte l'hébergement direct par XCTest Runner.** Passe à `ON` lorsque l'application est directement lancée ou injectée par un bundle XCTest / UI Testing (`xcodebuild test`). Reste généralement `OFF` lorsqu'un WDA / `testmanagerd` externe pilote une application lancée indépendamment (dans ce cas, `XAM` et `AXS` passent à `ON`). |
| **Debugger Attached** | `sysctl(CTL_KERN, KERN_PROC, KERN_PROC_PID)` vérifiant `kp_proc.p_flag & P_TRACED` | **Détecte l'attachement d'un débogueur.** Passe à `ON` lorsqu'un débogueur tel que LLDB ou `debugserver` est attaché au processus ; `OFF` lors d'un lancement normal depuis l'écran d'accueil. |
| **Screen Capture** | Lit `UIScreen.main.isCaptured` | **Détecte la capture vidéo en direct.** Passe à `ON` lors d'un enregistrement d'écran, d'une recopie AirPlay ou d'un flux continu MJPEG / vidéo (p. ex. flux visuel WDA). |
| **External Display** | Vérifie `UIScreen.screens.count > 1` | **Détecte les écrans secondaires.** Passe à `ON` lorsqu'un moniteur externe ou un écran virtuel est connecté. |
| **Recent Screenshot Event** | Observe `UIApplication.userDidTakeScreenshotNotification` (fenêtre de 1.5s) | **Détecte les captures d'écran système.** Clignote en `ON` pendant `1.5` seconde après chaque capture système, utile pour repérer les scripts effectuant des captures répétées. |
| **External Keyboard** | Vérifie `GCKeyboard.coalesced != nil` (`GameController`) | **Détecte les claviers HID physiques ou virtuels.** Passe à `ON` lorsqu'un clavier matériel ou HID virtuel est rattaché. |
| **Pointer Device** | Vérifie `GCMouse.current != nil` (`GameController`) | **Détecte les souris ou pointeurs HID physiques ou virtuels.** Passe à `ON` lorsqu'une souris, un trackpad ou un pointeur HID virtuel est connecté. |
| **Guided Access** | Lit `UIAccessibility.isGuidedAccessEnabled` | **Détecte le mode mono-application restreint.** Passe à `ON` lorsque l'Accès guidé est activé. |

> **Comportement type** : Lors d'un lancement manuel normal, les 12 indicateurs sont `OFF` (`0/12`). Dès que WDA ou XCTest se connecte via `testmanagerd` et active l'état système **Automation**, **XAM Automation Mode** et **AXS Automation Enabled** passent immédiatement à `ON`. Lorsque le contrôleur demande `/source` ou localise des éléments, **AX Tree Snapshot Probe** passe à `ON` (et déclenche le blocage de 30s si **Snapshot Guard** est actif).

---

## 2. Intégrité du système et détection de hooks (Onglet « Jailbreak Detection »)

Utilisez le filtre supérieur **All / Hits** pour afficher tous les chemins testés ou uniquement les anomalies détectées, et touchez **Refresh** pour relancer l'analyse :

- **Appels système `svc #0x80` directs et indirects** (`JailbreakRawSyscall.c`) : Teste 18 chemins courants via `libc` (`access`, `stat`) et via des instructions ARM64 en ligne directes/indirectes (`x16 = 0`) pour `SYS_access` (33) et `SYS_stat64` (338). Un chemin n'est validé que si les deux appels `svc` renvoient `ENOENT` (2) ; toute divergence entre `libc` et `svc` brut signale un hook utilisateur potentiel (ex. RootHide).
- **Arguments de démarrage et PID parent** : Résout `kern.bootargs` avec `sysctlnametomib` + `SYS_sysctl` (202) pour inspecter les marqueurs (`amfi_get_out_of_my_way`, `cs_enforcement_disable`, `pe_i_can_has_debugger`, `rd=md0`, `wdt=-1`), vérifie `P_TRACED` et compare `libc getppid()` à `SYS_getppid` (39) pour confirmer `launchd` (PID 1) sur appareil physique.

---

## 3. Verdict tactile et modes d'affichage (`UITouch` + `IOHIDEvent`, Onglet « Touch »)

Piloté par `ADTouchProbe` (`TouchProbe.m`), cet onglet intercepte `-[UIApplication sendEvent:]` au lancement, suit chaque flux par pointeur `UITouch`, lit les champs digitizer privés de `_hidEvent` (rayons majeur/mineur `20/21`, pression `10`, contact `9`, Index/Identity `5/6`, `senderID`) ainsi que `_pressure`, et enregistre les trames JSONL dans `Documents/touchprobe.jsonl`.

Le sélecteur **Frames / Verdicts** bascule entre le flux temps réel par trame et les verdicts par geste ; **Copy Path** copie le chemin du journal et **Clear** réinitialise les données et compteurs.

Au relâchement du doigt (`UITouchPhaseEnded` / `UITouchPhaseCancelled`), le geste est classé comme **Humain** ou **Automatisation suspectée** selon ces règles :

1. **Quantification du rayon et variation de palier** (normalisée par `_pointsPerInch / 25.4`) :
   - `UITouchPhaseEnded` doit remettre `majorRadius` à `0` ; une valeur non nulle au relâchement déclenche une détection.
   - Gestes multi-trames (>= 5 trames) dont le taux de changement de palier dépasse 30%.
2. **Tolérance de rayon (`majorRadiusTolerance`)** :
   - Modification de la tolérance au cours du geste ou remise à `0` au relâchement alors qu'elle était non nulle au départ.
3. **Cohérence de la force et matériel 3D Touch** :
   - `force` ou `_pressure` non nuls sur matériel sans 3D Touch.
   - Pression constante non nulle sur >= 4 trames sur un appareil compatible 3D Touch.
4. **Horodatages dupliqués** :
   - Trames consécutives sur un même doigt présentant `dt <= 0.0001ms`.
5. **Cinématique de glissement (Distance >= 30pt)** :
   - **Vitesse constante** : Coefficient de variation `std / mean < 15%` sur >= 5 échantillons de vitesse.
   - **Absence d'accélération** : Les segments centraux ne dépassent pas `1.2x` la vitesse du segment initial.
   - **Linéarité** : Déviation latérale maximale `< 0.5%` de la longueur totale.
6. **HID `senderID` et diversité inter-gestes** (étalonné sur 285 gestes humains réels) :
   - **Changement d'émetteur** : Une variation de `IOHIDEventGetSenderID` entre deux gestes consécutifs trahit l'injection d'événements HID virtuels.
   - **Fenêtre glissante (30 derniers gestes)** :
     - 20 derniers gestes partageant exactement le même palier initial (~0.5% de faux positifs sur main réelle) ;
     - >= 25 gestes multi-trames récents (>= 3 trames) sans aucune transition de palier ;
     - 4 gestes multi-trames consécutifs (>= 4 trames) présentant exactement la même séquence de paliers ;
     - Séquences de pression identiques sur des gestes consécutifs sur matériel 3D Touch.

---

## 4. Défense anti-capture XCTest / WDA (`AXTrap` et `AXTrap2`)

WebDriverAgent et XCTest s'appuyant sur le pipeline de capture d'accessibilité d'UIKit pour localiser les éléments, le dépôt propose deux défenses applicatives sans jailbreak :

1. **Défense 1 : `AXTrap` — Interception de capture + Blocage du thread principal (Active à la racine)**
   - **Source** : [`AutomationDetect/AXTrap.swift`](./AutomationDetect/AXTrap.swift), intégré en tant que vue transparente et non interactive (`AXTrapView`) en arrière-plan de [`ContentView.swift`](./AutomationDetect/ContentView.swift).
   - **Mécanisme** : Surcharge les sélecteurs historiques (`_accessibilityUserTestingChildren`) ainsi que ceux d'iOS 17+/27 (`_accessibilityUserTestingChildrenCount`, `_accessibilityUserTestingElementAttributes`, `_accessibilityUserTestingSnapshotWithOptions:`, `_accessibilityUserTestingChildrenWithRange:`, `_accessibilityUserTestingSnapshotDescendantsWithAttributes:...`) sur `AXTrapView`, et détecte les énumérations intensives de `accessibilityElements` lorsque VoiceOver et Contrôle de sélection sont inactifs (bloquant ainsi les extractions pures `AXUIElement` sans gêner l'utilisation normale ni VoiceOver). L'interrupteur **XCTest / WDA Snapshot Guard** du premier onglet active ou désactive le blocage de 30s.

2. **Défense 2 : `AXTrap2` — Saturation par `UITableView` paresseux d'un million de lignes (Alternative incluse)**
   - **Source** : [`AutomationDetect/AXTrap2.swift`](./AutomationDetect/AXTrap2.swift) (`AXTrapView2`).
   - **Mécanisme** : Place un `UITableView` plein écran, transparent et non interactif déclarant `1,000,000` lignes avec le texte `"·"`. L'usage normal et VoiceOver ne chargent paresseusement que les quelques lignes visibles sans impact notable, tandis que les captures opaques de XCUITest / WDA tentent d'instancier les cellules séquentiellement jusqu'à épuiser le délai de session.

---

## Structure du projet

```text
AutomationDetect/
├── AutomationDetect/
│   ├── AutomationDetectApp.swift    # Point d'entrée ; installe le hook sendEvent d'ADTouchProbe
│   ├── ContentView.swift            # TabView racine avec AXTrap et minuteur de rafraîchissement 1s
│   ├── StatusCatalog.swift          # Catalogue des 12 contrôles d'automatisation et d'environnement
│   ├── StatusCore.swift             # Sondes natives/privées, modèle de risque et recommandations
│   ├── SystemInfoViews.swift        # Tableau de bord Automation et interrupteur AXTrap
│   ├── StatusDetailViews.swift      # Composants de ligne et vue détaillée de détection
│   ├── JailbreakDetection.swift     # Moteur de chemins, sysctl, getppid et écarts de hooks
│   ├── JailbreakRawSyscall.c/.h     # Sondes ARM64 svc #0x80 directes et indirectes
│   ├── JailbreakDetectionView.swift # Interface de détection du jailbreak
│   ├── TouchProbe.m/.h              # Capture de trames UITouch + IOHIDEvent et verdict
│   ├── TouchProbeView.swift         # Interface en direct des trames et verdicts
│   ├── AXTrap.swift / AXTrap2.swift # Détection de captures XCTest / WDA et protection anti-scraping
│   ├── SharedChrome.swift           # Palette adaptative iOS native et composants partagés
│   ├── en.lproj/                    # Localisation anglaise
│   └── zh-Hans.lproj/               # Localisation en chinois simplifié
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

## Prérequis et compilation

- macOS avec Xcode
- iOS 15.0 ou ultérieur (appareil physique recommandé pour tester HID, appels système et automatisation)

Compilation en ligne de commande :

```bash
xcodebuild -project AutomationDetect.xcodeproj \
  -scheme AutomationDetect \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  build
```

## Confidentialité

Toutes les détections, analyses tactiles et vérifications anti-scraping s'exécutent localement sur l'appareil. L'application ne contient aucune journalisation distante, télémétrie ou communication réseau.

## Licence

Ce projet est publié sous licence [MIT License](./LICENSE).
