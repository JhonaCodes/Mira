<img src="icon.png" width="112" alt="Mira">

# Mira

Visor de Android y iPhone para macOS hecho en SwiftUI. Detecta los dispositivos disponibles mediante ADB y las herramientas de Xcode y muestra la pantalla del que elijas. Guarda capturas PNG a resolución original. No requiere Android Studio.

## Instalación y Android

1. En una Mac con Apple Silicon y macOS 14 o posterior, instala ADB y scrcpy. Si usas Homebrew y todavía no los tienes, ejecuta `brew install --cask android-platform-tools` y `brew install scrcpy`.
2. Descarga el ZIP de [Releases](../../releases/latest), descomprímelo y mueve Mira a Aplicaciones. El binario tiene firma ad hoc y no está notarizado por Apple. También puedes compilarlo localmente.
3. Activa la depuración USB en Android y autoriza la conexión a tu Mac. Abre Mira y selecciona el dispositivo.

| Atajo | Acción |
| --- | --- |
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

## iPhone y iPad (experimental)

Se necesita Xcode instalado y seleccionado, con una versión de `devicectl` que incluya `device capture screenshot` y `device orientation rotate`. Conecta el teléfono, desbloquéalo y acepta confiar en la Mac. Puede requerir el modo desarrollador. Selecciónalo en la barra lateral.

La vista de iOS utiliza capturas PNG periódicas y tiene una frecuencia menor que la transmisión de Android. El botón **Girar** envía una solicitud al dispositivo. Su disponibilidad depende del modelo, la versión del sistema y la aplicación activa. El control del sensor y el explorador de archivos son exclusivos de Android. El soporte de iOS aún requiere validación en hardware real.

## Compilación

Con Xcode y las herramientas de línea de comandos instaladas, ejecuta `./build.sh` desde la raíz del proyecto. El script genera el ícono y la aplicación optimizada en `build/Mira.app`.

## Privacidad

El video se procesa en la Mac. Mira no incorpora telemetría. Muestra los identificadores de los dispositivos en el panel y usa el modelo y la fecha para nombrar las capturas. En iOS se elimina el PNG temporal después de leerlo. Para transmitir en Android, copia temporalmente el servidor de scrcpy al dispositivo y usa una conexión local mediante ADB. Al cerrar la sesión intenta retirar el archivo y la redirección de puerto.
