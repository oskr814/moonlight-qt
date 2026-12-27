# Guía para montar el modo consola

Cómo convertir un Mac conectado al televisor en una consola que enciende el PC, juega y lo apaga, todo con el mando.

Está probado con **una sola instalación**: un Mac con macOS 27, un PC con Windows y Sunshine, un televisor Samsung y Home Assistant. Con otros equipos quizá tengas que adaptar algo.

- [Cómo funciona](#cómo-funciona)
- [Qué necesitas](#qué-necesitas)
- [1. Preparar el PC](#1-preparar-el-pc)
- [2. Preparar Home Assistant](#2-preparar-home-assistant)
- [3. Compilar la aplicación](#3-compilar-la-aplicación)
- [4. Configurarla](#4-configurarla)
- [5. Asignar el botón del mando](#5-asignar-el-botón-del-mando)
- [Medir la red](#medir-la-red)
- [Problemas frecuentes](#problemas-frecuentes)

## Cómo funciona

Cada equipo tiene una tarea. El Mac dirige, y Home Assistant se ocupa de la corriente, para que el corte ocurra aunque el Mac se suspenda.

```mermaid
flowchart LR
    Mando([Mando]) -->|botón de inicio| Mac[Mac<br/>Moonlight Consola]
    Mac -->|scripts| HA[Home Assistant]
    HA -->|corriente| Enchufe[Enchufe con<br/>medidor de consumo]
    Enchufe --> PC[PC con Windows<br/>Sunshine y Steam]
    HA -->|encender y HDMI| TV[Televisor]
    Mac <-->|video, audio y mando| PC
    Mac -->|HDMI| TV
```

### Al jugar

```mermaid
sequenceDiagram
    actor J as Jugador
    participant M as Mac
    participant H as Home Assistant
    participant T as Televisor
    participant P as PC
    J->>M: Mantiene pulsado el botón de inicio
    M->>H: Enciende el televisor
    H->>T: Encender y poner HDMI, solo si está apagado
    M->>H: Enciende el PC
    H->>P: Da corriente al enchufe
    P->>P: Arranca, inicia sesión y abre Sunshine
    loop Hasta que responda
        M->>P: ¿Está listo Sunshine?
    end
    M->>P: Abre Steam Big Picture
    P-->>M: Video y audio
```

### Al apagar

```mermaid
sequenceDiagram
    actor J as Jugador
    participant M as Mac
    participant P as PC
    participant H as Home Assistant
    J->>M: Start + Select + L1 + R1
    M-->>J: Menú
    J->>M: Apagar PC
    M->>P: Abre la aplicación "Apagar PC" de Sunshine
    P->>P: Cierra Windows
    M->>H: Programa el corte (30 min)
    H->>H: Espera a que termine la cuenta
    alt El PC ya no consume
        H->>P: Quita la corriente
    else Sigue consumiendo
        H->>H: No corta y deja un aviso
    end
```

Si vuelves a jugar antes de que termine la cuenta, el corte se cancela.

## Qué necesitas

- Un **Mac** conectado al televisor.
- Un **PC con Windows**, con [Sunshine](https://github.com/LizardByte/Sunshine) y Steam.
- **[Home Assistant](https://www.home-assistant.io/)** en la misma red.
- Un **enchufe inteligente que mida el consumo** y soporte la potencia del PC.
- Un **mando** compatible con macOS.
- Opcional: un televisor que Home Assistant pueda controlar.

> [!WARNING]
> Quitar la corriente a un PC encendido puede dañar datos. El script solo corta cuando el consumo es bajo, así que **ajusta bien el umbral** y haz las primeras pruebas mirando el PC.

## 1. Preparar el PC

1. **Arranque con corriente.** En la BIOS, activa la opción que enciende el equipo al recibir corriente. Suele llamarse *Restore on AC Power Loss* o *AC Back*.
2. **Inicio de sesión automático.** Usa [Autologon](https://learn.microsoft.com/sysinternals/downloads/autologon) de Microsoft. Cualquiera que encienda el PC entrará en esa cuenta: conviene que sea una secundaria, solo para jugar.
3. **Steam en Big Picture.** En los parámetros de Steam, dentro de *Interfaz*, activa que se ejecute al iniciar el equipo y que empiece en modo Big Picture. Si aun así arranca minimizado, desactiva el inicio automático y crea en la carpeta `shell:startup` un acceso directo a:
   ```
   "C:\Program Files (x86)\Steam\steam.exe" -bigpicture
   ```
4. **Aplicaciones de Sunshine.** En su panel web, en *Applications*, deja la que trae para Steam Big Picture y crea estas dos:

   | Nombre | Comando | Para qué |
   |---|---|---|
   | `Apagar PC` | `shutdown /s /t 10`, como comando *detached* | Apagar Windows desde el mando |
   | `Medir red` | `C:\Tools\iperf3\iperf3.exe -s -1` | Medir la red (opcional) |

   Puedes usar otros nombres y elegirlos después en la aplicación.
5. **iperf3**, solo para medir la red. Cópialo a una carpeta fija, como `C:\Tools\iperf3`, y permítelo en el Firewall de Windows para redes privadas.

## 2. Preparar Home Assistant

El archivo [`home-assistant/pc_consola.yaml`](../../home-assistant/pc_consola.yaml) trae los scripts, el temporizador y la automatización, con las instrucciones al principio.

1. Sustituye `CAMBIAR_ENCHUFE`, `CAMBIAR_CONSUMO` y `CAMBIAR_TELEVISOR` por tus entidades.
2. Anota cuántos vatios consume el PC apagado, suspendido y encendido en reposo. Ajusta el umbral de **15 W** para que quede entre apagado y encendido.
3. Copia el archivo a `config/packages/` y reinicia Home Assistant.
4. En tu perfil, crea un **token de larga duración** para la aplicación.

| Script | Qué hace |
|---|---|
| `script.pc_encender` | Cancela el corte pendiente y da corriente. Si ya había corriente pero el PC no arranca, la quita unos segundos y la devuelve. |
| `script.pc_programar_corte` | Inicia la cuenta atrás. |
| `script.pc_cortar` | Quita la corriente solo si el consumo es bajo. |
| `script.tv_encender` | Enciende el televisor y pone HDMI. Si ya estaba encendido, no lo toca. |

## 3. Compilar la aplicación

No hay versión compilada para descargar. Necesitas las herramientas de desarrollo de Apple y [Homebrew](https://brew.sh/).

```bash
brew install qt
git clone --recursive --branch consola https://github.com/Oskr814/moonlight-qt.git
cd moonlight-qt
scripts/build-consola.sh
```

El resultado queda en `../moonlight-consola-build/dist/Moonlight Consola.app`. Cópialo a Aplicaciones.

La firma es local, no de Apple. Por eso, macOS vuelve a pedir permiso para el Llavero cada vez que instalas una versión nueva: elige **Permitir siempre**.

## 4. Configurarla

![Configuración](img/ajustes.jpg)

Todo está en **Configuración**. Solo hace falta un teclado la primera vez.

1. **PC:** empareja el PC con el PIN de Sunshine y elige qué aplicación abre el juego y cuál apaga el equipo.
2. **Home Assistant:** escribe la dirección y el token, y pulsa **Probar**. El token se guarda en el Llavero de macOS.
3. **Televisor:** actívalo y escribe su dirección MAC.
4. **Encendido:** elige si juega nada más abrirse y cuántos minutos esperar antes de quitar la corriente.

Conviene reservar en el router las direcciones IP del PC, el televisor y Home Assistant.

## 5. Asignar el botón del mando

En **Configuración → Mando → Botón de inicio** se abre el ajuste de macOS. Asigna **Moonlight Consola** a la pulsación larga.

Durante el juego, **Start + Select + L1 + R1** vuelve al menú sin cerrar nada en el PC.

## Medir la red

![Resultado de la medición, con datos de ejemplo](img/red.jpg)

**Configuración → Red → Medir mi red** prueba 720p, 1080p, 1440p y 4K a los fotogramas por segundo que tengas elegidos. El PC envía datos durante 6 segundos por resolución, a 1,5 veces su bitrate recomendado, y la aplicación cuenta las pérdidas y los microcortes.

| Resultado | Significado |
|---|---|
| **Fluido** | Menos del 0,5 % de pérdidas y ningún microcorte |
| **Posibles tirones** | Pérdidas pequeñas o algún microcorte |
| **No alcanza** | Se pierde el 2 % o más, o no llega el 90 % de la velocidad |

Solo mide la red. Si sale **Fluido** y aun así hay tirones, busca la causa en el PC o en la decodificación del Mac.

## Problemas frecuentes

| Qué pasa | Qué probar |
|---|---|
| El botón del mando no abre la aplicación | Comprueba que no haya otra sesión de usuario abierta en el Mac, por ejemplo por Compartir Pantalla. Reiniciar lo resuelve. |
| Se ve el escritorio de Windows en vez de Big Picture | Sube **Encendido → Espera a que Windows inicie sesión**, y revisa el arranque de Steam. |
| El televisor se enciende y se apaga | `KEY_POWER` alterna encendido y apagado. No lo repitas hasta estar seguro de que el estado está al día: el de Samsung tarda unos 10 segundos. |
| La medición dice que hay algo abierto | Sunshine da por abierta la aplicación hasta que alguien la cierra. Usa **Cerrar y medir**. |
| Dos mandos cuentan como uno | Comprueba en `joy.cpl` que Windows vea dos. Si es así, asigna cada uno a un jugador en el juego o emulador. |
| El juego no llena la pantalla | Pon **Avanzado → Pantalla del juego** en **Completa**. |
