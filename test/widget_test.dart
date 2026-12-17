import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:metaboom/services/metadata_service.dart';
import 'package:metaboom/widgets/terminal_result.dart';

void main() {
  group('MetadataService human-readable formatting & dates', () {
    test('formats dates as Month D YYYY and humanizes photo metadata', () {
      final normalized = MetadataService.normalizeDictionary({
        'type': 'Photo',
        'file_name': 'fox.jpg',
        'file_size_bytes': 2097152,
        'width': 4000,
        'height': 3000,
        'date_time_original': '2034:11:04 18:22:05',
        'make': 'Google',
        'exposure_time': '0.008',
        'f_number': '1.8',
        'orientation': '6',
        'flash': '16',
        'gps_latitude': 37.774929,
        'gps_longitude': -122.419418,
        'xmp_gcamera_hdr': 'HDR+ Enhanced',
      });

      expect(normalized['File Size'], '2.00 MB');
      expect(normalized['Resolution'], '4000 x 3000 (12.0 MP)');
      expect(normalized['Captured Date'], 'November 4 2034');
      expect(normalized['Shutter Speed'], '1/125 sec');
      expect(normalized['Aperture'], 'f/1.8');
      expect(normalized['Orientation'], 'Rotated 90 deg CW');
      expect(normalized['Flash'], 'Did Not Fire, Suppressed');
      expect(normalized['GPS Location'], '37.77493 N, 122.41942 W');
      expect(normalized['Gcamera Hdr'], 'HDR+ Enhanced');
    });

    test('formats video duration, bitrate, codecs and compact dates', () {
      final normalized = MetadataService.normalizeDictionary({
        'type': 'Video',
        'duration_ms': '65420',
        'creation_date': '20341104T120000.000Z',
        'bitrate_bps': 14500000,
        'video_codec': 'video/hevc',
        'audio_channels': '2',
      });

      expect(normalized['Duration'], '1 min 5 sec');
      expect(normalized['Captured Date'], 'November 4 2034');
      expect(normalized['Bitrate'], '14.5 Mbps');
      expect(normalized['Video Codec'], 'H.265 (HEVC)');
      expect(normalized['Audio Channels'], 'Stereo (2)');
    });
  });

  group('TerminalResult rendering', () {
    testWidgets('uses white SpaceGrotesk font on black background', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: Brightness.dark,
            fontFamily: 'SpaceGrotesk',
          ),
          home: Scaffold(
            body: TerminalResult(
              fullText: 'TYPE: PHOTO\nCAPTURED DATE: November 4 2034',
              entryCount: 2,
              onCopy: null,
              onClose: () {},
              copied: false,
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('2 FIELDS'), findsOneWidget);

      final selectable = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(selectable.style?.fontFamily, 'SpaceGrotesk');
      expect(selectable.style?.color, Colors.white);
      expect(selectable.style?.fontSize, 16);
      expect(selectable.data, contains('TYPE: PHOTO'));
    });
  });
}
