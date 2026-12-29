<img src="icon.png" width="112" alt="Mira">

# Mira

Visor de Android para macOS hecho en SwiftUI. Detecta los dispositivos disponibles por ADB y muestra la pantalla del que elijas. Guarda capturas PNG a resolución original. No requiere Android Studio.

## Uso

1. En una Mac con Apple Silicon y macOS 14 o posterior, instala ADB y scrcpy. Si usas Homebrew y todavía no los tienes, ejecuta `brew install --cask android-platform-tools` y `brew install scrcpy`.
2. Descarga el ZIP de [Releases](../../releases/latest), descomprímelo y mueve Mira a Aplicaciones. El binario tiene firma ad hoc y no está notarizado por Apple. También puedes compilarlo localmente.
3. Activa la depuración USB en Android y autoriza la conexión a tu Mac. Abre Mira y selecciona el dispositivo.

| Atajo | Acción |
| --- | --- |
| ⌘S | Guardar un PNG en Imágenes/Mira |
| ⌘O | Abrir la carpeta en Finder |
| ⌘R | Reconectar el video |

La transmisión usa el servidor de scrcpy 4.1 instalado por separado, con un máximo de 30 fps y 1600 píxeles en el lado mayor. Si la versión es incompatible o falla el video, Mira intenta actualizar la pantalla mediante capturas ADB. La app no controla Android ni transmite audio. Algunas aplicaciones Android bloquean la captura de contenido protegido.

## Compilación

Con Xcode y las herramientas de línea de comandos instaladas, ejecuta `./build.sh` desde la raíz del proyecto. El script genera el ícono y la aplicación optimizada en `build/Mira.app`.

## Privacidad

El video se procesa en la Mac. Mira no incorpora telemetría. Muestra los identificadores de los dispositivos en el panel y usa el modelo y la fecha para nombrar las capturas. Para transmitir, copia temporalmente el servidor de scrcpy al dispositivo y usa una conexión local mediante ADB. Al cerrar la sesión intenta retirar el archivo y la redirección de puerto.
