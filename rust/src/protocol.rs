use serde::{Deserialize, Serialize};
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};

use crate::error::{SharingError, SharingResult};

/// Wire protocol version for shar-ing.
pub const PROTOCOL_VERSION: u32 = 1;

/// Strict upper bound on any JSON control frame (64 KiB).
pub const MAX_CONTROL_MESSAGE_BYTES: usize = 64 * 1024;

/// Default streaming chunk size (256 KiB) for bounded memory usage on large videos.
pub const DEFAULT_CHUNK_SIZE: usize = 256 * 1024;

/// Maximum accepted data chunk size on the wire (1 MiB).
pub const MAX_DATA_CHUNK_BYTES: usize = 1024 * 1024;

/// Maximum number of items allowed in a single transfer offer.
pub const MAX_ITEMS_PER_OFFER: usize = 1_000;

/// mDNS / DNS-SD service type announced by shar-ing devices on the LAN.
pub const MDNS_SERVICE_TYPE: &str = "_sharing._tcp.local.";

/// Frame type discriminators separating control frames, file chunks, video frames, and audio frames.
pub const FRAME_TYPE_CONTROL: u8 = 0x01;
pub const FRAME_TYPE_DATA: u8 = 0x02;
pub const FRAME_TYPE_VIDEO_FRAME: u8 = 0x03;
pub const FRAME_TYPE_AUDIO_FRAME: u8 = 0x04;

/// Maximum accepted compressed video frame size (4 MiB).
pub const MAX_VIDEO_FRAME_BYTES: usize = 4 * 1024 * 1024;

/// Maximum accepted PCM audio frame size (256 KiB).
pub const MAX_AUDIO_FRAME_BYTES: usize = 256 * 1024;

/// Supported photo file extensions (lowercase, without leading dot).
pub const PHOTO_EXTENSIONS: &[&str] = &[
    "jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "bmp", "tif", "tiff", "svg", "dng", "raw",
];

/// Supported video file extensions (lowercase, without leading dot).
pub const VIDEO_EXTENSIONS: &[&str] = &["mp4", "mov", "m4v", "mkv", "avi", "webm", "3gp"];

/// Common audio file extensions.
pub const AUDIO_EXTENSIONS: &[&str] = &["mp3", "m4a", "wav", "flac", "aac", "ogg", "opus", "wma"];

/// Common document file extensions.
pub const DOCUMENT_EXTENSIONS: &[&str] = &[
    "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "md", "csv", "rtf", "odt", "ods",
    "odp", "pages", "numbers", "key", "epub", "json", "xml",
];

/// Common archive/package file extensions.
pub const ARCHIVE_EXTENSIONS: &[&str] = &["zip", "rar", "7z", "tar", "gz", "bz2", "xz", "dmg", "apk"];

/// File category for UI presentation and metadata; all valid file types are transferable.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MediaKind {
    Photo,
    Video,
    Audio,
    Document,
    Archive,
    Other,
}

/// Optional metadata describing a media item without modifying its original bytes.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
pub struct MediaMetadata {
    pub width: Option<u32>,
    pub height: Option<u32>,
    pub duration_ms: Option<u64>,
    pub created_at_unix: Option<i64>,
}

/// A single photo or video offered for transfer.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MediaOfferItem {
    pub item_id: String,
    pub file_name: String,
    pub size_bytes: u64,
    pub media_kind: MediaKind,
    pub mime_type: Option<String>,
    pub sha256_hex: Option<String>,
    pub metadata: MediaMetadata,
}

/// Remote input actions sent from macOS to Android during a screen mirroring session.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
pub enum RemoteAction {
    Tap {
        x_norm: f32,
        y_norm: f32,
    },
    Swipe {
        start_x: f32,
        start_y: f32,
        end_x: f32,
        end_y: f32,
        duration_ms: u32,
    },
    GlobalAction {
        kind: String,
    },
    SetAudioEnabled {
        enabled: bool,
    },
    SetScreenDim {
        enabled: bool,
    },
}

/// Control messages exchanged over the encrypted TLS session.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "PascalCase")]
pub enum ControlMessage {
    Hello {
        protocol_version: u32,
        device_id: String,
        device_name: String,
        platform: String,
        cert_fingerprint: String,
    },
    DeviceInfo {
        device_id: String,
        device_name: String,
        platform: String,
        app_version: String,
        cert_fingerprint: String,
    },
    PairingRequest {
        session_id: String,
        device_id: String,
        device_name: String,
        platform: String,
        cert_fingerprint: String,
        verification_code: String,
    },
    PairingConfirm {
        session_id: String,
        accepted: bool,
        device_id: String,
        cert_fingerprint: String,
        reason: Option<String>,
    },
    Unpair {
        device_id: String,
        cert_fingerprint: String,
    },
    MediaTransferOffer {
        transfer_id: String,
        sender_device_id: String,
        sender_device_name: String,
        items: Vec<MediaOfferItem>,
        total_bytes: u64,
    },
    TransferAccept {
        transfer_id: String,
        accepted_item_ids: Vec<String>,
    },
    TransferReject {
        transfer_id: String,
        reason: Option<String>,
    },
    TransferProgress {
        transfer_id: String,
        item_id: String,
        bytes_transferred: u64,
        total_bytes: u64,
    },
    TransferComplete {
        transfer_id: String,
        item_id: String,
        sha256_hex: String,
        verified: bool,
    },
    TransferCancel {
        transfer_id: String,
        reason: Option<String>,
    },
    ScreenMirrorRequest {
        session_id: String,
        requester_device_id: String,
        requester_device_name: String,
        max_width: u32,
        fps: u8,
        quality: u8,
    },
    ScreenMirrorAccept {
        session_id: String,
        width: u32,
        height: u32,
    },
    ScreenMirrorReject {
        session_id: String,
        reason: Option<String>,
    },
    ScreenMirrorStop {
        session_id: String,
    },
    RemoteInputEvent {
        session_id: String,
        action: RemoteAction,
    },
    Error {
        code: String,
        message: String,
    },
}

/// Validates and sanitizes a proposed file name against path traversal and control characters.
pub fn validate_file_name(name: &str) -> SharingResult<String> {
    let trimmed = name.trim();
    if trimmed.is_empty() {
        return Err(SharingError::InvalidFileName("File name cannot be empty".into()));
    }
    if trimmed.len() > 255 {
        return Err(SharingError::InvalidFileName(
            "File name exceeds 255 bytes".into(),
        ));
    }
    if trimmed == "." || trimmed == ".." || trimmed.starts_with('.') {
        return Err(SharingError::InvalidFileName(format!(
            "Hidden or relative path name rejected: {trimmed}"
        )));
    }
    if trimmed.contains('/')
        || trimmed.contains('\\')
        || trimmed.contains("..")
        || trimmed.contains('\0')
    {
        return Err(SharingError::InvalidFileName(format!(
            "Path traversal or separator characters rejected: {trimmed}"
        )));
    }
    if trimmed.chars().any(|c| c.is_control()) {
        return Err(SharingError::InvalidFileName(
            "Control characters in file name are not allowed".into(),
        ));
    }
    Ok(trimmed.to_string())
}

/// Classifies any file into a category based on extension and/or MIME type.
/// All valid files are accepted while preserving original bytes without conversion.
pub fn classify_media(file_name: &str, mime_type: Option<&str>) -> SharingResult<MediaKind> {
    let ext = file_name
        .rsplit_once('.')
        .map(|(_, e)| e.to_ascii_lowercase());

    if let Some(ref ext) = ext {
        if PHOTO_EXTENSIONS.contains(&ext.as_str()) {
            return Ok(MediaKind::Photo);
        }
        if VIDEO_EXTENSIONS.contains(&ext.as_str()) {
            return Ok(MediaKind::Video);
        }
        if AUDIO_EXTENSIONS.contains(&ext.as_str()) {
            return Ok(MediaKind::Audio);
        }
        if DOCUMENT_EXTENSIONS.contains(&ext.as_str()) {
            return Ok(MediaKind::Document);
        }
        if ARCHIVE_EXTENSIONS.contains(&ext.as_str()) {
            return Ok(MediaKind::Archive);
        }
    }

    if let Some(mime) = mime_type {
        let lower = mime.trim().to_ascii_lowercase();
        if lower.starts_with("image/") {
            return Ok(MediaKind::Photo);
        }
        if lower.starts_with("video/") {
            return Ok(MediaKind::Video);
        }
        if lower.starts_with("audio/") {
            return Ok(MediaKind::Audio);
        }
        if lower.starts_with("text/") || lower == "application/pdf" {
            return Ok(MediaKind::Document);
        }
        if lower.contains("zip") || lower.contains("compressed") || lower.contains("tar") {
            return Ok(MediaKind::Archive);
        }
    }

    Ok(MediaKind::Other)
}

/// Validates a complete MediaOfferItem before allocating resources or accepting a transfer.
pub fn validate_offer_item(item: &MediaOfferItem) -> SharingResult<()> {
    if item.item_id.trim().is_empty() || item.item_id.len() > 128 {
        return Err(SharingError::InvalidInput("Invalid item_id".into()));
    }
    let clean_name = validate_file_name(&item.file_name)?;
    let detected = classify_media(&clean_name, item.mime_type.as_deref())?;
    if detected != item.media_kind {
        return Err(SharingError::Protocol(format!(
            "Media kind mismatch for '{clean_name}': declared {:?}, detected {:?}",
            item.media_kind, detected
        )));
    }
    if item.size_bytes == 0 {
        return Err(SharingError::InvalidInput(format!(
            "File '{clean_name}' has size 0 bytes"
        )));
    }
    if let Some(ref hash) = item.sha256_hex {
        if hash.len() != 64 || !hash.chars().all(|c| c.is_ascii_hexdigit()) {
            return Err(SharingError::InvalidInput(
                "Invalid SHA-256 hex digest format".into(),
            ));
        }
    }
    Ok(())
}

/// Validates a full transfer offer before presenting it to the receiver.
pub fn validate_transfer_offer(items: &[MediaOfferItem], total_bytes: u64) -> SharingResult<()> {
    if items.is_empty() {
        return Err(SharingError::InvalidInput(
            "Transfer offer must include at least one media item".into(),
        ));
    }
    if items.len() > MAX_ITEMS_PER_OFFER {
        return Err(SharingError::InvalidInput(format!(
            "Too many items in offer ({}; max {})",
            items.len(),
            MAX_ITEMS_PER_OFFER
        )));
    }
    let mut sum: u64 = 0;
    for item in items {
        validate_offer_item(item)?;
        sum = sum
            .checked_add(item.size_bytes)
            .ok_or_else(|| SharingError::Protocol("Total transfer size overflow".into()))?;
    }
    if sum != total_bytes {
        return Err(SharingError::Protocol(format!(
            "Offer total_bytes ({total_bytes}) does not match sum of item sizes ({sum})"
        )));
    }
    Ok(())
}

/// Writes a length-prefixed JSON control message to an async writer.
pub async fn write_control_message<W: AsyncWrite + Unpin>(
    writer: &mut W,
    msg: &ControlMessage,
) -> SharingResult<()> {
    let payload = serde_json::to_vec(msg)
        .map_err(|e| SharingError::Protocol(format!("Failed to serialize control message: {e}")))?;
    if payload.len() > MAX_CONTROL_MESSAGE_BYTES {
        return Err(SharingError::MessageTooLarge {
            size: payload.len(),
            max: MAX_CONTROL_MESSAGE_BYTES,
        });
    }
    let mut header = [0u8; 5];
    header[0] = FRAME_TYPE_CONTROL;
    header[1..5].copy_from_slice(&(payload.len() as u32).to_be_bytes());
    writer.write_all(&header).await?;
    writer.write_all(&payload).await?;
    writer.flush().await?;
    Ok(())
}

/// Reads a length-prefixed JSON control message, enforcing `MAX_CONTROL_MESSAGE_BYTES`
/// before allocating memory.
pub async fn read_control_message<R: AsyncRead + Unpin>(
    reader: &mut R,
) -> SharingResult<ControlMessage> {
    let mut header = [0u8; 5];
    reader.read_exact(&mut header).await?;
    if header[0] != FRAME_TYPE_CONTROL {
        return Err(SharingError::Protocol(format!(
            "Expected control frame (0x01), got 0x{:02x}",
            header[0]
        )));
    }
    let len = u32::from_be_bytes([header[1], header[2], header[3], header[4]]) as usize;
    if len == 0 {
        return Err(SharingError::Protocol("Empty control frame".into()));
    }
    if len > MAX_CONTROL_MESSAGE_BYTES {
        return Err(SharingError::MessageTooLarge {
            size: len,
            max: MAX_CONTROL_MESSAGE_BYTES,
        });
    }
    let mut buf = vec![0u8; len];
    reader.read_exact(&mut buf).await?;
    serde_json::from_slice(&buf)
        .map_err(|e| SharingError::Protocol(format!("Malformed control message JSON: {e}")))
}

/// Writes a bounded binary data chunk frame.
pub async fn write_data_chunk<W: AsyncWrite + Unpin>(
    writer: &mut W,
    data: &[u8],
) -> SharingResult<()> {
    if data.len() > MAX_DATA_CHUNK_BYTES {
        return Err(SharingError::MessageTooLarge {
            size: data.len(),
            max: MAX_DATA_CHUNK_BYTES,
        });
    }
    let mut header = [0u8; 5];
    header[0] = FRAME_TYPE_DATA;
    header[1..5].copy_from_slice(&(data.len() as u32).to_be_bytes());
    writer.write_all(&header).await?;
    writer.write_all(data).await?;
    Ok(())
}

/// Writes a compressed screen-mirror video frame (JPEG bytes).
pub async fn write_video_frame<W: AsyncWrite + Unpin>(
    writer: &mut W,
    jpeg_bytes: &[u8],
) -> SharingResult<()> {
    if jpeg_bytes.len() > MAX_VIDEO_FRAME_BYTES {
        return Err(SharingError::MessageTooLarge {
            size: jpeg_bytes.len(),
            max: MAX_VIDEO_FRAME_BYTES,
        });
    }
    let mut header = [0u8; 5];
    header[0] = FRAME_TYPE_VIDEO_FRAME;
    header[1..5].copy_from_slice(&(jpeg_bytes.len() as u32).to_be_bytes());
    writer.write_all(&header).await?;
    writer.write_all(jpeg_bytes).await?;
    writer.flush().await?;
    Ok(())
}

/// Writes a raw PCM audio frame (16-bit mono 48kHz).
pub async fn write_audio_frame<W: AsyncWrite + Unpin>(
    writer: &mut W,
    pcm_bytes: &[u8],
) -> SharingResult<()> {
    if pcm_bytes.len() > MAX_AUDIO_FRAME_BYTES {
        return Err(SharingError::MessageTooLarge {
            size: pcm_bytes.len(),
            max: MAX_AUDIO_FRAME_BYTES,
        });
    }
    let mut header = [0u8; 5];
    header[0] = FRAME_TYPE_AUDIO_FRAME;
    header[1..5].copy_from_slice(&(pcm_bytes.len() as u32).to_be_bytes());
    writer.write_all(&header).await?;
    writer.write_all(pcm_bytes).await?;
    writer.flush().await?;
    Ok(())
}

/// Reads either a control message, a binary data chunk, a video frame, or an audio frame.
pub enum IncomingFrame {
    Control(ControlMessage),
    Data(Vec<u8>),
    VideoFrame(Vec<u8>),
    AudioFrame(Vec<u8>),
}

/// Reads the next framed message (control, binary data, or video frame), validating size bounds first.
pub async fn read_next_frame<R: AsyncRead + Unpin>(reader: &mut R) -> SharingResult<IncomingFrame> {
    let mut header = [0u8; 5];
    reader.read_exact(&mut header).await?;
    let frame_type = header[0];
    let len = u32::from_be_bytes([header[1], header[2], header[3], header[4]]) as usize;

    match frame_type {
        FRAME_TYPE_CONTROL => {
            if len == 0 || len > MAX_CONTROL_MESSAGE_BYTES {
                return Err(SharingError::MessageTooLarge {
                    size: len,
                    max: MAX_CONTROL_MESSAGE_BYTES,
                });
            }
            let mut buf = vec![0u8; len];
            reader.read_exact(&mut buf).await?;
            let msg = serde_json::from_slice(&buf).map_err(|e| {
                SharingError::Protocol(format!("Malformed control message JSON: {e}"))
            })?;
            Ok(IncomingFrame::Control(msg))
        }
        FRAME_TYPE_DATA => {
            if len > MAX_DATA_CHUNK_BYTES {
                return Err(SharingError::MessageTooLarge {
                    size: len,
                    max: MAX_DATA_CHUNK_BYTES,
                });
            }
            let mut buf = vec![0u8; len];
            reader.read_exact(&mut buf).await?;
            Ok(IncomingFrame::Data(buf))
        }
        FRAME_TYPE_VIDEO_FRAME => {
            if len > MAX_VIDEO_FRAME_BYTES {
                return Err(SharingError::MessageTooLarge {
                    size: len,
                    max: MAX_VIDEO_FRAME_BYTES,
                });
            }
            let mut buf = vec![0u8; len];
            reader.read_exact(&mut buf).await?;
            Ok(IncomingFrame::VideoFrame(buf))
        }
        FRAME_TYPE_AUDIO_FRAME => {
            if len > MAX_AUDIO_FRAME_BYTES {
                return Err(SharingError::MessageTooLarge {
                    size: len,
                    max: MAX_AUDIO_FRAME_BYTES,
                });
            }
            let mut buf = vec![0u8; len];
            reader.read_exact(&mut buf).await?;
            Ok(IncomingFrame::AudioFrame(buf))
        }
        other => Err(SharingError::Protocol(format!(
            "Unknown frame type: 0x{other:02x}"
        ))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_path_traversal_and_unsafe_names() {
        assert!(validate_file_name("../secret.jpg").is_err());
        assert!(validate_file_name("folder/photo.jpg").is_err());
        assert!(validate_file_name("folder\\photo.jpg").is_err());
        assert!(validate_file_name(".hidden.jpg").is_err());
        assert!(validate_file_name("").is_err());
        assert!(validate_file_name("photo\0.jpg").is_err());
        assert_eq!(validate_file_name("IMG_2026.HEIC").unwrap(), "IMG_2026.HEIC");
    }

    #[test]
    fn classifies_all_file_types_cleanly() {
        assert_eq!(classify_media("a.jpg", None).unwrap(), MediaKind::Photo);
        assert_eq!(classify_media("a.HEIC", None).unwrap(), MediaKind::Photo);
        assert_eq!(classify_media("a.webp", None).unwrap(), MediaKind::Photo);
        assert_eq!(classify_media("clip.MP4", None).unwrap(), MediaKind::Video);
        assert_eq!(classify_media("clip.mov", None).unwrap(), MediaKind::Video);
        assert_eq!(classify_media("song.mp3", None).unwrap(), MediaKind::Audio);
        assert_eq!(
            classify_media("document.pdf", Some("application/pdf")).unwrap(),
            MediaKind::Document
        );
        assert_eq!(classify_media("notes.txt", None).unwrap(), MediaKind::Document);
        assert_eq!(classify_media("archive.zip", None).unwrap(), MediaKind::Archive);
        assert_eq!(classify_media("custom.bin", None).unwrap(), MediaKind::Other);
    }

    #[tokio::test]
    async fn control_frame_roundtrip_and_size_limit() {
        let msg = ControlMessage::Hello {
            protocol_version: PROTOCOL_VERSION,
            device_id: "dev-1".into(),
            device_name: "MacBook Pro".into(),
            platform: "macos".into(),
            cert_fingerprint: "AA:BB".into(),
        };
        let mut buf = Vec::new();
        write_control_message(&mut buf, &msg).await.unwrap();
        let mut cursor = std::io::Cursor::new(buf);
        let decoded = read_control_message(&mut cursor).await.unwrap();
        assert_eq!(msg, decoded);

        // Oversized header rejected before allocation
        let mut bad = [0u8; 5];
        bad[0] = FRAME_TYPE_CONTROL;
        bad[1..5].copy_from_slice(&((MAX_CONTROL_MESSAGE_BYTES as u32) + 1).to_be_bytes());
        let mut bad_cursor = std::io::Cursor::new(bad.to_vec());
        let err = read_control_message(&mut bad_cursor).await.unwrap_err();
        assert!(matches!(err, SharingError::MessageTooLarge { .. }));
    }
}
