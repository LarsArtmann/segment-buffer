{
  description = "High-throughput local buffer for cloud sync: spools batches to zstd+CBOR segment files with ack-based deletion and filename-based crash recovery";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    crane.url = "github:ipetkov/crane";
    # rust-overlay gives us pinned MSRV (1.87) and nightly toolchains
    # alongside whatever nixpkgs' default stable happens to be.
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      # Inline systems: nixpkgs 26.11 dropped x86_64-darwin, which github:nix-systems/default still lists.
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      imports = [ inputs.treefmt-nix.flakeModule ];

      perSystem =
        {
          config,
          pkgs,
          lib,
          ...
        }:
        let
          # Extend pkgs with rust-bin from rust-overlay so we can pull pinned
          # MSRV and nightly toolchains without changing default behavior.
          # `inputs` is available via closure (flake-parts injects it).
          pkgsRust = pkgs.extend (import inputs.rust-overlay);

          craneLib = inputs.crane.mkLib pkgs;

          # MSRV-pinned crane: proves `packages.default` builds on the crate's
          # declared floor (1.87), not just on whatever nixpkgs stable ships.
          # The checks (test/clippy/doc) keep using `craneLib` (stable) for
          # broader coverage; only the shipped package is MSRV-locked.
          craneLibMsrv = (inputs.crane.mkLib pkgsRust).overrideToolchain (
            p: p.rust-bin.stable."1.87.0".minimal
          );

          # Source filtered to Cargo-relevant files for build caching.
          src = craneLib.cleanCargoSource ./.;

          # zstd-sys compiles bundled libzstd from C (needs a C compiler, which
          # stdenv provides in builds); system zstd + pkg-config cover the
          # optional system-lib path used by some zstd-sys configurations.
          commonArgs = {
            inherit src;
            nativeBuildInputs = [ pkgs.pkg-config ];
            buildInputs = [ pkgs.zstd ];
            strictDeps = true;
            # (No postUnpack copy of README.md is needed. lib.rs used to embed
            # it via include_str! for the crate-root rustdoc, which
            # cleanCargoSource strips — that embedding was removed because it
            # also leaked a broken doctest from the README into `cargo test --doc`.
            # docs.rs renders the README via the `readme` field in Cargo.toml
            # regardless, so no README is needed inside the sandbox.)
            # Link against the Nix-provided libzstd instead of letting
            # zstd-sys compile its bundled C from source on every cold build.
            # zstd-sys's build.rs checks this env var and, when set, probes
            # libzstd via pkg-config (preferring a static link), skipping the
            # ~30-file C compile that dominated the cold test check (~164s →
            # much faster). Safe because the versions are kept in lock-step:
            # zstd-sys 2.0.16 ships `+zstd.1.5.7` and nixpkgs unstable provides
            # exactly zstd 1.5.7. A future drift would surface as a pkg-config
            # version-mismatch, never as silent corruption (the zstd frame
            # format is forward/backward compatible across 1.5.x anyway).
            ZSTD_SYS_USE_PKG_CONFIG = "1";
          };

          # Build dependencies once (with the encryption feature so aes-gcm and
          # rand are vendored), then reuse the artifacts across every check.
          cargoArtifacts = craneLib.buildDepsOnly (
            commonArgs
            // {
              cargoExtraArgs = "--features encryption";
            }
          );

          # Dependency artifacts built under the MSRV toolchain, reused by
          # `packages.default` so it does not rebuild deps from scratch.
          cargoArtifactsMsrv = craneLibMsrv.buildDepsOnly (
            commonArgs
            // {
              cargoExtraArgs = "--features encryption";
            }
          );
        in
        {
          devShells = {
            # Reproducible dev shell. mkShell (not mkShellNoCC) because zstd-sys
            # compiles bundled C and needs a C compiler from stdenv.
            default = pkgs.mkShell {
              packages = with pkgs; [
                rustc
                cargo
                rustfmt
                clippy
                rust-analyzer
                zstd
                pkg-config
                cargo-nextest
                bacon
                curl
                # Supply-chain scanners invoked by buildflow (cargo-audit,
                # cargo-deny) and verify-gate.sh; without them buildflow
                # falls back to `nix run nixpkgs#...` without project deps.
                cargo-audit
                cargo-deny
                # Formatters invoked by buildflow via `nix develop --command <tool>`.
                # nixfmt also backs the treefmt config below (programs.nixfmt).
                nixfmt
                dprint
                shfmt
                prettier
              ];
            };

            # Minimal CI shell: just the toolchain.
            ci = pkgs.mkShell {
              packages = with pkgs; [
                rustc
                cargo
                rustfmt
                clippy
              ];
            };

            # MSRV verification shell — pinned Rust 1.87 (the floor declared in
            # Cargo.toml's `rust-version`). Use this to validate that the crate
            # actually compiles on its declared MSRV:
            #
            #   nix develop .#msrv -c cargo check --all-targets --features encryption
            #
            # (Note: `cargo +1.87.0` syntax is rustup-only and does NOT work
            # inside a Nix shell — use the shell's cargo directly.)
            msrv = pkgs.mkShell {
              packages = [
                pkgsRust.rust-bin.stable."1.87.0".default
                pkgs.pkg-config
                pkgs.zstd
              ];
            };

            # Fuzz shell — nightly Rust for libfuzzer-sys / `cargo +nightly fuzz`.
            # Use this to actually run the fuzz targets:
            #
            #   nix develop .#fuzz -c cargo fuzz run fuzz_corrupted_read -- -max_total_time=60
            fuzz = pkgs.mkShell {
              packages = [
                (pkgsRust.rust-bin.nightly.latest.minimal.override {
                  extensions = [
                    "rust-src"
                    "rustc-codegen-cranelift"
                    "rustc-dev"
                  ];
                })
                pkgs.pkg-config
                pkgs.zstd
              ];
            };
          };

          packages.default = craneLibMsrv.buildPackage (
            commonArgs
            // {
              cargoArtifacts = cargoArtifactsMsrv;
              cargoExtraArgs = "--features encryption";
              doCheck = false;
              meta = with lib; {
                description = "High-throughput local buffer for cloud sync: zstd+CBOR segment spool with ack-based deletion";
                homepage = "https://github.com/LarsArtmann/segment-buffer";
                license = licenses.asl20;
                # Library-only crate: the build produces rlibs, no executable,
                # so mainProgram is deliberately OMITTED — `mainProgram = null`
                # documents the absence in nixpkgs terms, but nix >= 2.2x
                # materializes meta.mainProgram into the NIX_MAIN_PROGRAM env
                # attribute and rejects a null there ("The `env` attribute set
                # can only contain derivation, string, boolean or integer
                # attributes"). `nix run` is served by the fuzz-* apps.
                maintainers = [
                  {
                    name = "Lars Artmann";
                    github = "LarsArtmann";
                  }
                ];
                platforms = platforms.unix;
              };
            }
          );

          checks = {
            build = config.packages.default;
            test = craneLib.cargoTest (
              commonArgs
              // {
                inherit cargoArtifacts;
                cargoExtraArgs = "--features encryption";
                cargoTestExtraArgs = "--no-fail-fast";
              }
            );
            clippy = craneLib.cargoClippy (
              commonArgs
              // {
                inherit cargoArtifacts;
                cargoExtraArgs = "--all-targets --features encryption";
                cargoClippyExtraArgs = "-- -D warnings";
              }
            );
            fmt = craneLib.cargoFmt { src = ./.; };
            doc = craneLib.cargoDoc (
              commonArgs
              // {
                inherit cargoArtifacts;
                # Note: crane's cargoDoc already passes `--no-deps`, so it must
                # NOT be repeated here — recent crane versions turned the
                # duplicate into a hard `cargo doc` error
                # ("the argument '--no-deps' cannot be used multiple times").
                cargoExtraArgs = "--features encryption";
              }
            );
          };

          treefmt = {
            projectRootFile = "Cargo.toml";
            programs = {
              nixfmt.enable = true;
              rustfmt = {
                enable = true;
                # Match the crate's edition so `nix fmt` agrees with `cargo fmt`.
                edition = "2021";
              };
            };
          };

          # Reproducible fuzz runners. Each app runs one cargo-fuzz target
          # under the pinned nightly toolchain for `seconds` (default 60).
          # Override via:
          #   nix run .#fuzz-corrupted-read -- 300
          #   nix run .#fuzz-recovery -- --max-len=4096
          apps =
            let
              mkFuzzApp = target: description: {
                type = "app";
                meta = {
                  inherit description;
                  homepage = "https://github.com/LarsArtmann/segment-buffer";
                  license = lib.licenses.asl20;
                  mainProgram = "fuzz-${target}";
                  maintainers = [
                    {
                      name = "Lars Artmann";
                      github = "LarsArtmann";
                    }
                  ];
                };
                program = "${pkgs.writeShellScriptBin "fuzz-${target}" ''
                  set -euo pipefail
                  export PATH="${
                    pkgs.lib.makeBinPath [
                      (pkgsRust.rust-bin.nightly.latest.minimal.override {
                        extensions = [ "rust-src" ];
                      })
                      pkgs.cargo
                    ]
                  }:$PATH"
                  export LD_LIBRARY_PATH="${
                    pkgs.lib.makeLibraryPath [ pkgs.zstd ]
                  }''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
                  # cargo-fuzz needs to be on PATH; expect the caller to have
                  # installed it once via `cargo install cargo-fuzz`.
                  export PATH="$HOME/.cargo/bin:$PATH"
                  cd "$PWD"
                  exec cargo-fuzz run ${target} -- -max_total_time="''${1:-60}" "''${@:2}"
                ''}/bin/fuzz-${target}";
              };
            in
            {
              fuzz-corrupted-read = mkFuzzApp "fuzz_corrupted_read" "Fuzz decode_segment against corrupted segment bytes";
              fuzz-recovery = mkFuzzApp "fuzz_recovery" "Fuzz crash recovery against arbitrary segment directories";
            };
        };
    };
}
