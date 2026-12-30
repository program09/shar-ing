# SHAR-ING

Transferencia local, cifrada y sin compresión de **fotos y vídeos originales** entre Android y macOS en la misma red Wi-Fi, sin cuentas, suscripciones ni servidores en la nube.

## Arquitectura del monorepo

```text
shar-ing/
├── apps/
│   └── shar-ing/                 # Aplicación Flutter (Android y macOS)
│       ├── android/              # Manifiesto, permisos LAN/mDNS y Photo Picker
│       ├── macos/                # Entitlements, Bonjour (_sharing._tcp) y permisos
│       └── lib/
│           ├── core/
│           │   ├── bridge/       # Bindings flutter_rust_bridge y SharingController
│           │   └── theme/        # Tema Material 3 claro/oscuro
│           └── features/
│               ├── discovery/    # Descubrimiento mDNS de dispositivos cercanos
│               ├── home/         # Navegación adaptativa (Android / macOS)
│               ├── media_gallery/# Selección de fotos y vídeos sin compresión
│               ├── pairing/      # Emparejamiento explícito con código SAS de 6 dígitos
│               ├── settings/     # Nombre del dispositivo, carpeta destino y dispositivos
│               └── transfer/     # Confirmación entrante, progreso, cancelación e historial
├── rust/                         # Motor de red y seguridad (crate `shar_ing_core`)
│   └── src/
│       ├── api.rs                # Superficie pública expuesta vía flutter_rust_bridge
│       ├── discovery.rs          # Anuncio y exploración mDNS (`_sharing._tcp.local.`)
│       ├── error.rs              # Errores tipados y recuperables
│       ├── protocol.rs           # Mensajes de control acotados y validación de medios
│       ├── security.rs           # Identidad X.509, TLS con pinning, SAS 6 dígitos y SHA-256
│       ├── transfer.rs           # Streaming por bloques (256 KiB), .part atómico y cancelación
│       └── transport.rs          # Sesiones TLS TCP, confirmación explícita y eventos
├── scripts/
│   └── build_rust_android.sh     # Compilación cruzada de `libshar_ing_core.so` para Android
└── docs/
    └── PLAN_DroidToMac.md        # Plan de desarrollo y alcance del MVP
```

## Alcance del MVP

- **Solo fotos y vídeos:** `JPEG`, `PNG`, `HEIC/HEIF`, `WebP`, `MP4`, `MOV`, `M4V`. Otros archivos (PDF, documentos, audio, ZIP) se rechazan tanto en Flutter como en Rust.
- **Calidad original:** los bytes originales se transmiten por bloques de 256 KiB sin recomprimir ni convertir, y se verifican mediante **SHA-256** antes de mover el archivo `.part` temporal al destino final.
- **Seguridad y privacidad:**
  - Cifrado **TLS** en todas las conexiones.
  - Emparejamiento explícito con código de verificación **SAS de 6 dígitos** derivado de las huellas digitales de ambos certificados.
  - Pinning estricto del certificado del dispositivo emparejado; no se aceptan certificados a ciegas.
  - Confirmación manual obligatoria del receptor antes de aceptar cada transferencia.
  - Prevención de *path traversal* y sobrescritura silenciosa de archivos.

## Permisos requeridos

### Android (`apps/shar-ing/android/app/src/main/AndroidManifest.xml`)
- `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`: descubrimiento mDNS y transferencia TCP/TLS en la red local.
- `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO` (y `READ_EXTERNAL_STORAGE` hasta SDK 32): lectura de fotos y vídeos originales (en Android 13+ se usa el System Photo Picker).

### macOS (`apps/shar-ing/macos/Runner/`)
- `com.apple.security.network.server` y `com.apple.security.network.client`: servidor y cliente TLS/mDNS en la red local.
- `com.apple.security.files.user-selected.read-write`: selección de fotos/vídeos y carpeta de destino.
- `NSLocalNetworkUsageDescription` y `NSBonjourServices` (`_sharing._tcp`) en `Info.plist`.

> **Nota sobre redes Wi-Fi de invitados:** algunos routers aíslan clientes (AP Isolation) o bloquean tráfico multicast mDNS. Ambos dispositivos deben estar en una red local que permita comunicación entre clientes.

## Compilación y pruebas

### 1. Pruebas del motor Rust (unitarias e integración TLS + SHA-256)
```bash
cd rust
cargo test
```

### 2. Compilar la librería nativa Rust para Android (`arm64-v8a` y `x86_64`)
```bash
./scripts/build_rust_android.sh
```

### 3. Análisis y pruebas de Flutter
```bash
cd apps/shar-ing
flutter analyze
flutter test
```

### 4. Compilar APK de Android
```bash
cd apps/shar-ing
flutter build apk --debug
```

### 5. Compilar en macOS (requiere Xcode completo + CocoaPods)
```bash
cd apps/shar-ing
flutter build macos --debug
```
