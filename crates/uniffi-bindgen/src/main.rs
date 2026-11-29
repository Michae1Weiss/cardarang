//! The UniFFI binding generator, pinned to the workspace's UniFFI version:
//! `cargo run -p uniffi-bindgen -- generate --library LIB --language swift --out-dir DIR`.

fn main() {
    uniffi::uniffi_bindgen_main()
}
