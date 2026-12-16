{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
  };

  outputs = inputs:
    inputs.flake-parts.lib.mkFlake {inherit inputs;} {
      systems = ["x86_64-linux"];
      perSystem = {pkgs, ...}: let
        devDeps = with pkgs; [
          # Editor tools
          codebook

          marksman
          efm-langserver
          pandoc
          markdownlint-cli2

          bash-language-server
          shellcheck
          shfmt

          nixd
          alejandra

          # Agent tools
          python3
          dasel
        ];
      in {
        devShells.default = pkgs.mkShell {
          nativeBuildInputs = devDeps;

          OPENAI_API_BASE = "http://localhost:11434/v1";
          OPENAI_API_KEY = "none";
          DOCS_MCP_EMBEDDING_MODEL = "EmbeddingGemma-2-VRAM-IGPU";
        };
      };
    };
}
