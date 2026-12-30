<img src="icon.png" width="112" alt="Mira">

# Mira

Visor de Android y iPhone para macOS hecho en SwiftUI. Detecta los dispositivos disponibles mediante ADB y las herramientas de Xcode y muestra sus pantallas simultáneamente o de forma individual. Guarda capturas PNG a resolución original. No requiere Android Studio.

## Stream

Abrí **Stream** (⌘B) para preparar una grabación. Marcá uno o varios celulares en el panel. Las pantallas se distribuyen en partes iguales y siguen respondiendo al mouse. Para controlar un iPhone, activá MiraTouch antes de ocultar el panel.

Activá **Mi cámara** y permití el acceso si macOS lo solicita. Mira prioriza la cámara integrada. Arrastrá el recuadro para ubicarlo y ajustá su tamaño con el deslizador. Al salir de Stream se detiene la cámara.

Con **Vista limpia** (⇧⌘B) ocultás el panel. Usá ⇧⌘5 para grabar la región de la pantalla con macOS y elegí el micrófono en Opciones si querés narrar. Hacé clic en **Volver al panel**, siempre visible en la esquina superior izquierda, fuera de la escena. Mira no graba ni transmite por Internet.

### Componer la escena

- Pulsá **Editar posición** (⌘L). Arrastrá cada celular, elegí **Izq.**, **Centro** o **Der.** y usá el deslizador para ajustar su tamaño. La flecha circular restaura la ubicación automática.
- **Imagen o video** permite elegir varios archivos locales. Los videos se repiten y empiezan silenciados. Podés pausarlos o activar su sonido desde el panel.
- **Ventana o juego** abre el selector de macOS. Elegí una ventana abierta de Terminal, un navegador o un juego en modo ventana. Mira muestra la imagen en vivo sin audio. Para jugar o escribir, usá la ventana original. El contenido protegido puede aparecer negro.
- Arrastrá el contenido mientras editás. Cada elemento tiene controles de tamaño, orden y eliminación. La cámara queda encima.
- Elegí **Listo · Controlar** para volver a interactuar con los celulares, o **Vista limpia** para ocultar el panel. La escena se conserva mientras sigas en Stream y se descarta al salir con **Volver a Mira**.

## Cuadrícula

Con varios equipos conectados, Mira abre una cuadrícula de celdas iguales. El número de filas y columnas se ajusta al tamaño de la ventana y al número de dispositivos. Cada pantalla mantiene su proporción original.

- Un clic en el título selecciona la pantalla que usarán los controles de captura, giro, archivos y reconexión. El borde verde indica la selección.
- El doble clic en el título o la barra lateral permiten ampliar una pantalla. Las demás transmisiones se detienen mientras están ocultas.
- Pulsa **Cuadrícula** o **⌘G** para alternar entre ambas vistas. Si una pantalla aparece sin señal, comprueba que esté encendida y desbloqueada.

## Controles

En Android, pulsa directamente sobre la imagen para enviar un toque. Mantén pulsado para una pulsación larga y arrastra para deslizar. En vivo también puedes usar la rueda y escribir texto compatible con el teclado después de hacer clic en la pantalla. El clic derecho envía Atrás. La barra debajo de cada Android ofrece **Atrás**, **Inicio** y **Recientes**. El modo quiosco y las políticas del dispositivo pueden limitar esas acciones.

**Mantener encendido** está activado por defecto para las pantallas Android visibles. Mira solicita despertar la pantalla al iniciar la sesión y envía un evento sin carácter asignado cada cuatro segundos. Se detiene al desactivar el interruptor o cerrar la transmisión. No modifica el tiempo de bloqueo del sistema. Su eficacia depende de la versión de Android y de las políticas del equipo.

En iPhone la barra permite girar, capturar y alternar la vista. Con MiraTouch preparado, la vista admite clic, pulsación larga y arrastre. El botón derecho envía Inicio.

## Instalación y Android

1. En una Mac con Apple Silicon y macOS 14 o posterior, instala ADB y scrcpy. Si usas Homebrew y todavía no los tienes, ejecuta `brew install --cask android-platform-tools` y `brew install scrcpy`.
2. Descarga el ZIP de [Releases](../../releases/latest), descomprímelo y mueve Mira a Aplicaciones. El binario tiene firma ad hoc y no está notarizado por Apple. También puedes compilarlo localmente.
3. Activa la depuración USB en Android y autoriza la conexión a tu Mac. Abre Mira y selecciona el dispositivo.

| Atajo | Acción |
| --- | --- |
| ⌘G | Alternar cuadrícula y pantalla individual |
| ⌘T | Solicitar giro de 90° en el dispositivo seleccionado |
| ⌘E | Explorar el almacenamiento compartido de Android |
| ⌘⇧T | Activar la rotación automática de Android |
| ⌘S | Guardar un PNG en Imágenes/Mira |
| ⌘O | Abrir la carpeta en Finder |
| ⌘R | Reconectar el video |

La transmisión de Android usa el servidor de scrcpy 4.1 instalado por separado, con un máximo de 30 fps y 1600 píxeles en el lado mayor. Si la versión es incompatible o falla el video, Mira intenta actualizar la pantalla mediante capturas ADB. El botón **Girar** cambia la orientación del dispositivo mediante ADB. El bloqueo permanece al cerrar Mira. Usa el candado abierto para volver al modo automático. Algunas apps fuerzan su propia orientación y algunos dispositivos restringen estos comandos. Mira no transmite audio. Algunas aplicaciones Android bloquean la captura de contenido protegido.

## Archivos de Android

Abre **Archivos de Android** y entra en una carpeta con doble clic o con **Abrir**. Busca por nombre en la carpeta actual, selecciona uno o varios elementos con ⌘ o ⇧ y pulsa **Copiar a la Mac**. Elige el destino en Finder. Mira puede copiar carpetas completas y añade un número si el nombre ya existe. Cancelar detiene la transferencia en curso y conserva los elementos completados.

El explorador usa el almacenamiento compartido accesible por ADB y requiere que Android admita `find -printf`. Las carpetas privadas o restringidas pueden resultar inaccesibles. El explorador no modifica los originales.

## iPhone y iPad

Instala y selecciona Xcode con las herramientas de línea de comandos. Conecta el dispositivo por USB, desbloquéalo, acepta confiar en la Mac y selecciónalo en la barra lateral. El giro requiere una versión de `devicectl` que admita `device orientation rotate` y puede requerir el modo desarrollador.

Mira utiliza la entrada de pantalla USB de macOS para transmitir en vivo. Usa nombres diferentes si conectas varios dispositivos Apple. **Capturar** guarda el fotograma visible en PNG. Si no hay señal USB, Mira intenta usar capturas periódicas en los dispositivos compatibles con `device capture screenshot`.

**Girar** solicita un cambio de orientación en iOS. El bloqueo de orientación y las apps que solo funcionan en vertical pueden impedir que la interfaz gire. Se han probado el visor USB, las capturas y el comando de rotación en un iPhone físico. El control del sensor y el explorador de archivos son exclusivos de Android.

### Control opcional con MiraTouch

MiraTouch es un auxiliar de pruebas de interfaz de Xcode para un dispositivo físico de desarrollo. La descarga de Mira no contiene una copia firmada del auxiliar. Si solo necesitas ver la pantalla, no hace falta instalarlo.

1. Usa un iPhone propio conectado por USB con el modo desarrollador activo y Xcode configurado. Necesitas una identidad de desarrollo y un perfil comodín local válido que incluya el dispositivo. La preparación usa el equipo de firma del perfil compatible con vencimiento más lejano. No solicita perfiles nuevos.
2. Instala `iproxy` con `brew install libusbmuxd` si no está disponible. Desde el código fuente de esta versión ejecuta `/usr/bin/python3 iOS/prepare.py UDID` con el identificador físico de Xcode. Repite la preparación si vence la firma o cambia el auxiliar.
3. Desbloquea el teléfono, selecciónalo en Mira y pulsa **Activar control iOS**. Xcode instala e inicia MiraTouch-Runner. Espera a **Control iOS activo** antes de tocar. Si comienzas con un clic en la imagen, ese primer clic solo inicia la sesión.
4. Pulsa el mismo botón para detener la sesión. No es necesario abrir el icono de MiraTouch-Runner en el teléfono. Puedes eliminarlo del iPhone si ya no vas a usar el control.

Los gestos se envían al soltar el mouse y se procesan de uno en uno. Un nuevo gesto mientras se procesa el anterior se descarta. Esta vía no incluye escritura desde el teclado de la Mac ni gestos multitáctiles. Las pruebas de interfaz pueden tener latencia y algunas pantallas del sistema pueden restringirlas.

El auxiliar y la configuración de firma se conservan en el soporte de aplicaciones local de Mira, fuera del repositorio. La sesión se comunica por USB mediante puertos de bucle local y un identificador aleatorio por sesión. Xcode puede generar registros y capturas temporales de prueba. No compartas esos registros ni los productos firmados.

## Compilación

Con Xcode y las herramientas de línea de comandos instaladas, ejecuta `./build.sh` desde la raíz del proyecto. El script genera el ícono y la aplicación optimizada en `build/Mira.app`.

## Privacidad

El video se procesa en la Mac. Mira no incorpora telemetría. Muestra los identificadores de los dispositivos en el panel y usa el modelo y la fecha para nombrar las capturas. La señal USB de iOS no se guarda como video. En el modo de capturas periódicas se elimina cada PNG temporal después de leerlo. Para transmitir en Android, copia temporalmente el servidor de scrcpy al dispositivo y usa una conexión local mediante ADB. Al cerrar la sesión intenta retirar el archivo y la redirección de puerto.
