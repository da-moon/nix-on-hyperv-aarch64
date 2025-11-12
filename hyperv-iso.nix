{ config, lib, pkgs, modulesPath, ... }:
let
  kernel_rev = "427645e3db3a8896714f22a3d3fe0c3f7b317ad4";
  kernelConfigSource = builtins.fetchurl {
    url = "https://raw.githubusercontent.com/microsoft/WSL2-Linux-Kernel/"
      + kernel_rev + "/arch/arm64/configs/config-wsl-arm64";
    sha256 = "fb796b219b53e20ef3c6e7d1259cd55d24f8551d2cc59b34e5dde7f05c75c15f";
  };
  rawKernelConfig = builtins.readFile kernelConfigSource;
  kernelConfigOverrides = {
    CONFIG_DEBUG_INFO_BTF = "n";
    CONFIG_DEBUG_INFO = "y";
    CONFIG_TRANSPARENT_HUGEPAGE = "y";
    CONFIG_CLEANCACHE = "y";
    CONFIG_FRONTSWAP = "y";
    CONFIG_ZSWAP = "y";
    CONFIG_KASAN = "n";
    CONFIG_UBSAN = "n";
    CONFIG_DEBUG_KERNEL = "n";
    CONFIG_KALLSYMS_ALL = "n";
    CONFIG_FUNCTION_TRACER = "n";
    CONFIG_STACK_TRACER = "n";
    CONFIG_CC_OPTIMIZE_FOR_SIZE = "y";
    CONFIG_SLUB_DEBUG = "n";
    CONFIG_HYPERV_IOMMU = "y";
  };
  setConfigLine =
    cfg: name: value:
    let
      replacements = [
        "${name}=y"
        "${name}=m"
        "${name}=n"
        "# ${name} is not set"
      ];
      replacementValue = "${name}=${value}";
      replaced = lib.replaceStrings
        replacements
        (lib.replicate (builtins.length replacements) replacementValue)
        cfg;
    in if replaced == cfg then cfg + "\n" + replacementValue + "\n" else replaced;
  patchedKernelConfig = lib.foldl'
    (cfg: name: setConfigLine cfg name (kernelConfigOverrides.${name}))
    rawKernelConfig
    (builtins.attrNames kernelConfigOverrides);
  kernelConfigFile = pkgs.writeText "config-wsl-arm64-custom" patchedKernelConfig;
  kernelBuildEnv = pkgs.buildFHSUserEnv {
    name = "wsl2-kernel-build-env";
    targetPkgs = pkgs:
      with pkgs; [
        gcc
        binutils
        gnumake
        pkg-config
        glibc
        glibc.dev
        ncurses
        ncurses.dev
        zlib
        zlib.dev
        openssl
        openssl.dev
        python3
        pahole
        elfutils
        pkgsCross.aarch64-multiplatform.buildPackages.gcc
        bc
        flex
        bison
        util-linux
      ];
    profile = ''
      export ARCH=arm64
      export CROSS_COMPILE=aarch64-unknown-linux-gnu-
      export PATH=${pkgs.pahole}/bin:$PATH
      export PAHOLE=${pkgs.pahole}/bin/pahole
      export KCFLAGS="-O2"
      export MAKEFLAGS="-j$(nproc)"
      export LDFLAGS="-Wl,--no-keep-memory,--reduce-memory-overheads"
      export LD_LIBRARY_PATH=${pkgs.elfutils}/lib:${pkgs.zlib}/lib:$LD_LIBRARY_PATH
      ulimit -m 3072000
    '';
  };
  linux_sgx_pkg = { fetchgit, buildLinux, ... }@args:
    buildLinux (args // rec {
      version = "6.6.87.2";
      modDirVersion = version;
      src = fetchgit {
        url = "https://github.com/microsoft/WSL2-Linux-Kernel.git";
        rev = kernel_rev;
        hash = "sha256-UYPqnn605nPplLqDnEKGZ625K+AahOqy3D1ENQE7d/8=";
      };
      configfile = kernelConfigFile;
      nativeBuildInputs = (args.nativeBuildInputs or [ ]) ++ [
        kernelBuildEnv
        pkgs.pahole
        pkgs.python3
        pkgs.zlib.dev
        pkgs.elfutils
      ];
      kernelPatches = [ ];
      extraMeta.branch = "6.6";
    } // (args.argsOverride or { }));
  linux_sgx = pkgs.callPackage linux_sgx_pkg { };
in {
  imports = [
    (modulesPath + "/installer/cd-dvd/installation-cd-minimal.nix")
  ];

  boot.kernelPackages = pkgs.recurseIntoAttrs (pkgs.linuxPackagesFor linux_sgx);
  boot.loader = {
    efi = {
      canTouchEfiVariables = true;
      efiSysMountPoint = "/boot";
    };
    grub = {
      efiSupport = true;
      device = "nodev";
    };
    systemd-boot.enable = false;
  };
  boot.blacklistedKernelModules = [ "hyperv_fb" ];
  boot.kernelParams = [ "nomodeset" ];

  networking.hostName = "nixos-hyperv-iso";
  networking.networkmanager.enable = true;
  networking.wireless.enable = lib.mkForce false;

  users.users.nixos = {
    isNormalUser = true;
    extraGroups = [ "wheel" "networkmanager" "video" "input" ];
    home = "/home/nixos";
    shell = pkgs.bash;
  };

  users.users.root.initialHashedPassword = lib.mkForce "$6$f4BoGo8gwVIXDoX6$vtYGTiqHYPotqf9IN88cKYjRiwj81kORFzxjbomTNo0gZHZeCz2WvoSH/vNqOrI/iXH2a478YvCO9MfDOASc3.";

  security.sudo.wheelNeedsPassword = false;

  environment.systemPackages = with pkgs; [
    vim
    wget
    curl
    jq
    htop
    iotop
    dos2unix
  ];

  virtualisation.hypervGuest = {
    enable = true;
  };

  services.xserver.enable = false;

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "yes";
      PasswordAuthentication = true;
    };
  };

  nixpkgs.hostPlatform = "aarch64-linux";
  nixpkgs.config.allowUnfree = true;
  system.stateVersion = "25.05";

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  services.libinput.enable = true;

  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [ pkgs.mesa ];
  };

  boot.kernelModules = [ "hv_sock" "hv_netvsc" "hv_storvsc" "hv_utils" "hv_vmbus" ];

  isoImage = {
    isoName = "nixos-hyperv-aarch64-6.6.87.2";
    volumeID = "NIXOSHVARM64";
  };
}
