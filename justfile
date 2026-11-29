# List the recipes
default:
    @just --list

# Core tests
test:
    cargo test --workspace

# Lint everything, warnings are errors
lint:
    cargo clippy --workspace --all-targets -- -D warnings

# Fill FILE with sample decks
seed file="target/demo.sqlite":
    rm -f {{file}} {{file}}-wal {{file}}-shm
    cargo run -q -p cardarang-core --example seed -- {{file}}

# Run the Linux app, on the sample collection unless FILE is given
run file="target/demo.sqlite":
    CARDARANG_DATA={{file}} cargo run -q -p cardarang-linux

# Screenshot the Linux app: just shot out.png study (or add, deck:<name>)
shot png open="" file="target/demo.sqlite":
    cargo build -q -p cardarang-linux
    CARDARANG_DATA={{file}} CARDARANG_OPEN={{open}} CARDARANG_SCREENSHOT={{png}} target/debug/cardarang

# Generate the Swift bindings into target/swift, to check what Swift sees
swift:
    cargo build -q -p cardarang-ffi
    cargo run -q -p uniffi-bindgen -- generate --library target/debug/libcardarang_ffi.so --language swift --out-dir target/swift
