pub mod api;
pub mod discovery;
pub mod error;
mod frb_generated;
pub mod protocol;
pub mod security;
pub mod transfer;
pub mod transport;

use std::net::SocketAddr;
use std::path::PathBuf;
use std::sync::{Arc, OnceLock, RwLock};

use serde::{Deserialize, Serialize};
use tokio::runtime::Runtime;
use uuid::Uuid;

use crate::discovery::{DiscoveredDevice, DiscoveryManager};
use crate::error::{SharingError, SharingResult};
use crate::protocol::{classify_media, validate_file_name, MediaMetadata, MediaOfferItem};
use crate::security::{DeviceIdentity, PairedDevice, PairedDeviceStore};
use crate::transfer::OutgoingMediaFile;
use crate::transport::{EngineEvent, TransportEngine};

pub const ENGINE_VERSION: &str = env!("CARGO_PKG_VERSION");

/// Snapshot of the local engine status exposed to Flutter.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EngineStatus {
    pub version: String,
    pub running: bool,
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub cert_fingerprint: String,
    pub listen_port: u16,
    pub download_dir: String,
}

/// High-level facade coordinating the Tokio runtime, mDNS discovery, and TLS transport engine.
pub struct SharingEngine {
    runtime: Runtime,
    storage_dir: PathBuf,
    transport: Arc<TransportEngine>,
    discovery: RwLock<Option<DiscoveryManager>>,
}

static GLOBAL_ENGINE: OnceLock<RwLock<Option<Arc<SharingEngine>>>> = OnceLock::new();

fn global_slot() -> &'static RwLock<Option<Arc<SharingEngine>>> {
    GLOBAL_ENGINE.get_or_init(|| RwLock::new(None))
}

impl SharingEngine {
    /// Initializes and starts the shar-ing engine (TLS server + mDNS discovery).
    pub fn start(
        device_name: String,
        platform: String,
        storage_dir: PathBuf,
        download_dir: PathBuf,
        preferred_port: u16,
    ) -> SharingResult<Arc<Self>> {
        std::fs::create_dir_all(&storage_dir)?;
        std::fs::create_dir_all(&download_dir)?;

        let identity = DeviceIdentity::load_or_create(&storage_dir, device_name, platform)?;
        let paired_store = PairedDeviceStore::load(&storage_dir)?;
        let transport = Arc::new(TransportEngine::new(
            identity.clone(),
            paired_store,
            download_dir,
        ));

        let runtime = tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .thread_name("shar-ing-net")
            .build()
            .map_err(|e| SharingError::Internal(format!("Failed to build Tokio runtime: {e}")))?;

        let port = match runtime.block_on(transport.start_server(preferred_port)) {
            Ok(p) => p,
            Err(_) if preferred_port != 0 => runtime.block_on(transport.start_server(0))?,
            Err(e) => return Err(e),
        };

        let discovery = match DiscoveryManager::new(identity.device_id.clone()) {
            Ok(mgr) => {
                let _ = mgr.start_advertising(
                    &identity.device_name,
                    &identity.platform,
                    &identity.cert_fingerprint,
                    port,
                );
                let _ = mgr.start_browsing();
                Some(mgr)
            }
            Err(_) => None,
        };

        let engine = Arc::new(Self {
            runtime,
            storage_dir,
            transport,
            discovery: RwLock::new(discovery),
        });

        if let Ok(mut slot) = global_slot().write() {
            *slot = Some(engine.clone());
        }
        Ok(engine)
    }

    pub fn current() -> SharingResult<Arc<Self>> {
        global_slot()
            .read()
            .ok()
            .and_then(|g| g.clone())
            .ok_or_else(|| SharingError::Internal("Engine not started".into()))
    }

    pub fn status(&self) -> SharingResult<EngineStatus> {
        let id = self
            .transport
            .identity
            .read()
            .map_err(|_| SharingError::Internal("Identity lock poisoned".into()))?
            .clone();
        let download_dir = self
            .transport
            .download_dir
            .read()
            .map_err(|_| SharingError::Internal("Download dir lock poisoned".into()))?
            .display()
            .to_string();

        Ok(EngineStatus {
            version: ENGINE_VERSION.to_string(),
            running: true,
            device_id: id.device_id,
            device_name: id.device_name,
            platform: id.platform,
            cert_fingerprint: id.cert_fingerprint,
            listen_port: self.transport.listen_port(),
            download_dir,
        })
    }

    pub fn discovered_devices(&self) -> Vec<DiscoveredDevice> {
        self.discovery
            .read()
            .ok()
            .and_then(|g| g.as_ref().map(|d| d.list_devices()))
            .unwrap_or_default()
    }

    pub fn refresh_discovery(&self) -> SharingResult<()> {
        let id = self
            .transport
            .identity
            .read()
            .map_err(|_| SharingError::Internal("Identity lock poisoned".into()))?
            .clone();
        let port = self.transport.listen_port();
        if let Ok(guard) = self.discovery.read() {
            if let Some(ref mgr) = *guard {
                mgr.refresh(&id.device_name, &id.platform, &id.cert_fingerprint, port)?;
            }
        }
        Ok(())
    }

    pub fn paired_devices(&self) -> Vec<PairedDevice> {
        self.transport.paired_store.list()
    }

    pub fn unpair_device(&self, device_id: &str) -> SharingResult<bool> {
        let peer_fp = self
            .transport
            .paired_store
            .get(device_id)
            .map(|d| d.cert_fingerprint);
        let peer_addr = self
            .discovered_devices()
            .into_iter()
            .find(|d| d.device_id == device_id)
            .and_then(|d| format!("{}:{}", d.ip_address, d.port).parse::<SocketAddr>().ok());

        let removed = self.transport.paired_store.remove(device_id)?;

        if removed {
            if let (Some(addr), Some(fp)) = (peer_addr, peer_fp) {
                let transport = self.transport.clone();
                self.runtime.spawn(async move {
                    let _ = transport.notify_unpair(addr, fp).await;
                });
            }
        }
        Ok(removed)
    }

    pub fn update_device_name(&self, new_name: String) -> SharingResult<()> {
        self.transport.set_device_name(new_name.clone(), &self.storage_dir)?;
        let id = self
            .transport
            .identity
            .read()
            .map_err(|_| SharingError::Internal("Identity lock poisoned".into()))?
            .clone();
        let port = self.transport.listen_port();
        if let Ok(guard) = self.discovery.read() {
            if let Some(ref mgr) = *guard {
                let _ = mgr.start_advertising(
                    &id.device_name,
                    &id.platform,
                    &id.cert_fingerprint,
                    port,
                );
            }
        }
        Ok(())
    }

    pub fn update_download_dir(&self, path: PathBuf) -> SharingResult<()> {
        self.transport.set_download_dir(path)
    }

    pub fn set_auto_accept_transfers(&self, enabled: bool) {
        self.transport.set_auto_accept_transfers(enabled);
    }

    pub fn auto_accept_transfers(&self) -> bool {
        self.transport.auto_accept_transfers()
    }

    pub fn subscribe_events(&self) -> tokio::sync::broadcast::Receiver<EngineEvent> {
        self.transport.subscribe_events()
    }

    pub fn request_pairing(
        &self,
        ip: String,
        port: u16,
        peer_device_id: String,
        peer_device_name: String,
        peer_platform: String,
    ) -> SharingResult<PairedDevice> {
        let addr: SocketAddr = format!("{ip}:{port}")
            .parse()
            .map_err(|e| SharingError::InvalidInput(format!("Invalid address {ip}:{port}: {e}")))?;
        self.runtime.block_on(self.transport.request_pairing(
            addr,
            peer_device_id,
            peer_device_name,
            peer_platform,
        ))
    }

    pub fn respond_to_pairing(&self, session_id: &str, accept: bool) -> SharingResult<()> {
        self.transport.respond_to_pairing(session_id, accept)
    }

    pub fn respond_to_offer(&self, transfer_id: &str, accept: bool) -> SharingResult<()> {
        self.transport.respond_to_offer(transfer_id, accept)
    }

    pub fn cancel_transfer(&self, transfer_id: &str) -> bool {
        self.transport.cancel_transfer(transfer_id)
    }

    pub fn respond_to_mirror(
        &self,
        session_id: &str,
        accept: bool,
        width: u32,
        height: u32,
    ) -> SharingResult<()> {
        self.transport
            .respond_to_mirror(session_id, accept, width, height)
    }

    pub fn push_mirror_frame(&self, session_id: &str, jpeg_bytes: Vec<u8>) -> bool {
        self.transport.push_mirror_frame(session_id, jpeg_bytes)
    }

    pub fn push_mirror_audio(&self, session_id: &str, pcm_bytes: Vec<u8>) -> bool {
        self.transport.push_mirror_audio(session_id, pcm_bytes)
    }

    pub fn send_remote_input(
        &self,
        session_id: &str,
        action: crate::protocol::RemoteAction,
    ) -> SharingResult<()> {
        self.transport.send_remote_input(session_id, action)
    }

    pub fn stop_mirror_session(&self, session_id: &str) {
        self.transport.stop_mirror_session(session_id);
    }

    pub fn start_mirror_client<F>(
        &self,
        ip: String,
        port: u16,
        peer_device_id: String,
        session_id: String,
        max_width: u32,
        fps: u8,
        quality: u8,
        on_frame: F,
    ) -> SharingResult<()>
    where
        F: FnMut(Vec<u8>) -> bool + Send + 'static,
    {
        let addr: SocketAddr = format!("{ip}:{port}")
            .parse()
            .map_err(|e| SharingError::InvalidInput(format!("Invalid address {ip}:{port}: {e}")))?;
        let transport = self.transport.clone();
        self.runtime.spawn(async move {
            if let Err(err) = transport
                .run_mirror_client(
                    addr,
                    &peer_device_id,
                    session_id.clone(),
                    max_width,
                    fps,
                    quality,
                    on_frame,
                )
                .await
            {
                let _ = transport.event_tx.send(EngineEvent::MirrorSessionEnded {
                    session_id,
                    reason: Some(err.to_string()),
                });
            }
        });
        Ok(())
    }

    /// Starts sending the provided local photo/video file paths asynchronously on the engine runtime.
    /// Returns the `transfer_id` immediately so the UI can track progress or cancel.
    pub fn start_send_files(
        &self,
        ip: String,
        port: u16,
        peer_device_id: String,
        file_paths: Vec<String>,
    ) -> SharingResult<String> {
        let addr: SocketAddr = format!("{ip}:{port}")
            .parse()
            .map_err(|e| SharingError::InvalidInput(format!("Invalid address {ip}:{port}: {e}")))?;

        let mut outgoing = Vec::with_capacity(file_paths.len());
        for raw_path in file_paths {
            let path = PathBuf::from(&raw_path);
            let meta = std::fs::metadata(&path)?;
            if !meta.is_file() {
                return Err(SharingError::InvalidInput(format!(
                    "Not a file: {raw_path}"
                )));
            }
            let file_name = path
                .file_name()
                .and_then(|n| n.to_str())
                .ok_or_else(|| SharingError::InvalidFileName(raw_path.clone()))?;
            let clean_name = validate_file_name(file_name)?;
            let media_kind = classify_media(&clean_name, None)?;
            outgoing.push(OutgoingMediaFile {
                offer: MediaOfferItem {
                    item_id: Uuid::new_v4().to_string(),
                    file_name: clean_name,
                    size_bytes: meta.len(),
                    media_kind,
                    mime_type: None,
                    sha256_hex: None,
                    metadata: MediaMetadata::default(),
                },
                source_path: path,
            });
        }

        let transfer_id = Uuid::new_v4().to_string();
        let transport = self.transport.clone();
        let tid = transfer_id.clone();

        self.runtime.spawn(async move {
            let _ = transport
                .send_media_files(addr, &peer_device_id, outgoing, Some(tid))
                .await;
        });

        Ok(transfer_id)
    }

    pub fn stop(&self) {
        if let Ok(mut guard) = self.discovery.write() {
            if let Some(mgr) = guard.take() {
                mgr.stop();
            }
        }
    }
}
