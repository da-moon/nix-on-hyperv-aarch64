# nix-on-hyperv-aarch64

NixOS on Hyper-V on aarch64 architecture ( e.g Recent Surface Pro Models )

## Snippets

- Building the ISO ( ran this inside a hyperv VM on my surface pro 11)

```bash
nix-build '<nixpkgs/nixos>' \
  -A config.system.build.isoImage \
  -I nixos-config="$PWD/hyperv-iso.nix" \
  -o "$PWD/result"
```