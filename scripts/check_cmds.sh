#!/bin/bash

# Ensure temp directory exists
mkdir -p "$ROOT_DIR/temp"

check() {
	for cmd in "$@"; do
		printf "checking for %s... " "$cmd"
		sleep 0.01
		if command -v "$cmd" >/dev/null 2>&1; then
			echo "found"
		else
			echo "not found"
			echo "Error: '$cmd' is missing. Aborting."
			exit 1
		fi
	done
}

# Detect a working C compiler
detect_host_cc() {
	for cc in gcc clang cc; do
		cc_path=$(command -v "$cc" 2>/dev/null)
		if [[ -n "$cc_path" ]]; then
			test_file="$ROOT_DIR/temp/test.c"
			test_bin="$ROOT_DIR/temp/test_cc"
			echo 'int main() { return 0; }' >"$test_file"
			if "$cc_path" "$test_file" -o "$test_bin" &>/dev/null; then
				"$test_bin" &>/dev/null
				if [[ $? -eq 0 ]]; then
					HOST_CC="$cc_path"
					rm -f "$test_file" "$test_bin"
					echo "Detected working Host C compiler: $HOST_CC"
					return
				fi
			fi
		fi
	done
	echo "No working C compiler detected. Aborting."
	exit 1
}

# Detect a working C++ compiler
detect_host_cxx() {
	for cxx in g++ clang++ c++; do
		cxx_path=$(command -v "$cxx" 2>/dev/null)
		if [[ -n "$cxx_path" ]]; then
			test_file="$ROOT_DIR/temp/test.cpp"
			test_bin="$ROOT_DIR/temp/test_cxx"
			echo 'int main() { return 0; }' >"$test_file"
			if "$cxx_path" "$test_file" -o "$test_bin" &>/dev/null; then
				"$test_bin" &>/dev/null
				if [[ $? -eq 0 ]]; then
					HOST_CXX="$cxx_path"
					rm -f "$test_file" "$test_bin"
					echo "Detected working Host C++ compiler: $HOST_CXX"
					return
				fi
			fi
		fi
	done
	echo "No working C++ compiler detected. Aborting."
	exit 1
}

check which curl wget tar zip sed meson \
	make autopoint cmake ninja autoconf automake libtool pkg-config makeinfo \
	gettext gperf bison flex git xz unzip file find cp mv rm ln svn nasm yasm

has_rust_target() {
	printf 'pub fn probe() {}\n' | "${RUSTC:-rustc}" --target "$RUST_TARGET" \
		--crate-type lib --emit metadata -o - - >/dev/null 2>&1
}

if [[ "$ARCH" != riscv64 ]]; then
	# A system Rust installation may only provide the host standard library.
	if ! has_rust_target; then
		cargo_bin="${CARGO_HOME:-$HOME/.cargo}/bin"
		if [[ -z "${RUSTC:-}" && -x "$cargo_bin/rustup" ]] &&
			PATH="$cargo_bin:$PATH" has_rust_target; then
			export PATH="$cargo_bin:$PATH"
			echo "Using Rust from $cargo_bin for $RUST_TARGET"
		else
			echo "Error: ${RUSTC:-rustc} cannot compile for $RUST_TARGET. Install the matching standard library or run 'rustup target add $RUST_TARGET'." >&2
			exit 1
		fi
	fi
	check rustc cargo
	if ! cargo cinstall --version >/dev/null 2>&1; then
		echo "Error: librsvg and rav1e require cargo-c. Run 'cargo install cargo-c --locked' and ensure its bin directory is on PATH." >&2
		exit 1
	fi
fi

detect_host_cc
detect_host_cxx

export HOST_CC HOST_CXX
check java javac
