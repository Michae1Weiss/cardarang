//! Media files: recognised by their bytes, stored under the SHA-256 of those bytes, never
//! changed once written. Sole writer of the files in the media folder.
//! Rules: docs/adr/0007-content-model.md

use std::cell::RefCell;
use std::collections::HashMap;
use std::fs;
use std::io::Write;
use std::path::PathBuf;

use sha2::{Digest, Sha256};
use uuid::Uuid;

use crate::{Error, Result};

/// Larger files are refused: a card is studied on a phone, often on mobile data.
pub const MAX_MEDIA_BYTES: usize = 25 * 1024 * 1024;

/// The lowercase hex SHA-256 of a file's bytes; checked on construction, so it is always
/// safe to use as a file name.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct MediaId(String);

impl MediaId {
    pub fn parse(id: &str) -> Result<Self> {
        let valid = id.len() == 64 && id.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'));
        if valid { Ok(MediaId(id.to_owned())) } else { Err(Error::InvalidMediaId(id.to_owned())) }
    }

    pub fn of(bytes: &[u8]) -> Self {
        let digest = Sha256::digest(bytes);
        MediaId(digest.iter().map(|b| format!("{b:02x}")).collect())
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MediaKind {
    Image,
    Audio,
    Video,
}

impl MediaKind {
    pub(crate) fn to_db(self) -> &'static str {
        match self {
            MediaKind::Image => "image",
            MediaKind::Audio => "audio",
            MediaKind::Video => "video",
        }
    }

    pub(crate) fn from_db(kind: &str) -> Self {
        match kind {
            "audio" => MediaKind::Audio,
            "video" => MediaKind::Video,
            _ => MediaKind::Image,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Media {
    pub id: MediaId,
    pub kind: MediaKind,
    pub mime: String,
    /// Bytes.
    pub size: u64,
    /// Pixels; `None` for audio and video.
    pub width: Option<u32>,
    pub height: Option<u32>,
}

impl Media {
    /// Checks the bytes against the accepted formats and reads an image's size.
    pub(crate) fn inspect(bytes: &[u8]) -> Result<Media> {
        if bytes.len() > MAX_MEDIA_BYTES {
            return Err(Error::MediaTooLarge(bytes.len()));
        }
        let (kind, mime) = sniff(bytes).ok_or(Error::UnsupportedMedia)?;
        let (width, height) = match kind {
            MediaKind::Image => {
                let size = imagesize::blob_size(bytes).map_err(|_| Error::UnsupportedMedia)?;
                (Some(size.width as u32), Some(size.height as u32))
            }
            MediaKind::Audio | MediaKind::Video => (None, None),
        };
        Ok(Media {
            id: MediaId::of(bytes),
            kind,
            mime: mime.to_owned(),
            size: bytes.len() as u64,
            width,
            height,
        })
    }
}

/// The accepted formats of ADR 0007, by their magic bytes.
fn sniff(b: &[u8]) -> Option<(MediaKind, &'static str)> {
    use MediaKind::*;
    if b.starts_with(b"\x89PNG\r\n\x1a\n") {
        return Some((Image, "image/png"));
    }
    if b.starts_with(&[0xFF, 0xD8, 0xFF]) {
        return Some((Image, "image/jpeg"));
    }
    if b.starts_with(b"GIF87a") || b.starts_with(b"GIF89a") {
        return Some((Image, "image/gif"));
    }
    if b.len() >= 12 && &b[0..4] == b"RIFF" && &b[8..12] == b"WEBP" {
        return Some((Image, "image/webp"));
    }
    if b.len() >= 12 && &b[4..8] == b"ftyp" {
        return match &b[8..12] {
            b"M4A " | b"M4B " => Some((Audio, "audio/mp4")),
            b"isom" | b"iso2" | b"iso4" | b"iso5" | b"iso6" | b"mp41" | b"mp42" | b"avc1"
            | b"M4V " | b"dash" => Some((Video, "video/mp4")),
            _ => None,
        };
    }
    if b.starts_with(b"ID3") {
        return Some((Audio, "audio/mpeg"));
    }
    // A frame sync: ADTS (AAC) has layer bits 00, MPEG audio (MP3) does not.
    if b.len() >= 2 && b[0] == 0xFF && b[1] & 0xE0 == 0xE0 {
        return Some(if b[1] & 0x06 == 0 { (Audio, "audio/aac") } else { (Audio, "audio/mpeg") });
    }
    None
}

/// Where the files live: a folder next to the collection, or memory for tests and servers
/// that keep files elsewhere.
pub(crate) enum MediaStore {
    Dir(PathBuf),
    Memory(RefCell<HashMap<MediaId, Vec<u8>>>),
}

impl MediaStore {
    pub(crate) fn has(&self, id: &MediaId) -> bool {
        match self {
            MediaStore::Dir(dir) => dir.join(id.as_str()).is_file(),
            MediaStore::Memory(files) => files.borrow().contains_key(id),
        }
    }

    pub(crate) fn read(&self, id: &MediaId) -> Result<Vec<u8>> {
        match self {
            MediaStore::Dir(dir) => fs::read(dir.join(id.as_str())).map_err(|e| match e.kind() {
                std::io::ErrorKind::NotFound => Error::NotFound,
                _ => Error::Io(e),
            }),
            MediaStore::Memory(files) => files.borrow().get(id).cloned().ok_or(Error::NotFound),
        }
    }

    /// Writes the file unless it exists. A crash leaves either no file or the whole one: the
    /// bytes go to a temporary file, reach the disk, and are then renamed into place.
    pub(crate) fn write(&self, id: &MediaId, bytes: &[u8]) -> Result<()> {
        if self.has(id) {
            return Ok(());
        }
        match self {
            MediaStore::Dir(dir) => {
                fs::create_dir_all(dir)?;
                let tmp = dir.join(format!(".{}.{}.tmp", id.as_str(), Uuid::now_v7()));
                let mut file = fs::File::create(&tmp)?;
                file.write_all(bytes)?;
                file.sync_all()?;
                fs::rename(&tmp, dir.join(id.as_str()))?;
                Ok(())
            }
            MediaStore::Memory(files) => {
                files.borrow_mut().insert(id.clone(), bytes.to_vec());
                Ok(())
            }
        }
    }

    pub(crate) fn path(&self, id: &MediaId) -> Option<PathBuf> {
        match self {
            MediaStore::Dir(dir) => Some(dir.join(id.as_str())),
            MediaStore::Memory(_) => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The smallest valid PNG: one transparent pixel.
    pub(crate) const PIXEL_PNG: &[u8] = &[
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44,
        0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F,
        0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00,
        0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
        0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ];

    #[test]
    fn a_png_is_an_image_with_its_pixel_size() {
        let media = Media::inspect(PIXEL_PNG).unwrap();
        assert_eq!((media.kind, media.mime.as_str()), (MediaKind::Image, "image/png"));
        assert_eq!((media.width, media.height), (Some(1), Some(1)));
        assert_eq!(media.id, MediaId::of(PIXEL_PNG));
    }

    #[test]
    fn formats_are_told_apart_by_their_bytes() {
        let ftyp = |brand: &[u8; 4]| [&[0, 0, 0, 0x18][..], b"ftyp", brand].concat();
        assert_eq!(sniff(&ftyp(b"M4A ")), Some((MediaKind::Audio, "audio/mp4")));
        assert_eq!(sniff(&ftyp(b"isom")), Some((MediaKind::Video, "video/mp4")));
        assert_eq!(sniff(&ftyp(b"heic")), None);
        assert_eq!(sniff(b"ID3\x04"), Some((MediaKind::Audio, "audio/mpeg")));
        assert_eq!(sniff(&[0xFF, 0xFB, 0x90]), Some((MediaKind::Audio, "audio/mpeg")));
        assert_eq!(sniff(&[0xFF, 0xF1, 0x50]), Some((MediaKind::Audio, "audio/aac")));
        assert_eq!(sniff(b"GIF89a"), Some((MediaKind::Image, "image/gif")));
        assert_eq!(sniff(b"RIFF\0\0\0\0WEBPVP8 "), Some((MediaKind::Image, "image/webp")));
        assert_eq!(sniff(b"%PDF-1.7"), None);
    }

    #[test]
    fn an_id_that_is_not_a_hash_is_refused() {
        assert!(MediaId::parse("../../etc/passwd").is_err());
        assert!(MediaId::parse(&"A".repeat(64)).is_err());
        assert!(MediaId::parse(MediaId::of(b"x").as_str()).is_ok());
    }

    #[test]
    fn a_file_is_written_once_and_read_back() {
        let dir = tempfile::tempdir().unwrap();
        let store = MediaStore::Dir(dir.path().join("media"));
        let id = MediaId::of(PIXEL_PNG);
        store.write(&id, PIXEL_PNG).unwrap();
        store.write(&id, PIXEL_PNG).unwrap();
        assert_eq!(store.read(&id).unwrap(), PIXEL_PNG);
        assert_eq!(fs::read_dir(dir.path().join("media")).unwrap().count(), 1);
    }
}
