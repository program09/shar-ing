use thiserror::Error;

/// Typed, recoverable errors returned by the shar-ing core engine.
#[derive(Debug, Error)]
pub enum SharingError {
    #[error("Invalid input: {0}")]
    InvalidInput(String),

    #[error("Protocol error: {0}")]
    Protocol(String),

    #[error("Control message too large ({size} bytes; max {max} bytes)")]
    MessageTooLarge { size: usize, max: usize },

    #[error("Invalid or unsafe file name: {0}")]
    InvalidFileName(String),

    #[error("Unsupported media type (only photos and videos are supported in MVP): {0}")]
    UnsupportedMediaType(String),

    #[error("Device is not paired: {0}")]
    NotPaired(String),

    #[error("Pairing rejected: {0}")]
    PairingRejected(String),

    #[error("Pairing request expired")]
    PairingExpired,

    #[error("Device identity verification failed (certificate fingerprint mismatch)")]
    CertificateMismatch { expected: String, actual: String },

    #[error("TLS error: {0}")]
    Tls(String),

    #[error("Network error: {0}")]
    Network(String),

    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),

    #[error("Integrity check failed (SHA-256 mismatch): expected {expected}, got {actual}")]
    ChecksumMismatch { expected: String, actual: String },

    #[error("Transfer cancelled: {0}")]
    Cancelled(String),

    #[error("Transfer rejected by receiver: {0}")]
    TransferRejected(String),

    #[error("Discovery error: {0}")]
    Discovery(String),

    #[error("Internal error: {0}")]
    Internal(String),
}

impl SharingError {
    pub fn code(&self) -> &'static str {
        match self {
            Self::InvalidInput(_) => "INVALID_INPUT",
            Self::Protocol(_) => "PROTOCOL_ERROR",
            Self::MessageTooLarge { .. } => "MESSAGE_TOO_LARGE",
            Self::InvalidFileName(_) => "INVALID_FILE_NAME",
            Self::UnsupportedMediaType(_) => "UNSUPPORTED_MEDIA_TYPE",
            Self::NotPaired(_) => "NOT_PAIRED",
            Self::PairingRejected(_) => "PAIRING_REJECTED",
            Self::PairingExpired => "PAIRING_EXPIRED",
            Self::CertificateMismatch { .. } => "CERTIFICATE_MISMATCH",
            Self::Tls(_) => "TLS_ERROR",
            Self::Network(_) => "NETWORK_ERROR",
            Self::Io(_) => "IO_ERROR",
            Self::ChecksumMismatch { .. } => "CHECKSUM_MISMATCH",
            Self::Cancelled(_) => "CANCELLED",
            Self::TransferRejected(_) => "TRANSFER_REJECTED",
            Self::Discovery(_) => "DISCOVERY_ERROR",
            Self::Internal(_) => "INTERNAL_ERROR",
        }
    }
}

pub type SharingResult<T> = Result<T, SharingError>;
