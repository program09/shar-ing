# SHAR-ING

Transferencia local, cifrada y sin compresión de **cualquier tipo de archivo** (fotos, vídeos, documentos, PDF, audio, ZIP, etc.) entre **Android** y **macOS** en la misma red Wi-Fi, sin cuentas, suscripciones ni servidores en la nube.

---

## Funcionalidades principales

- **Descubrimiento automático en Wi-Fi** mediante mDNS/DNS-SD (`_sharing._tcp.local.`), sin escribir IPs manualmente y con re-escaneo automático.
- **Seguridad y privacidad:**
  - Cifrado **TLS** en todas las transferencias.
  - Emparejamiento explícito con código de verificación **SAS de 6 dígitos** y diálogo de confirmación.
  - Pinning estricto de certificado del dispositivo emparejado y sincronización automática al **desemparejar** desde cualquiera de los dos lados.
  - Confirmación manual al recibir archivos (con opción configurable en *Ajustes* para **aceptación automática** solo de dispositivos emparejados).
  - Verificación de integridad **SHA-256** antes de mover el archivo temporal `.part` al destino final y protección contra *path traversal* y sobrescritura silenciosa.
- **Cualquier tipo de archivo en calidad original:**
  - Streaming por bloques de `256 KiB` (memoria acotada incluso para vídeos grandes).
  - Miniaturas reales para fotos y vídeos (nativas en macOS con `AVAssetImageGenerator` y en Android con `MediaMetadataRetriever`), más iconos y etiquetas por extensión para documentos, audio y comprimidos.
  - **Arrastrar y soltar** múltiples archivos o carpetas en macOS, y menú desplegable flotante para seleccionar cualquier tipo de archivo.
  - Progreso individual por archivo en tiempo real; cada archivo se quita de la lista en cuanto se verifica su envío.
- **Historial local en SQLite (`sharing_history.db`):**
  - Filtros (*Todos*, *Enviados*, *Recibidos*), limpieza total o por entrada individual.
  - Guarda carpeta base y **ruta relativa** para **abrir directamente**, **compartir** (WhatsApp, AirDrop, Mail, Telegram, etc.), **mostrar en Finder** (macOS) o **reubicar** si moviste el archivo.
- **Experiencia nativa y personalización:**
  - **macOS:** diseño *Liquid Glass* con barra lateral estilo Finder, transparencia nativa (`NSVisualEffectView`) y tipografía de escritorio.
  - **Android:** Material 3, permiso de almacenamiento externo para guardar directo en `DCIM/Camera` (u otras carpetas públicas), indexación instantánea en Galería (`MediaScanner`) y `WifiManager.MulticastLock`.
  - **Idioma (i18n)** automático según el dispositivo o configurable (*Sistema* / *Español* / *English*) y **Tema** (*Sistema* / *Claro* / *Oscuro*).

---

## Requisitos previos e instalación

Para compilar y ejecutar el proyecto completo (motor Rust + app macOS + app Android) necesitas instalar:

### 1. Flutter SDK
- **Flutter 3.47+** (probado con Flutter `3.50.1` / Dart `3.14.0`).
- Descárgalo desde [docs.flutter.dev](https://docs.flutter.dev/get-started/install/macos) y añádelo a tu `PATH` (por ejemplo en `~/.zshrc`):
  ```bash
  export PATH="$HOME/SDKs/flutter/bin:$PATH"
  ```

### 2. Rust, Cargo y targets de Android
1. Instala Rust con `rustup`:
   ```bash
   curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
   source "$HOME/.cargo/env"
   ```
2. Añade los targets de compilación cruzada para Android:
   ```bash
   rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
   ```
3. *(Solo si modificas la API pública en `rust/src/api.rs`)* Instala el generador de bindings `flutter_rust_bridge_codegen`:
   ```bash
   cargo install flutter_rust_bridge_codegen --locked
   ```

### 3. Herramientas para macOS
- Instala **Xcode completo** desde la **App Store** (las *Command Line Tools* solas no bastan para `flutter build macos`).
- Configúralo en la terminal:
  ```bash
  sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
  sudo xcodebuild -runFirstLaunch
  ```
- *(Opcional, si agregas plugins basados en CocoaPods)*:
  ```bash
  brew install cocoapods
  ```

### 4. Herramientas para Android
- Instala **Android Studio** junto con:
  - **Android SDK** (API 34+ / probado con API 36)
  - **Android SDK Platform-Tools** (`adb`)
  - **Android NDK** (requerido por `scripts/build_rust_android.sh` para compilar `libshar_ing_core.so`)
- Verifica el entorno completo:
  ```bash
  flutter doctor -v
  rustc --version
  cargo --version
  ```

---

## Arquitectura del monorepo

```text
shar-ing/
├── apps/
│   └── shar-ing/                 # Aplicación Flutter (Android y macOS)
│       ├── android/              # Manifiesto, MainActivity.kt (Storage/MediaScanner/Share/MulticastLock)
│       ├── macos/                # MainFlutterWindow.swift (Vibrancy/Drag&Drop/Share/Thumbnails), Entitlements
│       └── lib/
│           ├── app.dart
│           ├── main.dart
│           ├── core/
│           │   ├── bridge/       # Bindings flutter_rust_bridge y SharingController
│           │   ├── l10n/         # Internacionalización ES/EN (AppStrings)
│           │   ├── storage/      # SQLite (HistoryDatabase), FileOpenerService, AndroidStorageService
│           │   └── theme/        # Tema adaptativo (Material 3 Android / Finder Liquid Glass macOS)
│           ├── features/
│           │   ├── discovery/    # Descubrimiento mDNS y emparejamiento
│           │   ├── home/         # Navegación adaptativa macOS / Android
│           │   ├── media_gallery/# Selección de archivos, menú flotante y progreso por archivo
│           │   ├── pairing/      # Diálogo de verificación SAS de 6 dígitos
│           │   ├── settings/     # Tema, idioma, nombre, auto-aceptar, carpeta destino y emparejados
│           │   └── transfer/     # Transferencias activas, historial visual SQLite y confirmación entrante
│           └── shared/           # FilePreviewWidget y VideoThumbnailWidget
├── rust/                         # Motor de red y seguridad (crate `shar_ing_core`)
│   └── src/
│       ├── api.rs                # API pública expuesta vía flutter_rust_bridge
│       ├── discovery.rs          # Anuncio, exploración y re-escaneo mDNS
│       ├── error.rs              # Errores tipados y recuperables
│       ├── protocol.rs           # Protocolo de control acotado y clasificación de archivos
│       ├── security.rs           # Identidad X.509, TLS con pinning, SAS 6 dígitos y SHA-256
│       ├── transfer.rs           # Streaming por bloques (256 KiB), .part atómico y cancelación
│       └── transport.rs          # Sesiones TLS TCP, auto-aceptar, unpair bidireccional y eventos
├── scripts/
│   ├── build_rust_android.sh     # Compila `libshar_ing_core.so` (arm64-v8a y x86_64) para Android
│   ├── build_rust_macos.sh       # Compila `libshar_ing_core.dylib` para macOS
│   └── embed_rust_macos.sh       # Empaqueta `shar_ing_core.framework` dentro de `shar_ing.app`
└── docs/
    └── PLAN_DroidToMac.md        # Plan de desarrollo inicial
```

---

## Cómo compilar y ejecutar

### 1. Compilar el motor nativo Rust (primera vez o tras cambios en `rust/`)
```bash
# Para Android (genera apps/shar-ing/android/app/src/main/jniLibs/*/libshar_ing_core.so)
./scripts/build_rust_android.sh

# Para macOS (genera rust/target/release/libshar_ing_core.dylib)
./scripts/build_rust_macos.sh
```

### 2. Instalar dependencias de Flutter
```bash
cd apps/shar-ing
flutter pub get
```

### 3. Ejecutar en macOS
```bash
cd apps/shar-ing
flutter run -d macos
```
*(El script `scripts/embed_rust_macos.sh` empaqueta y firma `shar_ing_core.framework` automáticamente durante la compilación de Xcode).*

### 4. Ejecutar o generar APK para Android
```bash
cd apps/shar-ing

# Ejecutar en teléfono Android conectado por USB o emulador
flutter run

# O generar APK instalable (debug / release)
flutter build apk --debug
# flutter build apk --release
```
El APK generado queda en `apps/shar-ing/build/app/outputs/flutter-apk/`.

### 5. Generar app compilada para macOS
```bash
cd apps/shar-ing
flutter build macos --debug
# flutter build macos --release
```
El bundle `.app` queda en `apps/shar-ing/build/macos/Build/Products/`.

### 6. Pruebas y análisis estático
```bash
# Pruebas unitarias y de integración Rust (TLS, SAS, SHA-256, auto-accept, unpair)
cd rust && cargo test

# Análisis estático y pruebas de Flutter
cd apps/shar-ing && flutter analyze && flutter test
```

### 7. Regenerar bindings (solo si editas `rust/src/api.rs`)
```bash
cd apps/shar-ing
flutter_rust_bridge_codegen generate
```

---

## Permisos requeridos

### Android (`apps/shar-ing/android/app/src/main/AndroidManifest.xml`)
- `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`: descubrimiento mDNS y transferencia TLS en red local.
- `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`, `READ_EXTERNAL_STORAGE` (≤ SDK 32): lectura de archivos originales.
- `MANAGE_EXTERNAL_STORAGE` (Android 11+) y `WRITE_EXTERNAL_STORAGE` (≤ SDK 29): permite guardar archivos recibidos en carpetas públicas como `DCIM/Camera` o `Download/SHAR-ING`.

### macOS (`apps/shar-ing/macos/Runner/`)
- `com.apple.security.network.server` y `com.apple.security.network.client`: servidor y cliente TLS/mDNS local.
- `com.apple.security.files.user-selected.read-write` y `com.apple.security.files.downloads.read-write`: selección de archivos, arrastrar/soltar y escritura en `~/Downloads/SHAR-ING` o carpeta elegida.
- `NSLocalNetworkUsageDescription` y `NSBonjourServices` (`_sharing._tcp`) en `Info.plist`.

> **Nota sobre redes Wi-Fi:** algunos routers con red de invitados (*AP Isolation*) bloquean el tráfico multicast mDNS o la comunicación directa entre dispositivos. Asegúrate de que ambos equipos estén en la misma red Wi-Fi local sin aislamiento de clientes.
