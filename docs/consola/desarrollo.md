# Cómo está hecho

Notas para quien quiera modificarlo o llevarlo a otro sistema. La base es [moonlight-qt](https://github.com/moonlight-stream/moonlight-qt) 6.2.0, y los cambios están en la rama `consola`.

## Piezas

```mermaid
flowchart TD
    subgraph Pantallas["Pantallas (QML)"]
        View[ConsoleView<br/>menú y carga]
        Settings[ConsoleSettingsView]
        Network[ConsoleNetworkView]
        Pairing[ConsolePairingView]
        Scene[ConsoleScene<br/>luna, anillo y cielo]
    end
    subgraph Logica["Lógica (C++)"]
        Controller[ConsoleController<br/>máquina de estados]
        HAClient[HomeAssistantClient]
        Test[NetworkTest<br/>iperf3]
        Mac[MacIntegration<br/>Llavero, ventana y puntero]
    end
    View --> Controller
    Settings --> Controller
    Network --> Controller
    Pairing --> Controller
    View -.-> Scene
    Settings -.-> Scene
    Network -.-> Scene
    Pairing -.-> Scene
    Controller --> HAClient
    Controller --> Test
    Controller --> Mac
    Controller --> Session[Session<br/>de Moonlight]
```

| Archivo | Tarea |
|---|---|
| `app/backend/consolecontroller.*` | Encender, esperar, jugar, apagar y medir |
| `app/backend/homeassistantclient.*` | Llamadas a la API de Home Assistant |
| `app/backend/networktest.*` | Ejecuta `iperf3` y valora el resultado |
| `app/backend/macintegration.*` | Lo propio de macOS |
| `app/gui/Console*.qml` | Las pantallas |
| `app/gui/shaders/` | Luna, anillo, resplandor y cielo |
| `app/res/console/moon.c` | Genera la textura de la luna, sin imágenes de terceros |

## Estados

```mermaid
stateDiagram-v2
    [*] --> Menu
    Menu --> Comprobando: Jugar
    Comprobando --> Encendiendo: el PC no responde
    Comprobando --> Abriendo: el PC ya está listo
    Encendiendo --> Esperando: hay corriente
    Esperando --> Asentando: Sunshine responde
    Asentando --> Abriendo: Windows inició sesión
    Abriendo --> Jugando
    Jugando --> Menu: Start + Select + L1 + R1
    Menu --> Apagando: Apagar PC
    Apagando --> Programando: Windows se cierra
    Programando --> EsperandoApagado: corte programado
    EsperandoApagado --> Menu: el PC deja de responder
    Programando --> Error
    Comprobando --> Error
    Encendiendo --> Error
    Esperando --> Error
    Abriendo --> Error
    Apagando --> Error
    Error --> Menu
```

El corte de corriente **solo se programa si el PC aceptó apagarse**. Si algo falla, el enchufe se queda encendido.

## Probar sin tocar tus equipos

`tests/console/simulador.py` abre la aplicación contra un PC y un Home Assistant simulados, con ajustes temporales:

```bash
python3 tests/console/simulador.py
```

No hay video: al llegar a ese punto, el PC simulado devuelve un error.

Las pruebas y el programa que dibuja las pantallas sin abrir una ventana están en `tests/console`:

```bash
mkdir -p /tmp/red && cd /tmp/red
qmake6 /ruta/al/proyecto/tests/console/network.pro && make && ./tst_networktest
```

Las capturas de esta documentación salen de `tests/console/screens`, con datos de ejemplo.

## Lo que aprendimos

- **La lógica del enchufe va en Home Assistant**, no en el Mac, que puede suspenderse a mitad de la cuenta.
- **Que Sunshine responda no significa que Windows esté listo.** Por eso hay una espera y reintentos al abrir el juego.
- **El paquete de red no siempre despierta el televisor**, y la tecla de encendido también apaga. El script pulsa una vez, espera, y pide HDMI sin aguardar a que se actualice el estado.
- **macOS muestra el escritorio al cambiar de ventana.** La nuestra se funde a negro y no se oculta hasta que la del juego está encima.
- **Un puntero quieto también genera eventos** cuando la lista se mueve debajo, y robaba la selección al mando. Ahora solo cuenta si se movió de verdad.
- **`iperf3 -s -1` atiende una sola medición y se cierra.** Así no queda un servidor abierto en el PC, a cambio de abrirlo de nuevo para cada resolución.
