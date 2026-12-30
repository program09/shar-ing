import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shar_ing/app.dart';
import 'package:shar_ing/core/bridge/engine_models.dart';
import 'package:shar_ing/core/bridge/sharing_controller.dart';
import 'package:shar_ing/features/media_gallery/media_picker_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('MediaPickerService classifies all file types cleanly', () {
    expect(MediaPickerService.classifyFile('IMG_001.jpg'), MediaItemKind.photo);
    expect(MediaPickerService.classifyFile('IMG_002.HEIC'), MediaItemKind.photo);
    expect(MediaPickerService.classifyFile('IMG_003.webp'), MediaItemKind.photo);
    expect(MediaPickerService.classifyFile('VID_001.mp4'), MediaItemKind.video);
    expect(MediaPickerService.classifyFile('VID_002.MOV'), MediaItemKind.video);
    expect(MediaPickerService.classifyFile('song.mp3'), MediaItemKind.audio);
    expect(MediaPickerService.classifyFile('report.pdf'), MediaItemKind.document);
    expect(MediaPickerService.classifyFile('notes.docx'), MediaItemKind.document);
    expect(MediaPickerService.classifyFile('archive.zip'), MediaItemKind.archive);
    expect(MediaPickerService.classifyFile('custom.bin'), MediaItemKind.other);
  });

  test('Byte and speed formatters format human-readable strings', () {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(2048), '2.0 KB');
    expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
    expect(formatSpeed(10 * 1024 * 1024), '10.0 MB/s');
  });

  testWidgets('SHAR-ING supports theme, i18n switching, and all tabs cleanly', (
    tester,
  ) async {
    final controller = SharingController(enableNativeBridge: false);
    await controller.setLocaleCode('es');
    await tester.pumpWidget(SharingApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('SHAR-ING'), findsWidgets);
    expect(find.text('Dispositivos'), findsWidgets);
    expect(find.text('Archivos'), findsWidgets);
    expect(find.text('Transferencias'), findsWidgets);
    expect(find.text('Ajustes'), findsWidgets);

    await tester.tap(find.text('Archivos').first);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.add_circle_outline_rounded), findsOneWidget);

    // Tapping center drop zone opens the floating dropdown menu
    await tester.tap(find.byIcon(Icons.add_circle_outline_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Cualquier archivo'), findsOneWidget);
    expect(find.text('Fotos y vídeos'), findsOneWidget);
    expect(find.text('Documentos'), findsOneWidget);
    expect(find.text('Audio'), findsOneWidget);

    // Dismiss popup menu before navigating
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ajustes').first);
    await tester.pumpAndSettle();
    expect(find.text('Apariencia e idioma'), findsOneWidget);

    // Switch theme to dark
    await tester.tap(find.text('Oscuro'));
    await tester.pumpAndSettle();
    expect(controller.themeMode, ThemeMode.dark);

    // Switch language to English
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(controller.localeCode, 'en');
    expect(find.text('Appearance & language'), findsOneWidget);
  });
}
