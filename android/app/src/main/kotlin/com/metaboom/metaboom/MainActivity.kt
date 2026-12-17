package com.metaboom.metaboom

import android.graphics.BitmapFactory
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.exifinterface.media.ExifInterface
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.xmlpull.v1.XmlPullParser
import org.xmlpull.v1.XmlPullParserFactory
import java.io.File
import java.io.RandomAccessFile
import java.io.StringReader
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.metaboom/metadata"
    }

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "extractMetadata") {
                    val path = call.argument<String>("path")
                    val kind = call.argument<String>("kind") ?: "photo"
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_PATH", "Media path is missing.", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            val data = if (kind == "video") {
                                extractVideoMetadata(path)
                            } else {
                                extractPhotoMetadata(path)
                            }
                            mainHandler.post { result.success(data) }
                        } catch (e: Exception) {
                            mainHandler.post {
                                result.error(
                                    "EXTRACTION_ERROR",
                                    e.message ?: "Failed to extract metadata.",
                                    null
                                )
                            }
                        }
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        executor.shutdown()
        super.onDestroy()
    }

    private fun extractPhotoMetadata(path: String): HashMap<String, Any?> {
        val map = linkedMapOf<String, Any?>()
        val file = File(path)
        map["file_name"] = file.name
        map["file_size_bytes"] = file.length()
        map["last_modified_ms"] = file.lastModified()

        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth > 0) map["width"] = bounds.outWidth
        if (bounds.outHeight > 0) map["height"] = bounds.outHeight
        if (!bounds.outMimeType.isNullOrBlank()) map["mime_type"] = bounds.outMimeType
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && bounds.outColorSpace != null) {
            map["detected_color_space"] = bounds.outColorSpace?.name
        }

        val exif = ExifInterface(path)
        val tagMap = linkedMapOf(
            "image_width" to ExifInterface.TAG_IMAGE_WIDTH,
            "image_length" to ExifInterface.TAG_IMAGE_LENGTH,
            "pixel_x_dimension" to ExifInterface.TAG_PIXEL_X_DIMENSION,
            "pixel_y_dimension" to ExifInterface.TAG_PIXEL_Y_DIMENSION,
            "orientation" to ExifInterface.TAG_ORIENTATION,
            "make" to ExifInterface.TAG_MAKE,
            "model" to ExifInterface.TAG_MODEL,
            "unique_camera_model" to "UniqueCameraModel",
            "software" to ExifInterface.TAG_SOFTWARE,
            "date_time" to ExifInterface.TAG_DATETIME,
            "date_time_original" to ExifInterface.TAG_DATETIME_ORIGINAL,
            "date_time_digitized" to ExifInterface.TAG_DATETIME_DIGITIZED,
            "offset_time" to ExifInterface.TAG_OFFSET_TIME,
            "offset_time_original" to ExifInterface.TAG_OFFSET_TIME_ORIGINAL,
            "offset_time_digitized" to ExifInterface.TAG_OFFSET_TIME_DIGITIZED,
            "subsec_time" to ExifInterface.TAG_SUBSEC_TIME,
            "subsec_time_original" to ExifInterface.TAG_SUBSEC_TIME_ORIGINAL,
            "subsec_time_digitized" to ExifInterface.TAG_SUBSEC_TIME_DIGITIZED,
            "exposure_time" to ExifInterface.TAG_EXPOSURE_TIME,
            "f_number" to ExifInterface.TAG_F_NUMBER,
            "aperture_value" to ExifInterface.TAG_APERTURE_VALUE,
            "max_aperture_value" to ExifInterface.TAG_MAX_APERTURE_VALUE,
            "shutter_speed" to ExifInterface.TAG_SHUTTER_SPEED_VALUE,
            "brightness_value" to ExifInterface.TAG_BRIGHTNESS_VALUE,
            "iso" to ExifInterface.TAG_PHOTOGRAPHIC_SENSITIVITY,
            "focal_length" to ExifInterface.TAG_FOCAL_LENGTH,
            "focal_length_35mm" to ExifInterface.TAG_FOCAL_LENGTH_IN_35MM_FILM,
            "digital_zoom_ratio" to ExifInterface.TAG_DIGITAL_ZOOM_RATIO,
            "flash" to ExifInterface.TAG_FLASH,
            "white_balance" to ExifInterface.TAG_WHITE_BALANCE,
            "exposure_program" to ExifInterface.TAG_EXPOSURE_PROGRAM,
            "exposure_mode" to ExifInterface.TAG_EXPOSURE_MODE,
            "exposure_bias" to ExifInterface.TAG_EXPOSURE_BIAS_VALUE,
            "metering_mode" to ExifInterface.TAG_METERING_MODE,
            "light_source" to ExifInterface.TAG_LIGHT_SOURCE,
            "scene_capture_type" to ExifInterface.TAG_SCENE_CAPTURE_TYPE,
            "scene_type" to ExifInterface.TAG_SCENE_TYPE,
            "sensing_method" to ExifInterface.TAG_SENSING_METHOD,
            "file_source" to ExifInterface.TAG_FILE_SOURCE,
            "custom_rendered" to ExifInterface.TAG_CUSTOM_RENDERED,
            "gain_control" to ExifInterface.TAG_GAIN_CONTROL,
            "contrast" to ExifInterface.TAG_CONTRAST,
            "saturation" to ExifInterface.TAG_SATURATION,
            "sharpness" to ExifInterface.TAG_SHARPNESS,
            "subject_distance" to ExifInterface.TAG_SUBJECT_DISTANCE,
            "subject_distance_range" to ExifInterface.TAG_SUBJECT_DISTANCE_RANGE,
            "color_space" to ExifInterface.TAG_COLOR_SPACE,
            "gamma" to ExifInterface.TAG_GAMMA,
            "bits_per_sample" to ExifInterface.TAG_BITS_PER_SAMPLE,
            "samples_per_pixel" to ExifInterface.TAG_SAMPLES_PER_PIXEL,
            "compression" to ExifInterface.TAG_COMPRESSION,
            "photometric_interpretation" to ExifInterface.TAG_PHOTOMETRIC_INTERPRETATION,
            "x_resolution" to ExifInterface.TAG_X_RESOLUTION,
            "y_resolution" to ExifInterface.TAG_Y_RESOLUTION,
            "resolution_unit" to ExifInterface.TAG_RESOLUTION_UNIT,
            "exif_version" to ExifInterface.TAG_EXIF_VERSION,
            "flashpix_version" to ExifInterface.TAG_FLASHPIX_VERSION,
            "dng_version" to ExifInterface.TAG_DNG_VERSION,
            "lens_make" to ExifInterface.TAG_LENS_MAKE,
            "lens_model" to ExifInterface.TAG_LENS_MODEL,
            "lens_specification" to ExifInterface.TAG_LENS_SPECIFICATION,
            "body_serial_number" to ExifInterface.TAG_BODY_SERIAL_NUMBER,
            "camera_owner" to ExifInterface.TAG_CAMERA_OWNER_NAME,
            "image_unique_id" to ExifInterface.TAG_IMAGE_UNIQUE_ID,
            "artist" to ExifInterface.TAG_ARTIST,
            "copyright" to ExifInterface.TAG_COPYRIGHT,
            "image_description" to ExifInterface.TAG_IMAGE_DESCRIPTION,
            "user_comment" to ExifInterface.TAG_USER_COMMENT,
            "gps_datestamp" to ExifInterface.TAG_GPS_DATESTAMP,
            "gps_timestamp" to ExifInterface.TAG_GPS_TIMESTAMP,
            "gps_speed" to ExifInterface.TAG_GPS_SPEED,
            "gps_speed_ref" to ExifInterface.TAG_GPS_SPEED_REF,
            "gps_img_direction" to ExifInterface.TAG_GPS_IMG_DIRECTION,
            "gps_img_direction_ref" to ExifInterface.TAG_GPS_IMG_DIRECTION_REF,
            "gps_map_datum" to ExifInterface.TAG_GPS_MAP_DATUM,
            "gps_processing_method" to ExifInterface.TAG_GPS_PROCESSING_METHOD
        )

        for ((key, tag) in tagMap) {
            val value = exif.getAttribute(tag)
            if (!value.isNullOrBlank()) {
                map[key] = value.trim()
            }
        }

        val latLong = exif.latLong
        if (latLong != null && latLong.size == 2) {
            map["gps_latitude"] = latLong[0]
            map["gps_longitude"] = latLong[1]
        }
        val altitude = exif.getAltitude(Double.NaN)
        if (!altitude.isNaN()) {
            map["gps_altitude_m"] = altitude
        }

        val xmpRaw = exif.getAttribute(ExifInterface.TAG_XMP)
        if (!xmpRaw.isNullOrBlank()) {
            parseXmpIntoMap(xmpRaw, map)
        }

        return map
    }

    private fun parseXmpIntoMap(xml: String, map: HashMap<String, Any?>) {
        try {
            val factory = XmlPullParserFactory.newInstance().apply { isNamespaceAware = false }
            val parser = factory.newPullParser()
            parser.setInput(StringReader(xml))

            var eventType = parser.eventType
            while (eventType != XmlPullParser.END_DOCUMENT) {
                if (eventType == XmlPullParser.START_TAG) {
                    val tagName = parser.name ?: ""
                    for (i in 0 until parser.attributeCount) {
                        val attrName = parser.getAttributeName(i) ?: continue
                        val attrVal = parser.getAttributeValue(i)?.trim() ?: continue
                        if (attrVal.isNotEmpty() &&
                            !attrName.startsWith("xmlns") &&
                            !attrName.startsWith("rdf:") &&
                            attrVal.length <= 240
                        ) {
                            val key = "xmp_${attrName.replace(':', '_')}"
                            map.putIfAbsent(key, attrVal)
                        }
                    }

                    val next = parser.next()
                    if (next == XmlPullParser.TEXT) {
                        val textVal = parser.text?.trim() ?: ""
                        if (textVal.isNotEmpty() &&
                            textVal.length <= 240 &&
                            !tagName.startsWith("rdf:") &&
                            !tagName.startsWith("x:")
                        ) {
                            val key = "xmp_${tagName.replace(':', '_')}"
                            map.putIfAbsent(key, textVal)
                        }
                    }
                    eventType = parser.eventType
                    continue
                }
                eventType = parser.next()
            }
        } catch (_: Exception) {
            // Skip malformed XMP fragments cleanly.
        }
    }

    private fun extractVideoMetadata(path: String): HashMap<String, Any?> {
        val map = linkedMapOf<String, Any?>()
        val file = File(path)
        map["file_name"] = file.name
        map["file_size_bytes"] = file.length()
        map["last_modified_ms"] = file.lastModified()

        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(path)
            val keyMap = linkedMapOf(
                "mime_type" to MediaMetadataRetriever.METADATA_KEY_MIMETYPE,
                "duration_ms" to MediaMetadataRetriever.METADATA_KEY_DURATION,
                "width" to MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH,
                "height" to MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT,
                "rotation_deg" to MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION,
                "bitrate_bps" to MediaMetadataRetriever.METADATA_KEY_BITRATE,
                "capture_fps" to MediaMetadataRetriever.METADATA_KEY_CAPTURE_FRAMERATE,
                "has_video" to MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO,
                "has_audio" to MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO,
                "has_image" to MediaMetadataRetriever.METADATA_KEY_HAS_IMAGE,
                "num_tracks" to MediaMetadataRetriever.METADATA_KEY_NUM_TRACKS,
                "creation_date" to MediaMetadataRetriever.METADATA_KEY_DATE,
                "location_iso6709" to MediaMetadataRetriever.METADATA_KEY_LOCATION,
                "title" to MediaMetadataRetriever.METADATA_KEY_TITLE,
                "author" to MediaMetadataRetriever.METADATA_KEY_AUTHOR,
                "writer" to MediaMetadataRetriever.METADATA_KEY_WRITER,
                "artist" to MediaMetadataRetriever.METADATA_KEY_ARTIST,
                "album" to MediaMetadataRetriever.METADATA_KEY_ALBUM,
                "album_artist" to MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST,
                "composer" to MediaMetadataRetriever.METADATA_KEY_COMPOSER,
                "genre" to MediaMetadataRetriever.METADATA_KEY_GENRE,
                "compilation" to MediaMetadataRetriever.METADATA_KEY_COMPILATION,
                "year" to MediaMetadataRetriever.METADATA_KEY_YEAR,
                "track_number" to MediaMetadataRetriever.METADATA_KEY_CD_TRACK_NUMBER,
                "disc_number" to MediaMetadataRetriever.METADATA_KEY_DISC_NUMBER
            )

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                keyMap["frame_count"] = MediaMetadataRetriever.METADATA_KEY_VIDEO_FRAME_COUNT
                keyMap["image_count"] = MediaMetadataRetriever.METADATA_KEY_IMAGE_COUNT
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                keyMap["color_standard"] = MediaMetadataRetriever.METADATA_KEY_COLOR_STANDARD
                keyMap["color_transfer"] = MediaMetadataRetriever.METADATA_KEY_COLOR_TRANSFER
                keyMap["color_range"] = MediaMetadataRetriever.METADATA_KEY_COLOR_RANGE
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                keyMap["audio_sample_rate_hz"] = MediaMetadataRetriever.METADATA_KEY_SAMPLERATE
                keyMap["bits_per_sample"] = MediaMetadataRetriever.METADATA_KEY_BITS_PER_SAMPLE
            }

            for ((name, key) in keyMap) {
                val value = retriever.extractMetadata(key)
                if (!value.isNullOrBlank()) {
                    map[name] = value.trim()
                }
            }
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }

        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(path)
            val trackCount = extractor.trackCount
            map["container_tracks"] = trackCount
            for (i in 0 until trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("video/")) {
                    map["video_codec"] = mime
                    putNumberIfPresent(format, MediaFormat.KEY_FRAME_RATE, "frame_rate", map)
                    putNumberIfPresent(format, MediaFormat.KEY_CAPTURE_RATE, "capture_rate", map)
                    putNumberIfPresent(format, MediaFormat.KEY_BIT_RATE, "video_bitrate_bps", map)
                    putNumberIfPresent(format, MediaFormat.KEY_I_FRAME_INTERVAL, "i_frame_interval_s", map)
                    putNumberIfPresent(format, MediaFormat.KEY_PROFILE, "video_profile", map)
                    putNumberIfPresent(format, MediaFormat.KEY_LEVEL, "video_level", map)
                    putNumberIfPresent(format, MediaFormat.KEY_COLOR_FORMAT, "color_format", map)
                    putNumberIfPresent(format, MediaFormat.KEY_MAX_INPUT_SIZE, "video_max_input_bytes", map)
                } else if (mime.startsWith("audio/")) {
                    map["audio_codec"] = mime
                    putNumberIfPresent(format, MediaFormat.KEY_SAMPLE_RATE, "audio_sample_rate_hz", map)
                    putNumberIfPresent(format, MediaFormat.KEY_CHANNEL_COUNT, "audio_channels", map)
                    putNumberIfPresent(format, MediaFormat.KEY_BIT_RATE, "audio_bitrate_bps", map)
                    putNumberIfPresent(format, MediaFormat.KEY_AAC_PROFILE, "aac_profile", map)
                    putNumberIfPresent(format, MediaFormat.KEY_PCM_ENCODING, "pcm_encoding", map)
                    if (format.containsKey(MediaFormat.KEY_LANGUAGE)) {
                        val lang = format.getString(MediaFormat.KEY_LANGUAGE)
                        if (!lang.isNullOrBlank()) map["audio_language"] = lang
                    }
                } else {
                    map["track_${i}_mime"] = mime
                    if (format.containsKey(MediaFormat.KEY_LANGUAGE)) {
                        val lang = format.getString(MediaFormat.KEY_LANGUAGE)
                        if (!lang.isNullOrBlank()) map["track_${i}_language"] = lang
                    }
                }
            }
        } finally {
            try {
                extractor.release()
            } catch (_: Exception) {
            }
        }

        parseMp4Atoms(file, map)
        return map
    }

    private fun parseMp4Atoms(file: File, map: HashMap<String, Any?>) {
        if (!file.exists() || file.length() < 16) return
        try {
            RandomAccessFile(file, "r").use { raf ->
                val keys = mutableListOf<String>()
                readAtomRange(raf, 0L, raf.length(), keys, map, depth = 0)
            }
        } catch (_: Exception) {
            // Non-MP4 containers (e.g. MKV/WebM) safely skip atom parsing.
        }
    }

    private fun readAtomRange(
        raf: RandomAccessFile,
        start: Long,
        end: Long,
        mdtaKeys: MutableList<String>,
        map: HashMap<String, Any?>,
        depth: Int
    ) {
        if (depth > 6) return
        var pos = start
        val header = ByteArray(8)
        while (pos + 8 <= end) {
            raf.seek(pos)
            if (raf.read(header) != 8) break
            val buf = ByteBuffer.wrap(header).order(ByteOrder.BIG_ENDIAN)
            var size = buf.int.toLong() and 0xFFFFFFFFL
            val type = String(header, 4, 4, Charsets.ISO_8859_1)
            var headerSize = 8L
            if (size == 1L && pos + 16 <= end) {
                val ext = ByteArray(8)
                if (raf.read(ext) != 8) break
                size = ByteBuffer.wrap(ext).order(ByteOrder.BIG_ENDIAN).long
                headerSize = 16L
            } else if (size == 0L) {
                size = end - pos
            }
            if (size < headerSize || pos + size > end) break

            val payloadStart = pos + headerSize
            val payloadEnd = pos + size

            when (type) {
                "moov", "udta" -> {
                    readAtomRange(raf, payloadStart, payloadEnd, mdtaKeys, map, depth + 1)
                }
                "meta" -> {
                    // ISO BMFF FullBox 'meta' starts with 4 zero bytes; QuickTime 'meta' starts directly with child box.
                    val probe = ByteArray(8)
                    val childStart = if (payloadStart + 8 <= payloadEnd) {
                        raf.seek(payloadStart)
                        raf.read(probe)
                        val maybeType = String(probe, 4, 4, Charsets.ISO_8859_1)
                        if (maybeType == "hdlr" || maybeType == "keys" || maybeType == "ilst") {
                            payloadStart
                        } else {
                            payloadStart + 4
                        }
                    } else {
                        payloadStart + 4
                    }
                    if (childStart < payloadEnd) {
                        readAtomRange(raf, childStart, payloadEnd, mdtaKeys, map, depth + 1)
                    }
                }
                "keys" -> {
                    parseMdtaKeys(raf, payloadStart, payloadEnd, mdtaKeys)
                }
                "ilst" -> {
                    parseIlst(raf, payloadStart, payloadEnd, mdtaKeys, map)
                }
            }
            pos += size
        }
    }

    private fun parseMdtaKeys(
        raf: RandomAccessFile,
        start: Long,
        end: Long,
        outKeys: MutableList<String>
    ) {
        if (start + 8 > end) return
        val length = (end - start).toInt().coerceAtMost(256 * 1024)
        val data = ByteArray(length)
        raf.seek(start)
        raf.readFully(data)
        val buf = ByteBuffer.wrap(data).order(ByteOrder.BIG_ENDIAN)
        buf.int // version + flags
        val count = buf.int
        for (i in 0 until count.coerceAtMost(200)) {
            if (buf.remaining() < 8) break
            val keySize = buf.int
            val keyNs = ByteArray(4)
            buf.get(keyNs)
            val strLen = keySize - 8
            if (strLen <= 0 || strLen > buf.remaining()) break
            val keyBytes = ByteArray(strLen)
            buf.get(keyBytes)
            outKeys.add(String(keyBytes, Charsets.UTF_8).trim())
        }
    }

    private fun parseIlst(
        raf: RandomAccessFile,
        start: Long,
        end: Long,
        mdtaKeys: List<String>,
        map: HashMap<String, Any?>
    ) {
        var pos = start
        val hdr = ByteArray(8)
        while (pos + 8 <= end) {
            raf.seek(pos)
            if (raf.read(hdr) != 8) break
            val buf = ByteBuffer.wrap(hdr).order(ByteOrder.BIG_ENDIAN)
            val size = buf.int.toLong() and 0xFFFFFFFFL
            if (size < 8 || pos + size > end) break

            val indexOneBased = ByteBuffer.wrap(hdr, 4, 4).order(ByteOrder.BIG_ENDIAN).int
            val fourCc = String(hdr, 4, 4, Charsets.ISO_8859_1)

            val resolvedKey = if (indexOneBased in 1..mdtaKeys.size) {
                mdtaKeys[indexOneBased - 1]
            } else {
                when (fourCc) {
                    "\u00A9mak" -> "device_make"
                    "\u00A9mod" -> "device_model"
                    "\u00A9swr", "\u00A9too" -> "encoder_software"
                    "\u00A9day" -> "atom_creation_date"
                    "\u00A9xyz" -> "atom_gps"
                    "\u00A9nam" -> "atom_title"
                    "\u00A9ART" -> "atom_artist"
                    "\u00A9alb" -> "atom_album"
                    "\u00A9cmt" -> "atom_comment"
                    else -> "atom_${fourCc.replace(Regex("[^A-Za-z0-9_.]"), "")}"
                }
            }

            val value = readFirstDataBoxValue(raf, pos + 8, pos + size)
            if (!value.isNullOrBlank()) {
                val cleanKey = resolvedKey.replace('.', '_').replace('-', '_').lowercase()
                map.putIfAbsent(cleanKey, value)
            }
            pos += size
        }
    }

    private fun readFirstDataBoxValue(raf: RandomAccessFile, start: Long, end: Long): String? {
        var pos = start
        val hdr = ByteArray(8)
        while (pos + 8 <= end) {
            raf.seek(pos)
            if (raf.read(hdr) != 8) break
            val size = ByteBuffer.wrap(hdr, 0, 4).order(ByteOrder.BIG_ENDIAN).int.toLong() and 0xFFFFFFFFL
            val type = String(hdr, 4, 4, Charsets.ISO_8859_1)
            if (size < 8 || pos + size > end) break
            if (type == "data" && size > 16) {
                val len = (size - 16).toInt().coerceAtMost(1024)
                val typeBuf = ByteArray(8)
                raf.seek(pos + 8)
                raf.readFully(typeBuf)
                val dataType = ByteBuffer.wrap(typeBuf, 0, 4).order(ByteOrder.BIG_ENDIAN).int
                val payload = ByteArray(len)
                raf.readFully(payload)
                return when (dataType) {
                    1 -> String(payload, Charsets.UTF_8).trim()
                    2 -> String(payload, Charsets.UTF_16BE).trim()
                    23 -> if (payload.size >= 4) {
                        ByteBuffer.wrap(payload).order(ByteOrder.BIG_ENDIAN).float.toString()
                    } else null
                    21 -> if (payload.size >= 4) {
                        ByteBuffer.wrap(payload).order(ByteOrder.BIG_ENDIAN).int.toString()
                    } else if (payload.size == 1) {
                        payload[0].toInt().toString()
                    } else null
                    else -> {
                        val txt = String(payload, Charsets.UTF_8).trim()
                        if (txt.all { !it.isISOControl() }) txt else null
                    }
                }
            }
            pos += size
        }
        return null
    }

    private fun putNumberIfPresent(
        format: MediaFormat,
        formatKey: String,
        targetKey: String,
        map: HashMap<String, Any?>
    ) {
        if (!format.containsKey(formatKey)) return
        try {
            map[targetKey] = format.getInteger(formatKey)
        } catch (_: Exception) {
            try {
                map[targetKey] = format.getFloat(formatKey)
            } catch (_: Exception) {
            }
        }
    }
}
