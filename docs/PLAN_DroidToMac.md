# DroidToMac --- Plan de desarrollo

**Versión:** 0.2\
**Fecha:** 30 de diciembre de 2026\
**Estado:** Plan inicial actualizado\
**Alcance del MVP:** únicamente fotos y vídeos

## 1. Visión del producto

DroidToMac será una aplicación para transferir fotografías y vídeos
entre un teléfono Android y un MacBook mediante una red local, sin
cuentas, suscripciones, almacenamiento en la nube ni servidores de
terceros.

El objetivo del MVP es permitir que ambos dispositivos se encuentren, se
emparejen de forma segura y transfieran archivos multimedia originales
de manera fiable, sin conversiones ni compresión automáticas.

### Principios

-   **Local primero:** los archivos viajan directamente entre los
    dispositivos.
-   **Sin pagos recurrentes:** no depender de servicios alojados de
    terceros.
-   **Privacidad:** cifrado en tránsito y aceptación explícita de cada
    transferencia.
-   **Calidad original:** no recomprimir, redimensionar ni convertir
    archivos automáticamente.
-   **Fiabilidad:** progreso, cancelación, errores claros y comprobación
    de integridad.

## 2. Alcance del producto

### Incluido en el MVP

-   Aplicación Flutter para Android y macOS.
-   Descubrimiento de dispositivos en la misma red local mediante
    mDNS/DNS-SD.
-   Emparejamiento explícito entre dispositivos.
-   Envío y recepción de fotos y vídeos en ambas direcciones.
-   Selección individual y múltiple de elementos multimedia.
-   Vista de galería y miniaturas cuando el sistema permita generarlas.
-   Barra de progreso, velocidad aproximada y tamaño transferido.
-   Cancelación de transferencias.
-   Selección de carpeta de destino en macOS.
-   Confirmación antes de aceptar transferencias entrantes.
-   Verificación de integridad mediante SHA-256.
-   Preservación de los bytes originales, sin compresión ni conversión.
-   Gestión de errores de conexión y transferencias interrumpidas.

### Formatos

Se admitirán los formatos multimedia que las APIs y plataformas puedan
seleccionar y leer como fotos o vídeos. Como referencia inicial:

  Tipo     Formatos habituales
  -------- ----------------------------
  Fotos    JPEG, PNG, HEIC/HEIF, WebP
  Vídeos   MP4, MOV, M4V

La lista definitiva se validará en Android y macOS. La extensión o el
MIME type no serán la única fuente para determinar el contenido: se
conservarán los bytes originales y se validarán los metadatos
disponibles.

### Fuera del alcance del MVP

-   PDF, documentos, hojas de cálculo y archivos comprimidos.
-   Música y archivos de audio independientes.
-   Transferencia genérica de cualquier tipo de archivo.
-   Sincronización de carpetas.
-   Transferencia por Internet o mediante nube.
-   Cuentas de usuario.
-   Conversión, edición o compresión de fotos y vídeos.
-   Álbumes compartidos o sincronización automática de bibliotecas.

### Posibles mejoras posteriores

-   Historial de transferencias.
-   Reanudación de transferencias interrumpidas.
-   Cola de transferencias.
-   Filtros por fecha, tipo de medio y álbum.
-   Selección de fotos y vídeos por lotes.
-   Opciones para conservar o excluir metadatos, siempre sin alterar los
    originales por defecto.

## 3. Arquitectura propuesta

``` text
shar-ing/
├── apps/
│   └── shar-ing/
│       ├── android/
│       ├── macos/
│       ├── lib/
│       │   ├── main.dart
│       │   ├── app.dart
│       │   ├── core/
│       │   │   ├── bridge/
│       │   │   ├── networking/
│       │   │   └── theme/
│       │   ├── features/
│       │   │   ├── home/
│       │   │   ├── discovery/
│       │   │   ├── pairing/
│       │   │   ├── media_gallery/
│       │   │   ├── transfer/
│       │   │   ├── history/
│       │   │   └── settings/
│       │   └── shared/
│       └── pubspec.yaml
├── rust/
│   ├── Cargo.toml
│   └── src/
│       ├── lib.rs
│       ├── discovery.rs
│       ├── transport.rs
│       ├── transfer.rs
│       ├── security.rs
│       ├── protocol.rs
│       └── error.rs
├── integration_tests/
├── docs/
├── README.md
└── .gitignore
```

### Responsabilidades

  -----------------------------------------------------------------------
  Capa o módulo                       Responsabilidad
  ----------------------------------- -----------------------------------
  Flutter                             Interfaz, selección de fotos y
                                      vídeos, miniaturas, permisos y
                                      experiencia de usuario

  flutter_rust_bridge                 Interfaz entre Dart y Rust

  `discovery.rs`                      Publicar y descubrir dispositivos
                                      mediante mDNS

  `transport.rs`                      Conexiones de red y gestión de
                                      sesiones

  `protocol.rs`                       Mensajes y estructuras del
                                      protocolo

  `transfer.rs`                       Envío, recepción, progreso y
                                      cancelación de medios

  `security.rs`                       Emparejamiento, autenticación y
                                      cifrado

  `error.rs`                          Errores tipados y mensajes
                                      recuperables
  -----------------------------------------------------------------------

La selección multimedia y el acceso a bibliotecas deben utilizar las
APIs nativas apropiadas. Rust recibirá referencias o flujos de bytes
autorizados por la aplicación, no rutas privadas asumidas o inventadas.

## 4. Tecnologías

  Área                       Tecnología propuesta
  -------------------------- ----------------------
  UI                         Flutter / Dart
  Motor de red               Rust
  Integración                flutter_rust_bridge
  Descubrimiento             mDNS / DNS-SD
  Transporte inicial         TCP
  Cifrado                    TLS
  Serialización de control   JSON
  Identificadores            UUID
  Integridad                 SHA-256
  Pruebas Dart               `flutter_test`
  Pruebas Rust               `cargo test`

Las versiones concretas de dependencias se fijarán y probarán al crear
el proyecto. No se debe asumir que una versión de crate o plugin es
compatible con todas las plataformas sin verificarlo.

## 5. Diseño de comunicación

### Flujo de conexión

1.  Cada dispositivo inicia DroidToMac.
2.  Cada dispositivo anuncia un servicio DroidToMac en la red local.
3.  Los dispositivos descubren los anuncios mDNS.
4.  El usuario selecciona el dispositivo de destino.
5.  Se realiza un emparejamiento explícito, por ejemplo mediante código
    de verificación.
6.  Se establece una conexión cifrada.
7.  El emisor selecciona fotos y/o vídeos.
8.  El receptor acepta o rechaza la oferta.
9.  Se transfieren los bytes originales y se verifica su integridad.
10. Ambos dispositivos muestran el resultado.

### Protocolo inicial

Separar los mensajes de control del flujo de bytes multimedia. Definir
una cabecera con longitud limitada y validar todos los campos antes de
reservar memoria o crear archivos.

Mensajes de control previstos:

-   `Hello`
-   `DeviceInfo`
-   `PairingRequest`
-   `PairingConfirm`
-   `MediaTransferOffer`
-   `TransferAccept`
-   `TransferReject`
-   `TransferProgress`
-   `TransferComplete`
-   `TransferCancel`
-   `Error`

Cada oferta debe incluir un identificador, nombre visible, tamaño, tipo
MIME opcional y metadatos multimedia disponibles. El nombre nunca debe
utilizarse sin validación como ruta de destino.

## 6. Seguridad y privacidad

Requisitos obligatorios antes de considerar el MVP listo:

-   Cifrar todas las transferencias con TLS.
-   Verificar la identidad del dispositivo emparejado; no aceptar
    certificados de forma ciega.
-   Mostrar una confirmación clara en el dispositivo receptor.
-   No aceptar transferencias automáticamente por defecto.
-   Limitar el tamaño de mensajes de control y validar entradas.
-   Prevenir path traversal y nombres de archivo maliciosos.
-   Evitar sobrescribir archivos sin confirmación.
-   Escribir primero en un archivo temporal y moverlo al destino tras
    verificar la integridad.
-   Calcular SHA-256 y comparar el resultado al terminar.
-   No registrar contenido multimedia ni datos sensibles.
-   Permitir cancelar una transferencia y limpiar archivos temporales.
-   No modificar los archivos originales.
-   Documentar los permisos de red y biblioteca multimedia requeridos en
    Android y macOS.

## 7. Plan de trabajo por fases

### Fase 0 --- Preparación del entorno

**Tareas** - Instalar y verificar Flutter, Dart, Rust, Cargo, Xcode y
Android SDK. - Crear el repositorio y la estructura inicial. - Crear las
aplicaciones Flutter para Android y macOS. - Crear el crate Rust. -
Configurar formato, análisis estático y pruebas.

**Criterio de salida:** ambas plataformas compilan y el crate Rust pasa
`cargo test`.

### Fase 1 --- Integración Flutter/Rust

**Tareas** - Añadir y configurar `flutter_rust_bridge`. - Definir la API
pública del motor. - Generar bindings Dart. - Exponer funciones de
versión y estado del motor. - Probar llamadas Dart → Rust en Android y
macOS.

**Criterio de salida:** ambas aplicaciones llaman al motor Rust y
muestran su versión sin bloquear la interfaz.

### Fase 2 --- Acceso a fotos y vídeos

**Tareas** - Integrar el selector multimedia apropiado en Android. -
Integrar el selector de archivos multimedia en macOS. - Solicitar
únicamente los permisos necesarios. - Obtener nombre, tamaño, MIME type
y metadatos disponibles. - Implementar miniaturas sin alterar los
originales. - Manejar elementos en la nube o no disponibles localmente,
si las APIs los presentan.

**Criterio de salida:** el usuario puede seleccionar fotos y vídeos en
ambas plataformas y la aplicación puede leerlos mediante APIs
autorizadas.

### Fase 3 --- Descubrimiento local

**Tareas** - Implementar publicación y exploración mDNS. - Definir el
tipo de servicio y metadatos anunciados. - Mostrar dispositivos
encontrados en Flutter. - Gestionar permisos, redes no disponibles y
desaparición de dispositivos. - Probar entre un Android físico y un
MacBook.

**Criterio de salida:** los dos dispositivos se descubren en una misma
red Wi-Fi sin introducir manualmente una IP.

### Fase 4 --- Emparejamiento y canal seguro

**Tareas** - Definir identidad de dispositivo. - Implementar
emparejamiento con verificación visible para ambos usuarios. -
Configurar TLS y validación de identidad. - Gestionar rechazo,
expiración y repetición de emparejamiento. - Probar conexiones no
autorizadas.

**Criterio de salida:** solo dispositivos emparejados pueden abrir una
sesión de transferencia autenticada.

### Fase 5 --- Transferencia multimedia

**Tareas** - Implementar ofertas y aceptación de fotos y vídeos. -
Transferir datos por bloques con memoria acotada. - Mantener intactos
los bytes originales. - Mostrar progreso y velocidad. - Implementar
cancelación y limpieza. - Validar nombres y rutas de destino. -
Verificar SHA-256. - Manejar desconexiones y falta de espacio. - Evitar
conversiones y compresión automáticas.

**Criterio de salida:** enviar fotos y vídeos Android ↔ Mac, incluidos
archivos grandes, sin cargar el archivo completo en memoria y con
integridad verificada.

### Fase 6 --- Experiencia de usuario

**Tareas** - Completar pantalla de inicio y dispositivos. - Crear vistas
de fotos y vídeos. - Añadir selección múltiple. - Añadir vista previa y
miniaturas. - Añadir confirmación de recepción. - Añadir estados de
transferencia y mensajes de error. - Implementar historial local. -
Añadir ajustes de nombre y carpeta de destino.

**Criterio de salida:** una persona puede transferir fotos y vídeos sin
usar herramientas de desarrollo ni introducir comandos.

### Fase 7 --- Pruebas y estabilización

**Tareas** - Pruebas unitarias de protocolo y validación. - Pruebas de
integración del motor Rust. - Pruebas en Android físico y macOS. -
Probar JPEG, PNG, HEIC/HEIF, WebP, MP4 y MOV según soporte de
plataforma. - Probar archivos pequeños y vídeos grandes. - Comparar
SHA-256 antes y después de transferir. - Probar Wi-Fi inestable,
desconexión y cancelación. - Revisar consumo de memoria, CPU y
batería. - Revisar permisos y comportamiento del firewall. - Auditar
dependencias y configuración TLS.

**Criterio de salida:** no quedan fallos críticos conocidos y se cumplen
los criterios de aceptación del MVP.

## 8. Pruebas de aceptación del MVP

-   [ ] Android detecta el MacBook en la misma red local.
-   [ ] MacBook detecta el Android en la misma red local.
-   [ ] El usuario puede emparejar los dispositivos de forma explícita.
-   [ ] Se pueden seleccionar fotos en Android y macOS.
-   [ ] Se pueden seleccionar vídeos en Android y macOS.
-   [ ] Se pueden enviar fotos Android → Mac.
-   [ ] Se pueden enviar vídeos Android → Mac.
-   [ ] Se pueden enviar fotos Mac → Android.
-   [ ] Se pueden enviar vídeos Mac → Android.
-   [ ] Se pueden seleccionar varios elementos multimedia.
-   [ ] El receptor debe aceptar la transferencia.
-   [ ] Se muestra el progreso de cada transferencia.
-   [ ] Se puede cancelar una transferencia.
-   [ ] La integridad SHA-256 se verifica al finalizar.
-   [ ] Los bytes originales se conservan sin compresión ni conversión.
-   [ ] Los archivos se guardan en el destino elegido.
-   [ ] Una desconexión se gestiona sin bloquear la aplicación.
-   [ ] No se necesita una cuenta ni un servicio en la nube.
-   [ ] Los documentos y otros archivos no multimedia no se ofrecen como
    contenido transferible en el MVP.

## 9. Riesgos y decisiones técnicas pendientes

  -----------------------------------------------------------------------
  Riesgo o decisión                   Acción
  ----------------------------------- -----------------------------------
  Permisos de red en macOS            Configurar y probar permisos de red
                                      local y firewall

  Acceso a biblioteca en Android      Evaluar Photo Picker y permisos
                                      según la versión Android objetivo

  Acceso multimedia en macOS          Usar APIs nativas y permisos del
                                      sistema

  Elementos multimedia en la nube     Definir cómo informar que el
                                      original aún no está disponible
                                      localmente

  TLS entre dispositivos              Definir emparejamiento y validación
                                      de identidad antes de transferir

  Vídeos grandes                      Usar streaming por bloques y
                                      límites de memoria

  Metadatos EXIF y fechas             Conservar los bytes originales;
                                      documentar metadatos expuestos por
                                      cada API

  Red Wi-Fi de invitados              Documentar que algunos routers
                                      aíslan clientes

  Compatibilidad de crates            Fijar versiones y probar
                                      compilación en ambas plataformas
  -----------------------------------------------------------------------

**Nota:** "Sin Internet" significa que la transferencia puede funcionar
dentro de una red local aunque esa red no tenga salida a Internet. La
disponibilidad de mDNS y la comunicación entre clientes dependen de la
configuración del router y del sistema operativo.

## 10. Primeros pasos ejecutables

Desde una terminal en el MacBook:

``` bash
mkdir droid_to_mac
cd droid_to_mac

flutter create --platforms=android,macos apps/droid_to_mac

mkdir rust
cd rust
cargo init --lib
```

Después:

``` bash
flutter doctor -v
rustc --version
cargo --version
xcodebuild -version
```

A continuación, configurar `flutter_rust_bridge`, generar los bindings y
verificar una llamada simple desde Flutter al motor Rust antes de
implementar la red.

## 11. Definición de terminado

Una funcionalidad se considera terminada cuando:

1.  Está implementada en las plataformas objetivo.
2.  Tiene pruebas relevantes.
3.  Maneja errores y cancelaciones.
4.  No expone datos sensibles.
5.  Está documentada.
6.  Ha sido probada en dispositivos reales cuando depende de hardware o
    red.

## 12. Orden inmediato de implementación

1.  Preparar el entorno y crear el monorepo.
2.  Compilar Flutter en Android y macOS.
3.  Compilar el crate Rust.
4.  Integrar Flutter con Rust.
5.  Implementar una llamada de prueba.
6.  Implementar selección multimedia en ambas plataformas.
7.  Implementar descubrimiento mDNS.
8.  Probar el descubrimiento entre dispositivos reales.

------------------------------------------------------------------------

**Meta del primer hito:** ejecutar DroidToMac en un Android y un
MacBook, conectar Flutter con Rust y conseguir que ambos dispositivos se
descubran en la red local.

**Meta del MVP:** transferir fotos y vídeos originales entre Android y
macOS de forma bidireccional, segura y sin servicios de terceros.
