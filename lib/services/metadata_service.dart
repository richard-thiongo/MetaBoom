import 'dart:convert';
import 'dart:io';

import 'package:exif/exif.dart';
import 'package:flutter/services.dart';

enum MediaKind { photo, video }

class MetadataResult {
  const MetadataResult({
    required this.filePath,
    required this.kind,
    required this.dictionary,
  });

  final String filePath;
  final MediaKind kind;
  final Map<String, dynamic> dictionary;

  String toTerminalText() => MetadataService.formatDictionary(dictionary);

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(dictionary);
}

class MetadataService {
  static const MethodChannel _channel = MethodChannel('com.metaboom/metadata');

  static const List<String> _months = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  Future<MetadataResult> extract({
    required String filePath,
    required MediaKind kind,
  }) async {
    final raw = <String, dynamic>{
      'type': kind == MediaKind.photo ? 'Photo' : 'Video',
    };

    try {
      final platformData = await _channel.invokeMapMethod<String, dynamic>(
        'extractMetadata',
        <String, dynamic>{
          'path': filePath,
          'kind': kind == MediaKind.photo ? 'photo' : 'video',
        },
      );
      if (platformData != null) {
        for (final entry in platformData.entries) {
          if (entry.value != null && entry.value.toString().trim().isNotEmpty) {
            raw[entry.key] = entry.value;
          }
        }
      }
    } on PlatformException {
      final file = File(filePath);
      if (await file.exists()) {
        final stat = await file.stat();
        raw['file_name'] = file.uri.pathSegments.last;
        raw['file_size_bytes'] = stat.size;
        raw['last_modified_ms'] = stat.modified.millisecondsSinceEpoch;
      }
    }

    if (kind == MediaKind.photo) {
      await _mergePhotoExtras(filePath, raw);
    }

    final normalized = normalizeDictionary(raw);
    return MetadataResult(
      filePath: filePath,
      kind: kind,
      dictionary: normalized,
    );
  }

  Future<void> _mergePhotoExtras(
    String filePath,
    Map<String, dynamic> target,
  ) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return;
      final bytes = await file.readAsBytes();

      // Merge any EXIF tags missed by platform reader (MakerNotes, sub-IFDs, etc.).
      try {
        final tags = await readExifFromBytes(bytes);
        for (final entry in tags.entries) {
          final cleanKey = entry.key
              .trim()
              .replaceAll(RegExp(r'\s+'), '_')
              .toLowerCase();
          if (cleanKey.contains('thumbnail') || cleanKey == 'jpegthumbnail') {
            continue;
          }
          final value = entry.value.printable.trim();
          if (value.isEmpty || value == '[]') continue;
          target.putIfAbsent(cleanKey, () => value);
        }
      } catch (_) {}

      // Parse PNG tEXt / iTXt / zTXt metadata chunks if file is PNG.
      if (bytes.length > 8 &&
          bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4E &&
          bytes[3] == 0x47) {
        _extractPngTextChunks(bytes, target);
      }

      // Parse JPEG COM (comment) markers if file is JPEG.
      if (bytes.length > 4 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
        _extractJpegComments(bytes, target);
      }
    } catch (_) {
      // Ignore extra parser failures.
    }
  }

  void _extractPngTextChunks(Uint8List bytes, Map<String, dynamic> target) {
    int offset = 8;
    while (offset + 12 <= bytes.length) {
      final length = (bytes[offset] << 24) |
          (bytes[offset + 1] << 16) |
          (bytes[offset + 2] << 8) |
          bytes[offset + 3];
      final type = ascii.decode(
        bytes.sublist(offset + 4, offset + 8),
        allowInvalid: true,
      );
      final dataStart = offset + 8;
      final dataEnd = dataStart + length;
      if (length < 0 || dataEnd + 4 > bytes.length) break;

      if (type == 'tEXt') {
        final chunk = bytes.sublist(dataStart, dataEnd);
        final sep = chunk.indexOf(0);
        if (sep > 0 && sep + 1 < chunk.length) {
          final key = latin1.decode(chunk.sublist(0, sep)).trim();
          final val = utf8
              .decode(chunk.sublist(sep + 1), allowMalformed: true)
              .trim();
          if (key.isNotEmpty && val.isNotEmpty) {
            target.putIfAbsent('png_${key.toLowerCase()}', () => val);
          }
        }
      } else if (type == 'zTXt') {
        final chunk = bytes.sublist(dataStart, dataEnd);
        final sep = chunk.indexOf(0);
        if (sep > 0 && sep + 2 < chunk.length && chunk[sep + 1] == 0) {
          try {
            final key = latin1.decode(chunk.sublist(0, sep)).trim();
            final inflated = zlib.decode(chunk.sublist(sep + 2));
            final val = utf8.decode(inflated, allowMalformed: true).trim();
            if (key.isNotEmpty && val.isNotEmpty) {
              target.putIfAbsent('png_${key.toLowerCase()}', () => val);
            }
          } catch (_) {}
        }
      } else if (type == 'iTXt') {
        final chunk = bytes.sublist(dataStart, dataEnd);
        final sep = chunk.indexOf(0);
        if (sep > 0 && sep + 5 < chunk.length) {
          final key = latin1.decode(chunk.sublist(0, sep)).trim();
          final compressed = chunk[sep + 1] == 1;
          int cursor = sep + 3;
          final langEnd = chunk.indexOf(0, cursor);
          if (langEnd >= 0) {
            final transEnd = chunk.indexOf(0, langEnd + 1);
            if (transEnd >= 0 && transEnd + 1 < chunk.length) {
              final rawText = chunk.sublist(transEnd + 1);
              try {
                final textBytes =
                    compressed ? zlib.decode(rawText) : rawText;
                final val = utf8.decode(textBytes, allowMalformed: true).trim();
                if (key.isNotEmpty && val.isNotEmpty) {
                  target.putIfAbsent('png_${key.toLowerCase()}', () => val);
                }
              } catch (_) {}
            }
          }
        }
      } else if (type == 'IEND') {
        break;
      }

      offset = dataEnd + 4;
    }
  }

  void _extractJpegComments(Uint8List bytes, Map<String, dynamic> target) {
    int i = 2;
    while (i + 4 < bytes.length) {
      if (bytes[i] != 0xFF) break;
      final marker = bytes[i + 1];
      if (marker == 0xDA || marker == 0xD9) break; // SOS or EOI
      if (marker == 0x00 || (marker >= 0xD0 && marker <= 0xD7)) {
        i += 2;
        continue;
      }
      final segLen = (bytes[i + 2] << 8) | bytes[i + 3];
      if (segLen < 2 || i + 2 + segLen > bytes.length) break;
      if (marker == 0xFE && segLen > 2) {
        final comment = utf8
            .decode(bytes.sublist(i + 4, i + 2 + segLen), allowMalformed: true)
            .trim();
        if (comment.isNotEmpty) {
          target.putIfAbsent('jpeg_comment', () => comment);
        }
      }
      i += 2 + segLen;
    }
  }

  /// Converts raw platform/EXIF/XMP/atom tags into a clean human-readable dictionary.
  static Map<String, dynamic> normalizeDictionary(Map<String, dynamic> raw) {
    final result = <String, dynamic>{};

    void put(String label, dynamic value) {
      if (value == null) return;
      final text = value.toString().trim();
      if (text.isEmpty) return;
      result.putIfAbsent(label, () => text);
    }

    // 1. Core File Info
    put('Type', raw['type']);
    put('File Name', raw['file_name']);
    if (raw['file_size_bytes'] is num) {
      put('File Size', formatBytes((raw['file_size_bytes'] as num).toInt()));
    } else if (raw['file_size'] != null) {
      put('File Size', raw['file_size']);
    }
    put('Format', _humanizeMime(raw['mime_type']?.toString()));

    // 2. Dates formatted strictly as "Month YYYY" (e.g. "November 2025")
    final capturedRaw = raw['date_time_original'] ??
        raw['creation_date'] ??
        raw['atom_creation_date'] ??
        raw['date_time'] ??
        raw['date_time_digitized'] ??
        raw['xmp_photoshop_datecreated'] ??
        raw['xmp_xmp_createdate'] ??
        raw['exif_datetimeoriginal'];
    if (capturedRaw != null) {
      put('Captured Date', formatFullDate(capturedRaw.toString()));
    }
    if (raw['date_time_digitized'] != null) {
      put('Digitized Date', formatFullDate(raw['date_time_digitized'].toString()));
    }
    if (raw['last_modified_ms'] is num) {
      final dt = DateTime.fromMillisecondsSinceEpoch(
        (raw['last_modified_ms'] as num).toInt(),
      );
      put('Modified Date', formatDateTimeFull(dt));
    }

    // 3. Dimensions & Duration
    final w = _parseNum(raw['width'] ?? raw['image_width'] ?? raw['pixel_x_dimension']);
    final h = _parseNum(raw['height'] ?? raw['image_length'] ?? raw['pixel_y_dimension']);
    if (w != null && h != null && w > 0 && h > 0) {
      final wi = w.round();
      final hi = h.round();
      if (raw['type'] == 'Photo') {
        final mp = (wi * hi) / 1000000.0;
        put('Resolution', '$wi x $hi (${mp.toStringAsFixed(1)} MP)');
      } else {
        put('Resolution', '$wi x $hi');
      }
    }
    if (raw['duration_ms'] != null) {
      final ms = int.tryParse(raw['duration_ms'].toString());
      if (ms != null) {
        put('Duration', formatHumanDuration(ms));
      }
    }
    if (raw['orientation'] != null) {
      put('Orientation', _decodeOrientation(raw['orientation'].toString()));
    }
    if (raw['rotation_deg'] != null) {
      put('Rotation', '${raw['rotation_deg']} degrees');
    }

    // 4. Camera / Device
    put('Camera Make', raw['make'] ?? raw['device_make'] ?? raw['com_android_manufacturer']);
    put(
      'Camera Model',
      raw['model'] ??
          raw['unique_camera_model'] ??
          raw['device_model'] ??
          raw['com_android_model'],
    );
    put('Lens Make', raw['lens_make']);
    put('Lens Model', raw['lens_model']);
    put('Software', raw['software'] ?? raw['encoder_software']);
    if (raw['com_android_version'] != null) {
      put('Android Version', 'Android ${raw['com_android_version']}');
    }

    // 5. Exposure & Optics
    if (raw['exposure_time'] != null) {
      put('Shutter Speed', _formatExposureTime(raw['exposure_time'].toString()));
    }
    if (raw['f_number'] != null) {
      put('Aperture', _formatAperture(raw['f_number'].toString()));
    }
    if (raw['iso'] != null) {
      put('ISO', 'ISO ${raw['iso']}');
    }
    if (raw['focal_length'] != null) {
      put('Focal Length', _formatFocalLength(raw['focal_length'].toString()));
    }
    if (raw['focal_length_35mm'] != null) {
      put('35mm Equivalent', '${raw['focal_length_35mm']} mm');
    }
    if (raw['digital_zoom_ratio'] != null) {
      put('Digital Zoom', '${_formatRationalOrNum(raw['digital_zoom_ratio'].toString())}x');
    }
    if (raw['exposure_bias'] != null) {
      put('Exposure Bias', '${_formatRationalOrNum(raw['exposure_bias'].toString())} EV');
    }
    if (raw['flash'] != null) {
      put('Flash', _decodeFlash(raw['flash'].toString()));
    }
    if (raw['white_balance'] != null) {
      put('White Balance', _decodeWhiteBalance(raw['white_balance'].toString()));
    }
    if (raw['exposure_program'] != null) {
      put('Exposure Program', _decodeExposureProgram(raw['exposure_program'].toString()));
    }
    if (raw['exposure_mode'] != null) {
      put('Exposure Mode', _decodeExposureMode(raw['exposure_mode'].toString()));
    }
    if (raw['metering_mode'] != null) {
      put('Metering Mode', _decodeMeteringMode(raw['metering_mode'].toString()));
    }
    if (raw['light_source'] != null) {
      put('Light Source', _decodeLightSource(raw['light_source'].toString()));
    }
    if (raw['scene_capture_type'] != null) {
      put('Scene Type', _decodeSceneCaptureType(raw['scene_capture_type'].toString()));
    }

    // 6. Video & Audio Streams
    if (raw['video_codec'] != null) {
      put('Video Codec', _humanizeCodec(raw['video_codec'].toString()));
    }
    final fps = raw['frame_rate'] ?? raw['capture_fps'] ?? raw['capture_rate'] ?? raw['com_android_capture_fps'];
    if (fps != null) {
      put('Frame Rate', '${_formatRationalOrNum(fps.toString())} fps');
    }
    if (raw['frame_count'] != null) {
      put('Frame Count', '${raw['frame_count']} frames');
    }
    final bitrate = raw['bitrate_bps'] ?? raw['video_bitrate_bps'];
    if (bitrate != null) {
      final bps = _parseNum(bitrate);
      if (bps != null && bps > 0) {
        put('Bitrate', formatBitrate(bps));
      }
    }
    if (raw['has_audio'] != null) {
      put('Audio Track', _yesNo(raw['has_audio'].toString()));
    }
    if (raw['audio_codec'] != null) {
      put('Audio Codec', _humanizeCodec(raw['audio_codec'].toString()));
    }
    if (raw['audio_sample_rate_hz'] != null) {
      final hz = _parseNum(raw['audio_sample_rate_hz']);
      if (hz != null && hz > 0) {
        put('Audio Sample Rate', '${(hz / 1000).toStringAsFixed(1)} kHz');
      }
    }
    if (raw['audio_channels'] != null) {
      put('Audio Channels', _decodeAudioChannels(raw['audio_channels'].toString()));
    }
    if (raw['audio_bitrate_bps'] != null) {
      final abps = _parseNum(raw['audio_bitrate_bps']);
      if (abps != null && abps > 0) {
        put('Audio Bitrate', formatBitrate(abps));
      }
    }
    if (raw['audio_language'] != null) {
      put('Audio Language', raw['audio_language'].toString().toUpperCase());
    }

    // 7. Color & Image Quality
    if (raw['color_space'] != null) {
      put('Color Space', _decodeColorSpace(raw['color_space'].toString()));
    } else if (raw['detected_color_space'] != null) {
      put('Color Space', raw['detected_color_space']);
    }
    if (raw['color_standard'] != null) {
      put('Color Standard', _decodeColorStandard(raw['color_standard'].toString()));
    }
    if (raw['color_transfer'] != null) {
      put('Color Transfer', _decodeColorTransfer(raw['color_transfer'].toString()));
    }
    if (raw['color_range'] != null) {
      put('Color Range', _decodeColorRange(raw['color_range'].toString()));
    }

    // 8. Location
    final lat = _parseNum(raw['gps_latitude']);
    final lon = _parseNum(raw['gps_longitude']);
    if (lat != null && lon != null) {
      final latDir = lat >= 0 ? 'N' : 'S';
      final lonDir = lon >= 0 ? 'E' : 'W';
      put(
        'GPS Location',
        '${lat.abs().toStringAsFixed(5)} $latDir, ${lon.abs().toStringAsFixed(5)} $lonDir',
      );
    } else if (raw['location_iso6709'] != null || raw['atom_gps'] != null) {
      final isoLoc = (raw['location_iso6709'] ?? raw['atom_gps']).toString();
      put('GPS Location', _formatIso6709(isoLoc));
    }
    if (raw['gps_altitude_m'] is num) {
      put(
        'GPS Altitude',
        '${(raw['gps_altitude_m'] as num).toStringAsFixed(1)} m',
      );
    }
    if (raw['gps_datestamp'] != null) {
      put('GPS Date', formatFullDate(raw['gps_datestamp'].toString()));
    }

    // 9. Authorship / Attribution
    put('Title', raw['title'] ?? raw['atom_title']);
    put('Author', raw['author'] ?? raw['artist'] ?? raw['atom_artist']);
    put('Copyright', raw['copyright']);
    put('Description', raw['image_description'] ?? raw['user_comment'] ?? raw['atom_comment'] ?? raw['jpeg_comment']);

    // 10. Include any remaining extracted metadata keys not already mapped
    const handledRawKeys = <String>{
      'type',
      'file_name',
      'file_size_bytes',
      'file_size',
      'last_modified_ms',
      'last_modified',
      'mime_type',
      'width',
      'height',
      'image_width',
      'image_length',
      'pixel_x_dimension',
      'pixel_y_dimension',
      'duration_ms',
      'duration',
      'orientation',
      'rotation_deg',
      'make',
      'device_make',
      'com_android_manufacturer',
      'model',
      'unique_camera_model',
      'device_model',
      'com_android_model',
      'lens_make',
      'lens_model',
      'software',
      'encoder_software',
      'com_android_version',
      'date_time',
      'date_time_original',
      'date_time_digitized',
      'creation_date',
      'atom_creation_date',
      'xmp_photoshop_datecreated',
      'xmp_xmp_createdate',
      'exif_datetimeoriginal',
      'exposure_time',
      'f_number',
      'iso',
      'focal_length',
      'focal_length_35mm',
      'digital_zoom_ratio',
      'exposure_bias',
      'flash',
      'white_balance',
      'exposure_program',
      'exposure_mode',
      'metering_mode',
      'light_source',
      'scene_capture_type',
      'video_codec',
      'frame_rate',
      'capture_fps',
      'capture_rate',
      'com_android_capture_fps',
      'frame_count',
      'bitrate_bps',
      'video_bitrate_bps',
      'has_audio',
      'has_video',
      'audio_codec',
      'audio_sample_rate_hz',
      'audio_channels',
      'audio_bitrate_bps',
      'audio_language',
      'color_space',
      'detected_color_space',
      'color_standard',
      'color_transfer',
      'color_range',
      'gps_latitude',
      'gps_longitude',
      'location_iso6709',
      'atom_gps',
      'gps_altitude_m',
      'gps_datestamp',
      'title',
      'atom_title',
      'author',
      'artist',
      'atom_artist',
      'copyright',
      'image_description',
      'user_comment',
      'atom_comment',
      'jpeg_comment',
      'xmp',
      'image_makerNote',
      'exif_makernote',
    };

    for (final entry in raw.entries) {
      final k = entry.key;
      if (handledRawKeys.contains(k) || handledRawKeys.contains(k.toLowerCase())) {
        continue;
      }
      final valStr = entry.value?.toString().trim() ?? '';
      if (valStr.isEmpty) continue;
      if (k.toLowerCase().contains('makernote') || valStr.length > 260) {
        continue;
      }
      final label = _humanizeKey(k);
      final formattedVal = _isDateKey(k) ? formatFullDate(valStr) : valStr;
      put(label, formattedVal);
    }

    return result;
  }

  static String formatDictionary(Map<String, dynamic> dictionary) {
    if (dictionary.isEmpty) return 'NO METADATA FOUND';
    final buffer = StringBuffer();
    for (final entry in dictionary.entries) {
      final key = entry.key.toUpperCase();
      final value = entry.value.toString().replaceAll('\n', ' ').trim();
      buffer.writeln('$key: $value');
    }
    return buffer.toString().trimRight();
  }

  static String formatFullDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return trimmed;

    // EXIF format: "2034:11:04 18:22:05" or "2034:11:04"
    final exifMatch = RegExp(r'^(\d{4}):(\d{2}):(\d{2})').firstMatch(trimmed);
    if (exifMatch != null) {
      final y = int.tryParse(exifMatch.group(1)!);
      final m = int.tryParse(exifMatch.group(2)!);
      final d = int.tryParse(exifMatch.group(3)!);
      if (y != null && m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return '${_months[m - 1]} $d $y';
      }
    }

    // Android video compact ISO format: "20341104T182205.000Z" or "20341104"
    final compactMatch = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T|$)').firstMatch(trimmed);
    if (compactMatch != null) {
      final y = int.tryParse(compactMatch.group(1)!);
      final m = int.tryParse(compactMatch.group(2)!);
      final d = int.tryParse(compactMatch.group(3)!);
      if (y != null && m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return '${_months[m - 1]} $d $y';
      }
    }

    // Standard ISO / dashed date: "2034-11-04..."
    final parsed = DateTime.tryParse(trimmed);
    if (parsed != null) {
      return formatDateTimeFull(parsed);
    }

    final isoPrefix = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(trimmed);
    if (isoPrefix != null) {
      final y = int.tryParse(isoPrefix.group(1)!);
      final m = int.tryParse(isoPrefix.group(2)!);
      final d = int.tryParse(isoPrefix.group(3)!);
      if (y != null && m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return '${_months[m - 1]} $d $y';
      }
    }

    return trimmed;
  }

  static String formatDateTimeFull(DateTime dt) {
    return '${_months[dt.month - 1]} ${dt.day} ${dt.year}';
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static String formatHumanDuration(int ms) {
    if (ms < 1000) return '$ms ms';
    final totalSec = ms / 1000.0;
    if (totalSec < 60) {
      return '${totalSec.toStringAsFixed(1)} sec';
    }
    final hours = ms ~/ 3600000;
    final minutes = (ms % 3600000) ~/ 60000;
    final seconds = (ms % 60000) ~/ 1000;
    if (hours > 0) {
      return '$hours hr $minutes min $seconds sec';
    }
    return '$minutes min $seconds sec';
  }

  static String formatBitrate(double bps) {
    if (bps >= 1000000) {
      return '${(bps / 1000000).toStringAsFixed(1)} Mbps';
    }
    if (bps >= 1000) {
      return '${(bps / 1000).toStringAsFixed(0)} kbps';
    }
    return '${bps.toStringAsFixed(0)} bps';
  }

  static double? _parseNum(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    final str = value.toString().trim();
    if (str.contains('/')) {
      final parts = str.split('/');
      if (parts.length == 2) {
        final a = double.tryParse(parts[0].trim());
        final b = double.tryParse(parts[1].trim());
        if (a != null && b != null && b != 0) return a / b;
      }
    }
    return double.tryParse(str);
  }

  static String _formatRationalOrNum(String raw) {
    final n = _parseNum(raw);
    if (n == null) return raw;
    if (n == n.roundToDouble()) return n.toInt().toString();
    return n.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  static String _formatExposureTime(String raw) {
    final n = _parseNum(raw);
    if (n == null || n <= 0) return raw;
    if (n < 1.0) {
      final denom = (1.0 / n).round();
      return '1/$denom sec';
    }
    return '${_formatRationalOrNum(raw)} sec';
  }

  static String _formatAperture(String raw) {
    final n = _parseNum(raw);
    if (n == null) return raw;
    return 'f/${_formatRationalOrNum(n.toString())}';
  }

  static String _formatFocalLength(String raw) {
    final n = _parseNum(raw);
    if (n == null) return raw;
    return '${_formatRationalOrNum(n.toString())} mm';
  }

  static String _humanizeMime(String? mime) {
    if (mime == null || mime.isEmpty) return '';
    return switch (mime.toLowerCase()) {
      'image/jpeg' => 'JPEG Image',
      'image/png' => 'PNG Image',
      'image/webp' => 'WebP Image',
      'image/heic' || 'image/heif' => 'HEIC Image',
      'image/x-adobe-dng' => 'DNG RAW Image',
      'video/mp4' => 'MP4 Video',
      'video/quicktime' => 'QuickTime MOV',
      'video/x-matroska' => 'Matroska MKV',
      'video/webm' => 'WebM Video',
      'video/3gpp' => '3GP Video',
      _ => mime,
    };
  }

  static String _humanizeCodec(String mime) {
    return switch (mime.toLowerCase()) {
      'video/avc' => 'H.264 (AVC)',
      'video/hevc' => 'H.265 (HEVC)',
      'video/x-vnd.on2.vp8' => 'VP8',
      'video/x-vnd.on2.vp9' => 'VP9',
      'video/av01' => 'AV1',
      'audio/mp4a-latm' => 'AAC',
      'audio/opus' => 'Opus',
      'audio/mpeg' => 'MP3',
      'audio/flac' => 'FLAC',
      'audio/raw' => 'PCM Raw',
      _ => mime,
    };
  }

  static String _decodeOrientation(String val) {
    return switch (val) {
      '1' => 'Normal',
      '2' => 'Flipped Horizontal',
      '3' => 'Rotated 180 deg',
      '4' => 'Flipped Vertical',
      '5' => 'Transposed',
      '6' => 'Rotated 90 deg CW',
      '7' => 'Transverse',
      '8' => 'Rotated 270 deg CW',
      _ => val,
    };
  }

  static String _decodeFlash(String val) {
    final code = int.tryParse(val);
    if (code == null) return val;
    final fired = (code & 0x1) != 0;
    final mode = (code >> 3) & 0x3;
    final noFunction = (code & 0x20) != 0;
    if (noFunction) return 'No Flash Function';
    final modeStr = switch (mode) {
      1 => ', Compulsory',
      2 => ', Suppressed',
      3 => ', Auto',
      _ => '',
    };
    return '${fired ? 'Fired' : 'Did Not Fire'}$modeStr';
  }

  static String _decodeWhiteBalance(String val) {
    return switch (val) {
      '0' => 'Auto',
      '1' => 'Manual',
      _ => val,
    };
  }

  static String _decodeExposureProgram(String val) {
    return switch (val) {
      '0' => 'Not Defined',
      '1' => 'Manual',
      '2' => 'Normal Program',
      '3' => 'Aperture Priority',
      '4' => 'Shutter Priority',
      '5' => 'Creative Program',
      '6' => 'Action Program',
      '7' => 'Portrait Mode',
      '8' => 'Landscape Mode',
      _ => val,
    };
  }

  static String _decodeExposureMode(String val) {
    return switch (val) {
      '0' => 'Auto Exposure',
      '1' => 'Manual Exposure',
      '2' => 'Auto Bracket',
      _ => val,
    };
  }

  static String _decodeMeteringMode(String val) {
    return switch (val) {
      '0' => 'Unknown',
      '1' => 'Average',
      '2' => 'Center-Weighted Average',
      '3' => 'Spot',
      '4' => 'Multi-Spot',
      '5' => 'Pattern / Matrix',
      '6' => 'Partial',
      '255' => 'Other',
      _ => val,
    };
  }

  static String _decodeLightSource(String val) {
    return switch (val) {
      '0' => 'Unknown',
      '1' => 'Daylight',
      '2' => 'Fluorescent',
      '3' => 'Tungsten',
      '4' => 'Flash',
      '9' => 'Fine Weather',
      '10' => 'Cloudy',
      '11' => 'Shade',
      '255' => 'Other',
      _ => val,
    };
  }

  static String _decodeSceneCaptureType(String val) {
    return switch (val) {
      '0' => 'Standard',
      '1' => 'Landscape',
      '2' => 'Portrait',
      '3' => 'Night Scene',
      _ => val,
    };
  }

  static String _decodeColorSpace(String val) {
    return switch (val) {
      '1' => 'sRGB',
      '2' => 'Adobe RGB',
      '65535' => 'Uncalibrated',
      _ => val,
    };
  }

  static String _decodeColorStandard(String val) {
    return switch (val) {
      '1' => 'BT.709',
      '2' => 'BT.601 PAL',
      '4' => 'BT.601 NTSC',
      '6' => 'BT.2020',
      _ => val,
    };
  }

  static String _decodeColorTransfer(String val) {
    return switch (val) {
      '1' => 'Linear',
      '3' => 'SDR (SMPTE 170M)',
      '6' => 'HDR PQ (ST 2084)',
      '7' => 'HDR HLG',
      _ => val,
    };
  }

  static String _decodeColorRange(String val) {
    return switch (val) {
      '1' => 'Full',
      '2' => 'Limited',
      _ => val,
    };
  }

  static String _decodeAudioChannels(String val) {
    return switch (val) {
      '1' => 'Mono (1)',
      '2' => 'Stereo (2)',
      '6' => '5.1 Surround (6)',
      '8' => '7.1 Surround (8)',
      _ => '$val channels',
    };
  }

  static String _yesNo(String val) {
    final lower = val.toLowerCase();
    if (lower == 'yes' || lower == 'true' || lower == '1') return 'Yes';
    if (lower == 'no' || lower == 'false' || lower == '0') return 'No';
    return val;
  }

  static String _formatIso6709(String raw) {
    final match = RegExp(r'^([+-]\d+(?:\.\d+)?)([+-]\d+(?:\.\d+)?)([+-]\d+(?:\.\d+)?)?')
        .firstMatch(raw.trim());
    if (match == null) return raw;
    final lat = double.tryParse(match.group(1)!);
    final lon = double.tryParse(match.group(2)!);
    if (lat == null || lon == null) return raw;
    final latDir = lat >= 0 ? 'N' : 'S';
    final lonDir = lon >= 0 ? 'E' : 'W';
    return '${lat.abs().toStringAsFixed(5)} $latDir, ${lon.abs().toStringAsFixed(5)} $lonDir';
  }

  static bool _isDateKey(String key) {
    final lower = key.toLowerCase();
    return lower.contains('date') ||
        lower.contains('created') ||
        lower.contains('modified');
  }

  static String _humanizeKey(String rawKey) {
    var cleaned = rawKey
        .replaceFirst(RegExp(r'^(xmp_|exif_|image_|atom_|png_|com_android_)'), '')
        .replaceAll('_', ' ')
        .replaceAll('.', ' ')
        .trim();
    if (cleaned.isEmpty) cleaned = rawKey;
    return cleaned
        .split(RegExp(r'\s+'))
        .map((w) => w.isEmpty
            ? w
            : '${w[0].toUpperCase()}${w.length > 1 ? w.substring(1) : ''}')
        .join(' ');
  }
}
