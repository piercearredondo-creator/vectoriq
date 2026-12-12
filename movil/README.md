# VectorIQ

Frontend Flutter con Material Design 3 para la prevención y la vigilancia del dengue en Lima Metropolitana. La app Android y la web tienen rutas, interfaces y almacenamiento independientes.

El proyecto se verificó con Flutter 3.50.3 y Dart 3.14.3.

En Windows, si Flutter solicita enlaces simbólicos para el scaffold de Linux, puedes deshabilitar ese destino con `flutter config --no-enable-linux-desktop` antes de ejecutar `flutter pub get`.

## Web

```powershell
flutter pub get
flutter build web --release --no-web-resources-cdn -t lib/main_web.dart
python -m http.server 8080 --bind 127.0.0.1 --directory build/web
```

Abre http://127.0.0.1:8080. El mapa incluye los 43 distritos como polígonos locales y permite buscar, seleccionar, filtrar y consultar el detalle. La gestión de estados de reportes se conserva en IndexedDB en el navegador y origen usados.

## Android

```powershell
flutter pub get
flutter build apk --release --target-platform android-arm64 -t lib/main_mobile.dart
```

El APK ARM64 se genera en `build/app/outputs/flutter-apk/app-release.apk`. La configuración actual lo firma con la clave de depuración del proyecto para instalación local. Puede abrirse sin un servidor. Desde **Revisar** puedes activar la cámara, elegir una foto o probar la imagen de ejemplo. Al seleccionar una foto propia, confirma el recipiente y la presencia de agua antes de guardar. El historial y las fotos se guardan localmente.

En el primer inicio, puedes conceder cámara y ubicación por separado u omitir ambas. El botón **Permisos** permite consultar y gestionar los accesos más adelante. Android permite compartir ubicación aproximada. Los reportes, la guía, los síntomas y el selector de fotos siguen accesibles cuando omites los permisos. La web funciona sin solicitarlos.

El diseño móvil incluye la bienvenida ilustrada, inicio con mapa y riesgo distrital de demostración, perfil local, notificaciones con filtros, tareas preventivas, accesibilidad y confirmación de reportes. El perfil, las preferencias y las tareas se guardan en el dispositivo. El modo local muestra qué datos y fotos están guardados.

### Pronósticos y escucha acústica

Inicio y Mapa identifican los distritos por UBIGEO. La compilación Android usa `com.vectoriq.app` y su configuración en `android/app/google-services.json` para iniciar una sesión anónima y leer la colección `pronosticos`. Firebase debe tener habilitados el proveedor anónimo y la lectura de los documentos según las reglas del proyecto. Si la compilación carece de esa configuración, se cargan los ejemplos identificados de `assets/pronosticos.json`.

En **Revisar → Escuchar zumbido**, la grabación WAV dura cuatro segundos y se mantiene en memoria. El envío utiliza la ruta autenticada del contrato con consentimiento de audio y ubicación, GPS dentro de Lima y el modelo habilitado. La demostración permite consultar los cuatro estados sin enviar información.

En Android, inicia la grabación con VectorIQ visible. Cuando aparezca **Grabando**, puedes minimizar la aplicación mientras se completa la muestra. Para obtener el botón **Cancelar** en el panel de Android, habilita el aviso de grabación en la misma pantalla. El servicio de micrófono termina con la captura o al cancelarla.

En **Revisar → Escuchar zumbido → Prueba de zumbido**, reproduce `assets/zumbido_demo.wav` en otro dispositivo y pulsa **Grabar 4 segundos** mientras suena. La prueba compara la grabación local con las frecuencias de la muestra sintética, informa la coincidencia y descarta el audio. La identificación de mosquitos requiere el modelo remoto habilitado.

## Pruebas

```powershell
dart analyze lib test
flutter test
```

## Dependencias por experiencia

| Librerías | Android | Web |
| --- | --- | --- |
| `flutter_riverpod`, `go_router`, `hive_ce` | Estado, navegación y base local | Estado, navegación e IndexedDB |
| `camera`, `image_picker`, `geolocator`, `connectivity_plus` | Cámara, galería, ubicación y estado de conexión | Sin uso en la interfaz web |
| `fl_chart`, `flutter_map` | Sin uso en la interfaz Android | Gráficos y mapa distrital |

## Datos y fuentes

- Las cifras, proyecciones, alertas, reportes precargados y la confianza de detección son de demostración. La revisión de fotos propias utiliza una sugerencia de color local y confirmación manual. No hay un modelo de IA ni sincronización entre plataformas.
- Límites distritales del INEI distribuidos por [Peru-maps](https://github.com/Rodasluis/Peru-maps). Se extrajeron los 43 códigos UBIGEO de la provincia de Lima. Se incluye la [licencia MIT](assets/peru-maps-LICENSE.txt).
- Contenido de salud basado en la [OPS](https://www.paho.org/es/documentos/afiche-signos-alarma-dengue-version-jpg) y la [OMS](https://www.who.int/es/news-room/questions-and-answers/item/dengue-and-severe-dengue).
- Inter se incluye con licencia [SIL OFL](assets/Inter-OFL.txt). Las cuatro fotografías de demostración fueron generadas a partir de las escenas de referencia de Stitch.

