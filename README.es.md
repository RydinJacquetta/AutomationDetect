# AutomationDetect

[English](./README.md) | [简体中文](./README.zh-CN.md) | [繁體中文](./README.zh-TW.md) | [日本語](./README.ja.md) | [한국어](./README.ko.md) | Español | [Français](./README.fr.md) | [Deutsch](./README.de.md)

`AutomationDetect` es una herramienta local de código abierto para diagnóstico y verificación en iOS, diseñada para la detección de automatización mediante **WebDriverAgent (WDA)** y **XCTest / XCUITest**, el análisis de comportamiento táctil/HID y la defensa frente al volcado del árbol de accesibilidad. Desarrollada con SwiftUI y Objective-C/C, todas las sondas y protecciones se ejecutan íntegramente en el dispositivo sin registros remotos ni tráfico de red.

---

## 1. Función de cada interruptor y detección (Pestaña «Automation», actualización 1s)

### Interruptor de control: `XCTest / WDA Snapshot Guard`

Ubicado en la parte superior de la pestaña **Automation** (`AXTrapConfig.enabled`, **activado por defecto**):

- **Activado (Modo de bloqueo activo)**: En cuanto WDA, XCUITest, `testmanagerd` o un lector rápido de `AXUIElement` intenta volcar la jerarquía de vistas, la app marca **AX Tree Snapshot Probe** en `ON`, incrementa el contador de capturas y bloquea el hilo principal durante `30` segundos (superando los tiempos límite habituales de WDA/XCUITest) para que la petición expire sin obtener nodos.
- **Desactivado (Modo solo detección)**: Desactiva el bloqueo del hilo principal manteniendo intactos la detección y el conteo. **AX Tree Snapshot Probe** sigue pasando a `ON` al detectar consultas del árbol, sin congelar la interfaz, ideal para realizar pruebas táctiles continuas en la pestaña **Touch** mientras la automatización sigue conectada.

### Qué hace y cuándo se activa cada uno de los 12 interruptores de estado

| Interruptor | Mecanismo subyacente | Propósito y condición exacta de activación |
| --- | --- | --- |
| **XAM Automation Mode** | Resuelve dinámicamente `XAMIsAutomationModeEnabled` desde `AutomationMode.framework` (`dlopen` / `dlsym`) | **Indicador del canal `testmanagerd` del sistema.** Se activa en **`ON` automáticamente en cuanto un controlador (Xcode UI Testing, `xcodebuild` o WDA) se conecta mediante `testmanagerd` y el sistema muestra o habilita el estado `Automation`**, incluso antes de tocar la pantalla o leer nodos. Vuelve a `OFF` al desconectar `testmanagerd` y salir de Automation Mode. |
| **AXS Automation Enabled** | Resuelve dinámicamente `_AXSAutomationEnabled` desde `libAccessibility.dylib` | **Indicador de automatización de accesibilidad (`testmanagerd` / XCTest / WDA).** También pertenece a la sesión `testmanagerd`: pasa a **`ON` en cuanto la sesión queda conectada y el dispositivo entra en estado `Automation`**, permaneciendo activo mientras dure la conexión (a diferencia de **AX Tree Snapshot Probe**, que detecta el volcado puntual de nodos). |
| **AX Tree Snapshot Probe** | `AXTrapView` intercepta selectores `UserTesting` (`_accessibilityUserTestingChildrenCount`, `_accessibilityUserTestingElementAttributes`, `_accessibilityUserTestingSnapshotWithOptions:`, `_accessibilityUserTestingChildren`, etc.) y lecturas en ráfaga de `accessibilityElements` sin VoiceOver ni Control por botón | **Captura el volcado real del árbol UI / Page Source.** Permanece en `OFF` si `testmanagerd` solo está conectado sin inspeccionar elementos. Cambia a **`ON` (ventana de 60s)** e incrementa el contador en cuanto WDA (`/source`, búsqueda de elementos), XCUITest o `AXUIElement` recorre la jerarquía. |
| **Injected Libraries** | Inspecciona `ProcessInfo.processInfo.environment["DYLD_INSERT_LIBRARIES"]` | **Detecta inyección de bibliotecas dinámicas.** Pasa a `ON` si se inyectaron dylibs externas, tweaks o frameworks de hook en el proceso (`OFF` en ejecuciones limpias). |
| **Test Session** | Comprueba `XCTestConfigurationFilePath`, `XCTestSessionIdentifier`, `XCInjectBundle`, `XCInjectBundleInto` y los argumentos `xctest` / `uitesting` | **Detecta ejecución directa bajo XCTest Runner.** Pasa a `ON` cuando la app es lanzada o inyectada directamente por un paquete XCTest / UI Testing (`xcodebuild test`). Suele mantenerse `OFF` cuando un WDA / `testmanagerd` externo controla una app lanzada de forma independiente (en cuyo caso se encienden `XAM` y `AXS`). |
| **Debugger Attached** | `sysctl(CTL_KERN, KERN_PROC, KERN_PROC_PID)` comprobando `kp_proc.p_flag & P_TRACED` | **Detecta depurador adjunto.** Pasa a `ON` cuando LLDB, `debugserver` u otro depurador está conectado al proceso; `OFF` al abrir normalmente desde la pantalla de inicio. |
| **Screen Capture** | Lee `UIScreen.main.isCaptured` | **Detecta captura de vídeo en vivo.** Pasa a `ON` durante grabación de pantalla, duplicación AirPlay o transmisión continua MJPEG / vídeo (p. ej., flujos visuales de WDA). |
| **External Display** | Comprueba `UIScreen.screens.count > 1` | **Detecta pantallas secundarias.** Pasa a `ON` cuando hay un monitor externo físico o pantalla virtual conectada. |
| **Recent Screenshot Event** | Observa `UIApplication.userDidTakeScreenshotNotification` (ventana de 1.5s) | **Detecta capturas de pantalla del sistema.** Parpadea en `ON` durante `1.5` segundos tras cada captura del sistema, útil para detectar sondeos visuales frecuentes. |
| **External Keyboard** | Comprueba `GCKeyboard.coalesced != nil` (`GameController`) | **Detecta teclados HID físicos o virtuales.** Pasa a `ON` al conectar un teclado físico o virtual HID. |
| **Pointer Device** | Comprueba `GCMouse.current != nil` (`GameController`) | **Detecta ratones o punteros HID físicos o virtuales.** Pasa a `ON` cuando hay un ratón, trackpad o puntero HID virtual conectado. |
| **Guided Access** | Lee `UIAccessibility.isGuidedAccessEnabled` | **Detecta modo restringido de una sola app.** Pasa a `ON` cuando Acceso guiado está activo. |

> **Comportamiento típico**: Al abrir la app manualmente en un dispositivo limpio, los 12 indicadores están en `OFF` (`0/12`). En cuanto WDA o XCTest se conecta mediante `testmanagerd` y aparece el estado **Automation** del sistema, **XAM Automation Mode** y **AXS Automation Enabled** pasan de inmediato a `ON`. Al solicitar `/source` o buscar elementos, **AX Tree Snapshot Probe** cambia a `ON` (y ejecuta el bloqueo de 30s si **Snapshot Guard** está activo).

---

## 2. Integridad del sistema y detección de hooks (Pestaña «Jailbreak Detection»)

Usa el filtro superior **All / Hits** para revisar todas las rutas o enfocarte solo en coincidencias anómalas, y pulsa **Refresh** para volver a analizar:

- **Llamadas al sistema `svc #0x80` directas e indirectas** (`JailbreakRawSyscall.c`): Comprueba 18 rutas habituales tanto mediante `libc` (`access`, `stat`) como con instrucciones ARM64 en línea directas e indirectas (`x16 = 0`) para `SYS_access` (33) y `SYS_stat64` (338). Una ruta solo se valida si ambas llamadas `svc` devuelven `ENOENT` (2); cualquier discrepancia entre `libc` y `svc` directo se señala como posible hook en espacio de usuario (p. ej., RootHide).
- **Argumentos de arranque y PID padre**: Resuelve `kern.bootargs` con `sysctlnametomib` + `SYS_sysctl` (202) buscando marcadores (`amfi_get_out_of_my_way`, `cs_enforcement_disable`, `pe_i_can_has_debugger`, `rd=md0`, `wdt=-1`), verifica `P_TRACED` y compara `libc getppid()` frente a `SYS_getppid` (39) para confirmar `launchd` (PID 1) en hardware físico.

---

## 3. Veredicto táctil y modos de vista (`UITouch` + `IOHIDEvent`, Pestaña «Touch»)

Impulsada por `ADTouchProbe` (`TouchProbe.m`), intercepta `-[UIApplication sendEvent:]` al iniciar la aplicación, rastrea cada flujo por puntero `UITouch`, lee los campos privados de digitalizador en `_hidEvent` (radios mayor/menor `20/21`, presión `10`, contacto `9`, Index/Identity `5/6`, `senderID`) y `_pressure`, y guarda registros JSONL en `Documents/touchprobe.jsonl`.

El selector **Frames / Verdicts** alterna entre el flujo de fotogramas en vivo y los veredictos por gesto; **Copy Path** copia la ruta del archivo JSONL y **Clear** reinicia registros y contadores.

Al levantar el dedo (`UITouchPhaseEnded` / `UITouchPhaseCancelled`), el gesto se clasifica como **Humano** o **Posible automatización** según estas reglas:

1. **Cuantización de radio y variación de niveles** (normalizado mediante `_pointsPerInch / 25.4`):
   - `UITouchPhaseEnded` debe restablecer `majorRadius` a `0`; un radio distinto de cero al soltar activa una alerta.
   - Gestos multifotograma (>= 5 fotogramas) con tasa de cambio de nivel de radio > 30%.
2. **Tolerancia de radio (`majorRadiusTolerance`)**:
   - Cambios de tolerancia durante el gesto o reinicio a `0` al soltar cuando era distinta de cero al inicio.
3. **Consistencia de fuerza y hardware 3D Touch**:
   - Valores no nulos de `force` o `_pressure` en dispositivos sin soporte 3D Touch.
   - Presión constante distinta de cero durante >= 4 fotogramas en dispositivos con 3D Touch.
4. **Marcas de tiempo duplicadas**:
   - Fotogramas consecutivos dentro del mismo flujo de dedo con `dt <= 0.0001ms`.
5. **Cinemática de deslizamiento (Distancia >= 30pt)**:
   - **Velocidad constante**: Coeficiente de variación `std / mean < 15%` en >= 5 muestras de velocidad.
   - **Ausencia de aceleración**: Los segmentos intermedios no superan en `1.2x` la velocidad del segmento inicial.
   - **Linealidad**: Desviación lateral máxima `< 0.5%` de la longitud total del trazo.
6. **HID `senderID` y diversidad entre gestos** (calibrado sobre 285 gestos humanos reales):
   - **Cambio de emisor**: Un cambio en `IOHIDEventGetSenderID` entre gestos consecutivos indica eventos HID virtuales inyectados.
   - **Ventana deslizante (últimos 30 gestos)**:
     - Los últimos 20 gestos comparten exactamente el mismo nivel de radio inicial (~0.5% de falsos positivos en manos reales);
     - >= 25 gestos multifotograma recientes (>= 3 fotogramas) sin ninguna transición de nivel;
     - 4 gestos multifotograma consecutivos (>= 4 fotogramas) con exactamente la misma secuencia de niveles;
     - Secuencias de presión idénticas en gestos consecutivos en dispositivos 3D Touch.

---

## 4. Protección contra instantáneas XCTest / WDA (`AXTrap` y `AXTrap2`)

Dado que WebDriverAgent y XCTest dependen del canal de instantáneas de accesibilidad de UIKit para localizar elementos, el repositorio incluye dos defensas en capa de aplicación sin necesidad de jailbreak:

1. **Defensa 1: `AXTrap` — Hook de instantánea + Bloqueo del hilo principal (Activa en la vista raíz)**
   - **Código fuente**: [`AutomationDetect/AXTrap.swift`](./AutomationDetect/AXTrap.swift), montado como una vista transparente y no interactiva (`AXTrapView`) detrás de [`ContentView.swift`](./AutomationDetect/ContentView.swift).
   - **Mecanismo**: Sobrescribe tanto los selectores tradicionales (`_accessibilityUserTestingChildren`) como los de iOS 17+/27 (`_accessibilityUserTestingChildrenCount`, `_accessibilityUserTestingElementAttributes`, `_accessibilityUserTestingSnapshotWithOptions:`, `_accessibilityUserTestingChildrenWithRange:`, `_accessibilityUserTestingSnapshotDescendantsWithAttributes:...`) en `AXTrapView`, y detecta enumeraciones rápidas de `accessibilityElements` cuando VoiceOver y Control por botón están desactivados (bloqueando volcados puros por `AXUIElement` sin afectar al uso normal ni a VoiceOver). El interruptor **XCTest / WDA Snapshot Guard** de la primera pestaña controla si ejecuta el bloqueo de 30s.

2. **Defensa 2: `AXTrap2` — Agotamiento con `UITableView` perezoso de un millón de filas (Alternativa incluida)**
   - **Código fuente**: [`AutomationDetect/AXTrap2.swift`](./AutomationDetect/AXTrap2.swift) (`AXTrapView2`).
   - **Mecanismo**: Inserta un `UITableView` transparente a pantalla completa sin interacción que declara `1,000,000` filas con texto de relleno `"·"`. El uso habitual y VoiceOver solo instancian de forma perezosa las celdas visibles sin coste apreciable, mientras que las instantáneas opacas de XCUITest / WDA intentan instanciar filas secuencialmente hasta agotar el tiempo de espera de la sesión.

---

## Estructura del proyecto

```text
AutomationDetect/
├── AutomationDetect/
│   ├── AutomationDetectApp.swift    # Punto de entrada; instala el hook sendEvent de ADTouchProbe
│   ├── ContentView.swift            # TabView raíz con AXTrap y temporizador de refresco de 1s
│   ├── StatusCatalog.swift          # Catálogo de las 12 comprobaciones de automatización y entorno
│   ├── StatusCore.swift             # Sondas nativas/privadas, modelo de riesgo y recomendaciones
│   ├── SystemInfoViews.swift        # Panel principal de automatización e interruptor AXTrap
│   ├── StatusDetailViews.swift      # Filas de lista y hoja de detalle de detección
│   ├── JailbreakDetection.swift     # Motor de rutas, sysctl, getppid y discrepancias de hooks
│   ├── JailbreakRawSyscall.c/.h     # Sondas ARM64 svc #0x80 directas/indirectas
│   ├── JailbreakDetectionView.swift # Interfaz de detección de jailbreak
│   ├── TouchProbe.m/.h              # Captura de fotogramas UITouch + IOHIDEvent y motor de veredicto
│   ├── TouchProbeView.swift         # Interfaz en vivo de fotogramas y veredictos
│   ├── AXTrap.swift / AXTrap2.swift # Detección de instantáneas XCTest/WDA y defensa anti-scraping
│   ├── SharedChrome.swift           # Paleta adaptativa nativa de iOS y componentes compartidos
│   ├── en.lproj/                    # Localización en inglés
│   └── zh-Hans.lproj/               # Localización en chino simplificado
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

## Requisitos y compilación

- macOS con Xcode
- iOS 15.0 o superior (se recomienda dispositivo físico para probar HID, llamadas al sistema y automatización)

Compilación desde la línea de comandos:

```bash
xcodebuild -project AutomationDetect.xcodeproj \
  -scheme AutomationDetect \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  build
```

## Privacidad

Todas las detecciones, análisis táctiles y comprobaciones anti-scraping se ejecutan localmente en el dispositivo. La aplicación no contiene registro remoto, analítica ni comunicación de red.

## Licencia

Este proyecto se distribuye bajo la [Licencia MIT](./LICENSE).
