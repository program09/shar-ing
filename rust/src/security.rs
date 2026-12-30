use std::collections::HashMap;
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use rcgen::{CertificateParams, DistinguishedName, DnType, KeyPair};
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer, ServerName, UnixTime};
use rustls::{ClientConfig, DigitallySignedStruct, ServerConfig, SignatureScheme};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use uuid::Uuid;

use crate::error::{SharingError, SharingResult};
use crate::protocol::validate_file_name;

/// Local device identity backed by a self-signed X.509 certificate for TLS.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DeviceIdentity {
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub cert_der: Vec<u8>,
    pub key_pkcs8_der: Vec<u8>,
    pub cert_fingerprint: String,
}

/// A device that the user has explicitly paired and verified.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PairedDevice {
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub cert_fingerprint: String,
    pub paired_at_unix: i64,
}

/// Computes the canonical uppercase hex SHA-256 fingerprint of a DER certificate.
pub fn cert_fingerprint_sha256(cert_der: &[u8]) -> String {
    let digest = Sha256::digest(cert_der);
    hex::encode_upper(digest)
}

/// Generates a 6-digit Short Authentication String (SAS) verification code derived
/// deterministically from both peers' TLS certificate fingerprints and the pairing session ID.
/// Both users compare this code visually before confirming pairing.
pub fn derive_pairing_code(
    fingerprint_a: &str,
    fingerprint_b: &str,
    session_id: &str,
) -> String {
    let (first, second) = if fingerprint_a <= fingerprint_b {
        (fingerprint_a, fingerprint_b)
    } else {
        (fingerprint_b, fingerprint_a)
    };
    let mut hasher = Sha256::new();
    hasher.update(b"shar-ing-pairing-v1:");
    hasher.update(first.as_bytes());
    hasher.update(b":");
    hasher.update(second.as_bytes());
    hasher.update(b":");
    hasher.update(session_id.as_bytes());
    let digest = hasher.finalize();
    let num = u32::from_be_bytes([digest[0], digest[1], digest[2], digest[3]]) % 1_000_000;
    format!("{num:06}")
}

impl DeviceIdentity {
    /// Generates a brand new device identity with an ECDSA/Ed25519 self-signed X.509 certificate.
    pub fn generate(device_name: String, platform: String) -> SharingResult<Self> {
        let device_id = Uuid::new_v4().to_string();
        let mut params = CertificateParams::new(vec![
            "shar-ing.local".to_string(),
            "localhost".to_string(),
            device_id.clone(),
        ])
        .map_err(|e| SharingError::Tls(format!("Failed to build cert params: {e}")))?;

        let mut dn = DistinguishedName::new();
        dn.push(DnType::CommonName, format!("shar-ing-{device_id}"));
        params.distinguished_name = dn;

        let key_pair = KeyPair::generate()
            .map_err(|e| SharingError::Tls(format!("Failed to generate key pair: {e}")))?;
        let cert = params
            .self_signed(&key_pair)
            .map_err(|e| SharingError::Tls(format!("Failed to self-sign certificate: {e}")))?;

        let cert_der = cert.der().to_vec();
        let key_pkcs8_der = key_pair.serialize_der();
        let cert_fingerprint = cert_fingerprint_sha256(&cert_der);

        Ok(Self {
            device_id,
            device_name,
            platform,
            cert_der,
            key_pkcs8_der,
            cert_fingerprint,
        })
    }

    /// Loads an existing identity from `storage_dir/identity.json` or creates and persists a new one.
    pub fn load_or_create(
        storage_dir: &Path,
        default_name: String,
        platform: String,
    ) -> SharingResult<Self> {
        fs::create_dir_all(storage_dir)?;
        let path = storage_dir.join("identity.json");
        if path.exists() {
            let data = fs::read_to_string(&path)?;
            if let Ok(mut identity) = serde_json::from_str::<DeviceIdentity>(&data) {
                if !default_name.trim().is_empty() && identity.device_name.trim().is_empty() {
                    identity.device_name = default_name;
                }
                return Ok(identity);
            }
        }
        let identity = Self::generate(default_name, platform)?;
        identity.save(storage_dir)?;
        Ok(identity)
    }

    pub fn save(&self, storage_dir: &Path) -> SharingResult<()> {
        fs::create_dir_all(storage_dir)?;
        let path = storage_dir.join("identity.json");
        let tmp = storage_dir.join("identity.json.tmp");
        let json = serde_json::to_string_pretty(self)
            .map_err(|e| SharingError::Internal(format!("Failed to serialize identity: {e}")))?;
        fs::write(&tmp, json)?;
        fs::rename(tmp, path)?;
        Ok(())
    }

    pub fn tls_server_config(&self) -> SharingResult<Arc<ServerConfig>> {
        ensure_crypto_provider();
        let certs = vec![CertificateDer::from(self.cert_der.clone())];
        let key = PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(self.key_pkcs8_der.clone()));
        let config = ServerConfig::builder()
            .with_no_client_auth()
            .with_single_cert(certs, key)
            .map_err(|e| SharingError::Tls(format!("Failed to build TLS server config: {e}")))?;
        Ok(Arc::new(config))
    }
}

/// Ensures the ring crypto provider is installed once for rustls.
pub fn ensure_crypto_provider() {
    let _ = rustls::crypto::ring::default_provider().install_default();
}

/// Persistent registry of explicitly paired devices and their pinned TLS fingerprints.
#[derive(Debug, Clone)]
pub struct PairedDeviceStore {
    storage_path: Option<PathBuf>,
    devices: Arc<Mutex<HashMap<String, PairedDevice>>>,
}

impl PairedDeviceStore {
    pub fn in_memory() -> Self {
        Self {
            storage_path: None,
            devices: Arc::new(Mutex::new(HashMap::new())),
        }
    }

    pub fn load(storage_dir: &Path) -> SharingResult<Self> {
        fs::create_dir_all(storage_dir)?;
        let path = storage_dir.join("paired_devices.json");
        let map: HashMap<String, PairedDevice> = if path.exists() {
            let content = fs::read_to_string(&path)?;
            serde_json::from_str(&content).unwrap_or_default()
        } else {
            HashMap::new()
        };
        Ok(Self {
            storage_path: Some(path),
            devices: Arc::new(Mutex::new(map)),
        })
    }

    pub fn upsert(&self, device: PairedDevice) -> SharingResult<()> {
        let mut guard = self
            .devices
            .lock()
            .map_err(|_| SharingError::Internal("Paired store lock poisoned".into()))?;
        guard.insert(device.device_id.clone(), device);
        self.persist_locked(&guard)
    }

    pub fn remove(&self, device_id: &str) -> SharingResult<bool> {
        let mut guard = self
            .devices
            .lock()
            .map_err(|_| SharingError::Internal("Paired store lock poisoned".into()))?;
        let removed = guard.remove(device_id).is_some();
        self.persist_locked(&guard)?;
        Ok(removed)
    }

    pub fn get(&self, device_id: &str) -> Option<PairedDevice> {
        self.devices
            .lock()
            .ok()
            .and_then(|g| g.get(device_id).cloned())
    }

    pub fn is_paired_with_fingerprint(&self, device_id: &str, fingerprint: &str) -> bool {
        self.get(device_id)
            .map(|d| d.cert_fingerprint.eq_ignore_ascii_case(fingerprint))
            .unwrap_or(false)
    }

    pub fn list(&self) -> Vec<PairedDevice> {
        self.devices
            .lock()
            .map(|g| g.values().cloned().collect())
            .unwrap_or_default()
    }

    fn persist_locked(&self, map: &HashMap<String, PairedDevice>) -> SharingResult<()> {
        if let Some(ref path) = self.storage_path {
            let tmp = path.with_extension("json.tmp");
            let json = serde_json::to_string_pretty(map).map_err(|e| {
                SharingError::Internal(format!("Failed to serialize paired devices: {e}"))
            })?;
            fs::write(&tmp, json)?;
            fs::rename(tmp, path)?;
        }
        Ok(())
    }
}

/// Custom TLS certificate verifier that NEVER blindly trusts certificates for transfers:
/// - In `Pinned` mode, it requires an exact SHA-256 fingerprint match against the paired device.
/// - In `Pairing` mode, it captures the peer certificate fingerprint so the caller can compute
///   the visual 6-digit SAS code and require explicit user confirmation before trusting it.
#[derive(Debug)]
struct FingerprintCertVerifier {
    expected_fingerprint: Option<String>,
    captured_fingerprint: Arc<Mutex<Option<String>>>,
}

impl ServerCertVerifier for FingerprintCertVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, rustls::Error> {
        let actual = cert_fingerprint_sha256(end_entity.as_ref());
        if let Ok(mut slot) = self.captured_fingerprint.lock() {
            *slot = Some(actual.clone());
        }
        if let Some(ref expected) = self.expected_fingerprint {
            if !expected.eq_ignore_ascii_case(&actual) {
                return Err(rustls::Error::General(format!(
                    "Certificate fingerprint mismatch: expected {expected}, actual {actual}"
                )));
            }
        }
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls12_signature(
            message,
            cert,
            dss,
            &rustls::crypto::ring::default_provider().signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(
            message,
            cert,
            dss,
            &rustls::crypto::ring::default_provider().signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        rustls::crypto::ring::default_provider()
            .signature_verification_algorithms
            .supported_schemes()
    }
}

/// Builds a TLS client configuration pinned to a paired device's exact certificate fingerprint.
pub fn build_pinned_client_config(expected_fingerprint: String) -> Arc<ClientConfig> {
    ensure_crypto_provider();
    let verifier = Arc::new(FingerprintCertVerifier {
        expected_fingerprint: Some(expected_fingerprint),
        captured_fingerprint: Arc::new(Mutex::new(None)),
    });
    let config = ClientConfig::builder()
        .dangerous()
        .with_custom_certificate_verifier(verifier)
        .with_no_client_auth();
    Arc::new(config)
}

/// Builds a TLS client configuration for the initial explicit pairing flow, returning a handle
/// containing the peer's observed certificate fingerprint after handshake.
pub fn build_pairing_client_config() -> (Arc<ClientConfig>, Arc<Mutex<Option<String>>>) {
    ensure_crypto_provider();
    let captured = Arc::new(Mutex::new(None));
    let verifier = Arc::new(FingerprintCertVerifier {
        expected_fingerprint: None,
        captured_fingerprint: captured.clone(),
    });
    let config = ClientConfig::builder()
        .dangerous()
        .with_custom_certificate_verifier(verifier)
        .with_no_client_auth();
    (Arc::new(config), captured)
}

/// Computes SHA-256 of a file using bounded 64 KiB streaming reads (never loads full file in RAM).
pub fn compute_file_sha256(path: &Path) -> SharingResult<String> {
    let mut file = fs::File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hex::encode(hasher.finalize()))
}

/// Resolves a safe `(temp_path, final_path)` pair inside `dest_dir`:
/// - Validates `file_name` against path traversal.
/// - Never overwrites an existing file silently; disambiguates with ` (1)`, ` (2)`, etc.
/// - Places the `.part` temporary file in `dest_dir` so atomic rename succeeds cleanly.
pub fn resolve_safe_destination(
    dest_dir: &Path,
    file_name: &str,
) -> SharingResult<(PathBuf, PathBuf)> {
    let clean = validate_file_name(file_name)?;
    fs::create_dir_all(dest_dir)?;

    let mut final_path = dest_dir.join(&clean);
    if final_path.exists() {
        let (stem, ext) = match clean.rsplit_once('.') {
            Some((s, e)) => (s, Some(e)),
            None => (clean.as_str(), None),
        };
        let mut counter = 1u32;
        loop {
            let candidate_name = match ext {
                Some(e) => format!("{stem} ({counter}).{e}"),
                None => format!("{stem} ({counter})"),
            };
            let candidate = dest_dir.join(&candidate_name);
            if !candidate.exists() {
                final_path = candidate;
                break;
            }
            counter = counter
                .checked_add(1)
                .ok_or_else(|| SharingError::Internal("Too many duplicate file names".into()))?;
        }
    }

    let temp_name = format!(".sharing_{}.part", Uuid::new_v4());
    let temp_path = dest_dir.join(temp_name);
    Ok((temp_path, final_path))
}

pub fn now_unix_secs() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pairing_code_is_symmetric_and_6_digits() {
        let code1 = derive_pairing_code("AA11", "BB22", "sess-123");
        let code2 = derive_pairing_code("BB22", "AA11", "sess-123");
        assert_eq!(code1, code2);
        assert_eq!(code1.len(), 6);
        assert!(code1.chars().all(|c| c.is_ascii_digit()));

        let different = derive_pairing_code("AA11", "CC33", "sess-123");
        assert_ne!(code1, different);
    }

    #[test]
    fn safe_destination_avoids_overwrite_and_traversal() {
        let tmp_dir = std::env::temp_dir().join(format!("sharing_test_{}", Uuid::new_v4()));
        fs::create_dir_all(&tmp_dir).unwrap();

        assert!(resolve_safe_destination(&tmp_dir, "../escape.jpg").is_err());

        let (_, first) = resolve_safe_destination(&tmp_dir, "IMG_001.jpg").unwrap();
        assert_eq!(first.file_name().unwrap(), "IMG_001.jpg");
        fs::write(&first, b"original").unwrap();

        let (temp, second) = resolve_safe_destination(&tmp_dir, "IMG_001.jpg").unwrap();
        assert_eq!(second.file_name().unwrap(), "IMG_001 (1).jpg");
        assert!(temp.file_name().unwrap().to_str().unwrap().ends_with(".part"));

        let _ = fs::remove_dir_all(&tmp_dir);
    }
}
