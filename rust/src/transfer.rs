use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

use sha2::{Digest, Sha256};
use tokio::fs;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};

use crate::error::{SharingError, SharingResult};
use crate::protocol::{
    read_control_message, read_next_frame, write_control_message, write_data_chunk, ControlMessage,
    IncomingFrame, MediaOfferItem, DEFAULT_CHUNK_SIZE,
};
use crate::security::resolve_safe_destination;

/// Progress snapshot emitted during an active send or receive transfer.
#[derive(Debug, Clone)]
pub struct TransferProgressUpdate {
    pub transfer_id: String,
    pub item_id: String,
    pub file_name: String,
    pub bytes_transferred: u64,
    pub total_bytes: u64,
    pub speed_bytes_per_sec: u64,
}

/// Summary of a completed media item transfer.
#[derive(Debug, Clone)]
pub struct CompletedItemResult {
    pub item_id: String,
    pub file_name: String,
    pub saved_path: Option<PathBuf>,
    pub size_bytes: u64,
    pub sha256_hex: String,
    pub verified: bool,
}

/// Input specification for a local media file to send.
#[derive(Debug, Clone)]
pub struct OutgoingMediaFile {
    pub offer: MediaOfferItem,
    pub source_path: PathBuf,
}

/// Streams accepted media items to the peer in bounded 256 KiB chunks, computing SHA-256
/// incrementally without loading full files into memory or altering original bytes.
pub async fn send_items<S, F>(
    stream: &mut S,
    transfer_id: &str,
    files: &[OutgoingMediaFile],
    cancel_flag: &Arc<AtomicBool>,
    mut on_progress: F,
) -> SharingResult<Vec<CompletedItemResult>>
where
    S: AsyncRead + AsyncWrite + Unpin,
    F: FnMut(TransferProgressUpdate),
{
    let mut results = Vec::with_capacity(files.len());
    let mut buf = vec![0u8; DEFAULT_CHUNK_SIZE];

    for item in files {
        let mut file = fs::File::open(&item.source_path).await?;
        let mut hasher = Sha256::new();
        let mut sent: u64 = 0;
        let total = item.offer.size_bytes;
        let started = Instant::now();
        let mut last_emit = Instant::now();

        while sent < total {
            if cancel_flag.load(Ordering::Relaxed) {
                let _ = write_control_message(
                    stream,
                    &ControlMessage::TransferCancel {
                        transfer_id: transfer_id.to_string(),
                        reason: Some("Cancelled by sender".into()),
                    },
                )
                .await;
                return Err(SharingError::Cancelled("Cancelled by sender".into()));
            }

            let remaining = (total - sent) as usize;
            let to_read = remaining.min(buf.len());
            let n = file.read(&mut buf[..to_read]).await?;
            if n == 0 {
                return Err(SharingError::Io(std::io::Error::new(
                    std::io::ErrorKind::UnexpectedEof,
                    format!(
                        "Source file '{}' ended early at {sent}/{total} bytes",
                        item.offer.file_name
                    ),
                )));
            }

            hasher.update(&buf[..n]);
            write_data_chunk(stream, &buf[..n]).await?;
            sent += n as u64;

            if last_emit.elapsed() >= Duration::from_millis(100) || sent == total {
                let elapsed_secs = started.elapsed().as_secs_f64().max(0.001);
                let speed = (sent as f64 / elapsed_secs) as u64;
                on_progress(TransferProgressUpdate {
                    transfer_id: transfer_id.to_string(),
                    item_id: item.offer.item_id.clone(),
                    file_name: item.offer.file_name.clone(),
                    bytes_transferred: sent,
                    total_bytes: total,
                    speed_bytes_per_sec: speed,
                });
                last_emit = Instant::now();
            }
        }

        let local_sha256 = hex::encode(hasher.finalize());
        write_control_message(
            stream,
            &ControlMessage::TransferComplete {
                transfer_id: transfer_id.to_string(),
                item_id: item.offer.item_id.clone(),
                sha256_hex: local_sha256.clone(),
                verified: true,
            },
        )
        .await?;

        // Wait for receiver's verification acknowledgement.
        match read_control_message(stream).await? {
            ControlMessage::TransferComplete {
                item_id,
                sha256_hex,
                verified,
                ..
            } => {
                if item_id != item.offer.item_id {
                    return Err(SharingError::Protocol(format!(
                        "Mismatched item_id in completion ack: expected {}, got {item_id}",
                        item.offer.item_id
                    )));
                }
                if !verified || !sha256_hex.eq_ignore_ascii_case(&local_sha256) {
                    return Err(SharingError::ChecksumMismatch {
                        expected: local_sha256,
                        actual: sha256_hex,
                    });
                }
                results.push(CompletedItemResult {
                    item_id,
                    file_name: item.offer.file_name.clone(),
                    saved_path: None,
                    size_bytes: total,
                    sha256_hex: local_sha256,
                    verified: true,
                });
            }
            ControlMessage::TransferCancel { reason, .. } => {
                return Err(SharingError::Cancelled(
                    reason.unwrap_or_else(|| "Cancelled by receiver".into()),
                ));
            }
            ControlMessage::Error { message, .. } => {
                return Err(SharingError::Protocol(message));
            }
            other => {
                return Err(SharingError::Protocol(format!(
                    "Unexpected message waiting for completion ack: {other:?}"
                )));
            }
        }
    }

    Ok(results)
}

/// Receives accepted media items into `.part` temporary files in `dest_dir`, verifies
/// SHA-256 integrity, and atomically moves each file to its safe final destination.
/// Always cleans up `.part` temporary files on error, disconnect, or cancellation.
pub async fn receive_items<S, F>(
    stream: &mut S,
    transfer_id: &str,
    items: &[MediaOfferItem],
    dest_dir: &Path,
    cancel_flag: &Arc<AtomicBool>,
    mut on_progress: F,
) -> SharingResult<Vec<CompletedItemResult>>
where
    S: AsyncRead + AsyncWrite + Unpin,
    F: FnMut(TransferProgressUpdate),
{
    let mut results = Vec::with_capacity(items.len());

    for item in items {
        let (temp_path, final_path) = resolve_safe_destination(dest_dir, &item.file_name)?;
        let receive_res = receive_single_item(
            stream,
            transfer_id,
            item,
            &temp_path,
            &final_path,
            cancel_flag,
            &mut on_progress,
        )
        .await;

        match receive_res {
            Ok(done) => results.push(done),
            Err(err) => {
                let _ = fs::remove_file(&temp_path).await;
                return Err(err);
            }
        }
    }

    Ok(results)
}

async fn receive_single_item<S, F>(
    stream: &mut S,
    transfer_id: &str,
    item: &MediaOfferItem,
    temp_path: &Path,
    final_path: &Path,
    cancel_flag: &Arc<AtomicBool>,
    on_progress: &mut F,
) -> SharingResult<CompletedItemResult>
where
    S: AsyncRead + AsyncWrite + Unpin,
    F: FnMut(TransferProgressUpdate),
{
    let mut file = fs::File::create(temp_path).await?;
    let mut hasher = Sha256::new();
    let mut received: u64 = 0;
    let total = item.size_bytes;
    let started = Instant::now();
    let mut last_emit = Instant::now();

    while received < total {
        if cancel_flag.load(Ordering::Relaxed) {
            let _ = write_control_message(
                stream,
                &ControlMessage::TransferCancel {
                    transfer_id: transfer_id.to_string(),
                    reason: Some("Cancelled by receiver".into()),
                },
            )
            .await;
            return Err(SharingError::Cancelled("Cancelled by receiver".into()));
        }

        match read_next_frame(stream).await? {
            IncomingFrame::Data(chunk) => {
                let next_total = received.checked_add(chunk.len() as u64).ok_or_else(|| {
                    SharingError::Protocol("Received byte count overflow".into())
                })?;
                if next_total > total {
                    return Err(SharingError::Protocol(format!(
                        "Received more bytes ({next_total}) than declared ({total}) for '{}'",
                        item.file_name
                    )));
                }
                hasher.update(&chunk);
                file.write_all(&chunk).await?;
                received = next_total;

                if last_emit.elapsed() >= Duration::from_millis(100) || received == total {
                    let elapsed_secs = started.elapsed().as_secs_f64().max(0.001);
                    let speed = (received as f64 / elapsed_secs) as u64;
                    on_progress(TransferProgressUpdate {
                        transfer_id: transfer_id.to_string(),
                        item_id: item.item_id.clone(),
                        file_name: item.file_name.clone(),
                        bytes_transferred: received,
                        total_bytes: total,
                        speed_bytes_per_sec: speed,
                    });
                    last_emit = Instant::now();
                }
            }
            IncomingFrame::Control(ControlMessage::TransferCancel { reason, .. }) => {
                return Err(SharingError::Cancelled(
                    reason.unwrap_or_else(|| "Cancelled by sender".into()),
                ));
            }
            IncomingFrame::Control(other) => {
                return Err(SharingError::Protocol(format!(
                    "Unexpected control message mid-stream: {other:?}"
                )));
            }
            IncomingFrame::VideoFrame(_) | IncomingFrame::AudioFrame(_) => {
                return Err(SharingError::Protocol(
                    "Unexpected media stream frame during file transfer".into(),
                ));
            }
        }
    }

    file.flush().await?;
    drop(file);

    let computed_sha256 = hex::encode(hasher.finalize());

    // Read sender's TransferComplete with its computed SHA-256 digest.
    let expected_sha256 = match read_control_message(stream).await? {
        ControlMessage::TransferComplete {
            item_id,
            sha256_hex,
            ..
        } => {
            if item_id != item.item_id {
                return Err(SharingError::Protocol(format!(
                    "Mismatched item_id in sender completion: expected {}, got {item_id}",
                    item.item_id
                )));
            }
            sha256_hex
        }
        ControlMessage::TransferCancel { reason, .. } => {
            return Err(SharingError::Cancelled(
                reason.unwrap_or_else(|| "Cancelled by sender".into()),
            ));
        }
        other => {
            return Err(SharingError::Protocol(format!(
                "Expected TransferComplete from sender, got {other:?}"
            )));
        }
    };

    // Also verify against pre-offered SHA-256 if one was included.
    if let Some(ref offer_hash) = item.sha256_hex {
        if !offer_hash.eq_ignore_ascii_case(&computed_sha256) {
            let _ = write_control_message(
                stream,
                &ControlMessage::TransferComplete {
                    transfer_id: transfer_id.to_string(),
                    item_id: item.item_id.clone(),
                    sha256_hex: computed_sha256.clone(),
                    verified: false,
                },
            )
            .await;
            return Err(SharingError::ChecksumMismatch {
                expected: offer_hash.clone(),
                actual: computed_sha256,
            });
        }
    }

    if !expected_sha256.eq_ignore_ascii_case(&computed_sha256) {
        let _ = write_control_message(
            stream,
            &ControlMessage::TransferComplete {
                transfer_id: transfer_id.to_string(),
                item_id: item.item_id.clone(),
                sha256_hex: computed_sha256.clone(),
                verified: false,
            },
        )
        .await;
        return Err(SharingError::ChecksumMismatch {
            expected: expected_sha256,
            actual: computed_sha256,
        });
    }

    // Integrity verified! Atomically move temporary file to final destination.
    fs::rename(temp_path, final_path).await?;

    write_control_message(
        stream,
        &ControlMessage::TransferComplete {
            transfer_id: transfer_id.to_string(),
            item_id: item.item_id.clone(),
            sha256_hex: computed_sha256.clone(),
            verified: true,
        },
    )
    .await?;

    Ok(CompletedItemResult {
        item_id: item.item_id.clone(),
        file_name: final_path
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or(&item.file_name)
            .to_string(),
        saved_path: Some(final_path.to_path_buf()),
        size_bytes: total,
        sha256_hex: computed_sha256,
        verified: true,
    })
}
