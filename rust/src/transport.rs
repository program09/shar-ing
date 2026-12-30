use std::collections::HashMap;
use std::net::SocketAddr;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, RwLock};
use std::time::Duration;

use rustls::pki_types::ServerName;
use serde::{Deserialize, Serialize};
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::{broadcast, mpsc, oneshot};
use tokio_rustls::{TlsAcceptor, TlsConnector};
use uuid::Uuid;

use crate::error::{SharingError, SharingResult};
use crate::protocol::{
    read_control_message, read_next_frame, validate_transfer_offer, write_audio_frame,
    write_control_message, write_video_frame, ControlMessage, IncomingFrame, MediaOfferItem,
    RemoteAction, PROTOCOL_VERSION,
};
use crate::security::{
    build_pairing_client_config, build_pinned_client_config, derive_pairing_code, now_unix_secs,
    DeviceIdentity, PairedDevice, PairedDeviceStore,
};
use crate::transfer::{
    receive_items, send_items, CompletedItemResult, OutgoingMediaFile, TransferProgressUpdate,
};

/// Timeout for a user to confirm or reject a pairing request.
const PAIRING_CONFIRM_TIMEOUT: Duration = Duration::from_secs(90);

/// Timeout for a receiver to accept or reject an incoming transfer offer.
const OFFER_CONFIRM_TIMEOUT: Duration = Duration::from_secs(120);

/// Events pushed from the Rust networking engine to the Flutter UI.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum EngineEvent {
    PairingCodeGenerated {
        session_id: String,
        peer_device_id: String,
        peer_device_name: String,
        verification_code: String,
        is_incoming: bool,
    },
    PairingCompleted {
        session_id: String,
        device_id: String,
        device_name: String,
        accepted: bool,
        reason: Option<String>,
    },
    DeviceUnpaired {
        device_id: String,
        device_name: String,
    },
    IncomingOffer {
        transfer_id: String,
        sender_device_id: String,
        sender_device_name: String,
        items: Vec<MediaOfferItem>,
        total_bytes: u64,
    },
    TransferProgress {
        transfer_id: String,
        item_id: String,
        file_name: String,
        bytes_transferred: u64,
        total_bytes: u64,
        speed_bytes_per_sec: u64,
        direction: String,
    },
    TransferCompleted {
        transfer_id: String,
        direction: String,
        peer_device_name: String,
        file_count: usize,
        total_bytes: u64,
        saved_paths: Vec<String>,
        verified: bool,
    },
    TransferFailed {
        transfer_id: String,
        direction: String,
        code: String,
        message: String,
    },
    IncomingMirrorRequest {
        session_id: String,
        requester_device_id: String,
        requester_device_name: String,
        max_width: u32,
        fps: u8,
        quality: u8,
    },
    MirrorSessionStarted {
        session_id: String,
        width: u32,
        height: u32,
    },
    MirrorSessionEnded {
        session_id: String,
        reason: Option<String>,
    },
    RemoteInputReceived {
        session_id: String,
        action: RemoteAction,
    },
}

/// Outgoing media packet pushed from Android into an active TLS mirror session.
#[derive(Debug, Clone)]
pub enum MirrorMediaPacket {
    Video(Vec<u8>),
    Audio(Vec<u8>),
}

/// Shared state for the TLS server, pending user confirmations, and active transfer cancellations.
pub struct TransportEngine {
    pub identity: Arc<RwLock<DeviceIdentity>>,
    pub paired_store: PairedDeviceStore,
    pub download_dir: Arc<RwLock<PathBuf>>,
    pub event_tx: broadcast::Sender<EngineEvent>,
    pending_pairings: Arc<Mutex<HashMap<String, oneshot::Sender<bool>>>>,
    pending_offers: Arc<Mutex<HashMap<String, oneshot::Sender<bool>>>>,
    pending_mirror_requests: Arc<Mutex<HashMap<String, oneshot::Sender<Option<(u32, u32)>>>>>,
    mirror_frame_senders: Arc<Mutex<HashMap<String, mpsc::Sender<MirrorMediaPacket>>>>,
    mirror_input_senders: Arc<Mutex<HashMap<String, mpsc::UnboundedSender<ControlMessage>>>>,
    active_cancellations: Arc<Mutex<HashMap<String, Arc<AtomicBool>>>>,
    listen_port: Arc<RwLock<u16>>,
    auto_accept_transfers: Arc<AtomicBool>,
}

impl TransportEngine {
    pub fn new(
        identity: DeviceIdentity,
        paired_store: PairedDeviceStore,
        download_dir: PathBuf,
    ) -> Self {
        let (event_tx, _) = broadcast::channel(256);
        Self {
            identity: Arc::new(RwLock::new(identity)),
            paired_store,
            download_dir: Arc::new(RwLock::new(download_dir)),
            event_tx,
            pending_pairings: Arc::new(Mutex::new(HashMap::new())),
            pending_offers: Arc::new(Mutex::new(HashMap::new())),
            pending_mirror_requests: Arc::new(Mutex::new(HashMap::new())),
            mirror_frame_senders: Arc::new(Mutex::new(HashMap::new())),
            mirror_input_senders: Arc::new(Mutex::new(HashMap::new())),
            active_cancellations: Arc::new(Mutex::new(HashMap::new())),
            listen_port: Arc::new(RwLock::new(0)),
            auto_accept_transfers: Arc::new(AtomicBool::new(false)),
        }
    }

    pub fn set_auto_accept_transfers(&self, enabled: bool) {
        self.auto_accept_transfers.store(enabled, Ordering::Relaxed);
    }

    pub fn auto_accept_transfers(&self) -> bool {
        self.auto_accept_transfers.load(Ordering::Relaxed)
    }

    pub fn subscribe_events(&self) -> broadcast::Receiver<EngineEvent> {
        self.event_tx.subscribe()
    }

    pub fn listen_port(&self) -> u16 {
        self.listen_port.read().map(|p| *p).unwrap_or(0)
    }

    pub fn set_download_dir(&self, path: PathBuf) -> SharingResult<()> {
        std::fs::create_dir_all(&path)?;
        if let Ok(mut guard) = self.download_dir.write() {
            *guard = path;
        }
        Ok(())
    }

    pub fn set_device_name(&self, new_name: String, storage_dir: &PathBuf) -> SharingResult<()> {
        let trimmed = new_name.trim();
        if trimmed.is_empty() || trimmed.len() > 64 {
            return Err(SharingError::InvalidInput(
                "Device name must be between 1 and 64 characters".into(),
            ));
        }
        let mut guard = self
            .identity
            .write()
            .map_err(|_| SharingError::Internal("Identity lock poisoned".into()))?;
        guard.device_name = trimmed.to_string();
        guard.save(storage_dir)?;
        Ok(())
    }

    /// Starts the TLS TCP listener on `0.0.0.0:port` (pass `0` for OS-assigned ephemeral port).
    /// Returns the actual bound port.
    pub async fn start_server(self: &Arc<Self>, port: u16) -> SharingResult<u16> {
        let listener = TcpListener::bind(("0.0.0.0", port))
            .await
            .map_err(|e| SharingError::Network(format!("Failed to bind TCP listener: {e}")))?;
        let bound_port = listener.local_addr()?.port();
        if let Ok(mut p) = self.listen_port.write() {
            *p = bound_port;
        }

        let tls_config = {
            let guard = self
                .identity
                .read()
                .map_err(|_| SharingError::Internal("Identity lock poisoned".into()))?;
            guard.tls_server_config()?
        };
        let acceptor = TlsAcceptor::from(tls_config);
        let engine = Arc::clone(self);

        tokio::spawn(async move {
            loop {
                match listener.accept().await {
                    Ok((tcp_stream, _peer_addr)) => {
                        let acceptor = acceptor.clone();
                        let engine = Arc::clone(&engine);
                        tokio::spawn(async move {
                            if let Ok(tls_stream) = acceptor.accept(tcp_stream).await {
                                let _ = engine.handle_incoming_connection(tls_stream).await;
                            }
                        });
                    }
                    Err(_) => break,
                }
            }
        });

        Ok(bound_port)
    }

    /// Responds to a pending incoming pairing request from the UI.
    pub fn respond_to_pairing(&self, session_id: &str, accept: bool) -> SharingResult<()> {
        let tx = self
            .pending_pairings
            .lock()
            .map_err(|_| SharingError::Internal("Pairing map lock poisoned".into()))?
            .remove(session_id)
            .ok_or(SharingError::PairingExpired)?;
        let _ = tx.send(accept);
        Ok(())
    }

    /// Responds to a pending incoming media transfer offer from the UI.
    pub fn respond_to_offer(&self, transfer_id: &str, accept: bool) -> SharingResult<()> {
        let tx = self
            .pending_offers
            .lock()
            .map_err(|_| SharingError::Internal("Offer map lock poisoned".into()))?
            .remove(transfer_id)
            .ok_or_else(|| {
                SharingError::InvalidInput(format!("No pending offer with id {transfer_id}"))
            })?;
        let _ = tx.send(accept);
        Ok(())
    }

    /// Signals cancellation for an active send or receive transfer.
    pub fn cancel_transfer(&self, transfer_id: &str) -> bool {
        if let Ok(map) = self.active_cancellations.lock() {
            if let Some(flag) = map.get(transfer_id) {
                flag.store(true, Ordering::Relaxed);
                return true;
            }
        }
        false
    }

    /// Responds to an incoming screen mirror request on Android after MediaProjection consent.
    pub fn respond_to_mirror(
        &self,
        session_id: &str,
        accept: bool,
        width: u32,
        height: u32,
    ) -> SharingResult<()> {
        let tx = self
            .pending_mirror_requests
            .lock()
            .map_err(|_| SharingError::Internal("Mirror map lock poisoned".into()))?
            .remove(session_id)
            .ok_or_else(|| {
                SharingError::InvalidInput(format!("No pending mirror session {session_id}"))
            })?;
        let _ = tx.send(if accept { Some((width, height)) } else { None });
        Ok(())
    }

    /// Pushes a compressed JPEG screen frame from Android into an active mirror session.
    /// Drops the frame non-blockingly if the network buffer is full to keep latency low.
    pub fn push_mirror_frame(&self, session_id: &str, jpeg_bytes: Vec<u8>) -> bool {
        if let Ok(map) = self.mirror_frame_senders.lock() {
            if let Some(tx) = map.get(session_id) {
                return tx.try_send(MirrorMediaPacket::Video(jpeg_bytes)).is_ok();
            }
        }
        false
    }

    /// Pushes a raw PCM audio chunk from Android into an active mirror session.
    pub fn push_mirror_audio(&self, session_id: &str, pcm_bytes: Vec<u8>) -> bool {
        if let Ok(map) = self.mirror_frame_senders.lock() {
            if let Some(tx) = map.get(session_id) {
                return tx.try_send(MirrorMediaPacket::Audio(pcm_bytes)).is_ok();
            }
        }
        false
    }

    /// Sends a remote touch/swipe/global action from macOS to Android during a mirror session.
    pub fn send_remote_input(&self, session_id: &str, action: RemoteAction) -> SharingResult<()> {
        let tx = self
            .mirror_input_senders
            .lock()
            .map_err(|_| SharingError::Internal("Mirror input lock poisoned".into()))?
            .get(session_id)
            .cloned()
            .ok_or_else(|| {
                SharingError::InvalidInput(format!("No active mirror session {session_id}"))
            })?;
        tx.send(ControlMessage::RemoteInputEvent {
            session_id: session_id.to_string(),
            action,
        })
        .map_err(|_| SharingError::Network("Mirror session closed".into()))
    }

    /// Stops an active screen mirror session on either side (Mac or Android).
    pub fn stop_mirror_session(&self, session_id: &str) {
        if let Ok(mut map) = self.mirror_input_senders.lock() {
            if let Some(tx) = map.remove(session_id) {
                let _ = tx.send(ControlMessage::ScreenMirrorStop {
                    session_id: session_id.to_string(),
                });
            }
        }
        if let Ok(mut map) = self.mirror_frame_senders.lock() {
            map.remove(session_id);
        }
    }

    async fn handle_incoming_connection(
        &self,
        mut stream: tokio_rustls::server::TlsStream<TcpStream>,
    ) -> SharingResult<()> {
        let first_msg = read_control_message(&mut stream).await?;
        let local_id = self
            .identity
            .read()
            .map_err(|_| SharingError::Internal("Identity lock poisoned".into()))?
            .clone();

        match first_msg {
            ControlMessage::PairingRequest {
                session_id,
                device_id,
                device_name,
                platform,
                cert_fingerprint,
                verification_code,
            } => {
                // Recompute the SAS code locally from both fingerprints to verify integrity.
                let expected_code = derive_pairing_code(
                    &local_id.cert_fingerprint,
                    &cert_fingerprint,
                    &session_id,
                );
                if expected_code != verification_code {
                    let _ = write_control_message(
                        &mut stream,
                        &ControlMessage::PairingConfirm {
                            session_id: session_id.clone(),
                            accepted: false,
                            device_id: local_id.device_id,
                            cert_fingerprint: local_id.cert_fingerprint,
                            reason: Some("Verification code mismatch".into()),
                        },
                    )
                    .await;
                    return Err(SharingError::PairingRejected(
                        "Verification code mismatch".into(),
                    ));
                }

                let (tx, rx) = oneshot::channel();
                if let Ok(mut map) = self.pending_pairings.lock() {
                    map.insert(session_id.clone(), tx);
                }

                let _ = self.event_tx.send(EngineEvent::PairingCodeGenerated {
                    session_id: session_id.clone(),
                    peer_device_id: device_id.clone(),
                    peer_device_name: device_name.clone(),
                    verification_code: expected_code,
                    is_incoming: true,
                });

                let decision = tokio::time::timeout(PAIRING_CONFIRM_TIMEOUT, rx).await;
                if let Ok(mut map) = self.pending_pairings.lock() {
                    map.remove(&session_id);
                }

                let accepted = matches!(decision, Ok(Ok(true)));
                if accepted {
                    self.paired_store.upsert(PairedDevice {
                        device_id: device_id.clone(),
                        device_name: device_name.clone(),
                        platform,
                        cert_fingerprint: cert_fingerprint.clone(),
                        paired_at_unix: now_unix_secs(),
                    })?;
                }

                let reason = if accepted {
                    None
                } else if decision.is_err() {
                    Some("Pairing request expired".into())
                } else {
                    Some("Rejected by user".into())
                };

                write_control_message(
                    &mut stream,
                    &ControlMessage::PairingConfirm {
                        session_id: session_id.clone(),
                        accepted,
                        device_id: local_id.device_id,
                        cert_fingerprint: local_id.cert_fingerprint,
                        reason: reason.clone(),
                    },
                )
                .await?;

                let _ = self.event_tx.send(EngineEvent::PairingCompleted {
                    session_id,
                    device_id,
                    device_name,
                    accepted,
                    reason,
                });
                Ok(())
            }
            ControlMessage::Unpair {
                device_id,
                cert_fingerprint,
            } => {
                // Only honor unpair from an authenticated paired peer whose fingerprint matches.
                if self
                    .paired_store
                    .is_paired_with_fingerprint(&device_id, &cert_fingerprint)
                {
                    let peer_name = self
                        .paired_store
                        .get(&device_id)
                        .map(|d| d.device_name)
                        .unwrap_or_else(|| "Device".into());
                    let _ = self.paired_store.remove(&device_id);
                    let _ = self.event_tx.send(EngineEvent::DeviceUnpaired {
                        device_id,
                        device_name: peer_name,
                    });
                }
                Ok(())
            }
            ControlMessage::Hello {
                protocol_version,
                device_id,
                device_name,
                cert_fingerprint,
                ..
            } => {
                if protocol_version != PROTOCOL_VERSION {
                    let _ = write_control_message(
                        &mut stream,
                        &ControlMessage::Error {
                            code: "PROTOCOL_VERSION_MISMATCH".into(),
                            message: format!(
                                "Unsupported protocol version {protocol_version}; expected {PROTOCOL_VERSION}"
                            ),
                        },
                    )
                    .await;
                    return Err(SharingError::Protocol("Protocol version mismatch".into()));
                }

                // Enforce strict pairing check before allowing any transfer offer.
                if !self
                    .paired_store
                    .is_paired_with_fingerprint(&device_id, &cert_fingerprint)
                {
                    let _ = write_control_message(
                        &mut stream,
                        &ControlMessage::Error {
                            code: "NOT_PAIRED".into(),
                            message: "Device is not paired or certificate fingerprint does not match"
                                .into(),
                        },
                    )
                    .await;
                    return Err(SharingError::NotPaired(device_id));
                }

                write_control_message(
                    &mut stream,
                    &ControlMessage::DeviceInfo {
                        device_id: local_id.device_id.clone(),
                        device_name: local_id.device_name.clone(),
                        platform: local_id.platform.clone(),
                        app_version: env!("CARGO_PKG_VERSION").to_string(),
                        cert_fingerprint: local_id.cert_fingerprint.clone(),
                    },
                )
                .await?;

                // Expect either MediaTransferOffer or ScreenMirrorRequest next.
                let next_msg = read_control_message(&mut stream).await?;
                if let ControlMessage::ScreenMirrorRequest {
                    session_id,
                    requester_device_id,
                    requester_device_name,
                    max_width,
                    fps,
                    quality,
                } = next_msg
                {
                    return self
                        .handle_incoming_mirror(
                            stream,
                            session_id,
                            if requester_device_id.is_empty() {
                                device_id
                            } else {
                                requester_device_id
                            },
                            if requester_device_name.is_empty() {
                                device_name
                            } else {
                                requester_device_name
                            },
                            max_width,
                            fps,
                            quality,
                        )
                        .await;
                }

                let ControlMessage::MediaTransferOffer {
                    transfer_id,
                    sender_device_id,
                    sender_device_name,
                    items,
                    total_bytes,
                } = next_msg
                else {
                    return Err(SharingError::Protocol(
                        "Expected MediaTransferOffer or ScreenMirrorRequest after Hello".into(),
                    ));
                };

                if sender_device_id != device_id {
                    return Err(SharingError::Protocol(
                        "Offer sender_device_id does not match authenticated Hello device_id"
                            .into(),
                    ));
                }

                if let Err(err) = validate_transfer_offer(&items, total_bytes) {
                    let _ = write_control_message(
                        &mut stream,
                        &ControlMessage::TransferReject {
                            transfer_id: transfer_id.clone(),
                            reason: Some(err.to_string()),
                        },
                    )
                    .await;
                    return Err(err);
                }

                // Ask user explicitly to accept or reject unless auto-accept for paired devices is enabled.
                if !self.auto_accept_transfers.load(Ordering::Relaxed) {
                    let (tx, rx) = oneshot::channel();
                    if let Ok(mut map) = self.pending_offers.lock() {
                        map.insert(transfer_id.clone(), tx);
                    }

                    let _ = self.event_tx.send(EngineEvent::IncomingOffer {
                        transfer_id: transfer_id.clone(),
                        sender_device_id: device_id,
                        sender_device_name: if sender_device_name.is_empty() {
                            device_name.clone()
                        } else {
                            sender_device_name.clone()
                        },
                        items: items.clone(),
                        total_bytes,
                    });

                    let decision = tokio::time::timeout(OFFER_CONFIRM_TIMEOUT, rx).await;
                    if let Ok(mut map) = self.pending_offers.lock() {
                        map.remove(&transfer_id);
                    }

                    if !matches!(decision, Ok(Ok(true))) {
                        let reason = if decision.is_err() {
                            "Offer timed out".to_string()
                        } else {
                            "Rejected by user".to_string()
                        };
                        let _ = write_control_message(
                            &mut stream,
                            &ControlMessage::TransferReject {
                                transfer_id: transfer_id.clone(),
                                reason: Some(reason.clone()),
                            },
                        )
                        .await;
                        let _ = self.event_tx.send(EngineEvent::TransferFailed {
                            transfer_id,
                            direction: "receive".into(),
                            code: "TRANSFER_REJECTED".into(),
                            message: reason,
                        });
                        return Ok(());
                    }
                }

                let accepted_ids: Vec<String> = items.iter().map(|i| i.item_id.clone()).collect();
                write_control_message(
                    &mut stream,
                    &ControlMessage::TransferAccept {
                        transfer_id: transfer_id.clone(),
                        accepted_item_ids: accepted_ids,
                    },
                )
                .await?;

                let cancel_flag = Arc::new(AtomicBool::new(false));
                if let Ok(mut map) = self.active_cancellations.lock() {
                    map.insert(transfer_id.clone(), cancel_flag.clone());
                }

                let dest_dir = self
                    .download_dir
                    .read()
                    .map_err(|_| SharingError::Internal("Download dir lock poisoned".into()))?
                    .clone();

                let event_tx = self.event_tx.clone();
                let res = receive_items(
                    &mut stream,
                    &transfer_id,
                    &items,
                    &dest_dir,
                    &cancel_flag,
                    |progress: TransferProgressUpdate| {
                        let _ = event_tx.send(EngineEvent::TransferProgress {
                            transfer_id: progress.transfer_id,
                            item_id: progress.item_id,
                            file_name: progress.file_name,
                            bytes_transferred: progress.bytes_transferred,
                            total_bytes: progress.total_bytes,
                            speed_bytes_per_sec: progress.speed_bytes_per_sec,
                            direction: "receive".into(),
                        });
                    },
                )
                .await;

                if let Ok(mut map) = self.active_cancellations.lock() {
                    map.remove(&transfer_id);
                }

                match res {
                    Ok(completed) => {
                        let saved_paths = completed
                            .iter()
                            .filter_map(|c| c.saved_path.as_ref().map(|p| p.display().to_string()))
                            .collect();
                        let _ = self.event_tx.send(EngineEvent::TransferCompleted {
                            transfer_id,
                            direction: "receive".into(),
                            peer_device_name: sender_device_name,
                            file_count: completed.len(),
                            total_bytes,
                            saved_paths,
                            verified: completed.iter().all(|c| c.verified),
                        });
                        Ok(())
                    }
                    Err(err) => {
                        let _ = self.event_tx.send(EngineEvent::TransferFailed {
                            transfer_id,
                            direction: "receive".into(),
                            code: err.code().into(),
                            message: err.to_string(),
                        });
                        Err(err)
                    }
                }
            }
            other => {
                let _ = write_control_message(
                    &mut stream,
                    &ControlMessage::Error {
                        code: "PROTOCOL_ERROR".into(),
                        message: format!("Unexpected initial message: {other:?}"),
                    },
                )
                .await;
                Err(SharingError::Protocol(format!(
                    "Unexpected initial message: {other:?}"
                )))
            }
        }
    }

    /// Initiates an explicit pairing session with a discovered peer.
    /// Emits `PairingCodeGenerated` with the 6-digit SAS verification code so both users
    /// can visually confirm it matches before the receiver accepts.
    pub async fn request_pairing(
        &self,
        addr: SocketAddr,
        peer_device_id: String,
        peer_device_name: String,
        peer_platform: String,
    ) -> SharingResult<PairedDevice> {
        let local_id = self
            .identity
            .read()
            .map_err(|_| SharingError::Internal("Identity lock poisoned".into()))?
            .clone();

        let (tls_config, captured_fp) = build_pairing_client_config();
        let connector = TlsConnector::from(tls_config);
        let tcp = TcpStream::connect(addr)
            .await
            .map_err(|e| SharingError::Network(format!("Failed to connect to {addr}: {e}")))?;
        let server_name = ServerName::try_from("shar-ing.local")
            .map_err(|e| SharingError::Tls(format!("Invalid SNI: {e}")))?;
        let mut tls = connector
            .connect(server_name, tcp)
            .await
            .map_err(|e| SharingError::Tls(format!("TLS handshake failed: {e}")))?;

        let peer_fingerprint = captured_fp
            .lock()
            .ok()
            .and_then(|g| g.clone())
            .ok_or_else(|| SharingError::Tls("Failed to capture peer certificate".into()))?;

        let session_id = Uuid::new_v4().to_string();
        let verification_code = derive_pairing_code(
            &local_id.cert_fingerprint,
            &peer_fingerprint,
            &session_id,
        );

        let _ = self.event_tx.send(EngineEvent::PairingCodeGenerated {
            session_id: session_id.clone(),
            peer_device_id: peer_device_id.clone(),
            peer_device_name: peer_device_name.clone(),
            verification_code: verification_code.clone(),
            is_incoming: false,
        });

        write_control_message(
            &mut tls,
            &ControlMessage::PairingRequest {
                session_id: session_id.clone(),
                device_id: local_id.device_id,
                device_name: local_id.device_name,
                platform: local_id.platform,
                cert_fingerprint: local_id.cert_fingerprint,
                verification_code,
            },
        )
        .await?;

        let reply = tokio::time::timeout(PAIRING_CONFIRM_TIMEOUT, read_control_message(&mut tls))
            .await
            .map_err(|_| SharingError::PairingExpired)??;

        match reply {
            ControlMessage::PairingConfirm {
                accepted,
                device_id,
                cert_fingerprint,
                reason,
                ..
            } => {
                if !accepted {
                    let msg = reason.unwrap_or_else(|| "Pairing rejected by peer".into());
                    let _ = self.event_tx.send(EngineEvent::PairingCompleted {
                        session_id,
                        device_id: peer_device_id,
                        device_name: peer_device_name,
                        accepted: false,
                        reason: Some(msg.clone()),
                    });
                    return Err(SharingError::PairingRejected(msg));
                }

                // Ensure the confirmed fingerprint matches the actual TLS certificate we connected to.
                if !cert_fingerprint.eq_ignore_ascii_case(&peer_fingerprint) {
                    return Err(SharingError::CertificateMismatch {
                        expected: peer_fingerprint,
                        actual: cert_fingerprint,
                    });
                }

                let paired = PairedDevice {
                    device_id: if device_id.is_empty() {
                        peer_device_id
                    } else {
                        device_id
                    },
                    device_name: peer_device_name.clone(),
                    platform: peer_platform,
                    cert_fingerprint: peer_fingerprint,
                    paired_at_unix: now_unix_secs(),
                };
                self.paired_store.upsert(paired.clone())?;

                let _ = self.event_tx.send(EngineEvent::PairingCompleted {
                    session_id,
                    device_id: paired.device_id.clone(),
                    device_name: paired.device_name.clone(),
                    accepted: true,
                    reason: None,
                });
                Ok(paired)
            }
            other => Err(SharingError::Protocol(format!(
                "Unexpected pairing response: {other:?}"
            ))),
        }
    }

    #[allow(clippy::too_many_arguments)]
    async fn handle_incoming_mirror(
        &self,
        mut stream: tokio_rustls::server::TlsStream<TcpStream>,
        session_id: String,
        requester_device_id: String,
        requester_device_name: String,
        max_width: u32,
        fps: u8,
        quality: u8,
    ) -> SharingResult<()> {
        let (tx, rx) = oneshot::channel();
        if let Ok(mut map) = self.pending_mirror_requests.lock() {
            map.insert(session_id.clone(), tx);
        }

        let _ = self.event_tx.send(EngineEvent::IncomingMirrorRequest {
            session_id: session_id.clone(),
            requester_device_id,
            requester_device_name,
            max_width,
            fps,
            quality,
        });

        let decision = tokio::time::timeout(OFFER_CONFIRM_TIMEOUT, rx).await;
        if let Ok(mut map) = self.pending_mirror_requests.lock() {
            map.remove(&session_id);
        }

        let Some((width, height)) = (match decision {
            Ok(Ok(Some(dims))) => Some(dims),
            _ => None,
        }) else {
            let reason = if decision.is_err() {
                "Mirror request timed out".to_string()
            } else {
                "Rejected by user".to_string()
            };
            let _ = write_control_message(
                &mut stream,
                &ControlMessage::ScreenMirrorReject {
                    session_id: session_id.clone(),
                    reason: Some(reason.clone()),
                },
            )
            .await;
            let _ = self.event_tx.send(EngineEvent::MirrorSessionEnded {
                session_id,
                reason: Some(reason),
            });
            return Ok(());
        };

        write_control_message(
            &mut stream,
            &ControlMessage::ScreenMirrorAccept {
                session_id: session_id.clone(),
                width,
                height,
            },
        )
        .await?;

        let (frame_tx, mut frame_rx) = mpsc::channel::<MirrorMediaPacket>(8);
        if let Ok(mut map) = self.mirror_frame_senders.lock() {
            map.insert(session_id.clone(), frame_tx);
        }

        let _ = self.event_tx.send(EngineEvent::MirrorSessionStarted {
            session_id: session_id.clone(),
            width,
            height,
        });

        let (mut reader, mut writer) = tokio::io::split(stream);
        let event_tx = self.event_tx.clone();
        let read_session_id = session_id.clone();

        let read_task = tokio::spawn(async move {
            loop {
                match read_next_frame(&mut reader).await {
                    Ok(IncomingFrame::Control(ControlMessage::RemoteInputEvent {
                        action,
                        ..
                    })) => {
                        let _ = event_tx.send(EngineEvent::RemoteInputReceived {
                            session_id: read_session_id.clone(),
                            action,
                        });
                    }
                    Ok(IncomingFrame::Control(ControlMessage::ScreenMirrorStop { .. })) => {
                        break;
                    }
                    Ok(_) => continue,
                    Err(_) => break,
                }
            }
        });

        let write_session_id = session_id.clone();
        let write_task = tokio::spawn(async move {
            while let Some(packet) = frame_rx.recv().await {
                let res = match packet {
                    MirrorMediaPacket::Video(jpeg) => write_video_frame(&mut writer, &jpeg).await,
                    MirrorMediaPacket::Audio(pcm) => write_audio_frame(&mut writer, &pcm).await,
                };
                if res.is_err() {
                    break;
                }
            }
            let _ = write_control_message(
                &mut writer,
                &ControlMessage::ScreenMirrorStop {
                    session_id: write_session_id,
                },
            )
            .await;
        });

        tokio::select! {
            _ = read_task => {},
            _ = write_task => {},
        }

        if let Ok(mut map) = self.mirror_frame_senders.lock() {
            map.remove(&session_id);
        }
        let _ = self.event_tx.send(EngineEvent::MirrorSessionEnded {
            session_id,
            reason: None,
        });
        Ok(())
    }

    /// Connects from macOS to a paired Android device and streams live screen frames
    /// to `on_frame` while allowing concurrent remote touch/navigation inputs.
    #[allow(clippy::too_many_arguments)]
    pub async fn run_mirror_client<F>(
        &self,
        addr: SocketAddr,
        peer_device_id: &str,
        session_id: String,
        max_width: u32,
        fps: u8,
        quality: u8,
        mut on_frame: F,
    ) -> SharingResult<()>
    where
        F: FnMut(Vec<u8>) -> bool + Send + 'static,
    {
        let paired = self
            .paired_store
            .get(peer_device_id)
            .ok_or_else(|| SharingError::NotPaired(peer_device_id.to_string()))?;

        let local_id = self
            .identity
            .read()
            .map_err(|_| SharingError::Internal("Identity lock poisoned".into()))?
            .clone();

        let tls_config = build_pinned_client_config(paired.cert_fingerprint.clone());
        let connector = TlsConnector::from(tls_config);
        let tcp = TcpStream::connect(addr)
            .await
            .map_err(|e| SharingError::Network(format!("Failed to connect to {addr}: {e}")))?;
        let server_name = ServerName::try_from("shar-ing.local")
            .map_err(|e| SharingError::Tls(format!("Invalid SNI: {e}")))?;
        let mut tls = connector
            .connect(server_name, tcp)
            .await
            .map_err(|e| SharingError::Tls(format!("TLS handshake failed: {e}")))?;

        write_control_message(
            &mut tls,
            &ControlMessage::Hello {
                protocol_version: PROTOCOL_VERSION,
                device_id: local_id.device_id.clone(),
                device_name: local_id.device_name.clone(),
                platform: local_id.platform.clone(),
                cert_fingerprint: local_id.cert_fingerprint.clone(),
            },
        )
        .await?;

        match read_control_message(&mut tls).await? {
            ControlMessage::DeviceInfo { .. } => {}
            ControlMessage::Error { code, message } => {
                if code == "NOT_PAIRED" {
                    let _ = self.paired_store.remove(&paired.device_id);
                    let _ = self.event_tx.send(EngineEvent::DeviceUnpaired {
                        device_id: paired.device_id.clone(),
                        device_name: paired.device_name.clone(),
                    });
                    return Err(SharingError::NotPaired(message));
                }
                return Err(SharingError::Protocol(format!("{code}: {message}")));
            }
            other => {
                return Err(SharingError::Protocol(format!(
                    "Expected DeviceInfo, got {other:?}"
                )));
            }
        }

        write_control_message(
            &mut tls,
            &ControlMessage::ScreenMirrorRequest {
                session_id: session_id.clone(),
                requester_device_id: local_id.device_id,
                requester_device_name: local_id.device_name,
                max_width,
                fps,
                quality,
            },
        )
        .await?;

        let (width, height) = match tokio::time::timeout(
            OFFER_CONFIRM_TIMEOUT,
            read_control_message(&mut tls),
        )
        .await
        .map_err(|_| SharingError::TransferRejected("Mirror request timed out".into()))??
        {
            ControlMessage::ScreenMirrorAccept { width, height, .. } => (width, height),
            ControlMessage::ScreenMirrorReject { reason, .. } => {
                return Err(SharingError::TransferRejected(
                    reason.unwrap_or_else(|| "Rejected by user".into()),
                ));
            }
            ControlMessage::Error { message, .. } => {
                return Err(SharingError::Protocol(message));
            }
            other => {
                return Err(SharingError::Protocol(format!(
                    "Unexpected mirror response: {other:?}"
                )));
            }
        };

        let (input_tx, mut input_rx) = mpsc::unbounded_channel::<ControlMessage>();
        if let Ok(mut map) = self.mirror_input_senders.lock() {
            map.insert(session_id.clone(), input_tx);
        }

        let _ = self.event_tx.send(EngineEvent::MirrorSessionStarted {
            session_id: session_id.clone(),
            width,
            height,
        });

        let (mut reader, mut writer) = tokio::io::split(tls);

        let write_task = tokio::spawn(async move {
            while let Some(msg) = input_rx.recv().await {
                let is_stop = matches!(msg, ControlMessage::ScreenMirrorStop { .. });
                if write_control_message(&mut writer, &msg).await.is_err() || is_stop {
                    break;
                }
            }
        });

        let read_task = tokio::spawn(async move {
            loop {
                match read_next_frame(&mut reader).await {
                    Ok(IncomingFrame::VideoFrame(jpeg)) => {
                        let mut packet = Vec::with_capacity(jpeg.len() + 1);
                        packet.push(0x01);
                        packet.extend_from_slice(&jpeg);
                        if !on_frame(packet) {
                            break;
                        }
                    }
                    Ok(IncomingFrame::AudioFrame(pcm)) => {
                        let mut packet = Vec::with_capacity(pcm.len() + 1);
                        packet.push(0x02);
                        packet.extend_from_slice(&pcm);
                        if !on_frame(packet) {
                            break;
                        }
                    }
                    Ok(IncomingFrame::Control(ControlMessage::ScreenMirrorStop { .. })) => {
                        break;
                    }
                    Ok(_) => continue,
                    Err(_) => break,
                }
            }
        });

        tokio::select! {
            _ = read_task => {},
            _ = write_task => {},
        }

        if let Ok(mut map) = self.mirror_input_senders.lock() {
            map.remove(&session_id);
        }
        let _ = self.event_tx.send(EngineEvent::MirrorSessionEnded {
            session_id,
            reason: None,
        });
        Ok(())
    }

    /// Best-effort notification to a paired peer that we have unpaired it.
    pub async fn notify_unpair(
        &self,
        addr: SocketAddr,
        peer_cert_fingerprint: String,
    ) -> SharingResult<()> {
        let local_id = self
            .identity
            .read()
            .map_err(|_| SharingError::Internal("Identity lock poisoned".into()))?
            .clone();

        let tls_config = build_pinned_client_config(peer_cert_fingerprint);
        let connector = TlsConnector::from(tls_config);
        let tcp = tokio::time::timeout(Duration::from_secs(3), TcpStream::connect(addr))
            .await
            .map_err(|_| SharingError::Network("Unpair notify timed out".into()))?
            .map_err(|e| SharingError::Network(format!("Failed to connect for unpair: {e}")))?;
        let server_name = ServerName::try_from("shar-ing.local")
            .map_err(|e| SharingError::Tls(format!("Invalid SNI: {e}")))?;
        let mut tls = tokio::time::timeout(
            Duration::from_secs(3),
            connector.connect(server_name, tcp),
        )
        .await
        .map_err(|_| SharingError::Tls("Unpair TLS handshake timed out".into()))?
        .map_err(|e| SharingError::Tls(format!("Unpair TLS failed: {e}")))?;

        write_control_message(
            &mut tls,
            &ControlMessage::Unpair {
                device_id: local_id.device_id,
                cert_fingerprint: local_id.cert_fingerprint,
            },
        )
        .await
    }

    /// Sends one or more photos/videos to an already-paired device over a certificate-pinned TLS session.
    pub async fn send_media_files(
        &self,
        addr: SocketAddr,
        peer_device_id: &str,
        files: Vec<OutgoingMediaFile>,
        transfer_id_override: Option<String>,
    ) -> SharingResult<Vec<CompletedItemResult>> {
        let paired = self
            .paired_store
            .get(peer_device_id)
            .ok_or_else(|| SharingError::NotPaired(peer_device_id.to_string()))?;

        let offers: Vec<MediaOfferItem> = files.iter().map(|f| f.offer.clone()).collect();
        let total_bytes: u64 = offers.iter().map(|o| o.size_bytes).sum();
        validate_transfer_offer(&offers, total_bytes)?;

        let local_id = self
            .identity
            .read()
            .map_err(|_| SharingError::Internal("Identity lock poisoned".into()))?
            .clone();

        let transfer_id = transfer_id_override.unwrap_or_else(|| Uuid::new_v4().to_string());
        let cancel_flag = Arc::new(AtomicBool::new(false));
        if let Ok(mut map) = self.active_cancellations.lock() {
            map.insert(transfer_id.clone(), cancel_flag.clone());
        }

        let res = self
            .execute_send(
                addr,
                &paired,
                &local_id,
                &transfer_id,
                &files,
                &offers,
                total_bytes,
                &cancel_flag,
            )
            .await;

        if let Ok(mut map) = self.active_cancellations.lock() {
            map.remove(&transfer_id);
        }

        match res {
            Ok(completed) => {
                let _ = self.event_tx.send(EngineEvent::TransferCompleted {
                    transfer_id,
                    direction: "send".into(),
                    peer_device_name: paired.device_name,
                    file_count: completed.len(),
                    total_bytes,
                    saved_paths: Vec::new(),
                    verified: completed.iter().all(|c| c.verified),
                });
                Ok(completed)
            }
            Err(err) => {
                let _ = self.event_tx.send(EngineEvent::TransferFailed {
                    transfer_id,
                    direction: "send".into(),
                    code: err.code().into(),
                    message: err.to_string(),
                });
                Err(err)
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    async fn execute_send(
        &self,
        addr: SocketAddr,
        paired: &PairedDevice,
        local_id: &DeviceIdentity,
        transfer_id: &str,
        files: &[OutgoingMediaFile],
        offers: &[MediaOfferItem],
        total_bytes: u64,
        cancel_flag: &Arc<AtomicBool>,
    ) -> SharingResult<Vec<CompletedItemResult>> {
        let tls_config = build_pinned_client_config(paired.cert_fingerprint.clone());
        let connector = TlsConnector::from(tls_config);
        let tcp = TcpStream::connect(addr)
            .await
            .map_err(|e| SharingError::Network(format!("Failed to connect to {addr}: {e}")))?;
        let server_name = ServerName::try_from("shar-ing.local")
            .map_err(|e| SharingError::Tls(format!("Invalid SNI: {e}")))?;
        let mut tls = connector.connect(server_name, tcp).await.map_err(|e| {
            let msg = e.to_string();
            if msg.contains("fingerprint mismatch") {
                SharingError::CertificateMismatch {
                    expected: paired.cert_fingerprint.clone(),
                    actual: "untrusted".into(),
                }
            } else {
                SharingError::Tls(format!("TLS handshake failed: {msg}"))
            }
        })?;

        write_control_message(
            &mut tls,
            &ControlMessage::Hello {
                protocol_version: PROTOCOL_VERSION,
                device_id: local_id.device_id.clone(),
                device_name: local_id.device_name.clone(),
                platform: local_id.platform.clone(),
                cert_fingerprint: local_id.cert_fingerprint.clone(),
            },
        )
        .await?;

        match read_control_message(&mut tls).await? {
            ControlMessage::DeviceInfo { .. } => {}
            ControlMessage::Error { code, message } => {
                if code == "NOT_PAIRED" {
                    // Peer already unpaired us (e.g. while we were offline); sync local state.
                    let _ = self.paired_store.remove(&paired.device_id);
                    let _ = self.event_tx.send(EngineEvent::DeviceUnpaired {
                        device_id: paired.device_id.clone(),
                        device_name: paired.device_name.clone(),
                    });
                    return Err(SharingError::NotPaired(message));
                }
                return Err(SharingError::Protocol(format!("{code}: {message}")));
            }
            other => {
                return Err(SharingError::Protocol(format!(
                    "Expected DeviceInfo, got {other:?}"
                )));
            }
        }

        write_control_message(
            &mut tls,
            &ControlMessage::MediaTransferOffer {
                transfer_id: transfer_id.to_string(),
                sender_device_id: local_id.device_id.clone(),
                sender_device_name: local_id.device_name.clone(),
                items: offers.to_vec(),
                total_bytes,
            },
        )
        .await?;

        match tokio::time::timeout(OFFER_CONFIRM_TIMEOUT, read_control_message(&mut tls))
            .await
            .map_err(|_| SharingError::TransferRejected("Receiver did not respond in time".into()))??
        {
            ControlMessage::TransferAccept { .. } => {}
            ControlMessage::TransferReject { reason, .. } => {
                return Err(SharingError::TransferRejected(
                    reason.unwrap_or_else(|| "Rejected by receiver".into()),
                ));
            }
            ControlMessage::Error { message, .. } => {
                return Err(SharingError::Protocol(message));
            }
            other => {
                return Err(SharingError::Protocol(format!(
                    "Unexpected offer response: {other:?}"
                )));
            }
        }

        let event_tx = self.event_tx.clone();
        send_items(
            &mut tls,
            transfer_id,
            files,
            cancel_flag,
            |progress: TransferProgressUpdate| {
                let _ = event_tx.send(EngineEvent::TransferProgress {
                    transfer_id: progress.transfer_id,
                    item_id: progress.item_id,
                    file_name: progress.file_name,
                    bytes_transferred: progress.bytes_transferred,
                    total_bytes: progress.total_bytes,
                    speed_bytes_per_sec: progress.speed_bytes_per_sec,
                    direction: "send".into(),
                });
            },
        )
        .await
    }
}
