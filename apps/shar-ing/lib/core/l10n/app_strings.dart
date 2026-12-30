import 'package:material_ui/material_ui.dart';

/// Clean, user-friendly i18n strings (Spanish & English) without technical jargon.
class AppStrings {
  const AppStrings(this.locale);

  final Locale locale;

  bool get isSpanish => locale.languageCode.toLowerCase().startsWith('es');

  static AppStrings of(BuildContext context) {
    final loc = Localizations.maybeLocaleOf(context) ?? const Locale('es');
    return AppStrings(loc);
  }

  String _t(String es, String en) => isSpanish ? es : en;

  // Navigation & sections
  String get favorites => _t('Favoritos', 'Favorites');
  String get devices => _t('Dispositivos', 'Devices');
  String get files => _t('Archivos', 'Files');
  String get photosAndVideos => _t('Fotos y vídeos', 'Photos & videos');
  String get anyFile => _t('Cualquier archivo', 'Any file');
  String get documents => _t('Documentos', 'Documents');
  String get audio => _t('Audio', 'Audio');
  String get screenMirror => _t('Pantalla', 'Screen');
  String get transfers => _t('Transferencias', 'Transfers');
  String get settings => _t('Ajustes', 'Settings');
  String get localNetwork => _t('Red local', 'Local network');
  String get encrypted => _t('Cifrado', 'Encrypted');
  String get active => _t('Activo', 'Active');
  String get starting => _t('Iniciando...', 'Starting...');

  // Discovery
  String get visibleOnLocalNetwork =>
      _t('Visible en tu red Wi-Fi', 'Visible on your Wi-Fi network');
  String get startingConnection =>
      _t('Iniciando conexión local...', 'Starting local connection...');
  String get securityCode => _t('Código de seguridad', 'Security code');
  String get nearbyDevices => _t('Dispositivos cercanos', 'Nearby devices');
  String get searchNearbyTooltip =>
      _t('Buscar dispositivos en Wi-Fi', 'Search devices on Wi-Fi');
  String get searchingWifi =>
      _t('Buscando en Wi-Fi...', 'Searching on Wi-Fi...');
  String get searchingDevicesTitle => _t(
        'Buscando dispositivos SHAR-ING en tu Wi-Fi...',
        'Searching for SHAR-ING devices on your Wi-Fi...',
      );
  String get searchingDevicesBody => _t(
        'Abre SHAR-ING en tu Android y MacBook conectados a la misma red Wi-Fi. No se requiere Internet ni cuenta.',
        'Open SHAR-ING on your Android and MacBook on the same Wi-Fi network. No Internet or account required.',
      );
  String get pairedSecure =>
      _t('Emparejado · Conexión segura', 'Paired · Secure connection');
  String get notPaired => _t('Sin emparejar', 'Not paired');
  String get send => _t('Enviar', 'Send');
  String get sending => _t('Enviando...', 'Sending...');
  String get pair => _t('Emparejar', 'Pair');
  String get refresh => _t('Actualizar', 'Refresh');
  String get retry => _t('Reintentar', 'Retry');
  String get connectionUnavailable => _t(
        'Servicio de conexión no disponible',
        'Connection service unavailable',
      );

  // Media gallery & drop
  String get photosOnly => _t('Solo fotos', 'Photos only');
  String get videosOnly => _t('Solo vídeos', 'Videos only');
  String get clear => _t('Limpiar', 'Clear');
  String selectedSummary(int count, String size) => _t(
        '$count seleccionado(s) · $size (calidad original)',
        '$count selected · $size (original quality)',
      );
  String get dropOrSelectMac => _t(
        'Selecciona o arrastra y suelta cualquier archivo aquí',
        'Select or drag and drop any files here',
      );
  String get selectOriginalsMobile => _t(
        'Selecciona fotos, vídeos, documentos, audio o cualquier archivo',
        'Select photos, videos, documents, audio, or any file',
      );
  String get supportedFormatsHint => _t(
        'Imágenes, vídeos, PDF, documentos, audio, ZIP y cualquier otro archivo.\nSe transfieren en calidad original sin compresión.',
        'Images, videos, PDFs, documents, audio, ZIPs, and any other file.\nTransferred in original quality without compression.',
      );
  String get destinationDevice =>
      _t('Dispositivo destino', 'Destination device');
  String get pairedOfflineHint => _t(
        'Dispositivo emparejado no detectado aún en la red. Abre SHAR-ING en el otro dispositivo y pulsa Actualizar.',
        'Paired device not found on the network yet. Open SHAR-ING on the other device and tap Refresh.',
      );
  String get pairFirstHint => _t(
        'Empareja un dispositivo cercano en la pestaña Dispositivos para enviar.',
        'Pair a nearby device in the Devices tab to send.',
      );
  String get photoBadge => _t('FOTO', 'PHOTO');
  String get videoBadge => _t('VÍDEO', 'VIDEO');
  String get queued => _t('En cola...', 'Queued...');
  String get verifyingFile =>
      _t('Verificando archivo...', 'Verifying file...');
  String get dropOverlayTitle => _t(
        'Suelta tus archivos aquí',
        'Drop your files here',
      );
  String get dropOverlaySubtitle => _t(
        'Fotos, vídeos, documentos, audio o cualquier archivo en calidad original',
        'Photos, videos, documents, audio, or any file in original quality',
      );

  // Transfers & history
  String get activeTransfers =>
      _t('Transferencias activas', 'Active transfers');
  String get noActiveTransfers =>
      _t('No hay transferencias en curso.', 'No active transfers.');
  String get receiving => _t('Recibiendo...', 'Receiving...');
  String get cancel => _t('Cancelar', 'Cancel');
  String get history => _t('Historial', 'History');
  String allCount(int count) => _t('Todos ($count)', 'All ($count)');
  String get sentFilter => _t('Enviados', 'Sent');
  String get receivedFilter => _t('Recibidos', 'Received');
  String get noHistoryYet => _t(
        'Aún no se han completado transferencias en este dispositivo.',
        'No transfers have been completed on this device yet.',
      );
  String get noHistoryForFilter => _t(
        'No hay transferencias para este filtro.',
        'No transfers match this filter.',
      );
  String receivedFrom(String peer) =>
      _t('Recibido de $peer', 'Received from $peer');
  String sentTo(String peer) => _t('Enviado a $peer', 'Sent to $peer');
  String get transferFailedOrCancelled => _t(
        'Transferencia fallida o cancelada',
        'Transfer failed or cancelled',
      );
  String filesCountSummary(int count, String size, String date) =>
      _t('$count archivo(s) · $size · $date', '$count file(s) · $size · $date');
  String get integrityVerified =>
      _t('Archivo verificado', 'File integrity verified');
  String get removeFromHistory =>
      _t('Eliminar del historial', 'Remove from history');
  String folderLabel(String path) => _t('Carpeta: $path', 'Folder: $path');
  String get movedOrDeleted =>
      _t('Movido o eliminado', 'Moved or deleted');
  String get open => _t('Abrir', 'Open');
  String get shareTooltip =>
      _t('Compartir (WhatsApp, etc.)', 'Share (WhatsApp, etc.)');
  String get showInFinder => _t('Mostrar en Finder', 'Show in Finder');
  String get locateFile => _t('Ubicar...', 'Locate...');

  // Pairing & incoming offer dialogs
  String get pairingRequestTitle =>
      _t('Solicitud de emparejamiento', 'Pairing request');
  String get pairingDeviceTitle =>
      _t('Emparejando dispositivo', 'Pairing device');
  String pairingIncomingBody(String peer) => _t(
        '$peer quiere emparejarse con este dispositivo. Comprueba que este código coincide en ambas pantallas:',
        '$peer wants to pair with this device. Verify that this code matches on both screens:',
      );
  String pairingOutgoingBody(String peer) => _t(
        'Comprueba que este código coincide en $peer y acepta en el otro dispositivo:',
        'Verify that this code matches on $peer and accept on the other device:',
      );
  String get pairingEncryptedHint => _t(
        'Conexión cifrada de extremo a extremo en tu red local.',
        'End-to-end encrypted connection on your local network.',
      );
  String get confirmPairTitle => _t('¿Emparejar dispositivo?', 'Pair device?');
  String confirmPairBody(String name) => _t(
        'Se enviará una solicitud de emparejamiento a $name. Ambos dispositivos mostrarán un código de 6 dígitos para confirmar.',
        'A pairing request will be sent to $name. Both devices will show a 6-digit code to confirm.',
      );
  String get confirmUnpairTitle =>
      _t('¿Desemparejar dispositivo?', 'Unpair device?');
  String confirmUnpairBody(String name) => _t(
        '¿Seguro que quieres desemparejar $name? Tendrás que volver a emparejar ambos dispositivos para transferir archivos.',
        'Are you sure you want to unpair $name? You will need to pair both devices again to transfer files.',
      );
  String get reject => _t('Rechazar', 'Reject');
  String get confirm => _t('Confirmar', 'Confirm');
  String get close => _t('Cerrar', 'Close');
  String get incomingTransferTitle =>
      _t('Transferencia entrante', 'Incoming transfer');
  String incomingTransferBody(String peer, int count, String size) => _t(
        '$peer quiere enviarte $count elemento(s) ($size):',
        '$peer wants to send you $count item(s) ($size):',
      );
  String photosCountChip(int count) => _t('$count foto(s)', '$count photo(s)');
  String videosCountChip(int count) => _t('$count vídeo(s)', '$count video(s)');
  String get incomingTransferNote => _t(
        'Los archivos originales se guardarán sin compresión y verificados automáticamente.',
        'Original files will be saved without compression and automatically verified.',
      );
  String get acceptAndReceive => _t('Aceptar y recibir', 'Accept & receive');

  // Settings
  String get deviceIdentity =>
      _t('Nombre del dispositivo', 'Device name');
  String get visibleNameLabel =>
      _t('Nombre visible en la red local', 'Visible name on local network');
  String get save => _t('Guardar', 'Save');
  String get appearanceAndLanguage =>
      _t('Apariencia e idioma', 'Appearance & language');
  String get theme => _t('Tema', 'Theme');
  String get themeSystem => _t('Sistema', 'System');
  String get themeLight => _t('Claro', 'Light');
  String get themeDark => _t('Oscuro', 'Dark');
  String get language => _t('Idioma', 'Language');
  String get languageSystem => _t('Sistema', 'System');
  String get receivingFiles => _t('Recepción de archivos', 'Receiving files');
  String get autoAcceptTitle => _t(
        'Aceptar transferencias automáticamente',
        'Auto-accept transfers',
      );
  String get autoAcceptSubtitle => _t(
        'Recibe fotos y vídeos de dispositivos ya emparejados sin pedir confirmación cada vez.',
        'Receive photos and videos from already paired devices without asking each time.',
      );
  String get destinationFolder =>
      _t('Carpeta de destino', 'Destination folder');
  String get externalStorageActive => _t(
        'Acceso a almacenamiento externo activo',
        'External storage access active',
      );
  String get externalStorageRequired => _t(
        'Permiso de almacenamiento externo requerido',
        'External storage permission required',
      );
  String get externalStorageActiveDesc => _t(
        'Puedes guardar archivos directamente en DCIM/Camera, Pictures o cualquier carpeta.',
        'You can save files directly into DCIM/Camera, Pictures, or any folder.',
      );
  String get externalStorageRequiredDesc => _t(
        'Actívalo para guardar fotos y vídeos en carpetas públicas como DCIM/Camera sin error de permisos.',
        'Enable it to save photos and videos in public folders like DCIM/Camera without permission errors.',
      );
  String get enable => _t('Activar', 'Enable');
  String get saveReceivedIn => _t(
        'Guardar fotos y vídeos recibidos en',
        'Save received photos and videos in',
      );
  String get defaultFolder => _t('Predeterminada', 'Default');
  String get change => _t('Cambiar', 'Change');
  String pairedDevicesTitle(int count) =>
      _t('Dispositivos emparejados ($count)', 'Paired devices ($count)');
  String get noPairedDevices => _t(
        'Ningún dispositivo emparejado todavía.',
        'No paired devices yet.',
      );
  String get unpair => _t('Desemparejar', 'Unpair');
  String get privacyTitle =>
      _t('Privacidad y seguridad', 'Privacy & security');
  String get connectScreen => _t('Ver pantalla', 'Connect screen');
  String get disconnectScreen => _t('Detener', 'Disconnect');
  String get popOutWindow => _t('Ventana flotante', 'Pop out');
  String get dockBackWindow => _t('Volver a integrar', 'Dock back');
  String get floatingWindowActiveTitle => _t(
        'Pantalla abierta en ventana independiente',
        'Screen open in independent window',
      );
  String get floatingWindowActiveBody => _t(
        'Puedes mover, redimensionar o fijar la ventana del móvil encima de otras apps. Ciérrala o pulsa "Volver a integrar" para verla aquí.',
        'You can move, resize, or pin the phone window above other apps. Close it or click "Dock back" to view it here.',
      );
  String get connectingScreen =>
      _t('Esperando permiso en Android...', 'Waiting for permission on Android...');
  String get screenMirrorEmptyTitle => _t(
        'Visualiza y controla tu Android desde el Mac',
        'View and control your Android from your Mac',
      );
  String get screenMirrorEmptyBody => _t(
        'Selecciona tu teléfono emparejado y pulsa "Ver pantalla". Podrás hacer clic, deslizar, hacer scroll y usar los botones de navegación sin cables ni ADB.',
        'Select your paired phone and click "Connect screen". You can tap, swipe, scroll, and use navigation buttons wirelessly without ADB.',
      );
  String get backAction => _t('Atrás', 'Back');
  String get homeAction => _t('Inicio', 'Home');
  String get recentsAction => _t('Recientes', 'Recents');
  String get notificationsAction => _t('Notificaciones', 'Notifications');
  String get lockAction => _t('Bloquear', 'Lock');
  String get enableAudioAction =>
      _t('Recibir audio del teléfono', 'Receive phone audio');
  String get muteAudioAction => _t('Silenciar audio', 'Mute audio');
  String get audioConfirmTitle =>
      _t('¿Recibir audio del teléfono?', 'Receive phone audio?');
  String audioConfirmBody(String peer) => _t(
        'El audio multimedia de $peer (videos, música y apps) se reproducirá en tu Mac. Si es la primera vez, Android puede pedir permiso de audio.',
        'Media audio from $peer (videos, music, and apps) will play on your Mac. If this is the first time, Android may ask for audio permission.',
      );
  String get enableAudioButton => _t('Activar audio', 'Enable audio');
  String get dimPhoneScreenAction =>
      _t('Atenuar pantalla física del teléfono', 'Dim physical phone screen');
  String get restorePhoneScreenAction =>
      _t('Restaurar brillo del teléfono', 'Restore phone brightness');
  String get mirrorModeLan => _t('Red local', 'Local network');
  String get mirrorModeAdbUsb => _t('ADB USB', 'ADB USB');
  String get mirrorModeAdbWifi => _t('ADB Wi-Fi', 'ADB Wi-Fi');
  String get adbTurnScreenOff => _t(
        'Apagar pantalla del celular (100 %)',
        'Turn off phone screen (100%)',
      );
  String get adbTurnScreenOffDesc => _t(
        'Apaga por completo el panel físico del teléfono mientras ves y controlas desde el Mac.',
        'Completely turns off the physical phone display while viewing and controlling from your Mac.',
      );
  String get adbEnableAudio => _t(
        'Recibir audio en el Mac',
        'Receive audio on Mac',
      );
  String get adbEnableAudioDesc => _t(
        'Redirige el sonido del teléfono a tu Mac y silencia el altavoz del celular.',
        'Redirects phone sound to your Mac and mutes the phone speaker.',
      );
  String get adbAlwaysOnTop => _t(
        'Ventana siempre encima',
        'Keep window always on top',
      );
  String get adbEnableWifiFromUsb =>
      _t('Activar ADB Wi-Fi', 'Enable ADB Wi-Fi');
  String get adbNoUsbDevices => _t(
        'No se detectó ningún teléfono por USB. Conecta el cable y activa Depuración USB en el teléfono.',
        'No USB phone detected. Connect the cable and enable USB Debugging on your phone.',
      );
  String get adbNoWifiDevices => _t(
        'No hay teléfonos conectados por ADB Wi-Fi todavía.',
        'No phones connected over ADB Wi-Fi yet.',
      );
  String get adbWifiConnectTitle =>
      _t('Conectar por IP (ADB Wi-Fi)', 'Connect by IP (ADB Wi-Fi)');
  String get adbWifiAddressLabel =>
      _t('Dirección IP:puerto (ej. 192.168.15.11:5555)', 'IP:port (e.g. 192.168.15.11:5555)');
  String get adbConnectButton => _t('Conectar', 'Connect');
  String get adbPairWifiToggle =>
      _t('Emparejar con código (Android 11+)', 'Pair with code (Android 11+)');
  String get adbPairQrButton => _t('Conectar con QR', 'Connect with QR');
  String get adbQrDialogTitle =>
      _t('Vincular Android con código QR', 'Pair Android with QR code');
  String get adbQrDialogHint => _t(
        'En tu Android abre Ajustes → Opciones de desarrollador → Depuración inalámbrica → Vincular dispositivo con un código QR y escanea este código.',
        'On your Android open Settings → Developer options → Wireless debugging → Pair device with QR code and scan this code.',
      );
  String get adbQrWaiting =>
      _t('Esperando escaneo desde Android...', 'Waiting for Android scan...');
  String get adbQrPairing =>
      _t('Emparejando dispositivo...', 'Pairing device...');
  String get adbQrConnecting =>
      _t('Conectando por Wi-Fi...', 'Connecting over Wi-Fi...');
  String get adbPairCodeLabel =>
      _t('Código de 6 dígitos', '6-digit code');
  String get adbPairButton => _t('Emparejar', 'Pair');
  String get adbOpenScreen =>
      _t('Abrir pantalla (60 FPS)', 'Open screen (60 FPS)');
  String get adbSessionActiveTitle => _t(
        'Pantalla abierta en modo rápido (60 FPS)',
        'Screen open in fast mode (60 FPS)',
      );
  String get adbSessionActiveBody => _t(
        'La pantalla del celular está controlada desde la ventana dedicada (atajos en ventana: ⌥+⇧+O encender pantalla física, ⌥+O apagarla).',
        'Your phone screen is running in the dedicated window (window shortcuts: ⌥+⇧+O turn physical screen on, ⌥+O turn it off).',
      );
  String get adbWakePhysicalScreen =>
      _t('Encender pantalla', 'Turn screen on');
  String get adbTurnOffPhysicalScreen =>
      _t('Apagar pantalla', 'Turn screen off');
  String get adbMissingTools => _t(
        'Falta instalar scrcpy o ADB en este Mac. Ejecuta: brew install scrcpy',
        'scrcpy or ADB is missing on this Mac. Run: brew install scrcpy',
      );
  String get adbDevModeUsbHint => _t(
        'Requiere activar el Modo desarrollador en tu Android (Ajustes → Acerca del teléfono → pulsa 7 veces en Número de compilación) y habilitar Depuración USB.',
        'Requires Developer mode on your Android (Settings → About phone → tap Build number 7 times) and enabling USB debugging.',
      );
  String get lanMirrorTempHint => _t(
        'Sesión temporal sin cables ni Modo desarrollador: se detiene automáticamente al bloquear el celular y solo atenúa el brillo físico. Para 60 FPS, uso con pantalla bloqueada y apagado físico al 100 %, usa ADB USB o ADB Wi-Fi.',
        'Temporary wireless session without Developer mode: ends automatically when you lock the phone and only dims physical brightness. For 60 FPS, lock-screen support, and 100% physical screen-off, use ADB USB or ADB Wi-Fi.',
      );
  String get adbDevModeWifiHint => _t(
        'Requiere activar el Modo desarrollador y Depuración inalámbrica en tu Android. Si es la primera vez sin cable, usa "Emparejar con código" (en Depuración inalámbrica → Vincular con código) y luego escribe aquí la IP y puerto principal de esa pantalla. También puedes activarlo en 1 clic desde la pestaña ADB USB.',
        'Requires Developer mode and Wireless debugging on your Android. On first wireless setup, use "Pair with code" (Wireless debugging → Pair device with pairing code), then enter the main IP:port shown on that screen here. You can also enable it in 1 click from the ADB USB tab.',
      );
  String get incomingMirrorTitle =>
      _t('Solicitud para ver pantalla', 'Screen mirror request');
  String incomingMirrorBody(String peer) => _t(
        '$peer quiere ver y controlar la pantalla de este teléfono en tiempo real. A continuación Android pedirá tu permiso para compartir pantalla.',
        '$peer wants to view and control this phone screen in real time. Android will next ask for your permission to share the screen.',
      );
  String get allow => _t('Permitir', 'Allow');
  String get remoteControlSection =>
      _t('Control remoto desde Mac', 'Remote control from Mac');
  String get accessibilityActive => _t(
        'Control táctil remoto activo',
        'Remote touch control active',
      );
  String get accessibilityRequired => _t(
        'Permiso de accesibilidad requerido para controlar',
        'Accessibility permission required for remote control',
      );
  String get accessibilityActiveDesc => _t(
        'Tu Mac puede enviar toques, desplazamientos y botones de navegación cuando compartas pantalla.',
        'Your Mac can send taps, swipes, and navigation actions while screen sharing.',
      );
  String get accessibilityRequiredDesc => _t(
        'Activa "SHAR-ING Remote Control" en Accesibilidad para poder hacer clic y deslizar desde el Mac.',
        'Enable "SHAR-ING Remote Control" in Accessibility so your Mac can tap and swipe.',
      );
  String get privacyBullets => _t(
        '• Transferencias 100% locales en tu Wi-Fi, sin nube ni cuentas.\n'
            '• Conexión cifrada con verificación explícita mediante código de 6 dígitos.\n'
            '• Confirmación manual por defecto (o automática opcional solo para dispositivos emparejados).\n'
            '• Verificación automática de integridad sin comprimir tus originales.',
        '• 100% local transfers on your Wi-Fi, no cloud and no accounts.\n'
            '• Encrypted connection with explicit 6-digit verification code.\n'
            '• Manual confirmation by default (or optional auto-accept for paired devices only).\n'
            '• Automatic integrity verification without compressing your originals.',
      );
}
